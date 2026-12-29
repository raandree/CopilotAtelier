function Get-CopilotAtelierClientAdapter
{
    <#
        .SYNOPSIS
            Reports how a shipped Custom agent profile is composed for each
            supported Copilot client, and what that client cannot do.

        .DESCRIPTION
            Custom agent files are discovered by more than one Copilot client,
            but discovery is not parity. The profiles in this library are
            authored in the VS Code shape, and the Copilot CLI contract differs:
            one model string instead of a priority array, a small set of runtime
            tool names instead of product-qualified tool identifiers, and no
            subagent allow-list, handoff, or argument hint.

            This command makes that difference explicit and inspectable. For
            each requested profile and client it returns the composed
            frontmatter, the composed file content, the tools that survive the
            mapping, the tools deliberately withheld, the workflow modes the
            client cannot run, and every capability that is unsupported together
            with the reason. The VS Code profile is the authoritative source and
            is returned unchanged, so running this command can never be the
            thing that alters the working experience.

            A composed variant carries its own limitations. The content begins
            with an additive client-limitation section, bounded by explicit
            markers and bound to the shared body by its SHA-256, that refuses
            the workflow modes this client cannot honour. The shared body itself
            is byte for byte the authoritative one.

            Every result reports ArtifactSha256, the SHA-256 of the file a
            client loads: for a composed variant the UTF-8 bytes of its content,
            which the build writes as they are, and for the authoritative client
            the profile file's bytes as they are on disk. The client contract
            commits a runtime receipt per adapted agent: the cases that ran
            against one exact file, that file's SHA-256, the runtime and its
            version, the date, what the run observed, and each outcome. A
            behavioral case also records its model and how many of its runs
            passed, and counts as passed only with at least five runs, all
            passed, or for a case paired with runs without the profile, at
            least four more passed. While
            ArtifactSha256 matches the receipt, RuntimeReceiptStatus is Bound
            and VerifiedCase lists the cases the receipt records as passed. The
            result reports RuntimeVerified only when every case the receipt
            records passed and at least one of them is a Runtime case, such as
            C1 or C2; a behavioral case never raises the claim on its own.
            VerifiedRuntime then names that runtime, and VerifiedClientVersion is
            its version. A receipt with a case that did not pass, such as a C2
            that failed on delegation nothing showed to be bounded, leaves the
            result at StructurallyChecked, and RuntimeReceipt still records each
            outcome. A case that only reads the file, such as C3, does not depend
            on that version. Once the file changes, the receipt is Stale, and the
            result falls back to StructurallyChecked with no runtime, no version,
            no verified case, and no receipt.

            The command reads files only. It does not contact the network, write
            anything, install a variant, or invoke a model, so it is safe to use
            as an offline smoke check of the compatibility mapping. The composed
            content is a build artifact for review and for the module and clone
            channels; it is not deployed into the discovery folders, because two
            profiles for one agent in a directory that several clients read is a
            duplicate discovery entry rather than a compatibility fix.

            Only profiles listed in the adapted rollout are composed for a
            non-authoritative client. Asking for any other profile is an error
            rather than an untested best effort.

        .PARAMETER Name
            One Custom agent profile to report. Without it, every adapted
            profile is returned.

        .PARAMETER Client
            One client to report. Without it, every supported client is returned
            with the authoritative client first.

        .PARAMETER ContentPath
            The directory that holds the customization directories. Defaults to
            the module base, or the repository root when the source files are
            dot-sourced during development.

        .PARAMETER RequiredWorkflow
            Workflow modes the caller depends on, such as bounded-default,
            review:on or cycle:full. A client that cannot run one of them raises
            a terminating error instead of returning content, and so does a mode
            the profile's shared body does not offer.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Get-CopilotAtelierClientAdapter | Format-Table Name, Client, VerificationState, Tool

            Shows every adapted profile and the tools each client variant keeps.

        .EXAMPLE
            (Get-CopilotAtelierClientAdapter -Name software-engineer -Client copilot-cli).UnsupportedCapability

            Lists what the Copilot CLI variant of the representative profile
            cannot do, and why.

        .EXAMPLE
            Get-CopilotAtelierClientAdapter -Name software-engineer | Format-List Client, VerificationState, VerifiedRuntime, VerifiedClientVersion, VerifiedCase, RuntimeReceiptStatus

            Shows, per client, how far the committed runtime receipt reaches for
            the profile as it is on disk now.

        .LINK
            https://github.com/raandree/CopilotAtelier
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter(Position = 0)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $Name,

        [Parameter()]
        [ValidateSet('vscode', 'copilot-cli')]
        [System.String]
        $Client,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $ContentPath,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [System.String[]]
        $RequiredWorkflow
    )

    $ErrorActionPreference = 'Stop'

    if (-not $PSBoundParameters.ContainsKey('ContentPath'))
    {
        $ContentPath = Get-CopilotAtelierContentPath
    }

    $ContentPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ContentPath)

    if (-not (Test-Path -LiteralPath $ContentPath -PathType Container))
    {
        throw "The customization content path '$ContentPath' does not exist or is not a directory."
    }

    $contract = Get-CopilotAtelierClientContract
    $agentDirectory = Join-Path -Path $ContentPath -ChildPath (Get-CopilotAtelierDirectoryMap)['agents']

    if (-not (Test-Path -LiteralPath $agentDirectory -PathType Container))
    {
        throw "The Custom agent directory '$agentDirectory' does not exist."
    }

    $adaptedName = @($contract.AdaptedAgent.Keys)

    if ($PSBoundParameters.ContainsKey('Name'))
    {
        if ($Name -notin $adaptedName)
        {
            throw "The Custom agent '$Name' is not part of the adapted client rollout. Adapted so far: $($adaptedName -join ', '). Roll a profile out only after its own compatibility test passes."
        }

        $requestedName = @($Name)
    }
    else
    {
        $requestedName = $adaptedName
    }

    $requestedClient = if ($PSBoundParameters.ContainsKey('Client'))
    {
        @($Client)
    }
    else
    {
        @($contract.Client.Keys)
    }

    foreach ($currentName in $requestedName)
    {
        $sourcePath = Join-Path -Path $agentDirectory -ChildPath "$currentName.agent.md"

        if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf))
        {
            throw "The Custom agent profile '$sourcePath' does not exist."
        }

        foreach ($currentClient in $requestedClient)
        {
            $clientContract = $contract.Client[$currentClient]
            $adapted = $contract.AdaptedAgent[$currentName]

            $workflow = @($adapted.RequiredWorkflow)

            if ($PSBoundParameters.ContainsKey('RequiredWorkflow'))
            {
                $workflow += $RequiredWorkflow
            }

            $composed = ConvertTo-CopilotAtelierClientAgent -Path $sourcePath -Client $currentClient `
                -RequiredCapability $adapted.RequiredCapability -RequiredWorkflow $workflow -Workflow $adapted.Workflow[$currentClient]

            # The bytes a client loads: the shipped profile as it is on disk, or
            # the composed content exactly as the build writes it.
            $artifactByte = if ($clientContract.IsAuthoritativeSource)
            {
                [System.IO.File]::ReadAllBytes($sourcePath)
            }
            else
            {
                [System.Text.UTF8Encoding]::new($false).GetBytes($composed.Content)
            }

            $hashProvider = [System.Security.Cryptography.SHA256]::Create()

            try
            {
                $artifactSha256 = [System.BitConverter]::ToString($hashProvider.ComputeHash($artifactByte)).Replace('-', '').ToLowerInvariant()
            }
            finally
            {
                $hashProvider.Dispose()
            }

            $verification = Resolve-CopilotAtelierClientVerification -ClientContract $clientContract `
                -Name $currentName -ArtifactSha256 $artifactSha256

            [pscustomobject] @{
                Name                     = $currentName
                Client                   = $currentClient
                ClientDisplayName        = $clientContract.DisplayName
                IsAdapted                = $true
                IsAuthoritativeSource    = $clientContract.IsAuthoritativeSource
                VerificationState        = $verification.VerificationState
                VerifiedRuntime          = $verification.VerifiedRuntime
                VerifiedClientVersion    = $verification.VerifiedClientVersion
                VerifiedCase             = @($verification.VerifiedCase)
                RuntimeReceipt           = $verification.RuntimeReceipt
                RuntimeReceiptStatus     = $verification.RuntimeReceiptStatus
                SourceProfileObservation = $clientContract.SourceProfileObservation
                DocumentationUri         = $clientContract.DocumentationUri
                RequiredCapability       = @($adapted.RequiredCapability)
                RequiredWorkflow         = @($workflow)
                SourcePath               = $sourcePath
                FileName                 = $composed.FileName
                Frontmatter              = $composed.Frontmatter
                Preamble                 = $composed.Preamble
                Body                     = $composed.Body
                SharedBodyHash           = $composed.SharedBodyHash
                Content                  = $composed.Content
                ArtifactSha256           = $artifactSha256
                Tool                     = @($composed.Tool)
                WithheldTool             = @($composed.WithheldTool)
                UnsupportedCapability    = @($composed.UnsupportedCapability)
                WorkflowCapability       = @($composed.WorkflowCapability)
                UnsupportedWorkflow      = @($composed.UnsupportedWorkflow)
            }
        }
    }
}
