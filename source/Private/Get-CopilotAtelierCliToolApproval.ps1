function Get-CopilotAtelierCliToolApproval
{
    <#
        .SYNOPSIS
            Reads COPILOT_ALLOW_ALL and says whether the Copilot CLI reads it as on.

        .DESCRIPTION
            Reads the variable through Invoke-CopilotAtelierEnvironmentVariable
            and classifies its value as Copilot CLI 1.0.125 documents it in
            copilot help environment: true, 1, yes, on, and y turn it on, in any
            letter case and between white space; false, 0, no, off, n, and an
            empty value turn it off. Any other value is not on: the CLI refuses
            to start with it. A value that is exactly true also trusts the
            working directory.

            While it is on, every Copilot CLI started with it runs every tool
            call without asking: a copilot -p run with the variable at 1 ran a
            shell command, a file edit, and a web_fetch that the same run
            without it was refused. Effect describes that for the scope read,
            and RemoveCommand removes the User-scope variable in Windows
            PowerShell 5.1 and PowerShell 7 alike; [NullString]::Value matters,
            because a plain $null leaves an empty value behind in PowerShell 7.

        .PARAMETER Scope
            User, the default, for the user's persistent environment, or Process
            for this PowerShell session.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            (Get-CopilotAtelierCliToolApproval).IsOn

            Returns $true while COPILOT_ALLOW_ALL pre-approves the user's Copilot CLI tool calls.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter()]
        [ValidateSet('Process', 'User')]
        [System.String]
        $Scope = 'User'
    )

    $name = 'COPILOT_ALLOW_ALL'
    $value = Invoke-CopilotAtelierEnvironmentVariable -Name $name -Scope $Scope
    $isOn = $null -ne $value -and $value.Trim() -in @('true', '1', 'yes', 'on', 'y')

    $started = if ($Scope -eq 'User') { 'started from a new shell' } else { 'started from this PowerShell session' }
    $effect = "so every Copilot CLI $started runs every tool call without asking, such as a shell command, a file edit, or a web fetch, whichever agent it runs"
    if ($value -ceq 'true')
    {
        $effect += ", and because it is exactly 'true', the CLI also trusts the working directory and loads that directory's Skills, plugins, MCP servers, and hooks"
    }

    [pscustomobject] @{
        Name          = $name
        Scope         = $Scope
        Value         = $value
        IsOn          = $isOn
        Effect        = $effect
        RemoveCommand = "[Environment]::SetEnvironmentVariable('$name', [NullString]::Value, 'User')"
    }
}
