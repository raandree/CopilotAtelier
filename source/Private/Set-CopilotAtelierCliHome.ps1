function Set-CopilotAtelierCliHome
{
    <#
        .SYNOPSIS
            Creates or refreshes the Copilot CLI home that carries the composed
            client variants together with the lifecycle Instructions, hooks, and
            Skills.

        .DESCRIPTION
            The Copilot CLI and VS Code both read ~/.copilot/agents, so the
            composed Copilot CLI variant of a Custom agent cannot sit there
            beside the VS Code profile without a second discovery entry. This
            command gives the variants a home of their own, which only a CLI
            started with COPILOT_HOME pointing at it reads. Its agents folder
            holds the composed variants alone; instructions, hooks, and skills
            are links to the Canonical target, the same folders ~/.copilot links
            to, so the CLI there loads the Pre-flight and Post-flight
            Instructions and runs the push guard. The hook lines find their
            scripts under ~/.copilot/hooks/scripts, never under COPILOT_HOME.

            Each variant is written byte for byte as the adapter composes it and
            recorded with its SHA-256 in .copilot-atelier-cli-home.json. A later
            run rewrites only a file that still has the recorded hash, so a
            variant edited in place is kept and reported, and a file this module
            did not write there is never adopted, even when its bytes match. A
            recorded variant that is no longer composed is removed when
            unchanged. A link that cannot be created is reported with a warning,
            because without the hooks link no push guard runs there. Nothing here
            sets COPILOT_HOME.

        .PARAMETER Path
            The Copilot CLI home.

        .PARAMETER TargetPath
            The Canonical target whose instructions, hooks, and skills the home
            links to.

        .PARAMETER Variant
            The composed variants to place in the agents folder. Each needs
            FileName and Content, as Get-CopilotAtelierClientAdapter returns them.

        .PARAMETER LinkItemType
            Junction on Windows, SymbolicLink elsewhere.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Set-CopilotAtelierCliHome -Path ~/.copilot-atelier-cli -TargetPath ~/CopilotAtelier -Variant (Get-CopilotAtelierClientAdapter -Client copilot-cli) -LinkItemType Junction

            Writes the composed Copilot CLI variants and links the home to the Canonical target.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $Path,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $TargetPath,

        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [psobject[]]
        $Variant,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Junction', 'SymbolicLink')]
        [System.String]
        $LinkItemType
    )

    $ErrorActionPreference = 'Stop'

    $manifestPath = Join-Path -Path $Path -ChildPath '.copilot-atelier-cli-home.json'
    $agentPath = Join-Path -Path $Path -ChildPath 'agents'
    $encoding = [System.Text.UTF8Encoding]::new($false)
    $isWindowsHost = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    $comparer = if ($isWindowsHost) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
    $comparison = if ($isWindowsHost) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

    $getHash = {
        param ([System.Byte[]] $Byte)

        $sha256 = [System.Security.Cryptography.SHA256]::Create()

        try
        {
            [System.BitConverter]::ToString($sha256.ComputeHash($Byte)).Replace('-', '').ToLowerInvariant()
        }
        finally
        {
            $sha256.Dispose()
        }
    }

    # Stages next to the destination, then replaces it, so a reader never sees half a file.
    $writeFile = {
        param ([System.String] $Destination, [System.Byte[]] $Byte)

        $stagePath = Join-Path -Path (Split-Path -Path $Destination -Parent) -ChildPath ('.copilot-atelier-cli-{0}.tmp' -f [guid]::NewGuid().ToString('N'))
        $stream = $null
        $created = $false

        try
        {
            Assert-CopilotAtelierRegularPath -LiteralPath $stagePath -RootPath $Path
            $stream = [System.IO.File]::Open($stagePath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            $created = $true
            $stream.Write($Byte, 0, $Byte.Length)
            $stream.Flush($true)
            $stream.Dispose()
            $stream = $null
            Assert-CopilotAtelierRegularPath -LiteralPath $Destination -RootPath $Path

            if ([System.IO.File]::Exists($Destination))
            {
                [System.IO.File]::Replace($stagePath, $Destination, [System.Management.Automation.Language.NullString]::Value)
            }
            else
            {
                [System.IO.File]::Move($stagePath, $Destination)
            }
        }
        finally
        {
            if ($stream)
            {
                $stream.Dispose()
            }

            if ($created -and [System.IO.File]::Exists($stagePath))
            {
                Remove-Item -LiteralPath $stagePath -Force -Confirm:$false
            }
        }
    }

    Assert-CopilotAtelierRegularPath -LiteralPath $agentPath -RootPath $Path

    $manifest = Get-CopilotAtelierCliHomeManifest -Path $Path
    $recorded = [System.Collections.Generic.Dictionary[string, string]]::new($comparer)

    foreach ($entry in @($manifest.files))
    {
        if ($entry)
        {
            $recorded[$entry.path] = $entry.sha256
        }
    }

    #region Decide every variant before the first write.
    $plan = [System.Collections.Generic.List[psobject]]::new()
    $composed = [System.Collections.Generic.HashSet[string]]::new($comparer)

    foreach ($current in $Variant)
    {
        if ([string] $current.FileName -cnotmatch '\A[A-Za-z][A-Za-z0-9._-]*\.agent\.md\z')
        {
            throw "The Copilot CLI variant file name '$($current.FileName)' is not a plain Custom agent file name."
        }

        $relativePath = 'agents/' + $current.FileName

        if (-not $composed.Add($relativePath))
        {
            throw "Two Copilot CLI variants would both be written to '$relativePath'."
        }

        $byte = $encoding.GetBytes([string] $current.Content)
        $hash = & $getHash $byte
        $destination = Join-Path -Path $agentPath -ChildPath $current.FileName
        Assert-CopilotAtelierRegularPath -LiteralPath $destination -RootPath $Path

        $action = 'Write'
        $recordHash = $hash
        $reason = $null

        if ([System.IO.Directory]::Exists($destination))
        {
            $action = 'Keep'
            $recordHash = $null
            $reason = "a directory is in the way of the Copilot CLI variant '$relativePath'"
        }
        elseif ([System.IO.File]::Exists($destination))
        {
            $currentHash = & $getHash ([System.IO.File]::ReadAllBytes($destination))

            if (-not $recorded.ContainsKey($relativePath))
            {
                $action = 'Keep'
                $recordHash = $null
                $reason = "the Copilot CLI variant '$relativePath' was not written by this module, so it is not adopted, even with matching bytes. Remove it and install again to let this module own it"
            }
            elseif ($currentHash -ceq $hash)
            {
                # Already current: either unchanged or written by a run that stopped before its manifest.
                $action = 'Current'
            }
            elseif ($currentHash -cne $recorded[$relativePath])
            {
                $action = 'Keep'
                $recordHash = $recorded[$relativePath]
                $reason = "the Copilot CLI variant '$relativePath' was changed after this module wrote it, so it is not refreshed. Remove it and install again to get the current variant"
            }
        }

        $plan.Add([pscustomobject] @{
                RelativePath = $relativePath
                Destination  = $destination
                Byte         = $byte
                Action       = $action
                RecordHash   = $recordHash
                Reason       = $reason
            })
    }

    $retired = [System.Collections.Generic.List[psobject]]::new()

    foreach ($relativePath in @($recorded.Keys))
    {
        if ($composed.Contains($relativePath))
        {
            continue
        }

        $destination = Join-Path -Path $Path -ChildPath $relativePath
        Assert-CopilotAtelierRegularPath -LiteralPath $destination -RootPath $Path

        if (-not [System.IO.File]::Exists($destination))
        {
            continue
        }

        $unchanged = (& $getHash ([System.IO.File]::ReadAllBytes($destination))) -ceq $recorded[$relativePath]
        $retired.Add([pscustomobject] @{
                RelativePath = $relativePath
                Destination  = $destination
                Unchanged    = $unchanged
                RecordHash   = $recorded[$relativePath]
            })
    }
    #endregion

    $written = [System.Collections.Generic.List[string]]::new()
    $preserved = [System.Collections.Generic.List[string]]::new()
    $removed = [System.Collections.Generic.List[string]]::new()
    $nextFile = [System.Collections.Generic.List[psobject]]::new()

    if (-not $PSCmdlet.ShouldProcess($Path, 'Write the Copilot CLI variants and link the Copilot CLI home to the Canonical target'))
    {
        return [pscustomobject] @{
            Path           = $Path
            WrittenFiles   = @()
            PreservedFiles = @()
            RemovedFiles   = @()
        }
    }

    if (-not [System.IO.Directory]::Exists($agentPath))
    {
        $null = New-Item -ItemType Directory -Path $agentPath -Force
    }

    foreach ($entry in $plan)
    {
        switch ($entry.Action)
        {
            'Write'
            {
                & $writeFile $entry.Destination $entry.Byte
                $written.Add($entry.RelativePath)
                Write-Information -MessageData "Copilot CLI variant written: $($entry.Destination)"
            }
            'Keep'
            {
                $preserved.Add($entry.RelativePath)
                Write-Warning -Message "Preserved '$($entry.Destination)': $($entry.Reason)."
            }
        }

        if ($entry.RecordHash)
        {
            $nextFile.Add([pscustomobject] @{ path = $entry.RelativePath; sha256 = $entry.RecordHash })
        }
    }

    foreach ($entry in $retired)
    {
        if ($entry.Unchanged)
        {
            Assert-CopilotAtelierRegularPath -LiteralPath $entry.Destination -RootPath $Path
            Remove-Item -LiteralPath $entry.Destination -Force -Confirm:$false
            $removed.Add($entry.RelativePath)
            Write-Information -MessageData "Removed retired Copilot CLI variant: $($entry.Destination)"
        }
        else
        {
            $preserved.Add($entry.RelativePath)
            $nextFile.Add([pscustomobject] @{ path = $entry.RelativePath; sha256 = $entry.RecordHash })
            Write-Warning -Message "Preserved '$($entry.Destination)': the retired Copilot CLI variant was changed after this module wrote it."
        }
    }

    foreach ($directoryName in @('instructions', 'hooks', 'skills'))
    {
        $linkPath = Join-Path -Path $Path -ChildPath $directoryName
        $linkTarget = Join-Path -Path $TargetPath -ChildPath $directoryName

        Set-CustomizationLink -LinkPath $linkPath -TargetPath $linkTarget -LinkItemType $LinkItemType

        $link = Get-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue
        $resolved = if ($link -and $link.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) -and @($link.Target).Count -eq 1)
        {
            $target = [string] @($link.Target)[0]
            if (-not [System.IO.Path]::IsPathRooted($target))
            {
                $target = Join-Path -Path $Path -ChildPath $target
            }

            [System.IO.Path]::GetFullPath($target).TrimEnd([char[]] '\/')
        }

        if (-not [string]::Equals($resolved, $linkTarget.TrimEnd([char[]] '\/'), $comparison))
        {
            Write-Warning -Message "The Copilot CLI home's '$directoryName' is not linked to '$linkTarget', so the Copilot CLI there runs without the $directoryName this module deploys$(if ($directoryName -eq 'hooks') { ', and no hook guards a push' }). Make '$linkPath' an empty folder or remove it, then install again."
        }
    }

    $nextManifest = [ordered] @{
        schema          = 1
        owner           = 'CopilotAtelier/Install-CopilotAtelier'
        canonicalTarget = $TargetPath
        files           = @($nextFile | Sort-Object -Property path)
    }

    & $writeFile $manifestPath ($encoding.GetBytes((ConvertTo-Json -InputObject $nextManifest -Depth 5)))

    Write-Information -MessageData "Copilot CLI home: $Path"
    Write-Information -MessageData "  Start the Copilot CLI with COPILOT_HOME set to '$Path' to use it; this command never sets COPILOT_HOME."

    [pscustomobject] @{
        Path           = $Path
        WrittenFiles   = @($written)
        PreservedFiles = @($preserved)
        RemovedFiles   = @($removed)
    }
}
