function Get-CopilotAtelierCliHomeRemovalPlan
{
    <#
        .SYNOPSIS
            Decides what Uninstall-CopilotAtelier removes from the Copilot CLI
            home, before anything is removed.

        .DESCRIPTION
            Returns nothing when the home does not exist. A home without a
            manifest holds nothing this module wrote, so when it, or its agents
            folder, is not a plain folder, it is left as it is with a warning and
            nothing is returned either. Otherwise checks that the home and its
            agents folder are plain folders and reads and validates the manifest,
            so a home this module cannot read safely stops the removal before the
            first file goes, with what to do about it.

            The plan applies only when the manifest records the Canonical
            target being removed, compared under the target's filename comparer,
            the one Uninstall-CopilotAtelier decides the links with. A home that
            serves another Canonical target is left as it is. Each recorded
            variant whose bytes have the recorded or the pending SHA-256 is
            planned for removal; one with other bytes, or a link in its place, is
            reported and preserved, together with the manifest. The staging files
            an interrupted write left are planned for removal too.

        .PARAMETER Path
            The Copilot CLI home.

        .PARAMETER TargetPath
            The Canonical target being removed.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Get-CopilotAtelierCliHomeRemovalPlan -Path ~/.copilot-atelier-cli -TargetPath ~/CopilotAtelier

            Returns the variants an uninstallation of ~/CopilotAtelier removes from the home.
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
        $TargetPath
    )

    $ErrorActionPreference = 'Stop'

    try
    {
        $null = [System.IO.File]::GetAttributes($Path)
    }
    catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException]
    {
        return
    }

    try
    {
        Assert-CopilotAtelierCliHomeLayout -Path $Path
    }
    catch
    {
        # Without a manifest, nothing in the home is this module's, so its layout stops nothing.
        if (Test-Path -LiteralPath (Join-Path -Path $Path -ChildPath '.copilot-atelier-cli-home.json'))
        {
            throw
        }

        Write-Warning -Message "Left the Copilot CLI home '$Path' as it is: it has no manifest, and it or its agents folder is not a plain folder, so this module removes nothing from it."

        return
    }

    $manifest = Get-CopilotAtelierCliHomeManifest -Path $Path

    $targetFullPath = [System.IO.Path]::GetFullPath($TargetPath)
    if ($targetFullPath.Length -gt [System.IO.Path]::GetPathRoot($targetFullPath).Length)
    {
        $targetFullPath = $targetFullPath.TrimEnd([char[]] '\/')
    }

    # Uninstall-CopilotAtelier decides with the same comparer which links reach the target.
    $targetComparer = Get-CopilotAtelierPathComparer -Path $targetFullPath
    $applies = $null -ne $manifest -and $targetComparer.Equals($manifest.canonicalTarget, $targetFullPath)
    $remove = [System.Collections.Generic.List[psobject]]::new()
    $preserved = [System.Collections.Generic.List[string]]::new()

    if ($applies)
    {
        foreach ($file in @($manifest.files))
        {
            $destination = Join-Path -Path $Path -ChildPath $file.path

            if (Test-CopilotAtelierLeafLink -LiteralPath $destination -RootPath $Path)
            {
                $preserved.Add($file.path)
                Write-Warning -Message "Preserved '$destination' in the Copilot CLI home: it is a link, not the variant this module wrote. Remove the link and run the command again to finish the home."
                continue
            }

            if ([System.IO.Directory]::Exists($destination))
            {
                $preserved.Add($file.path)
                Write-Warning -Message "Preserved '$destination' in the Copilot CLI home: it is a directory, not the variant this module wrote. Remove it and uninstall again to finish the home."
                continue
            }

            if (-not [System.IO.File]::Exists($destination))
            {
                continue
            }

            $hash = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()

            if ($hash -cne $file.sha256 -and $hash -cne $file.pendingSha256)
            {
                $preserved.Add($file.path)
                Write-Warning -Message "Preserved modified Copilot CLI variant '$destination'. Restore or remove it and uninstall again to finish the home."
                continue
            }

            $remove.Add([pscustomobject] @{
                    RelativePath = $file.path
                    Destination  = $destination
                    Hash         = $hash
                })
        }
    }

    $recordedTarget = if ($null -ne $manifest) { $manifest.canonicalTarget }
    $staging = @(
        if ($null -eq $manifest -or $applies)
        {
            Get-CopilotAtelierCliHomeStagingFile -Path $Path
        }
    )

    [pscustomobject] @{
        Path           = $Path
        TargetPath     = $targetFullPath
        HasManifest    = $null -ne $manifest
        RecordedTarget = $recordedTarget
        Applies        = $applies
        Remove         = @($remove)
        PreservedFiles = @($preserved)
        Staging        = $staging
    }
}
