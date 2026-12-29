<#
    .SYNOPSIS
        Deploys the Copilot customizations from a repository clone.

    .DESCRIPTION
        Development and clone-based entry point for CopilotAtelier. Dot-sources
        the module commands from source/ and runs Install-CopilotAtelier against
        the repository root, so the customizations in the working tree are
        deployed without building or installing the module first.

        Installed from the PowerShell Gallery, use Install-CopilotAtelier and
        Update-CopilotAtelier instead.

    .PARAMETER TargetPath
        Explicit Canonical target. Bypasses ambiguous OneDrive account selection
        without prompting. Passed through to Install-CopilotAtelier.

    .PARAMETER Repair
        Replaces modified Owned files still present in this clone's payload.
        Their modified content is not backed up. Does not overwrite untracked
        files. Passed through to Install-CopilotAtelier; preview with WhatIf.

    .PARAMETER InstallationProfile
        Opt-in Skill selection passed through to Install-CopilotAtelier. The
        complete installation is the default. Without any selection parameter an
        existing deployment keeps the selection it recorded. Run
        Get-CopilotAtelierProfile to see what each profile deploys.

    .PARAMETER IncludeSkill
        Skill identifiers added to the profile selection, together with their
        declared dependencies. Passed through to Install-CopilotAtelier.

    .PARAMETER ExcludeSkill
        Skill identifiers dropped from the selection. Mandatory lifecycle and
        security Skills, and Skills another selected Skill requires, are refused
        before anything is written. Passed through to Install-CopilotAtelier.

    .PARAMETER SkipCopilotCliEnvironment
        Leaves COPILOT_ALLOW_ALL unread and unchanged, so the installation gives
        no warning while it is on. Installation changes it only with
        AllowAllCopilotCliTools; this switch stays for the scripts and sandboxed
        tests that pass it. Cannot be combined with AllowAllCopilotCliTools.

    .PARAMETER AllowAllCopilotCliTools
        Turns COPILOT_ALLOW_ALL on at User scope, so that every Copilot CLI
        started with it runs every tool call without asking, whichever agent it
        runs. A value already on is kept, and on Linux and macOS only the
        session changes. Off by default; without it the installation leaves the
        variable as it is and warns while it is on. Passed through to
        Install-CopilotAtelier.

    .PARAMETER IncludeClaudeCodeLinks
        Additionally links ~/.claude/skills and ~/.agents/skills to the Skills
        directory so Claude Code and other agentskills.io clients discover the
        same library. Off by default: VS Code reads all three user-level skill
        locations, so enabling this registers every Skill more than once in
        VS Code. Create-only, because an existing path belongs to that tool.

    .PARAMETER IncludeCopilotCliHome
        Additionally creates the Copilot CLI home ~/.copilot-atelier-cli, whose
        agents folder holds the composed Copilot CLI variants and whose
        instructions, hooks, and skills link to the canonical target. Start the
        CLI with COPILOT_HOME pointing at it. Passed through to
        Install-CopilotAtelier.

    .PARAMETER Force
        Replaces a discovery folder that already holds real content, after
        merging that content into the canonical target. Without it such a folder
        is left alone and reported, so a first run over an existing profile
        never removes anything the user put there.

    .EXAMPLE
        ./Setup-CopilotSettings.ps1

        Deploys the customizations in this clone and configures VS Code.

    .EXAMPLE
        ./Setup-CopilotSettings.ps1 -InstallationProfile engineering

        Deploys only the engineering Skill selection from this clone.

    .EXAMPLE
        ./Setup-CopilotSettings.ps1 -AllowAllCopilotCliTools

        Also turns COPILOT_ALLOW_ALL on at User scope, which pre-approves every
        tool call of every Copilot CLI started with it, for unattended copilot
        -p runs.

    .LINK
        https://github.com/raandree/CopilotAtelier
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
param
(
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$TargetPath,

    [Parameter()]
    [switch]$Repair,

    [Parameter()]
    [ValidateSet('complete', 'engineering', 'research', 'document-processing')]
    [string]$InstallationProfile,

    [Parameter()]
    [AllowEmptyCollection()]
    [string[]]$IncludeSkill,

    [Parameter()]
    [AllowEmptyCollection()]
    [string[]]$ExcludeSkill,

    [Parameter()]
    [switch]$SkipCopilotCliEnvironment,

    [Parameter()]
    [switch]$AllowAllCopilotCliTools,

    [Parameter()]
    [switch]$IncludeClaudeCodeLinks,

    [Parameter()]
    [switch]$IncludeCopilotCliHome,

    [Parameter()]
    [switch]$Force
)

$ErrorActionPreference = 'Stop'

$sourcePath = Join-Path -Path $PSScriptRoot -ChildPath 'source'

foreach ($scopeName in @('Private', 'Public')) {
    $scopePath = Join-Path -Path $sourcePath -ChildPath $scopeName

    if (-not (Test-Path -LiteralPath $scopePath)) {
        throw "Unable to find the module sources at '$scopePath'."
    }

    Get-ChildItem -LiteralPath $scopePath -Filter '*.ps1' -File |
        ForEach-Object -Process {
            . $_.FullName
        }
}

$installParameter = @{} + $PSBoundParameters
$installParameter['ContentPath'] = $PSScriptRoot

# The script is the interactive entry point, so its progress is always shown.
if (-not $installParameter.ContainsKey('InformationAction')) {
    $installParameter['InformationAction'] = 'Continue'
}

if ($PSCmdlet.ShouldProcess($PSScriptRoot, 'Deploy clone Customizations and configure the client')) {
    Install-CopilotAtelier @installParameter
}
