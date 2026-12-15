<#
    Whether this machine's Windows PowerShell 5.1 looks for modules in its working directory when its documents folder
    does not resolve.

    Windows PowerShell 5.1 used to put the relative WindowsPowerShell\Modules first on its module path in that case, so a
    module planted under its working directory came first (R12-08). On Windows Server 2025, OS build 26100.34034, after
    the security update installed on 2026-12-13, it leaves that folder out instead. The answer is measured, never read
    from a build number: 5.1 starts with a profile folder that has no documents folder and the machine's PSModulePath,
    or none where the machine sets none, as a logon environment hands them on, and reports whether it lists a module
    planted in WindowsPowerShell\Modules under its working directory. The same process first lists a built-in module, so
    a 5.1 that did not start, or cannot list modules, throws instead of answering no.
#>
function Test-WindowsPowerShellWorkingDirectoryLookup {
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        # An empty folder the probe may create files under; the caller removes it.
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Root
    )

    $windowsPowerShell = [System.IO.Path]::Combine([System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::System), 'WindowsPowerShell', 'v1.0', 'powershell.exe')
    if (-not [System.IO.File]::Exists($windowsPowerShell)) {
        throw "Windows PowerShell 5.1 was not found at '$windowsPowerShell'."
    }

    $profileFolder = [System.IO.Path]::Combine($Root, 'profile-without-documents')
    $workingDirectory = [System.IO.Path]::Combine($Root, 'cwd')
    $moduleFolder = [System.IO.Path]::Combine($workingDirectory, 'WindowsPowerShell', 'Modules', 'WorkingDirectoryLookup')
    $null = [System.IO.Directory]::CreateDirectory($profileFolder)
    $null = [System.IO.Directory]::CreateDirectory($moduleFolder)
    [System.IO.File]::WriteAllText([System.IO.Path]::Combine($moduleFolder, 'WorkingDirectoryLookup.psm1'), 'function Get-WorkingDirectoryLookup { 1 }')

    $probe = 'if ($PSVersionTable.PSVersion.Major -ne 5 -or -not (Get-Module -ListAvailable -Name Microsoft.PowerShell.Utility)) { exit 2 }; if (Get-Module -ListAvailable -Name WorkingDirectoryLookup) { exit 0 }; exit 1'
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($windowsPowerShell)
    foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', $probe) {
        $startInfo.ArgumentList.Add($argument)
    }

    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.WorkingDirectory = $workingDirectory
    $startInfo.Environment['USERPROFILE'] = $profileFolder
    $startInfo.Environment['HOME'] = $profileFolder

    $machineModulePath = [System.Environment]::GetEnvironmentVariable('PSModulePath', [System.EnvironmentVariableTarget]::Machine)
    if ([string]::IsNullOrEmpty($machineModulePath)) {
        $null = $startInfo.Environment.Remove('PSModulePath')
    } else {
        $startInfo.Environment['PSModulePath'] = $machineModulePath
    }

    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        $standardOutput = $process.StandardOutput.ReadToEndAsync()
        $standardError = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(60000)) {
            $process.Kill($true)
            throw 'Windows PowerShell 5.1 did not say within 60 seconds whether it looks in its working directory.'
        }

        switch ($process.ExitCode) {
            0 { return $true }
            1 { return $false }
            default {
                throw ("Windows PowerShell 5.1 could not list modules (exit {0}): {1} {2}" -f $process.ExitCode, $standardOutput.Result, $standardError.Result)
            }
        }
    } finally {
        $process.Dispose()
    }
}
