BeforeDiscovery {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '../..')
    $script:moduleName = 'CopilotAtelier'
    $script:isWindowsHost = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT

    # The subdirectory under output/ is a Sampler setting, so it is matched rather than hard-coded.
    $builtManifest = @(
        Get-ChildItem -Path (Join-Path -Path $script:projectPath -ChildPath "output/*/$script:moduleName/*/$script:moduleName.psd1") -ErrorAction SilentlyContinue |
            Sort-Object -Property { [System.Version] $_.Directory.Name } -Descending
    )

    if (-not $builtManifest)
    {
        throw "The built module '$script:moduleName' was not found. Run './build.ps1 -Tasks build' first."
    }

    Remove-Module -Name $script:moduleName -Force -ErrorAction SilentlyContinue

    $script:moduleUnderTest = Import-Module -Name $builtManifest[0].FullName -Force -PassThru -ErrorAction Stop

    $script:functionTestCase = @(
        Get-Command -Module $script:moduleUnderTest -CommandType Function |
            ForEach-Object -Process {
                @{
                    Name = $_.Name
                }
            }
    )
}

BeforeAll {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '../..')
    $script:moduleName = 'CopilotAtelier'
    $script:sourcePath = Join-Path -Path $script:projectPath -ChildPath 'source'
}

Describe 'Changelog management' -Tag 'QA' {
    It 'Should parse as a Keep a Changelog document' {
        { Get-ChangelogData -Path (Join-Path -Path $script:projectPath -ChildPath 'CHANGELOG.md') -ErrorAction Stop } |
            Should -Not -Throw
    }

    It 'Should have an Unreleased section' {
        $changelog = Get-ChangelogData -Path (Join-Path -Path $script:projectPath -ChildPath 'CHANGELOG.md') -ErrorAction Stop

        $changelog.Unreleased | Should -Not -BeNullOrEmpty
    }

    It 'Should keep the Unreleased section within the GitHub release body limit' {
        <#
            Publish_Release_To_GitHub sends this section as the release body, and
            the REST API rejects a body over 125000 characters with HTTP 422 after
            the release tag has already been created. Fail here, with headroom.
        #>
        $changelog = Get-ChangelogData -Path (Join-Path -Path $script:projectPath -ChildPath 'CHANGELOG.md') -ErrorAction Stop

        $changelog.Unreleased.RawData.Length |
            Should -BeLessThan 100000 -Because 'the GitHub release body limit is 125000 characters; cut a release before then'
    }
}

Describe 'Manifest encoding' -Tag 'QA' {
    BeforeAll {
        $script:builtManifestPath = (
            Get-ChildItem -Path (Join-Path -Path $script:projectPath -ChildPath "output/*/$script:moduleName/*/$script:moduleName.psd1") -ErrorAction SilentlyContinue |
                Sort-Object -Property { [System.Version] $_.Directory.Name } -Descending |
                Select-Object -First 1
        ).FullName
    }

    It 'Should carry a UTF-8 byte-order mark so Windows PowerShell 5.1 decodes non-ASCII release notes correctly' {
        <#
            A BOM-less file is decoded by Windows PowerShell 5.1 with the system
            ANSI code page, not UTF-8. The release notes embedded here come from
            CHANGELOG.md and routinely contain non-ASCII characters (em dashes,
            curly quotes, section signs), which then corrupt into mojibake that
            breaks the manifest's restricted-language parser -- Install-Module
            reports it only as "not a properly-formed module".
        #>
        $bytes = [System.IO.File]::ReadAllBytes($script:builtManifestPath)

        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF

        $hasBom | Should -BeTrue -Because 'Repair_ManifestEncoding must re-save the manifest with a UTF-8 BOM'
    }
}

