function Test-CopilotAtelierLeafLink
{
    <#
        .SYNOPSIS
            Tells whether a path ends in a link that Assert-CopilotAtelierRegularPath
            refuses.

        .DESCRIPTION
            Checks the folders above the path with Assert-CopilotAtelierRegularPath
            first, so a link or a file further up still throws. Then returns $true
            when the path itself is a junction or symbolic link the check refuses,
            so a caller can keep and report that one entry instead of stopping.
            Returns $false for a regular path, for a cloud placeholder the check
            accepts, and for a path that does not exist yet.

        .PARAMETER LiteralPath
            The path to check.

        .PARAMETER RootPath
            The folder the path must stay inside.

        .OUTPUTS
            System.Boolean

        .EXAMPLE
            Test-CopilotAtelierLeafLink -LiteralPath ~/.copilot-atelier-cli/agents/software-engineer.agent.md -RootPath ~/.copilot-atelier-cli

            Returns $true when a link has taken the place of the variant.
    #>
    [CmdletBinding()]
    [OutputType([System.Boolean])]
    param
    (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $LiteralPath,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $RootPath
    )

    Assert-CopilotAtelierRegularPath -LiteralPath (Split-Path -Path $LiteralPath -Parent) -RootPath $RootPath

    try
    {
        Assert-CopilotAtelierRegularPath -LiteralPath $LiteralPath -RootPath $RootPath
    }
    catch
    {
        $refusal = $_
        $attributes = $null

        try
        {
            $attributes = [System.IO.File]::GetAttributes($LiteralPath)
        }
        catch
        {
            Write-Verbose -Message "Cannot read the attributes of '$LiteralPath': $($_.Exception.Message)"
        }

        if ($null -ne $attributes -and $attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint))
        {
            return $true
        }

        throw $refusal
    }

    return $false
}
