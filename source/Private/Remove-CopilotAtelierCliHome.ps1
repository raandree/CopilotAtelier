function Remove-CopilotAtelierCliHome
{
    <#
        .SYNOPSIS
            Removes from the Copilot CLI home what a removal plan names, then the
            manifest, the agents folder, and the home once they are this
            module's alone.

        .DESCRIPTION
            Runs after Uninstall-CopilotAtelier removed the home's links to the
            Canonical target together with the other Discovery links, and before
            it removes the Deployment record. Each planned variant is hashed
            again right before it goes and kept when it changed meanwhile. The
            staging files an interrupted write left go too. The manifest goes
            last, and only when nothing it records was kept and no instructions,
            hooks, or skills link of the home still reaches the Canonical target,
            decided under the comparer Uninstall-CopilotAtelier removed the links
            with. ManifestKept in the result tells Uninstall-CopilotAtelier to
            keep the Deployment record as well, so a later uninstallation still
            finds the home it has to finish. The agents folder and the home go
            when they are empty. A home that serves another Canonical target is
            left as it is. The files the Copilot CLI writes there itself, such as
            its configuration, sign-in state, logs, and sessions, are personal
            content, so the home stays while any is in it.

        .PARAMETER Plan
            The plan Get-CopilotAtelierCliHomeRemovalPlan returned before the
            removal started.

        .PARAMETER LinkComparer
            The filename comparer Uninstall-CopilotAtelier decided with which
            links reach the Canonical target.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Remove-CopilotAtelierCliHome -Plan (Get-CopilotAtelierCliHomeRemovalPlan -Path ~/.copilot-atelier-cli -TargetPath ~/CopilotAtelier) -LinkComparer ([System.StringComparer]::OrdinalIgnoreCase)

            Removes the unchanged variants and reports the ones it kept.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter(Mandatory = $true)]
        [System.Management.Automation.PSObject]
        $Plan,

        [Parameter(Mandatory = $true)]
        [System.Collections.Generic.IEqualityComparer[System.String]]
        $LinkComparer
    )

    $ErrorActionPreference = 'Stop'

    $Path = $Plan.Path
    $removed = [System.Collections.Generic.List[string]]::new()
    $preserved = [System.Collections.Generic.List[string]]::new()
    $manifestPath = Join-Path -Path $Path -ChildPath '.copilot-atelier-cli-home.json'
    $agentPath = Join-Path -Path $Path -ChildPath 'agents'
    $homeRemoved = $false

    foreach ($file in @($Plan.PreservedFiles))
    {
        $preserved.Add($file)
    }

    foreach ($file in @($Plan.Remove))
    {
        Assert-CopilotAtelierRegularPath -LiteralPath $file.Destination -RootPath $Path

        if (-not [System.IO.File]::Exists($file.Destination))
        {
            continue
        }

        if ((Get-FileHash -LiteralPath $file.Destination -Algorithm SHA256).Hash.ToLowerInvariant() -cne $file.Hash)
        {
            $preserved.Add($file.RelativePath)
            Write-Warning -Message "Preserved Copilot CLI variant '$($file.Destination)': it changed during the removal."
            continue
        }

        if ($PSCmdlet.ShouldProcess($file.Destination, 'Remove the Copilot CLI variant'))
        {
            Remove-Item -LiteralPath $file.Destination -Force -Confirm:$false
            $removed.Add($file.RelativePath)
        }
    }

    # A home that serves another Canonical target is not this removal's to tidy.
    if (-not $Plan.HasManifest -or $Plan.Applies)
    {
        if ($Plan.Applies -and $preserved.Count -eq 0)
        {
            $linkLeft = @(
                foreach ($directoryName in @('instructions', 'hooks', 'skills'))
                {
                    $resolved = Resolve-CopilotAtelierLinkTarget -LinkPath (Join-Path -Path $Path -ChildPath $directoryName)

                    if ($resolved -and $LinkComparer.Equals($resolved, (Join-Path -Path $Plan.TargetPath -ChildPath $directoryName)))
                    {
                        $directoryName
                    }
                }
            )

            if ($linkLeft.Count -eq 0 -and $PSCmdlet.ShouldProcess($manifestPath, 'Remove the Copilot CLI home manifest'))
            {
                Assert-CopilotAtelierRegularPath -LiteralPath $manifestPath -RootPath $Path

                if ([System.IO.File]::Exists($manifestPath))
                {
                    Remove-Item -LiteralPath $manifestPath -Force -Confirm:$false
                }
            }
        }

        # Named by Set-CopilotAtelierCliHome alone and created with CreateNew, so they are this module's.
        foreach ($stagePath in @($Plan.Staging))
        {
            Assert-CopilotAtelierRegularPath -LiteralPath $stagePath -RootPath $Path

            if ([System.IO.File]::Exists($stagePath))
            {
                Remove-Item -LiteralPath $stagePath -Force -Confirm:$false
            }
        }

        Assert-CopilotAtelierRegularPath -LiteralPath $agentPath -RootPath $Path

        if ([System.IO.Directory]::Exists($agentPath) -and [System.IO.Directory]::GetFileSystemEntries($agentPath).Length -eq 0)
        {
            [System.IO.Directory]::Delete($agentPath, $false)
        }

        Assert-CopilotAtelierRegularPath -LiteralPath $Path -RootPath $Path

        if ([System.IO.Directory]::Exists($Path) -and [System.IO.Directory]::GetFileSystemEntries($Path).Length -eq 0)
        {
            [System.IO.Directory]::Delete($Path, $false)
            $homeRemoved = $true
        }
    }

    [pscustomobject] @{
        Path           = $Path
        PlannedFiles   = @($Plan.Remove | ForEach-Object -Process { $_.RelativePath })
        RemovedFiles   = @($removed)
        PreservedFiles = @($preserved)
        ManifestKept   = [System.Boolean] ($Plan.Applies -and [System.IO.File]::Exists($manifestPath))
        HomeRemoved    = $homeRemoved
    }
}
