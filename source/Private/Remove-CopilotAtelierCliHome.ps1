function Remove-CopilotAtelierCliHome
{
    <#
        .SYNOPSIS
            Removes the composed variants this module owns in the Copilot CLI
            home, and its manifest once nothing it recorded is left.

        .DESCRIPTION
            Removes each variant the manifest records whose bytes still have the
            recorded SHA-256. A variant changed since is kept and reported, and
            so is the manifest that records it, so a later run can still tell
            the file apart. The agents folder goes when it is empty. Everything
            else in the home stays: the links are removed with the other
            Discovery links, and the files the Copilot CLI writes there itself,
            such as its configuration, sign-in state, logs, and sessions, are
            personal content.

        .PARAMETER Path
            The Copilot CLI home.

        .PARAMETER Manifest
            The validated manifest that Get-CopilotAtelierCliHomeManifest read
            before the removal started.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Remove-CopilotAtelierCliHome -Path ~/.copilot-atelier-cli -Manifest (Get-CopilotAtelierCliHomeManifest -Path ~/.copilot-atelier-cli)

            Removes the unchanged variants and reports the ones it kept.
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
        [System.Management.Automation.PSObject]
        $Manifest
    )

    $ErrorActionPreference = 'Stop'

    $removed = [System.Collections.Generic.List[string]]::new()
    $preserved = [System.Collections.Generic.List[string]]::new()
    $manifestPath = Join-Path -Path $Path -ChildPath '.copilot-atelier-cli-home.json'
    $agentPath = Join-Path -Path $Path -ChildPath 'agents'

    foreach ($file in @($Manifest.files))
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

        if ((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash -ne $file.sha256)
        {
            $preserved.Add($file.path)
            Write-Warning -Message "Preserved modified Copilot CLI variant '$destination'."
            continue
        }

        if ($PSCmdlet.ShouldProcess($destination, 'Remove the Copilot CLI variant'))
        {
            Remove-Item -LiteralPath $destination -Force -Confirm:$false
            $removed.Add($file.path)
        }
    }

    if ($preserved.Count -eq 0 -and $PSCmdlet.ShouldProcess($manifestPath, 'Remove the Copilot CLI home manifest'))
    {
        Assert-CopilotAtelierRegularPath -LiteralPath $manifestPath -RootPath $Path
        Remove-Item -LiteralPath $manifestPath -Force -Confirm:$false
    }

    Assert-CopilotAtelierRegularPath -LiteralPath $agentPath -RootPath $Path

    if ([System.IO.Directory]::Exists($agentPath) -and [System.IO.Directory]::GetFileSystemEntries($agentPath).Length -eq 0)
    {
        [System.IO.Directory]::Delete($agentPath, $false)
    }

    [pscustomobject] @{
        Path           = $Path
        RemovedFiles   = @($removed)
        PreservedFiles = @($preserved)
        HomeRemoved    = $false
    }
}
