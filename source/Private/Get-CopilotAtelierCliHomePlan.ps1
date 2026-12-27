function Get-CopilotAtelierCliHomePlan
{
    <#
        .SYNOPSIS
            Decides what an installation writes, keeps, removes, and links in the
            Copilot CLI home, before anything is written.

        .DESCRIPTION
            Checks that the home and its agents folder are plain folders, reads
            and validates the manifest, and compares the Canonical target the
            manifest records with the one being installed. A home that serves
            another Canonical target is planned as Skip, with the reason, unless
            -Retarget is given; then the links that address the recorded target
            are planned to point at the new one.

            Each composed variant is planned as Write, Current, or Keep. A file
            counts as written by this module when its bytes have the recorded
            SHA-256 or the pending one an interrupted run recorded before its
            write. A file with other bytes is kept: changed after this module
            wrote it, or never written by it, which is never adopted, even with
            matching bytes. A link in a variant's place is kept and reported,
            and nothing is written or read through it. A recorded variant that is
            no longer composed is planned for removal, unless a link is in its
            place; the apply step hashes it again first. The staging files an
            interrupted write left are planned for removal.

            Each of the instructions, hooks, and skills folders is planned as
            Create, Current, Repoint, or Foreign. Foreign is a link to somewhere
            else, a folder with content, or a file: it stays as it is, because it
            is the user's. A Foreign instructions or skills folder that the
            manifest records as already reported, with the same reason, is
            marked Reported; a Foreign hooks folder never is, because no hook
            guards a push there. A link planned as Repoint records the target it
            resolved to, so the apply step can check it again.

            Refusals name what is wrong and how to recover. Nothing here writes.

        .PARAMETER Path
            The Copilot CLI home.

        .PARAMETER TargetPath
            The Canonical target the home links to.

        .PARAMETER Variant
            The composed variants, each with FileName and Content, as
            Get-CopilotAtelierClientAdapter returns them.

        .PARAMETER Retarget
            Points a home that serves another Canonical target at this one.
            Install-CopilotAtelier passes -IncludeCopilotCliHome here.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Get-CopilotAtelierCliHomePlan -Path ~/.copilot-atelier-cli -TargetPath ~/CopilotAtelier -Variant (Get-CopilotAtelierClientAdapter -Client copilot-cli)

            Returns the plan for refreshing the home without writing anything.
    #>
    [CmdletBinding()]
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

        [Parameter()]
        [System.Management.Automation.SwitchParameter]
        $Retarget
    )

    $ErrorActionPreference = 'Stop'

    Assert-CopilotAtelierCliHomeLayout -Path $Path

    $manifest = Get-CopilotAtelierCliHomeManifest -Path $Path
    $agentPath = Join-Path -Path $Path -ChildPath 'agents'
    $encoding = [System.Text.UTF8Encoding]::new($false)
    $comparer = Get-CopilotAtelierPathComparer -Path $Path

    $targetFullPath = [System.IO.Path]::GetFullPath($TargetPath)
    if ($targetFullPath.Length -gt [System.IO.Path]::GetPathRoot($targetFullPath).Length)
    {
        $targetFullPath = $targetFullPath.TrimEnd([char[]] '\/')
    }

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

    $recordedTarget = if ($null -ne $manifest) { $manifest.canonicalTarget }
    $previousTarget = $null

    if ($null -ne $recordedTarget -and -not $comparer.Equals($recordedTarget, $targetFullPath))
    {
        if (-not $Retarget)
        {
            return [pscustomobject] @{
                Path           = $Path
                TargetPath     = $targetFullPath
                RecordedTarget = $recordedTarget
                Action         = 'Skip'
                Reason         = "it serves another Canonical target, '$recordedTarget'. Install with -IncludeCopilotCliHome to point it at '$targetFullPath'; until then it keeps the variants and links it has."
                Variant        = @()
                Retired        = @()
                Link           = @()
                Staging        = @()
            }
        }

        $previousTarget = $recordedTarget
    }

    $recorded = [System.Collections.Generic.Dictionary[string, psobject]]::new($comparer)

    foreach ($entry in @($manifest.files))
    {
        if ($entry)
        {
            $recorded[$entry.path] = $entry
        }
    }

    #region Variants
    $variantPlan = [System.Collections.Generic.List[psobject]]::new()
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
        $isLink = Test-CopilotAtelierLeafLink -LiteralPath $destination -RootPath $Path

        $entry = if ($recorded.ContainsKey($relativePath)) { $recorded[$relativePath] }
        $action = 'Write'
        $currentHash = $null
        $recordHash = $hash
        $reason = $null

        if ($isLink)
        {
            $action = 'Keep'
            $recordHash = $null
            $reason = "the Copilot CLI variant '$relativePath' is a link, so nothing is written through it. Remove the link and install again to get the current variant"
        }
        elseif ([System.IO.Directory]::Exists($destination))
        {
            $action = 'Keep'
            $recordHash = $null
            $reason = "a directory is in the way of the Copilot CLI variant '$relativePath'"
        }
        elseif ([System.IO.File]::Exists($destination))
        {
            $currentHash = & $getHash ([System.IO.File]::ReadAllBytes($destination))

            if ($null -eq $entry)
            {
                $action = 'Keep'
                $recordHash = $null
                $reason = "the Copilot CLI variant '$relativePath' was not written by this module, so it is not adopted, even with matching bytes. Remove it and install again to let this module own it"
            }
            elseif ($currentHash -ceq $hash)
            {
                $action = 'Current'
            }
            elseif ($currentHash -cne $entry.sha256 -and $currentHash -cne $entry.pendingSha256)
            {
                $action = 'Keep'
                $recordHash = $entry.sha256
                $reason = "the Copilot CLI variant '$relativePath' was changed after this module wrote it, so it is not refreshed. Remove it and install again to get the current variant"
            }
        }

        $variantPlan.Add([pscustomobject] @{
                RelativePath = $relativePath
                Destination  = $destination
                Byte         = $byte
                Hash         = $hash
                CurrentHash  = $currentHash
                Action       = $action
                RecordHash   = $recordHash
                Reason       = $reason
            })
    }
    #endregion

    #region Recorded variants that are no longer composed
    $retired = [System.Collections.Generic.List[psobject]]::new()

    foreach ($relativePath in @($recorded.Keys))
    {
        if ($composed.Contains($relativePath))
        {
            continue
        }

        $destination = Join-Path -Path $Path -ChildPath $relativePath

        if (Test-CopilotAtelierLeafLink -LiteralPath $destination -RootPath $Path)
        {
            $retired.Add([pscustomobject] @{
                    RelativePath = $relativePath
                    Destination  = $destination
                    Action       = 'Keep'
                    Reason       = "the retired Copilot CLI variant '$relativePath' is a link, not the file this module wrote, so it is not removed. Remove the link yourself if you no longer need it"
                    RecordHash   = $null
                    PendingHash  = $null
                })
            continue
        }

        if (-not [System.IO.File]::Exists($destination))
        {
            continue
        }

        $retired.Add([pscustomobject] @{
                RelativePath = $relativePath
                Destination  = $destination
                Action       = 'Remove'
                Reason       = $null
                RecordHash   = $recorded[$relativePath].sha256
                PendingHash  = $recorded[$relativePath].pendingSha256
            })
    }
    #endregion

    #region Links
    $linkPlan = [System.Collections.Generic.List[psobject]]::new()

    foreach ($directoryName in @('instructions', 'hooks', 'skills'))
    {
        $linkPath = Join-Path -Path $Path -ChildPath $directoryName
        $linkTarget = Join-Path -Path $targetFullPath -ChildPath $directoryName
        $action = 'Create'
        $reason = $null
        $attributes = $null
        $resolved = $null

        try
        {
            $attributes = [System.IO.File]::GetAttributes($linkPath)
        }
        catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException]
        {
            Write-Verbose -Message "Copilot CLI home link does not exist yet: $linkPath"
        }

        if ($null -ne $attributes)
        {
            if ($attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint))
            {
                $resolved = Resolve-CopilotAtelierLinkTarget -LinkPath $linkPath

                if ($resolved -and $comparer.Equals($resolved, $linkTarget))
                {
                    $action = 'Current'
                }
                elseif ($resolved -and $previousTarget -and $comparer.Equals($resolved, (Join-Path -Path $previousTarget -ChildPath $directoryName)))
                {
                    $action = 'Repoint'
                }
                else
                {
                    $action = 'Foreign'
                    $reason = if ($resolved) { "links to '$resolved'" } else { 'is a link this module cannot read' }
                }
            }
            elseif ($attributes.HasFlag([System.IO.FileAttributes]::Directory))
            {
                if ([System.IO.Directory]::GetFileSystemEntries($linkPath).Length -gt 0)
                {
                    $action = 'Foreign'
                    $reason = 'is a folder with content of its own'
                }
            }
            else
            {
                $action = 'Foreign'
                $reason = 'is a file'
            }
        }

        $reported = $action -eq 'Foreign' -and $directoryName -ne 'hooks' -and $null -ne $manifest -and
            $manifest.keptLinks.ContainsKey($directoryName) -and $manifest.keptLinks[$directoryName] -ceq $reason

        $linkPlan.Add([pscustomobject] @{
                Name          = $directoryName
                LinkPath      = $linkPath
                LinkTarget    = $linkTarget
                Action        = $action
                Reason        = $reason
                CurrentTarget = $resolved
                Reported      = [System.Boolean] $reported
            })
    }
    #endregion

    [pscustomobject] @{
        Path           = $Path
        TargetPath     = $targetFullPath
        RecordedTarget = $recordedTarget
        Action         = 'Apply'
        Reason         = $null
        Variant        = @($variantPlan)
        Retired        = @($retired)
        Link           = @($linkPlan)
        Staging        = @(Get-CopilotAtelierCliHomeStagingFile -Path $Path)
    }
}