Describe 'Release versioning' -Tag 'QA' {
    BeforeAll {
        $script:gitVersionConfiguration = Get-Content -Raw -LiteralPath (Join-Path -Path $script:projectPath -ChildPath 'GitVersion.yml') |
            ConvertFrom-Yaml
    }

    It 'Should configure a branch matching the synthetic branch name of a tag build' {
        # A tag push checks out refs/tags/<tag>, so GitVersion versions a 'tags/<tag>' branch.
        $matchingBranch = @(
            $script:gitVersionConfiguration.branches.Values |
                Where-Object -FilterScript {
                    $_.regex -and 'tags/v2.0.0' -match $_.regex
                }
        )

        $matchingBranch | Should -Not -BeNullOrEmpty -Because 'GitVersion aborts a tag build when no branch configuration matches'
    }

    It 'Should match <BranchName> to exactly one branch configuration' -ForEach @(
        @{ BranchName = 'main' }
        @{ BranchName = 'ai/fix-manifest-bom-ps51' }
        @{ BranchName = 'ai/precompact-checkpoint' }
        @{ BranchName = 'feature/new-skill' }
        @{ BranchName = 'fix/broken-link' }
        @{ BranchName = 'hotfix/urgent' }
        @{ BranchName = 'tags/v4.0.0' }
    ) {
        <#
            GitVersion takes the first matching configuration and warns about the
            others on standard output -- the same stream the pipeline reads its
            JSON from, so a second match is enough to fail the build step. An
            unanchored regex is how one branch name matches two configurations.
        #>
        $matchingBranch = @(
            $script:gitVersionConfiguration.branches.GetEnumerator() |
                Where-Object -FilterScript {
                    $_.Value.regex -and $BranchName -match $_.Value.regex
                } |
                ForEach-Object -Process { $_.Key }
        )

        $matchingBranch.Count |
            Should -Be 1 -Because "'$BranchName' matched: $($matchingBranch -join ', ')"
    }

    Context 'Bump pattern selected by a commit message' {
        BeforeAll {
            <#
                GitVersion 5 compiles each pattern with IgnoreCase and matches it
                against the whole commit message, body included, trying major,
                minor, patch, and no-bump in that order. This models which pattern
                a message selects, not the version GitVersion then computes: it
                still raises every increment to at least the branch's default, so
                a message that selects no pattern, or the no-bump one, gets a
                patch on main.
            #>
            $script:bumpPattern = [ordered] @{
                Major  = $script:gitVersionConfiguration['major-version-bump-message']
                Minor  = $script:gitVersionConfiguration['minor-version-bump-message']
                Patch  = $script:gitVersionConfiguration['patch-version-bump-message']
                NoBump = $script:gitVersionConfiguration['no-bump-message']
            }

            function Get-MatchedBumpPattern
            {
                param
                (
                    [Parameter(Mandatory = $true)]
                    [System.String]
                    $Message
                )

                foreach ($patternName in $script:bumpPattern.Keys)
                {
                    $isMatch = [System.Text.RegularExpressions.Regex]::IsMatch(
                        $Message,
                        $script:bumpPattern[$patternName],
                        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
                    )

                    if ($isMatch)
                    {
                        return $patternName
                    }
                }

                'NoMatch'
            }
        }

        It 'Should select <Expected> for <Name>' -ForEach @(
            @{ Name = 'a breaking marker after the type'; Message = 'feat!: drop Windows PowerShell 5.1'; Expected = 'Major' }
            @{ Name = 'a breaking marker after the scope'; Message = 'fix(hooks)!: rename the launcher parameter'; Expected = 'Major' }
            @{ Name = 'a BREAKING CHANGE footer'; Message = "feat: rename the profile key`n`nBREAKING CHANGE: the old key is ignored."; Expected = 'Major' }
            @{ Name = 'an explicit +semver: major'; Message = 'chore: retire the v5 layout +semver: major'; Expected = 'Major' }
            @{ Name = 'a feat subject'; Message = 'feat(skills): calibrate answers to the contributor'; Expected = 'Minor' }
            @{ Name = 'a fix subject'; Message = 'fix(long-running-job-monitor): write heartbeat state in one rename'; Expected = 'Patch' }
            @{ Name = 'a perf subject'; Message = 'perf: cache the parsed manifest'; Expected = 'Patch' }
            @{ Name = 'an explicit +semver:skip'; Message = 'Updating ChangeLog since v6.0.0 +semver:skip'; Expected = 'NoBump' }
            @{ Name = 'a docs subject'; Message = 'docs: prefix every path with the repository root'; Expected = 'NoMatch' }
        ) {
            Get-MatchedBumpPattern -Message $Message | Should -Be $Expected
        }

        It 'Should not select a pattern above the subject type for <Name>' -ForEach @(
            # Regression guard: the review text of #25 versioned main 6.0.0, and
            # the first three bodies are taken from real commits.
            @{ Name = '"Major" in review prose'; Message = "fix: bound delegated answers in contributor calibration`n`nThe second review found four Major issues."; Expected = 'Patch' }
            @{ Name = '"non-breaking" in a body'; Message = "fix: keep the profile key`n`nThe rename stays non-breaking."; Expected = 'Patch' }
            @{ Name = 'a body that starts with Add-'; Message = "fix(hooks): give the Copilot SDK host the SessionStart context`n`nAdd-SessionContext wrote its context only under hookSpecificOutput."; Expected = 'Patch' }
            @{ Name = 'a lowercase breaking change line'; Message = "docs: explain the migration`n`nbreaking change: none expected"; Expected = 'NoMatch' }
            @{ Name = 'BREAKING CHANGE inside a sentence'; Message = "docs: explain the footer`n`nWrite BREAKING CHANGE: at the start of a footer line."; Expected = 'NoMatch' }
            @{ Name = 'a feat line in a merge commit body'; Message = "Merge pull request #26 from raandree/ai/contributor-calibration`n`nfeat: calibrate answers"; Expected = 'NoMatch' }
        ) {
            Get-MatchedBumpPattern -Message $Message | Should -Be $Expected
        }
    }
}

