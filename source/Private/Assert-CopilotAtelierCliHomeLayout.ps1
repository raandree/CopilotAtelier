function Assert-CopilotAtelierCliHomeLayout
{
    <#
        .SYNOPSIS
            Refuses a Copilot CLI home, or an agents folder in it, that is not a
            plain folder.

        .DESCRIPTION
            Install-CopilotAtelier writes the composed variants into the agents
            folder of the Copilot CLI home, and Uninstall-CopilotAtelier removes
            them from there. Through a link either would act on whatever folder
            the link addresses, so a home or agents folder that is a link or a
            file is refused before anything is written or removed, with what to
            do about it. A path that does not exist yet passes.

        .PARAMETER Path
            The Copilot CLI home.

        .OUTPUTS
            None.

        .EXAMPLE
            Assert-CopilotAtelierCliHomeLayout -Path ~/.copilot-atelier-cli

            Throws when the home or its agents folder is a link or a file.
    #>
    [CmdletBinding()]
    [OutputType([System.Void])]
    param
    (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $Path
    )

    $agentPath = Join-Path -Path $Path -ChildPath 'agents'
    $recovery = 'Replace it with a plain folder and run the command again. The home was left as it is.'

    try
    {
        Assert-CopilotAtelierRegularPath -LiteralPath $agentPath -RootPath $Path
    }
    catch
    {
        throw "The Copilot CLI home '$Path' or its agents folder is not a plain folder, so this module writes and removes no variant through it: $($_.Exception.Message) $recovery"
    }

    if ([System.IO.File]::Exists($agentPath))
    {
        throw "The Copilot CLI home's agents folder '$agentPath' is a file, not a plain folder. $recovery"
    }
}
