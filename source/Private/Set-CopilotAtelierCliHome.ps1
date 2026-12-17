function Set-CopilotAtelierCliHome
{
    <#
        .SYNOPSIS
            Applies a Copilot CLI home plan: writes the composed client variants
            and links the home to the lifecycle Instructions, hooks, and Skills.

        .DESCRIPTION
            The Copilot CLI and VS Code both read ~/.copilot/agents, so the
            composed Copilot CLI variant of a Custom agent cannot sit there
            beside the VS Code profile without a second discovery entry. This
            command gives the variants a home of their own, which the Copilot
            CLI reads only when COPILOT_HOME points at it. Its agents folder
            holds the composed variants alone; instructions, hooks, and skills
            are links to the Canonical target, the same folders ~/.copilot links
            to, so the CLI there loads the Pre-flight and Post-flight
            Instructions and runs the push guard. The hook lines find their
            scripts under ~/.copilot/hooks/scripts, never under COPILOT_HOME.

            It applies what Get-CopilotAtelierCliHomePlan decided. The staging
            files an interrupted write left go first. Before the first variant
            is written, the manifest records the hash each write is about to
            leave, so a run that stops halfway leaves files a later run still
            recognises as its own. A file is hashed again right before it is
            overwritten or removed, and a link is checked again right before it
            is created or re-pointed; either is kept when it changed meanwhile.
            A write that fails names the file. The final manifest names the
            Canonical target and each variant with its SHA-256. A link that is
            not this module's stays as it is and is reported, because without
            the hooks link no push guard runs there: an instructions or skills
            link with a warning once and then as information while it stays the
            same, which the manifest records as keptLinks, and a hooks link with
            a warning every time. Nothing here sets COPILOT_HOME.

        .PARAMETER Plan
            The plan Get-CopilotAtelierCliHomePlan returned, with Action Apply.

        .PARAMETER LinkItemType
            Junction on Windows, SymbolicLink elsewhere.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Set-CopilotAtelierCliHome -Plan (Get-CopilotAtelierCliHomePlan -Path ~/.copilot-atelier-cli -TargetPath ~/CopilotAtelier -Variant (Get-CopilotAtelierClientAdapter -Client copilot-cli)) -LinkItemType Junction

            Writes the composed Copilot CLI variants and links the home to the Canonical target.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSObject]
        $Plan,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Junction', 'SymbolicLink')]
        [System.String]
        $LinkItemType
    )

    $ErrorActionPreference = 'Stop'

    if ($Plan.Action -ne 'Apply')
    {
        throw "The Copilot CLI home plan for '$($Plan.Path)' is '$($Plan.Action)', not Apply."
    }

    $Path = $Plan.Path
    $manifestPath = Join-Path -Path $Path -ChildPath '.copilot-atelier-cli-home.json'
    $agentPath = Join-Path -Path $Path -ChildPath 'agents'
    $encoding = [System.Text.UTF8Encoding]::new($false)
    $comparer = Get-CopilotAtelierPathComparer -Path $Path

    $getFileHash = {
        param ([System.String] $LiteralPath)

        (Get-FileHash -LiteralPath $LiteralPath -Algorithm SHA256).Hash.ToLowerInvariant()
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
        catch
        {
            throw "Could not write '$Destination': $($_.Exception.GetBaseException().Message)"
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

    $writeManifest = {
        param ([System.String] $CanonicalTarget, [System.Collections.IDictionary[]] $File, [System.Collections.IDictionary] $KeptLink)

        $content = [ordered] @{
            schema          = 1
            owner           = 'CopilotAtelier/Install-CopilotAtelier'
            canonicalTarget = $CanonicalTarget
            files           = @($File | Sort-Object -Property { $_.path })
        }

        if ($null -ne $KeptLink -and $KeptLink.Count -gt 0)
        {
            $content.keptLinks = $KeptLink
        }

        & $writeFile $manifestPath ($encoding.GetBytes((ConvertTo-Json -InputObject $content -Depth 5)))
    }

    # Whether a link is still as the plan saw it, so one the user put there since stays theirs.
    $isAsPlanned = {
        param ([System.Management.Automation.PSObject] $Link)

        try
        {
            $attributes = [System.IO.File]::GetAttributes($Link.LinkPath)
        }
        catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException]
        {
            return $Link.Action -eq 'Create'
        }

        if ($attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint))
        {
            $resolved = Resolve-CopilotAtelierLinkTarget -LinkPath $Link.LinkPath

            return $Link.Action -eq 'Repoint' -and $resolved -and $comparer.Equals($resolved, $Link.CurrentTarget)
        }

        return $Link.Action -eq 'Create' -and $attributes.HasFlag([System.IO.FileAttributes]::Directory) -and
            [System.IO.Directory]::GetFileSystemEntries($Link.LinkPath).Length -eq 0
    }

    $written = [System.Collections.Generic.List[string]]::new()
    $preserved = [System.Collections.Generic.List[string]]::new()
    $removed = [System.Collections.Generic.List[string]]::new()
    $nextFile = [System.Collections.Generic.List[System.Collections.IDictionary]]::new()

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

    Assert-CopilotAtelierCliHomeLayout -Path $Path

    # Named by $writeFile alone and created with CreateNew, so they are this module's.
    foreach ($stagePath in @($Plan.Staging))
    {
        Assert-CopilotAtelierRegularPath -LiteralPath $stagePath -RootPath $Path

        if ([System.IO.File]::Exists($stagePath))
        {
            Remove-Item -LiteralPath $stagePath -Force -Confirm:$false
            Write-Verbose -Message "Removed a staging file an interrupted write left: $stagePath"
        }
    }

    #region Record the intent before the first variant write.
    if (@($Plan.Variant | Where-Object -Property Action -EQ -Value 'Write').Count -gt 0)
    {
        $intent = [System.Collections.Generic.List[System.Collections.IDictionary]]::new()

        foreach ($entry in $Plan.Variant)
        {
            switch ($entry.Action)
            {
                'Write'
                {
                    if ($null -eq $entry.CurrentHash)
                    {
                        $intent.Add([ordered] @{ path = $entry.RelativePath; sha256 = $entry.Hash })
                    }
                    else
                    {
                        $intent.Add([ordered] @{ path = $entry.RelativePath; sha256 = $entry.CurrentHash; pendingSha256 = $entry.Hash })
                    }
                }
                default
                {
                    if ($entry.RecordHash)
                    {
                        $intent.Add([ordered] @{ path = $entry.RelativePath; sha256 = $entry.RecordHash })
                    }
                }
            }
        }

        foreach ($entry in $Plan.Retired)
        {
            if ($entry.Action -eq 'Keep')
            {
                continue
            }

            $record = [ordered] @{ path = $entry.RelativePath; sha256 = $entry.RecordHash }
            if ($entry.PendingHash)
            {
                $record.pendingSha256 = $entry.PendingHash
            }

            $intent.Add($record)
        }

        # The recorded target stays until the links follow, so a run that stops here can still re-point them.
        $intentTarget = if ($Plan.RecordedTarget) { $Plan.RecordedTarget } else { $Plan.TargetPath }
        $intentKeptLink = [ordered] @{}
        foreach ($link in @($Plan.Link | Where-Object -Property Reported -EQ -Value $true))
        {
            $intentKeptLink[$link.Name] = $link.Reason
        }

        & $writeManifest $intentTarget @($intent) $intentKeptLink
    }
    #endregion

    foreach ($entry in $Plan.Variant)
    {
        $action = $entry.Action
        $reason = $entry.Reason
        $recordHash = $entry.RecordHash

        if ($action -eq 'Write')
        {
            $nowHash = if ([System.IO.File]::Exists($entry.Destination)) { & $getFileHash $entry.Destination }

            if ($null -ne $nowHash -and $nowHash -cne $entry.CurrentHash -and $nowHash -cne $entry.Hash)
            {
                $action = 'Keep'
                $recordHash = $entry.CurrentHash
                $reason = if ($null -eq $entry.CurrentHash)
                {
                    "the Copilot CLI variant '$($entry.RelativePath)' appeared while this installation ran, so it is not adopted. Remove it and install again to let this module own it"
                }
                else
                {
                    "the Copilot CLI variant '$($entry.RelativePath)' changed while this installation ran, so it is not refreshed. Remove it and install again to get the current variant"
                }
            }
        }

        switch ($action)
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
                Write-Warning -Message "Preserved '$($entry.Destination)': $reason."
            }
        }

        if ($recordHash)
        {
            $nextFile.Add([ordered] @{ path = $entry.RelativePath; sha256 = $recordHash })
        }
    }

    foreach ($entry in $Plan.Retired)
    {
        if ($entry.Action -eq 'Keep')
        {
            $preserved.Add($entry.RelativePath)
            Write-Warning -Message "Preserved '$($entry.Destination)': $($entry.Reason)."
            continue
        }

        Assert-CopilotAtelierRegularPath -LiteralPath $entry.Destination -RootPath $Path

        if (-not [System.IO.File]::Exists($entry.Destination))
        {
            continue
        }

        $nowHash = & $getFileHash $entry.Destination

        if ($nowHash -ceq $entry.RecordHash -or ($entry.PendingHash -and $nowHash -ceq $entry.PendingHash))
        {
            Remove-Item -LiteralPath $entry.Destination -Force -Confirm:$false
            $removed.Add($entry.RelativePath)
            Write-Information -MessageData "Removed retired Copilot CLI variant: $($entry.Destination)"
        }
        else
        {
            $preserved.Add($entry.RelativePath)
            $nextFile.Add([ordered] @{ path = $entry.RelativePath; sha256 = $entry.RecordHash })
            Write-Warning -Message "Preserved '$($entry.Destination)': the retired Copilot CLI variant was changed after this module wrote it."
        }
    }

    $keptLink = [ordered] @{}

    foreach ($link in $Plan.Link)
    {
        $consequence = "the Copilot CLI there runs without the $($link.Name) this module deploys$(if ($link.Name -eq 'hooks') { ', and no hook guards a push' })"

        if ($link.Action -eq 'Foreign')
        {
            $message = "The Copilot CLI home's '$($link.Name)' is not a link to '$($link.LinkTarget)' (it $($link.Reason)), so it stays as it is, and $consequence. Remove '$($link.LinkPath)' and install again to link it."

            # A hooks link of the user's own is warned about every time, because no hook guards a push there.
            if ($link.Name -ne 'hooks')
            {
                $keptLink[$link.Name] = $link.Reason
            }

            if ($link.Reported)
            {
                Write-Information -MessageData $message
            }
            else
            {
                Write-Warning -Message $message
            }

            continue
        }

        if ($link.Action -in @('Create', 'Repoint'))
        {
            if (-not (& $isAsPlanned $link))
            {
                Write-Warning -Message "The Copilot CLI home's '$($link.Name)' changed while this installation ran, so it stays as it is, and $consequence. Remove '$($link.LinkPath)' and install again to link it."
                continue
            }

            Set-CustomizationLink -LinkPath $link.LinkPath -TargetPath $link.LinkTarget -LinkItemType $LinkItemType
        }

        $resolved = Resolve-CopilotAtelierLinkTarget -LinkPath $link.LinkPath

        if (-not $resolved -or -not $comparer.Equals($resolved, $link.LinkTarget))
        {
            Write-Warning -Message "The Copilot CLI home's '$($link.Name)' is not linked to '$($link.LinkTarget)', so $consequence. Make '$($link.LinkPath)' an empty folder or remove it, then install again."
        }
    }

    & $writeManifest $Plan.TargetPath @($nextFile) $keptLink

    Write-Information -MessageData "Copilot CLI home: $Path"
    Write-Information -MessageData "  Start the Copilot CLI with COPILOT_HOME set to '$Path' to use it; this command never sets COPILOT_HOME."

    [pscustomobject] @{
        Path           = $Path
        WrittenFiles   = @($written)
        PreservedFiles = @($preserved)
        RemovedFiles   = @($removed)
    }
}
