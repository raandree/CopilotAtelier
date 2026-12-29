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
            working directory. The comparison is ordinal after String.Trim(),
            because the CLI trims Unicode white space only: it ran with a 1
            followed by a no-break space and refused to start with a 1 after a
            byte-order mark or before a zero-width space, which a culture-aware
            comparison would read as 1.

            While it is on, every Copilot CLI started with it runs every tool
            call without asking: a copilot -p run with the variable at 1 ran a
            shell command, a file edit, and a web_fetch that the same run
            without it was refused. Effect describes that, Reopen says why open
            shells keep the old value, and RemoveCommand removes the User-scope
            variable in Windows PowerShell 5.1 and PowerShell 7 alike;
            [NullString]::Value matters, because a plain $null leaves an empty
            value behind in PowerShell 7.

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
    $isOn = $false
    if ($null -ne $value)
    {
        foreach ($onValue in @('true', '1', 'yes', 'on', 'y'))
        {
            if ([System.String]::Equals($value.Trim(), $onValue, [System.StringComparison]::OrdinalIgnoreCase))
            {
                $isOn = $true
            }
        }
    }

    $effect = 'so every Copilot CLI started with it runs every tool call without asking, such as a shell command, a file edit, or a web fetch, whichever agent it runs'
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
        Reopen        = "then restart VS Code and the terminals that are open, because a shell started from one of them keeps the old value; Remove-Item Env:$name clears it in this PowerShell session"
        RemoveCommand = "[Environment]::SetEnvironmentVariable('$name', [NullString]::Value, 'User')"
    }
}
