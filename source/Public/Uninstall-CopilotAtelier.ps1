function Uninstall-CopilotAtelier
{
    <#
        .SYNOPSIS
            Removes verified deployment files while preserving personal content.

        .DESCRIPTION
            Validates the entire Deployment record before removing files. Only
            regular files with a matching recorded SHA-256 are removed. Modified
            and untracked files are preserved, along with Discovery links needed
            to reach them. Empty managed directories and matching Discovery links
            are removed without following links. Legacy deployments without file
            ownership are reported and left untouched.

            VS Code settings, keybindings, environment variables, module versions,
            and native plugin installations are not removed. Their prior state
            is not owned by the Deployment record. While COPILOT_ALLOW_ALL is on
            at User scope, which versions before 7.0.0 set without asking, a
            warning says what it does and names the command that removes it.

            A competing local operation on the same Canonical target is refused.
            Recover an interrupted apply with the updated Install-CopilotAtelier
            before removal. Coordination does not lock cloud sync across machines.

            The private Contributor profile in the Canonical target's contributor
            folder is personal content and stays. Before any file is removed, the
            registration file ~/.copilot/hooks/contributor-profile.json is
            reconciled under the profile lock and removed when this module owns
            it: its bytes match the hash its record holds, whichever template
            wrote it. The lock stays held until the hook scripts are removed, so
            no profile write can register the hook meanwhile. A foreign or
            modified registration, a pending one whose record arrived without
            the file, or a held lock stops the removal before anything changes
            and names the file, because removing the hook scripts would leave it
            warning on every tool call. Open chats keep the hooks they loaded
            until restarted.

            The Copilot CLI home that Install-CopilotAtelier -IncludeCopilotCliHome
            created loses the variants whose bytes still match its manifest, the
            staging files an interrupted write left, and its instructions, hooks,
            and skills links together with the other Discovery links. Its
            manifest goes last, once nothing it records is kept and no link of
            the home still reaches the Canonical target; while the manifest
            stays, the Deployment record stays too, and a warning names what
            keeps the manifest: once that is restored or removed, the next
            uninstallation finishes the home. A variant you edited, or a link in
            its place, is kept and reported. The files the Copilot CLI wrote
            there itself, such as its configuration, sign-in state, logs, and
            sessions, stay, and so does the home while they are in it. A home
            that serves another Canonical target is left as it is, also when an
            installation into that target rewrote the manifest during this
            removal, and so, with a warning, is a home without a manifest that
            is a link or has an agents folder that is one. An invalid manifest,
            or a home that has a manifest but is a link or has an agents folder
            that is one, stops the removal before anything changes and says how
            to recover. When no Deployment record is left but the home still
            serves the Canonical target, a warning says how to remove the home.
            The -WhatIf preview names the variants it would remove.

        .PARAMETER TargetPath
            Explicit Canonical target. Defaults to the normal profile resolver,
            which fails instead of prompting when OneDrive selection is ambiguous.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Uninstall-CopilotAtelier -WhatIf

            Previews removal without changing the profile.

        .EXAMPLE
            Uninstall-CopilotAtelier -TargetPath ~/CopilotAtelier -Confirm:$false

            Removes unchanged owned files from the selected deployment.

        .LINK
            https://github.com/raandree/CopilotAtelier
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $TargetPath
    )

    $ErrorActionPreference = 'Stop'
    $pathParameters = @{ NonInteractive = $true }
    if ($PSBoundParameters.ContainsKey('TargetPath'))
    {
        $pathParameters.TargetPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($TargetPath)
    }
    $path = Get-CopilotAtelierPath @pathParameters

    # Environment variables stay, so the one an earlier installation set without asking is named while it is on.
    $toolApproval = Get-CopilotAtelierCliToolApproval
    if ($toolApproval.IsOn)
    {
        Write-Warning -Message "COPILOT_ALLOW_ALL is still '$($toolApproval.Value)' at User scope, $($toolApproval.Effect). Uninstall-CopilotAtelier leaves environment variables as they are; to remove it, run $($toolApproval.RemoveCommand), $($toolApproval.Reopen)."
    }

    $record = Get-CopilotAtelierDeploymentRecord -TargetPath $path.TargetPath
    $removed = [System.Collections.Generic.List[string]]::new()
    $preserved = [System.Collections.Generic.List[string]]::new()
    $planned = [System.Collections.Generic.List[object]]::new()
    # One comparer decides which links reach the Canonical target, here and for the Copilot CLI home.
    $targetComparer = Get-CopilotAtelierPathComparer -Path $path.TargetPath
    $directories = [System.Collections.Generic.HashSet[string]]::new($targetComparer)
    $registration = $null

    if ($null -eq $record -or $record.SchemaVersion -ne 1)
    {
        if ($null -ne $record)
        {
            Write-Warning -Message 'Legacy Deployment record has no file ownership. Nothing was removed.'
        }
        else
        {
            $homeManifest = $null
            try
            {
                $homeManifest = Get-CopilotAtelierCliHomeManifest -Path $path.CopilotCliHome
            }
            catch
            {
                Write-Verbose -Message "Cannot read the Copilot CLI home manifest: $($_.Exception.Message)"
            }

            if ($null -ne $homeManifest -and $targetComparer.Equals($homeManifest.canonicalTarget, $path.TargetPath.TrimEnd([char[]] '\/')))
            {
                Write-Warning -Message "Found no Deployment record in '$($path.TargetPath)', but the Copilot CLI home '$($path.CopilotCliHome)' still serves it, so the home was left as it is. To remove the home, delete its manifest first and then its instructions, hooks, and skills links without recursion, as Migration and rollback in the README describes; or run Install-CopilotAtelier -TargetPath '$($path.TargetPath)' -SkipCopilotCliEnvironment and then Uninstall-CopilotAtelier -TargetPath '$($path.TargetPath)', which leave the VS Code settings and keybindings that installation merges."
            }
        }
        return [pscustomobject]@{ TargetPath = $path.TargetPath; RemovedFiles = @(); PreservedFiles = @(); PlannedFiles = @() }
    }
    if ($record.Applying)
    {
        throw 'An interrupted deployment must be recovered with Install-CopilotAtelier before removal.'
    }
    $recordHash = (Get-FileHash -LiteralPath $path.DeploymentManifestPath -Algorithm SHA256).Hash
    $copilotCliHomePlan = Get-CopilotAtelierCliHomeRemovalPlan -Path $path.CopilotCliHome -TargetPath $path.TargetPath
    $copilotCliHomeResult = $null
    if ($null -ne $copilotCliHomePlan)
    {
        if ($copilotCliHomePlan.HasManifest -and -not $copilotCliHomePlan.Applies)
        {
            Write-Warning -Message "Left the Copilot CLI home '$($path.CopilotCliHome)' as it is: it serves another Canonical target, '$($copilotCliHomePlan.RecordedTarget)'."
        }

        $copilotCliHomeResult = [pscustomobject]@{
            Path = $path.CopilotCliHome
            PlannedFiles = @($copilotCliHomePlan.Remove | ForEach-Object -Process { $_.RelativePath })
            RemovedFiles = @()
            PreservedFiles = @($copilotCliHomePlan.PreservedFiles)
            HomeRemoved = $false
        }
    }

    foreach ($file in $record.Files)
    {
        $destination = Join-Path -Path $path.TargetPath -ChildPath $file.Path
        $parent = Split-Path -Path $destination -Parent
        while ($parent -and $parent -ne $path.TargetPath)
        {
            $null = $directories.Add($parent)
            $parent = Split-Path -Path $parent -Parent
        }
        if (-not (Test-Path -LiteralPath $destination))
        {
            continue
        }
        if ((Test-Path -LiteralPath $destination -PathType Leaf) -and
            (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -eq $file.Sha256)
        {
            $planned.Add($file)
        }
        else
        {
            $preserved.Add($file.Path)
            Write-Warning -Message "Preserved modified file '$($file.Path)'."
        }
    }

    $removalAction = "Remove $($planned.Count) verified deployment files and empty managed directories"
    if ($null -ne $copilotCliHomePlan -and $copilotCliHomePlan.Applies)
    {
        $removalAction += ", and $(@($copilotCliHomePlan.Remove).Count) Copilot CLI variant(s) with the links of the Copilot CLI home '$($path.CopilotCliHome)'"
    }

    if ($PSCmdlet.ShouldProcess($path.TargetPath, $removalAction))
    {
        $deploymentLock = Enter-CopilotAtelierDeploymentLock -TargetPath $path.TargetPath
        try
        {
            if ((Get-FileHash -LiteralPath $path.DeploymentManifestPath -Algorithm SHA256).Hash -ne $recordHash)
            {
                throw 'Deployment changed before removal. Retry with the current Deployment record.'
            }

            <#
                The contributor profile registration runs a deployed hook script
                on every tool call, so it is reconciled before any file goes, and
                the profile lock stays held until the scripts are gone, so no
                writer can register while they go; a registration that cannot be
                reconciled stops the removal here. The profile itself is personal
                content and stays.
            #>
            . (Get-CopilotAtelierContributorProfileScriptPath)
            $contributorUninstall = Invoke-ContributorRegistrationUninstall -Location (Resolve-ContributorProfileLocation -UserHome $path.UserHome)
            try
            {
                foreach ($file in $planned)
                {
                    $destination = Join-Path -Path $path.TargetPath -ChildPath $file.Path
                    Assert-CopilotAtelierRegularPath -LiteralPath $destination -RootPath $path.TargetPath
                    if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $file.Sha256)
                    {
                        throw "Deployment changed during removal: '$($file.Path)'."
                    }
                    Remove-Item -LiteralPath $destination -Force -Confirm:$false
                    $removed.Add($file.Path)
                }

                foreach ($directoryName in @('agents', 'instructions', 'skills', 'prompts', 'hooks'))
                {
                    $null = $directories.Add((Join-Path -Path $path.TargetPath -ChildPath $directoryName))
                }
                foreach ($directory in $directories | Sort-Object -Property Length -Descending)
                {
                    Assert-CopilotAtelierRegularPath -LiteralPath $directory -RootPath $path.TargetPath
                    if ([System.IO.Directory]::Exists($directory) -and [System.IO.Directory]::GetFileSystemEntries($directory).Length -eq 0)
                    {
                        [System.IO.Directory]::Delete($directory, $false)
                    }
                }
            }
            finally
            {
                Exit-ContributorRegistrationUninstall -Handle $contributorUninstall
            }

            $registration = $contributorUninstall.Status

            $linkRoots = @($path.CopilotRoot)
            foreach ($directoryName in @('agents', 'instructions', 'skills', 'prompts', 'hooks'))
            {
                $destination = Join-Path -Path $path.TargetPath -ChildPath $directoryName
                if (Test-Path -LiteralPath $destination)
                {
                    continue
                }
                $linkRoots = @($path.CopilotRoot)
                if ($directoryName -eq 'skills')
                {
                    $linkRoots += Join-Path -Path $path.UserHome -ChildPath '.claude'
                    $linkRoots += Join-Path -Path $path.UserHome -ChildPath '.agents'
                }
                # Without its manifest too, so a home whose manifest an earlier version removed loses its links.
                if ($null -ne $copilotCliHomePlan -and $directoryName -in @('instructions', 'skills', 'hooks'))
                {
                    $linkRoots += $path.CopilotCliHome
                }
                foreach ($linkRoot in $linkRoots)
                {
                    Assert-CopilotAtelierRegularPath -LiteralPath $linkRoot -RootPath $linkRoot
                    $linkPath = Join-Path -Path $linkRoot -ChildPath $directoryName
                    $linkTarget = Resolve-CopilotAtelierLinkTarget -LinkPath $linkPath
                    if ($linkTarget -and $targetComparer.Equals($linkTarget, $destination.TrimEnd([char[]] '\/')))
                    {
                        Remove-Item -LiteralPath $linkPath -Force -Confirm:$false
                    }
                }
            }

            # The Copilot CLI writes its own files into its home; while any is there, the home stays.
            if ($null -ne $copilotCliHomePlan)
            {
                $copilotCliHomeResult = Remove-CopilotAtelierCliHome -Plan $copilotCliHomePlan -LinkComparer $targetComparer -Confirm:$false
            }

            # A home that keeps its manifest is reached again only through the record.
            if ($null -ne $copilotCliHomeResult -and $copilotCliHomeResult.ManifestKept)
            {
                $keptBy = @($copilotCliHomeResult.KeptBy)
                $reason = if ($keptBy.Count -gt 0) { ': ' + ($keptBy -join '; ') } else { '' }
                Write-Warning -Message "Kept the Deployment record in '$($path.TargetPath)', because the Copilot CLI home '$($path.CopilotCliHome)' keeps its manifest$reason. Once you restore or remove what keeps it, the next Uninstall-CopilotAtelier finishes the home."
            }
            elseif ($preserved.Count -eq 0)
            {
                Remove-Item -LiteralPath $path.DeploymentManifestPath -Force -Confirm:$false
            }
            if ([System.IO.Directory]::Exists($path.TargetPath) -and [System.IO.Directory]::GetFileSystemEntries($path.TargetPath).Length -eq 0)
            {
                [System.IO.Directory]::Delete($path.TargetPath, $false)
            }
        }
        finally
        {
            $deploymentLock.Dispose()
        }
    }

    [pscustomobject]@{
        TargetPath = $path.TargetPath
        RemovedFiles = @($removed)
        PreservedFiles = @($preserved)
        PlannedFiles = @($planned | ForEach-Object -Process { $_.Path })
        ContributorRegistration = $registration
        CopilotCliHome = $copilotCliHomeResult
    }
}
