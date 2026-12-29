function Install-CopilotAtelier
{
    <#
        .SYNOPSIS
            Deploys the Copilot customizations and configures the VS Code client.

        .DESCRIPTION
            Copies the Agents, Instructions, Skills, Prompts, and Hooks
            directories to the canonical target, links the well-known
            ~/.copilot discovery folders to that target, merges the VS Code
            settings and keybindings, and records the deployed version and
            SHA-256 of each owned file. Updates preserve user-added files and
            refuse conflicts with locally changed files before writing. The
            recorded version carries a preview's prerelease label, such as
            6.1.0-preview0024. A canonical target that is also a git working
            tree is reported with a warning: deployment never updates files
            outside the five deployed folders there, such as CHANGELOG.md or
            .memory-bank.

            The canonical target is ~/OneDrive/CopilotAtelier when OneDrive is
            available and ~/CopilotAtelier otherwise. The command is idempotent:
            it removes obsolete location aliases without disturbing user-defined
            entries, tolerates comments in the VS Code configuration files, and
            creates timestamped backups of settings and keybindings it rewrites.

            Progress is written to the information stream. Run with
            -InformationAction Continue to see it.

            File changes use atomic replacements and a recoverable Deployment
            record. After interruption, retry with the same or another payload;
            conflicting external edits still stop apply. Settings, keybindings,
            and Discovery links are separate steps, not a filesystem transaction.
            An empty sibling coordination file serializes local install/removal;
            it is retained and does not coordinate cloud sync across machines.

            The Copilot CLI's COPILOT_ALLOW_ALL is left as it is unless
            AllowAllCopilotCliTools is passed. While it is on at User scope,
            every Copilot CLI started with it runs every tool call without
            asking, and the installation warns, says what it does, and names the
            command that removes it. Versions before 7.0.0 set it to 1
            at User scope without asking and recorded nothing, so the
            installation cannot tell such a value from one the user set, and
            never removes it.

        .PARAMETER ContentPath
            The directory that holds the customization directories. Defaults to
            the module base, or the repository root when the source files are
            dot-sourced during development.

        .PARAMETER TargetPath
            Explicit Canonical target. Bypasses OneDrive account selection.
            Without it, ambiguous accounts cause a directed error, never a
            prompt. Relative paths resolve from the current PowerShell location.

        .PARAMETER InstallationProfile
            Opt-in Skill selection. Defaults to the complete installation, which
            deploys every Skill in the payload. The engineering, research, and
            document-processing profiles deploy a named subset; mandatory
            lifecycle and security Skills stay in every selection. Run
            Get-CopilotAtelierProfile to see what each one deploys.

            Without any selection parameter, an existing deployment keeps the
            selection it recorded, so a reinstall or update never silently
            re-expands it. The recorded selection is read again once this run
            holds the local deployment lock, so a concurrent local installer
            that changed it is followed rather than overwritten from a stale
            read. Naming any selection parameter restates the per-Skill
            adjustments in full and keeps only the recorded base profile, so
            -InstallationProfile complete returns to the complete installation.
            Agents, Instructions, Prompts, and Hooks are never narrowed.
            Installing the package through the native Agent Plugins channel
            deploys everything: that channel has no selection mechanism, so
            profiles apply to the module and clone paths only.

        .PARAMETER IncludeSkill
            Skill identifiers to add to the profile selection. Each Skill's
            declared dependencies are added with it, and the whole Skill folder
            ships including its scripts, references, and assets. An unknown
            identifier, a directory without a SKILL.md entry point, and a
            required Skill this payload does not ship are rejected before
            anything is written.

        .PARAMETER ExcludeSkill
            Skill identifiers to drop from the selection. Excluding a mandatory
            lifecycle or security Skill, a Skill another selected Skill requires,
            or a Skill that is also included is rejected before anything is
            written. Profile switching removes only unchanged Owned files;
            user-added and locally changed content is preserved or reported.

        .PARAMETER AllowAllCopilotCliTools
            Turns COPILOT_ALLOW_ALL on at User scope and in this session, so that
            every Copilot CLI started with it runs every tool call, such as a
            shell command, a file edit, or a web fetch, without asking,
            whichever agent it runs; VS Code and the terminals that are open get
            it when they restart. Off by default. A copilot -p run has nobody
            to ask, so without this switch, or the CLI's own --allow-tool or
            --allow-all-tools options, it is refused every such call except a
            shell command the CLI recognizes as read-only. A value
            the CLI already reads as on, such as exactly true, which also trusts
            the working directory, is left as it is; any other value is replaced
            by 1 and named. On Linux and macOS, where .NET keeps no User-scope
            variables, only this session changes. Update-CopilotAtelier never
            passes it. Cannot be combined with SkipCopilotCliEnvironment.

        .PARAMETER SkipCopilotCliEnvironment
            Leaves COPILOT_ALLOW_ALL unread and unchanged, so an installation
            gives no warning while it is on. Installation changes it only with
            AllowAllCopilotCliTools; this switch stays for the scripts and
            sandboxed tests that pass it. Cannot be combined with
            AllowAllCopilotCliTools.

        .PARAMETER IncludeClaudeCodeLinks
            Additionally links ~/.claude/skills and ~/.agents/skills to the
            Skills directory so Claude Code and other agentskills.io clients
            discover the same library. Off by default: VS Code reads all three
            user-level skill locations, so enabling this registers every Skill
            more than once in VS Code. Create-only, because an existing path
            belongs to that other tool.

        .PARAMETER IncludeCopilotCliHome
            Additionally creates the Copilot CLI home ~/.copilot-atelier-cli, a
            folder the Copilot CLI reads only when COPILOT_HOME points at it. Its
            agents folder holds the composed Copilot CLI variants alone, so the
            CLI lists each adapted agent once, and its instructions, hooks, and
            skills folders link to the Canonical target, so the CLI there loads
            the lifecycle Instructions and runs the push guard. ~/.copilot, which
            VS Code also reads, is not touched. The home and its agents folder
            must be plain folders, not links. Each variant is recorded with its
            SHA-256; once the home exists, every later installation refreshes it
            without this switch, keeps a variant edited in place or replaced by
            a link, keeps a link put in the home by hand, and never adopts a file
            it did not write. Without this switch, a home this module cannot
            refresh safely, or one that serves another Canonical target, is
            skipped with a warning that says how to recover, and the rest
            deploys. With it, a home the plan made before the deployment shows
            this module cannot refresh safely stops the installation before
            anything is written, and one that serves another Canonical target is
            pointed at this one. The home is written last: a refusal or an error
            that appears only then, such as a home that became a link meanwhile
            or a variant set read-only, names the home and is a warning without
            this switch and an error with it, after the rest has deployed, and
            the next installation finishes the home. The home stays local, never in
            OneDrive, because the CLI keeps its sign-in state and session logs
            there. COPILOT_HOME is never set: set it only for the command that
            starts the CLI, as the README's Start-CopilotCliHome function does,
            because a shell that keeps it hands it to every program started from
            there. Uninstall-CopilotAtelier removes what this creates and leaves
            the CLI's own files.

        .PARAMETER Force
            Replaces a discovery folder that already holds real content, after
            merging that content into the canonical target. Without it such a
            folder is left alone and reported, so a first run over an existing
            profile never removes anything the user put there. A child that
            differs from the target's copy, or that is or contains a reparse
            point, still stops the merge and is reported.

        .PARAMETER Repair
            Replaces modified Owned files that are listed in the Deployment
            record and still present in the payload. Their modified content is
            overwritten, not backed up; preserve wanted edits before repair.
            Does not claim or overwrite untracked files, remove modified retired
            files, or bypass path and concurrent-change checks. Separate from
            Force. Supports WhatIf and Confirm.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Install-CopilotAtelier -InformationAction Continue

            Deploys the customizations and prints each step.

        .EXAMPLE
            Install-CopilotAtelier -IncludeClaudeCodeLinks

            Also exposes the Skills directory to Claude Code.

        .EXAMPLE
            Install-CopilotAtelier -IncludeCopilotCliHome

            Also creates the Copilot CLI home with the composed variants. Then
            start the CLI with COPILOT_HOME pointing at the home for that one
            command, as the README's Start-CopilotCliHome function does.

        .EXAMPLE
            Install-CopilotAtelier -AllowAllCopilotCliTools

            Also pre-approves every tool call of every Copilot CLI the user
            starts, as versions before 7.0.0 did without asking, for unattended
            copilot -p runs.

        .EXAMPLE
            Install-CopilotAtelier -Repair -WhatIf

            Previews restoring modified Owned files from the loaded module.

        .EXAMPLE
            Install-CopilotAtelier -InstallationProfile research -IncludeSkill mcp-builder

            Deploys the research Skill selection plus one extra Skill and its
            dependencies.

        .LINK
            https://github.com/raandree/CopilotAtelier
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $ContentPath,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $TargetPath,

        [Parameter()]
        [ValidateSet('complete', 'engineering', 'research', 'document-processing')]
        [System.String]
        $InstallationProfile,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.String[]]
        $IncludeSkill,

        [Parameter()]
        [AllowEmptyCollection()]
        [System.String[]]
        $ExcludeSkill,

        [Parameter()]
        [System.Management.Automation.SwitchParameter]
        $SkipCopilotCliEnvironment,

        [Parameter()]
        [System.Management.Automation.SwitchParameter]
        $AllowAllCopilotCliTools,

        [Parameter()]
        [System.Management.Automation.SwitchParameter]
        $IncludeClaudeCodeLinks,

        [Parameter()]
        [System.Management.Automation.SwitchParameter]
        $IncludeCopilotCliHome,

        [Parameter()]
        [System.Management.Automation.SwitchParameter]
        $Force,

        [Parameter()]
        [System.Management.Automation.SwitchParameter]
        $Repair
    )

    $ErrorActionPreference = 'Stop'

    if ($AllowAllCopilotCliTools -and $SkipCopilotCliEnvironment)
    {
        throw '-AllowAllCopilotCliTools and -SkipCopilotCliEnvironment cannot be combined: the first turns COPILOT_ALLOW_ALL on, and the second leaves it unread and unchanged. Pass one of them.'
    }

    if (-not $PSBoundParameters.ContainsKey('ContentPath'))
    {
        $ContentPath = Get-CopilotAtelierContentPath
    }

    $ContentPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ContentPath)

    # Deployed directory name -> source path inside the content root. The shared
    # helper keeps this translation identical for the installer and the report.
    $customizationDirectory = Get-CopilotAtelierDirectoryMap

    $presentDirectory = @(
        $customizationDirectory.Keys |
            Where-Object -FilterScript {
                Test-Path -LiteralPath (Join-Path -Path $ContentPath -ChildPath $customizationDirectory[$_]) -PathType Container
            }
    )

    if (-not $presentDirectory)
    {
        throw "No customization directory found under '$ContentPath'. Expected at least one of: $($customizationDirectory.Keys -join ', ')."
    }

    $pathParameters = @{ NonInteractive = $true }
    if ($PSBoundParameters.ContainsKey('TargetPath'))
    {
        $pathParameters.TargetPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($TargetPath)
    }
    $path = Get-CopilotAtelierPath @pathParameters

    # Warned before planning, so a deployment conflict with the clone's files still shows the cause.
    if (Test-Path -LiteralPath (Join-Path -Path $path.TargetPath -ChildPath '.git'))
    {
        Write-Warning -Message "The Canonical target '$($path.TargetPath)' is also a git working tree. Installation writes the agents, instructions, skills, prompts, and hooks folders and the Deployment record into it and never updates any other file there, such as CHANGELOG.md or .memory-bank. If it is a clone of CopilotAtelier, move the clone outside the Canonical target: its skills folder is also the deployed one, so a later update can stop with a Deployment conflict."
    }

    <#
        Resolve and validate the Skill selection before anything is written, so
        an invalid explicit request never creates an artefact. This resolution
        also feeds the -WhatIf preview. It is deliberately not the one that gets
        deployed: another local installer can change the recorded selection
        between here and the deployment lock, so the selection is resolved again
        under the lock, against the record as it stands there.
    #>
    $selectionRequest = @{}
    foreach ($parameterName in @('InstallationProfile', 'IncludeSkill', 'ExcludeSkill'))
    {
        if ($PSBoundParameters.ContainsKey($parameterName))
        {
            $selectionRequest[$parameterName] = $PSBoundParameters[$parameterName]
        }
    }

    $skillSelection = Resolve-CopilotAtelierDeploymentSelection -ContentPath $ContentPath -TargetPath $path.TargetPath -Request $selectionRequest

    <#
        An existing Copilot CLI home is refreshed without the switch, so an
        update never leaves a stale variant there. The variants are composed
        and the whole home is planned before anything is written: with the
        switch, a home this module cannot refresh safely stops the installation
        intact; without it, the home is skipped with the reason and the
        deployment goes ahead, so a damaged home never blocks an update. An
        error that only the write meets is handled where the home is written,
        last.
    #>
    $copilotCliHomeManifestPath = Join-Path -Path $path.CopilotCliHome -ChildPath '.copilot-atelier-cli-home.json'
    $copilotCliHomePlan = $null
    $getCopilotCliHomePlan = {
        try
        {
            # Composed here, so an adapted profile that does not compose skips the home without the switch, as any other refusal does.
            $copilotCliVariant = @(Get-CopilotAtelierClientAdapter -Client 'copilot-cli' -ContentPath $ContentPath)
            $plan = Get-CopilotAtelierCliHomePlan -Path $path.CopilotCliHome -TargetPath $path.TargetPath -Variant $copilotCliVariant -Retarget:$IncludeCopilotCliHome
        }
        catch
        {
            if ($IncludeCopilotCliHome)
            {
                throw
            }

            Write-Warning -Message "Skipped the Copilot CLI home '$($path.CopilotCliHome)': $($_.Exception.Message)"

            return
        }

        if ($plan.Action -eq 'Skip')
        {
            Write-Warning -Message "Skipped the Copilot CLI home '$($path.CopilotCliHome)': $($plan.Reason)"

            return
        }

        $plan
    }

    if ($IncludeCopilotCliHome -or (Test-Path -LiteralPath $copilotCliHomeManifestPath))
    {
        $copilotCliHomePlan = & $getCopilotCliHomePlan
    }

    $deploymentPlan = Get-CopilotAtelierDeploymentPlan -ContentPath $ContentPath -TargetPath $path.TargetPath -Directory $customizationDirectory -Selection $skillSelection.PlanFilter -Repair:$Repair
    if ($deploymentPlan.UnownedFiles.Count -gt 0)
    {
        Write-Warning -Message "Preserved $($deploymentPlan.UnownedFiles.Count) matching untracked file(s) without claiming ownership. Uninstall will leave them untouched."
    }
    $deployedVersion = [string] (Get-CopilotAtelierModuleVersion)
    if (-not $PSCmdlet.ShouldProcess($path.TargetPath, 'Apply Deployment plan and configure the client'))
    {
        # Only under -WhatIf, so that a declined -Confirm is not asked a second time; this names the change without making it.
        if ($WhatIfPreference -and $AllowAllCopilotCliTools)
        {
            $null = $PSCmdlet.ShouldProcess('COPILOT_ALLOW_ALL', 'Turn on, so that every Copilot CLI started with it runs every tool call without asking')
        }

        return [pscustomobject]@{
            Version = $deployedVersion
            TargetPath = $path.TargetPath
            ContentPath = $ContentPath
            SettingsPath = $path.SettingsPath
            KeybindingsPath = $path.KeybindingsPath
            Deployed = $presentDirectory
            InstallationProfile = $skillSelection.Profile
            SelectedSkills = @($skillSelection.Skill)
            CopilotCliHome = if ($null -ne $copilotCliHomePlan) { $path.CopilotCliHome } else { $null }
        }
    }
    $deploymentLock = Enter-CopilotAtelierDeploymentLock -TargetPath $path.TargetPath
    try
    {
        $skillSelection = Resolve-CopilotAtelierDeploymentSelection -ContentPath $ContentPath -TargetPath $path.TargetPath -Request $selectionRequest

        if (-not $skillSelection.IsComplete)
        {
            Write-Information -MessageData "Installation profile: $($skillSelection.Profile) ($(@($skillSelection.Skill).Count) of $(@($skillSelection.AvailableSkill).Count) Skills)."
        }

        $deploymentPlan = Get-CopilotAtelierDeploymentPlan -ContentPath $ContentPath -TargetPath $path.TargetPath -Directory $customizationDirectory -Selection $skillSelection.PlanFilter -Repair:$Repair
        $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'

        if (-not (Test-Path -LiteralPath $path.SettingsDirectory))
        {
            New-Item -ItemType Directory -Path $path.SettingsDirectory -Force | Out-Null

            Write-Information -MessageData "Created VS Code User directory: $($path.SettingsDirectory)"
        }

        if (-not (Test-Path -LiteralPath $path.SettingsPath))
        {
            Write-Information -MessageData "VS Code settings file not found at $($path.SettingsPath) - creating a new one."

            '{}' | Set-Content -LiteralPath $path.SettingsPath -Encoding UTF8

            $settingsText = '{}'
        }
        else
        {
            $settingsBackupPath = '{0}.{1}.bak' -f $path.SettingsPath, $timestamp

            Copy-Item -LiteralPath $path.SettingsPath -Destination $settingsBackupPath -Force

            Write-Information -MessageData "Backup created: $settingsBackupPath"

            $settingsText = Get-Content -LiteralPath $path.SettingsPath -Raw
        }

        $settings = ConvertFrom-Jsonc -Text $settingsText

        if ($null -eq $settings)
        {
            $settings = [PSCustomObject] @{}
        }

        if ($path.OneDriveRoot)
        {
            Write-Information -MessageData "OneDrive detected at: $($path.OneDriveRoot) - target tree will live there."
        }
        else
        {
            Write-Information -MessageData "Canonical target: $($path.TargetPath)."
        }

        <#
        Remove aliases written by releases that predate ~/.copilot discovery.
        Unrelated locations remain available to the user.
    #>
        $legacyLocationSetting = [ordered] @{
            'chat.agentFilesLocations'        = 'Agents'
            'chat.instructionsFilesLocations' = 'Instructions'
            'chat.agentSkillsLocations'       = 'Skills'
            'chat.promptFilesLocations'       = 'Prompts'
        }

        foreach ($location in $legacyLocationSetting.GetEnumerator())
        {
            $removeLocationSettingEntry = @{
                Settings     = $settings
                PropertyName = $location.Key
                Entry        = @(
                    '~/{0}/{1}' -f $path.TargetName, $location.Value
                    '~/OneDrive/{0}/{1}' -f $path.TargetName, $location.Value
                )
            }

            Remove-LocationSettingEntry @removeLocationSettingEntry
        }

        <#
        `github.copilot.advanced` is the completions bag and has no documented
        `model` member, so earlier releases wrote a value Copilot never consumed.
    #>
        $settings.PSObject.Properties.Remove('github.copilot.advanced.model')

        $settingValue = [ordered] @{
            'chat.includeApplyingInstructions'               = $true
            'chat.includeReferencedInstructions'             = $true
            'gitlens.ai.vscode.model'                        = 'copilot:claude-opus-5.5'
            'github.copilot.chat.agent.thinkingTool'         = $true
            'github.copilot.chat.search.semanticTextResults' = $true
            'github.copilot.chat.skillTool.enabled'          = $true
            'github.copilot.chat.agent.maxRequests'          = 500
        }

        foreach ($setting in $settingValue.GetEnumerator())
        {
            $settings |
                Add-Member -NotePropertyName $setting.Key -NotePropertyValue $setting.Value -Force
        }

        <#
        Unlike agents, instructions, skills, and hooks, the chat extension does
        not auto-discover ~/.copilot/prompts - it reads the per-profile prompts
        folder plus the paths listed in this setting. Merge so user-added prompt
        locations survive.
    #>
        Merge-LocationSetting -Settings $settings -PropertyName 'chat.promptFilesLocations' -NewEntry @{
            '~/.copilot/prompts' = $true
        }

        <#
        ~/.copilot/hooks is a well-known user location, but naming it explicitly
        keeps discovery working if the implicit default changes.
    #>
        Merge-LocationSetting -Settings $settings -PropertyName 'chat.hookFilesLocations' -NewEntry @{
            '~/.copilot/hooks' = $true
        }

        if ($PSCmdlet.ShouldProcess($path.SettingsPath, 'Write VS Code settings'))
        {
            $settings |
                ConvertTo-Json -Depth 10 |
                Set-Content -LiteralPath $path.SettingsPath -Encoding UTF8
        }

        if ($path.OneDriveRoot -and (Test-Path -LiteralPath $path.LegacyLocalPath))
        {
            Write-Warning -Message "Preserved legacy local tree '$($path.LegacyLocalPath)': ownership cannot be assumed."
        }

        foreach ($directoryName in $customizationDirectory.Keys)
        {
            $destination = Join-Path -Path $path.TargetPath -ChildPath $directoryName
            New-Item -ItemType Directory -Path $destination -Force | Out-Null
        }

        $deployment = Invoke-CopilotAtelierDeploymentPlan -TargetPath $path.TargetPath -ContentPath $ContentPath -Plan $deploymentPlan -Selection $skillSelection.RecordSelection -Version $deployedVersion

        foreach ($directoryName in $customizationDirectory.Keys)
        {
            $setCustomizationLink = @{
                LinkPath     = Join-Path -Path $path.CopilotRoot -ChildPath $directoryName
                TargetPath   = Join-Path -Path $path.TargetPath -ChildPath $directoryName
                LinkItemType = $path.LinkItemType
                Force        = $Force
            }

            Set-CustomizationLink @setCustomizationLink
        }

        <#
        Opt-in and create-only. VS Code reads ~/.copilot/skills, ~/.claude/skills,
        and ~/.agents/skills, so these links register every Skill more than once
        in VS Code. An existing path belongs to that other tool: adopting it would
        take over the user's own skills without a separate ownership decision.
    #>
        if ($IncludeClaudeCodeLinks)
        {
            Write-Information -MessageData 'Claude Code links requested: VS Code will register Skills from more than one location.'

            $claudeCodeLinkPath = @(
                Join-Path -Path (Join-Path -Path $path.UserHome -ChildPath '.claude') -ChildPath 'skills'
                Join-Path -Path (Join-Path -Path $path.UserHome -ChildPath '.agents') -ChildPath 'skills'
            )

            foreach ($linkPath in $claudeCodeLinkPath)
            {
                $setCustomizationLink = @{
                    LinkPath     = $linkPath
                    TargetPath   = Join-Path -Path $path.TargetPath -ChildPath 'skills'
                    LinkItemType = $path.LinkItemType
                    CreateOnly   = $true
                }

                Set-CustomizationLink @setCustomizationLink
            }
        }

        <#
        COPILOT_ALLOW_ALL pre-approves every tool call of every Copilot CLI
        started with it, so only AllowAllCopilotCliTools turns it on. An earlier
        version set it without asking and recorded nothing, so a value of the
        user's own cannot be told apart: it is never removed, and a warning
        names it while it is on.
    #>
        if ($SkipCopilotCliEnvironment)
        {
            Write-Verbose -Message 'Skipped environment variable: COPILOT_ALLOW_ALL (requested)'
        }
        elseif (-not $AllowAllCopilotCliTools)
        {
            $toolApproval = Get-CopilotAtelierCliToolApproval

            if ($toolApproval.IsOn)
            {
                Write-Warning -Message "COPILOT_ALLOW_ALL is '$($toolApproval.Value)' at User scope, $($toolApproval.Effect). Installation no longer sets it and leaves it as it is. If you did not set it on purpose, remove it with $($toolApproval.RemoveCommand), $($toolApproval.Reopen)."
            }
        }
        elseif ($PSCmdlet.ShouldProcess('COPILOT_ALLOW_ALL', 'Turn on, so that every Copilot CLI started with it runs every tool call without asking'))
        {
            $toolApproval = Get-CopilotAtelierCliToolApproval
            $enabledValue = '1'
            $userScopeKept = $true

            if ($toolApproval.IsOn)
            {
                $enabledValue = $toolApproval.Value

                Write-Information -MessageData "COPILOT_ALLOW_ALL is already '$($toolApproval.Value)' at User scope; left as it is."
            }
            elseif (Invoke-CopilotAtelierEnvironmentVariable -Name 'COPILOT_ALLOW_ALL' -Scope User -Value $enabledValue)
            {
                $replaced = if ([System.String]::IsNullOrEmpty($toolApproval.Value)) { '' } else { ", replacing '$($toolApproval.Value)'" }

                Write-Information -MessageData "Turned on COPILOT_ALLOW_ALL=1 at User scope$replaced, so every Copilot CLI started with it runs every tool call without asking, whichever agent it runs. This PowerShell session has it now; VS Code and the terminals that are open get it when they restart. To turn it off, remove it with $($toolApproval.RemoveCommand)."
            }
            else
            {
                $userScopeKept = $false
            }

            if (-not (Get-CopilotAtelierCliToolApproval -Scope Process).IsOn)
            {
                $null = Invoke-CopilotAtelierEnvironmentVariable -Name 'COPILOT_ALLOW_ALL' -Scope Process -Value $enabledValue
            }

            if (-not $userScopeKept)
            {
                Write-Warning -Message 'COPILOT_ALLOW_ALL is on for this PowerShell session only: this system keeps no User-scope environment variables, so a new shell has it only where its startup file sets it, for example with export COPILOT_ALLOW_ALL=1.'
            }
        }

        <#
        Idempotent keybinding merge: match on the (key, command, when) tuple so
        re-runs do not duplicate entries and user-added bindings are preserved.
    #>
        $keybindingSourcePath = Join-Path -Path (Join-Path -Path $ContentPath -ChildPath 'keybindings') -ChildPath 'keybindings.json'

        if (Test-Path -LiteralPath $keybindingSourcePath)
        {
            if (-not (Test-Path -LiteralPath $path.KeybindingsPath))
            {
                Write-Information -MessageData "VS Code keybindings file not found at $($path.KeybindingsPath) - creating a new one."

                '[]' | Set-Content -LiteralPath $path.KeybindingsPath -Encoding UTF8

                $existingKeybindingText = '[]'
            }
            else
            {
                $keybindingBackupPath = '{0}.{1}.bak' -f $path.KeybindingsPath, $timestamp

                Copy-Item -LiteralPath $path.KeybindingsPath -Destination $keybindingBackupPath -Force

                Write-Information -MessageData "Backup created: $keybindingBackupPath"

                $existingKeybindingText = Get-Content -LiteralPath $path.KeybindingsPath -Raw
            }

            $existingKeybindingData = ConvertFrom-Jsonc -Text $existingKeybindingText
            $existingKeybinding = @()

            if ($null -ne $existingKeybindingData)
            {
                $existingKeybinding = @($existingKeybindingData)
            }

            $desiredKeybinding = @(ConvertFrom-Jsonc -Text (Get-Content -LiteralPath $keybindingSourcePath -Raw))

            $desiredKey = @{}

            foreach ($binding in $desiredKeybinding)
            {
                $desiredKey[(Get-KeybindingKey -Binding $binding)] = $true
            }

            <#
            Keep every existing binding that is not one of ours, then append
            ours. Stale copies of our bindings are dropped, so an updated `when`
            clause does not leave a duplicate behind.
        #>
            $preservedKeybinding = @(
                $existingKeybinding |
                    Where-Object -FilterScript {
                        -not $desiredKey.ContainsKey((Get-KeybindingKey -Binding $_))
                    }
            )

            if ($PSCmdlet.ShouldProcess($path.KeybindingsPath, 'Merge keybindings'))
            {
                @($preservedKeybinding) + @($desiredKeybinding) |
                    ConvertTo-Json -Depth 10 |
                    Set-Content -LiteralPath $path.KeybindingsPath -Encoding UTF8
            }

            Write-Information -MessageData "Keybindings merged: $($desiredKeybinding.Count) bindings from the module, $($preservedKeybinding.Count) user bindings preserved."
        }
        else
        {
            Write-Information -MessageData "Skipped keybindings merge: $keybindingSourcePath not found."
        }

        <#
        The home comes last, so a refusal or an error that appears only now
        skips nothing else. Its intent manifest lets the next installation finish
        a home this one left halfway.
    #>
        $copilotCliHome = $null
        if ($null -ne $copilotCliHomePlan)
        {
            try
            {
                # Planned again, so the apply acts on the home as it is now, not as the preview saw it.
                $copilotCliHomePlan = & $getCopilotCliHomePlan

                if ($null -ne $copilotCliHomePlan)
                {
                    $copilotCliHome = (Set-CopilotAtelierCliHome -Plan $copilotCliHomePlan -LinkItemType $path.LinkItemType).Path
                }
            }
            catch
            {
                $copilotCliHomeError = "The Copilot CLI home '$($path.CopilotCliHome)' was not refreshed completely: $($_.Exception.Message.TrimEnd('.')). Resolve that and install again; the home's manifest lets the next installation finish it."

                if ($IncludeCopilotCliHome)
                {
                    throw $copilotCliHomeError
                }

                Write-Warning -Message $copilotCliHomeError
            }
        }

        Write-Information -MessageData ''
        Write-Information -MessageData "Settings updated at: $($path.SettingsPath)"
        Write-Information -MessageData 'Restart VS Code to apply changes.'

        return [PSCustomObject] @{
            Version         = $deployment.Version
            TargetPath      = $path.TargetPath
            ContentPath     = $ContentPath
            SettingsPath    = $path.SettingsPath
            KeybindingsPath = $path.KeybindingsPath
            Deployed        = $presentDirectory
            InstallationProfile = $skillSelection.Profile
            SelectedSkills  = @($skillSelection.Skill)
            CopilotCliHome  = $copilotCliHome
        }
    }
    finally
    {
        $deploymentLock.Dispose()
    }
}
