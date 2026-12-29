function Invoke-CopilotAtelierEnvironmentVariable
{
    <#
        .SYNOPSIS
            Reads or writes one environment variable of this process or of the user.

        .DESCRIPTION
            The module's one reader and writer of a User-scope environment
            variable, kept to the .NET calls alone so that tests can replace it:
            no test writes the real user environment, and a static test keeps
            every other source file off the environment API.

            Without Value it returns the variable's value, or $null when it is
            not set. With Value it sets the variable and returns $true, or
            returns $false without writing anything when Scope is User and the
            system is not Windows: .NET keeps variables only in the process
            environment there, so a User-scope write would not persist.

        .PARAMETER Name
            The name of the environment variable.

        .PARAMETER Scope
            Process for this process, or User for the user's persistent
            environment on Windows.

        .PARAMETER Value
            The value to set. Without it the variable is read.

        .OUTPUTS
            System.String when reading; System.Boolean when writing.

        .EXAMPLE
            Invoke-CopilotAtelierEnvironmentVariable -Name 'COPILOT_ALLOW_ALL' -Scope User

            Returns the user's value of COPILOT_ALLOW_ALL, or $null.
    #>
    [CmdletBinding(DefaultParameterSetName = 'Get')]
    [OutputType([System.String], ParameterSetName = 'Get')]
    [OutputType([System.Boolean], ParameterSetName = 'Set')]
    param
    (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Process', 'User')]
        [System.String]
        $Scope,

        [Parameter(Mandatory = $true, ParameterSetName = 'Set')]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $Value
    )

    $userScopeAvailable = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT

    if ($PSCmdlet.ParameterSetName -eq 'Get')
    {
        if ($Scope -eq 'User' -and -not $userScopeAvailable)
        {
            return $null
        }

        return [System.Environment]::GetEnvironmentVariable($Name, [System.EnvironmentVariableTarget] $Scope)
    }

    if ($Scope -eq 'User' -and -not $userScopeAvailable)
    {
        return $false
    }

    [System.Environment]::SetEnvironmentVariable($Name, $Value, [System.EnvironmentVariableTarget] $Scope)

    return $true
}
