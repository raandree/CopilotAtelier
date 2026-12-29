<#
    A stand-in for Invoke-CopilotAtelierEnvironmentVariable, the module's one
    reader and writer of COPILOT_ALLOW_ALL, so that no test reads or writes the
    real user environment. Dot-source it in a BeforeAll, register the mock with

        Mock -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName CopilotAtelier -MockWith $script:fakeEnvironmentMock

    and set what each scope holds with Reset-FakeEnvironment. -NoUserScope
    stands for Linux and macOS, where .NET keeps no User-scope variables: a
    read of that scope returns $null and a write returns $false, as the real
    function does there.
#>

function Reset-FakeEnvironment
{
    param
    (
        # Untyped, so that $null, a variable that is not set, stays apart from '', an empty one.
        $User = $null,
        $Process = $null,
        [System.Management.Automation.SwitchParameter] $NoUserScope
    )

    $script:fakeEnvironment = @{ User = $User; Process = $Process }
    $script:fakeUserScope = -not $NoUserScope
}

$script:fakeEnvironmentMock = {
    if ($Name -cne 'COPILOT_ALLOW_ALL')
    {
        throw "The fake environment holds COPILOT_ALLOW_ALL only, not '$Name'."
    }

    if (-not $PesterBoundParameters.ContainsKey('Value'))
    {
        if ($Scope -eq 'User' -and -not $script:fakeUserScope)
        {
            return $null
        }

        return $script:fakeEnvironment[$Scope]
    }

    if ($Scope -eq 'User' -and -not $script:fakeUserScope)
    {
        return $false
    }

    $script:fakeEnvironment[$Scope] = $Value

    return $true
}

Reset-FakeEnvironment
