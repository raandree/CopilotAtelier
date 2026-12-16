function Get-CopilotAtelierCliHomeRemovalPlan
{
    <#
        .SYNOPSIS
            Decides what Uninstall-CopilotAtelier removes from the Copilot CLI
            home, before anything is removed.

        .DESCRIPTION
            Returns nothing when the home does not exist. Otherwise checks that
            the home and its agents folder are plain folders and reads and
            validates the manifest, so a home this module cannot read safely
            stops the removal before the first file goes, with what to do about
            it.

            The plan applies only when the manifest records the Canonical
            target being removed. A home that serves another Canonical target
            is left as it is. Each recorded variant whose bytes have the
            recorded or the pending SHA-256 is planned for removal; one with
            other bytes is reported and preserved, together with the manifest.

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

    Assert-CopilotAtelierCliHomeLayout -Path $Path

    $manifest = Get-CopilotAtelierCliHomeManifest -Path $Path
    $comparer = Get-CopilotAtelierPathComparer -Path $Path

    $targetFullPath = [System.IO.Path]::GetFullPath($TargetPath)
    if ($targetFullPath.Length -gt [System.IO.Path]::GetPathRoot($targetFullPath).Length)
    {
        $targetFullPath = $targetFullPath.TrimEnd([char[]] '\/')
    }

    $applies = $null -ne $manifest -and $comparer.Equals($manifest.canonicalTarget, $targetFullPath)
    $remove = [System.Collections.Generic.List[psobject]]::new()
    $preserved = [System.Collections.Generic.List[string]]::new()

    if ($applies)
    {
        foreach ($file in @($manifest.files))
        {
            $destination = Join-Path -Path $Path -ChildPath $file.path
            Assert-CopilotAtelierRegularPath -LiteralPath $destination -RootPath $Path

            if ([System.IO.Directory]::Exists($destination))
            {
                $preserved.Add($file.path)
                Write-Warning -Message "Preserved '$destination' in the Copilot CLI home: it is a directory, not the variant this module wrote."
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
                Write-Warning -Message "Preserved modified Copilot CLI variant '$destination'."
                continue
            }

            $remove.Add([pscustomobject] @{
                    RelativePath = $file.path
                    Destination  = $destination
                    Hash         = $hash
                })
        }
    }

    [pscustomobject] @{
        Path           = $Path
        TargetPath     = $targetFullPath
        HasManifest    = $null -ne $manifest
        RecordedTarget = if ($null -ne $manifest) { $manifest.canonicalTarget }
        Applies        = $applies
        Remove         = @($remove)
        PreservedFiles = @($preserved)
    }
}
