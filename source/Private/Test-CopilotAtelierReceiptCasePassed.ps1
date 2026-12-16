function Test-CopilotAtelierReceiptCasePassed
{
    <#
        .SYNOPSIS
            Decides whether one case of a runtime receipt counts as passed.

        .DESCRIPTION
            A case counts only when it is one receipt object, not a dictionary
            or an array and not $null, with a single kind and a single outcome,
            each a string. Only an outcome of exactly Passed counts, and only
            for a kind the client contract defines: Runtime, File, or Behavior.
            A Behavior case is a sample of model-backed runs, so it counts only
            while its run counts carry the outcome: at least five runs, because
            fewer is not a result, and every one passed (pass^k). A paired case,
            which records BaselinePassedRuns for as many runs without the
            profile, counts only with at least four more passed runs than that
            arm: of five runs, 5 against 0, 5 against 1, or 4 against 0, each a
            one-sided Fisher p of 0.024 or less, the margin brief 20
            pre-registered. A count written as text, as a fraction, or out of
            range fails closed, so a mistyped outcome cannot raise a claim.

        .PARAMETER Case
            One entry of a receipt's Case list. $null is accepted and does not
            count.

        .OUTPUTS
            System.Boolean

        .EXAMPLE
            Test-CopilotAtelierReceiptCasePassed -Case ([pscustomobject] @{ Id = 'B1'; Kind = 'Behavior'; Outcome = 'Passed'; Runs = 5; PassedRuns = 5 })

            Returns $true: five of five runs passed.
    #>
    [CmdletBinding()]
    [OutputType([System.Boolean])]
    param
    (
        [Parameter(Mandatory)]
        [AllowNull()]
        [System.Object]
        $Case
    )

    # A dictionary hides its keys from a property check and an array compares as an empty, falsy result, so both fail closed.
    if ($null -eq $Case -or -not ($Case.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]))
    {
        return $false
    }

    if (-not ($Case.Kind -is [System.String]) -or -not ($Case.Outcome -is [System.String]))
    {
        return $false
    }

    if ($Case.Outcome -cne 'Passed')
    {
        return $false
    }

    if ($Case.Kind -ceq 'Runtime' -or $Case.Kind -ceq 'File')
    {
        return $true
    }

    if ($Case.Kind -cne 'Behavior')
    {
        return $false
    }

    $count = foreach ($value in @($Case.Runs, $Case.PassedRuns))
    {
        if ($value -is [System.Int32] -or $value -is [System.Int64]) { [System.Int64] $value } else { $null }
    }

    $runs = $count[0]
    $passedRuns = $count[1]

    if ($null -eq $runs -or $null -eq $passedRuns -or $runs -lt 5 -or $passedRuns -lt 0 -or $passedRuns -gt $runs)
    {
        return $false
    }

    if ($Case.PSObject.Properties.Name -contains 'BaselinePassedRuns')
    {
        $baseline = $Case.BaselinePassedRuns

        if (-not ($baseline -is [System.Int32] -or $baseline -is [System.Int64]) -or $baseline -lt 0 -or $baseline -gt $runs)
        {
            return $false
        }

        return ($passedRuns - $baseline) -ge 4
    }

    return $passedRuns -eq $runs
}