Describe 'General module control' -Tag 'QA' {
    It 'Should pin the supported Pester 5 dependency instead of following a new major' {
        $requiredModules = Import-PowerShellDataFile -LiteralPath (Join-Path $script:projectPath 'RequiredModules.psd1')
        $requiredModules.Pester | Should -Match '^5\.\d+\.\d+$'
        (Get-Module -Name Pester).Version.Major | Should -Be 5
    }

    It 'Should import without errors' {
        { Import-Module -Name $script:moduleName -Force -ErrorAction Stop } | Should -Not -Throw

        Get-Module -Name $script:moduleName | Should -Not -BeNullOrEmpty
    }

    # CI runs every leg in PowerShell 7, and the 5.1 parser rejects some text PowerShell 7 accepts.
    It 'Should parse and import without errors in Windows PowerShell 5.1' -Skip:(-not $script:isWindowsHost) {
        $windowsPowerShell = [System.IO.Path]::Combine([System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::System), 'WindowsPowerShell', 'v1.0', 'powershell.exe')
        $manifestPath = Join-Path -Path (Get-Module -Name $script:moduleName).ModuleBase -ChildPath "$script:moduleName.psd1"
        $parsedPath = @(
            Join-Path -Path $script:projectPath -ChildPath 'Setup-CopilotSettings.ps1'
            Get-ChildItem -LiteralPath $script:sourcePath -Recurse -File -Include '*.ps1', '*.psm1' | ForEach-Object -Process { $_.FullName }
            # hooks.json runs these with powershell on Windows.
            Get-ChildItem -LiteralPath (Join-Path -Path $script:projectPath -ChildPath 'com.github.copilot/hooks/scripts') -File -Filter '*.ps1' | ForEach-Object -Process { $_.FullName }
        )

        $probe = @'
$ErrorActionPreference = 'Stop'
$problem = @(
    foreach ($file in $env:COPILOTATELIER_QA_PARSE.Split([char] '|'))
    {
        $tokens = $null
        $parseErrors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref] $tokens, [ref] $parseErrors)
        foreach ($parseError in $parseErrors) { '{0}:{1}: {2}' -f $file, $parseError.Extent.StartLineNumber, $parseError.Message }
    }
)
if ($problem.Count -gt 0) { $problem; exit 2 }
Import-Module -Name $env:COPILOTATELIER_QA_MANIFEST -Force
if (-not (Get-Command -Name Install-CopilotAtelier -ErrorAction SilentlyContinue)) { 'Install-CopilotAtelier was not exported.'; exit 3 }
'{0} parsed {1} files and imported the module.' -f $PSVersionTable.PSVersion, $env:COPILOTATELIER_QA_PARSE.Split([char] '|').Count
'@

        $startInfo = [System.Diagnostics.ProcessStartInfo]::new($windowsPowerShell)
        foreach ($argument in '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($probe)))
        {
            $startInfo.ArgumentList.Add($argument)
        }

        $startInfo.UseShellExecute = $false
        $startInfo.CreateNoWindow = $true
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.Environment['COPILOTATELIER_QA_PARSE'] = $parsedPath -join '|'
        $startInfo.Environment['COPILOTATELIER_QA_MANIFEST'] = $manifestPath

        $process = [System.Diagnostics.Process]::Start($startInfo)
        try
        {
            $standardOutput = $process.StandardOutput.ReadToEndAsync()
            $standardError = $process.StandardError.ReadToEndAsync()
            if (-not $process.WaitForExit(120000))
            {
                $process.Kill($true)
                throw 'Windows PowerShell 5.1 did not parse and import the module within 120 seconds.'
            }

            $process.ExitCode | Should -Be 0 -Because ('Windows PowerShell 5.1 reported: {0} {1}' -f $standardOutput.Result, $standardError.Result)
        }
        finally
        {
            $process.Dispose()
        }
    }

    It 'Should export exactly the documented commands' {
        $expected = @(
            'Export-CopilotAtelierContributorProfile'
            'Get-CopilotAtelierClientAdapter'
            'Get-CopilotAtelierContributorProfile'
            'Get-CopilotAtelierFootprint'
            'Get-CopilotAtelierProfile'
            'Get-CopilotAtelierSkillHealth'
            'Get-CopilotAtelierVersion'
            'Import-CopilotAtelierContributorProfile'
            'Install-CopilotAtelier'
            'Remove-CopilotAtelierContributorProfile'
            'Set-CopilotAtelierContributorProfile'
            'Test-CopilotAtelier'
            'Uninstall-CopilotAtelier'
            'Update-CopilotAtelier'
        )

        $actual = @(
            (Get-Command -Module $script:moduleName -CommandType Function).Name |
                Sort-Object
        )

        $actual | Should -Be $expected
    }

    It 'Should ship the customization directories inside the built module' {
        $moduleBase = (Get-Module -Name $script:moduleName).ModuleBase

        foreach ($directoryName in @('com.github.copilot/agents', 'com.github.copilot/rules', 'skills', 'com.github.copilot/commands', 'com.github.copilot/hooks', 'keybindings'))
        {
            $directoryPath = Join-Path -Path $moduleBase -ChildPath $directoryName

            Test-Path -LiteralPath $directoryPath -PathType Container |
                Should -BeTrue -Because "'$directoryName' is part of the distributed payload"

            @(Get-ChildItem -LiteralPath $directoryPath -Recurse -File) |
                Should -Not -BeNullOrEmpty -Because "'$directoryName' must not be shipped empty"
        }
    }

    It 'Should not ship eval scratch directories inside the built module' {
        $moduleBase = (Get-Module -Name $script:moduleName).ModuleBase

        $scratchDirectory = @(
            Get-ChildItem -LiteralPath $moduleBase -Recurse -Directory |
                Where-Object -FilterScript { $_.Name -in @('work', '.evalwork') }
        )

        $scratchDirectory.FullName -join '; ' |
            Should -BeNullOrEmpty -Because 'a harness run left scratch output inside a payload directory and the build published it'
    }
}

