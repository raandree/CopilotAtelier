<#
    A stand-in for Invoke-CopilotAtelierEnvironmentVariable, the module's one
    reader and writer of COPILOT_ALLOW_ALL, so that a suite that runs the
    commands in its own process neither reads nor writes the real user
    environment. Dot-source it in a BeforeAll, register the mock with

        Mock -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName CopilotAtelier -MockWith $script:fakeEnvironmentMock

    then call Assert-FakeEnvironment, which stops the suite unless the module
    reaches the fake, and set what each scope holds with Reset-FakeEnvironment.
    -NoUserScope stands for Linux and macOS, where .NET keeps no User-scope
    variables: a read of that scope returns $null and a write returns $false,
    as the real function does there.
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

# Fails closed: a case that ran without the fake would read or write the real user environment.
function Assert-FakeEnvironment
{
    $canary = 'fake-environment-canary-' + [guid]::NewGuid().ToString('N')
    Reset-FakeEnvironment -User $canary
    $answer = InModuleScope CopilotAtelier { Invoke-CopilotAtelierEnvironmentVariable -Name 'COPILOT_ALLOW_ALL' -Scope User }
    Reset-FakeEnvironment

    if ($answer -cne $canary)
    {
        throw 'The module does not reach the fake environment, so no case may run: it would read or write the real user environment.'
    }
}

Reset-FakeEnvironment
