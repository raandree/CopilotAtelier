function Get-CopilotAtelierCliHomeStagingFile
{
    <#
        .SYNOPSIS
            Lists the staging files an interrupted write left in the Copilot CLI
            home.

        .DESCRIPTION
            Set-CopilotAtelierCliHome writes each variant and the manifest to a
            staging file beside its destination first, created with CreateNew
            under a name no one else uses, .copilot-atelier-cli-<32 hex digits>.tmp,
            and then replaces the destination with it. A process that is stopped
            in between leaves the staging file. This lists such regular files in
            the home and in its agents folder, so the next installation or
            uninstallation can remove them. A link or a folder with that name is
            not listed. Run it only after Assert-CopilotAtelierCliHomeLayout.

        .PARAMETER Path
            The Copilot CLI home.

        .OUTPUTS
            System.String

        .EXAMPLE
            Get-CopilotAtelierCliHomeStagingFile -Path ~/.copilot-atelier-cli

            Returns the full path of each staging file left in the home.
    #>
    [CmdletBinding()]
    [OutputType([System.String])]
    param
    (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $Path
    )

    foreach ($folder in @($Path, (Join-Path -Path $Path -ChildPath 'agents')))
    {
        if (-not [System.IO.Directory]::Exists($folder))
        {
            continue
        }

        foreach ($entry in [System.IO.Directory]::GetFiles($folder, '.copilot-atelier-cli-*.tmp'))
        {
            if ([System.IO.Path]::GetFileName($entry) -cmatch '\A\.copilot-atelier-cli-[0-9a-f]{32}\.tmp\z' -and
                -not [System.IO.File]::GetAttributes($entry).HasFlag([System.IO.FileAttributes]::ReparsePoint))
            {
                $entry
            }
        }
    }
}