Describe 'Quality for module' -Tag 'QA' {
    It 'Should have a unit test for <Name>' -ForEach $script:functionTestCase {
        $testPath = Join-Path -Path $script:projectPath -ChildPath 'tests'

        @(Get-ChildItem -Path $testPath -Recurse -Filter "$Name.Tests.ps1") |
            Should -Not -BeNullOrEmpty
    }

    It 'Should pass PSScriptAnalyzer for <Name>' -ForEach $script:functionTestCase -Skip:(-not (Get-Command -Name Invoke-ScriptAnalyzer -ErrorAction SilentlyContinue)) {
        $functionFile = Get-ChildItem -Path $script:sourcePath -Recurse -Filter "$Name.ps1"

        $analyzerResult = @(Invoke-ScriptAnalyzer -Path $functionFile.FullName)
        $report = $analyzerResult | Format-Table -AutoSize | Out-String -Width 120

        $analyzerResult | Should -BeNullOrEmpty -Because "some rule triggered.`r`n`r`n$report"
    }
}

Describe 'Help for module' -Tag 'QA' {
    BeforeAll {
        function Get-ParsedFunction
        {
            param
            (
                [Parameter(Mandatory = $true)]
                [System.String]
                $FunctionName,

                [Parameter(Mandatory = $true)]
                [System.String]
                $SourcePath
            )

            $functionFile = Get-ChildItem -Path $SourcePath -Recurse -Filter "$FunctionName.ps1"

            $scriptContent = Get-Content -Raw -Path $functionFile.FullName

            $abstractSyntaxTree = [System.Management.Automation.Language.Parser]::ParseInput(
                $scriptContent, [ref] $null, [ref] $null
            )

            return $abstractSyntaxTree.FindAll(
                {
                    $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst]
                }, $true
            ) |
                Where-Object -FilterScript {
                    $_.Name -eq $FunctionName
                }
        }
    }

    It 'Should have a .SYNOPSIS for <Name>' -ForEach $script:functionTestCase {
        $help = (Get-ParsedFunction -FunctionName $Name -SourcePath $script:sourcePath).GetHelpContent()

        $help.Synopsis | Should -Not -BeNullOrEmpty
    }

    It 'Should have a .DESCRIPTION longer than 40 characters for <Name>' -ForEach $script:functionTestCase {
        $help = (Get-ParsedFunction -FunctionName $Name -SourcePath $script:sourcePath).GetHelpContent()

        $help.Description.Length | Should -BeGreaterThan 40
    }

    It 'Should have at least one .EXAMPLE for <Name>' -ForEach $script:functionTestCase {
        $help = (Get-ParsedFunction -FunctionName $Name -SourcePath $script:sourcePath).GetHelpContent()

        $help.Examples.Count | Should -BeGreaterThan 0
    }

    It 'Should document every parameter of <Name>' -ForEach $script:functionTestCase {
        $parsedFunction = Get-ParsedFunction -FunctionName $Name -SourcePath $script:sourcePath
        $help = $parsedFunction.GetHelpContent()

        $commonParameter = [System.Management.Automation.PSCmdlet]::CommonParameters +
            [System.Management.Automation.PSCmdlet]::OptionalCommonParameters

        $parameterName = @(
            (Get-Command -Name $Name -Module $script:moduleName).Parameters.Keys |
                Where-Object -FilterScript {
                    $_ -notin $commonParameter
                }
        )

        foreach ($name in $parameterName)
        {
            $help.Parameters.($name.ToUpper()) | Should -Not -BeNullOrEmpty -Because "the parameter '$name' must be documented"
        }
    }
}
