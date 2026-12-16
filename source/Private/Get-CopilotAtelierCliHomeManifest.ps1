function Get-CopilotAtelierCliHomeManifest
{
    <#
        .SYNOPSIS
            Reads and validates the ownership manifest of the Copilot CLI home.

        .DESCRIPTION
            The manifest records each composed client variant this module wrote
            into the agents folder of the Copilot CLI home, with its SHA-256, so
            a later installation refreshes only those files and Uninstall removes
            only those still byte for byte what it wrote. Returns nothing when
            the home has no manifest. A manifest that is not a single object, has
            another schema or owner, or lists a path outside the agents folder,
            a malformed hash, or a path twice is refused with an error before
            anything is written or removed.

        .PARAMETER Path
            The Copilot CLI home.

        .OUTPUTS
            System.Management.Automation.PSCustomObject

        .EXAMPLE
            Get-CopilotAtelierCliHomeManifest -Path ~/.copilot-atelier-cli

            Returns the validated manifest, or nothing when the home has none.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.PSCustomObject])]
    param
    (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $Path
    )

    $manifestPath = Join-Path -Path $Path -ChildPath '.copilot-atelier-cli-home.json'

    if (-not (Test-Path -LiteralPath $manifestPath))
    {
        return
    }

    Assert-CopilotAtelierRegularPath -LiteralPath $manifestPath -RootPath $Path

    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf))
    {
        throw "The Copilot CLI home manifest '$manifestPath' is not a file. Nothing was changed."
    }

    $text = [System.IO.File]::ReadAllText($manifestPath)

    # A top-level array would be unrolled by ConvertFrom-Json into its element.
    if ($text.TrimStart() -notmatch '\A\{')
    {
        throw "The Copilot CLI home manifest '$manifestPath' is not a JSON object. Nothing was changed."
    }

    try
    {
        $manifest = ConvertFrom-Json -InputObject $text -ErrorAction Stop
    }
    catch
    {
        throw "The Copilot CLI home manifest '$manifestPath' is not valid JSON: $($_.Exception.Message) Nothing was changed."
    }

    if (($manifest.schema -isnot [System.Int64] -and $manifest.schema -isnot [System.Int32]) -or $manifest.schema -ne 1)
    {
        throw "The Copilot CLI home manifest '$manifestPath' declares schema '$($manifest.schema)', but this module reads schema 1. Nothing was changed."
    }

    if ($manifest.owner -cne 'CopilotAtelier/Install-CopilotAtelier')
    {
        throw "The Copilot CLI home manifest '$manifestPath' names the owner '$($manifest.owner)', not CopilotAtelier/Install-CopilotAtelier. Nothing was changed."
    }

    if ($null -ne $manifest.files -and $manifest.files -isnot [System.Array])
    {
        throw "The Copilot CLI home manifest '$manifestPath' does not list its files as an array. Nothing was changed."
    }

    $isWindowsHost = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
    $comparer = if ($isWindowsHost) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
    $seen = [System.Collections.Generic.HashSet[string]]::new($comparer)
    $file = [System.Collections.Generic.List[psobject]]::new()

    foreach ($entry in @($manifest.files))
    {
        if ($entry -isnot [System.Management.Automation.PSCustomObject] -or
            $entry.path -isnot [System.String] -or $entry.sha256 -isnot [System.String] -or
            $entry.path -cnotmatch '\Aagents/[A-Za-z][A-Za-z0-9._-]*\.agent\.md\z' -or
            $entry.sha256 -cnotmatch '\A[0-9a-f]{64}\z')
        {
            throw "The Copilot CLI home manifest '$manifestPath' holds an entry that is not an agents/<name>.agent.md path with a lowercase SHA-256. Nothing was changed."
        }

        if (-not $seen.Add($entry.path))
        {
            throw "The Copilot CLI home manifest '$manifestPath' lists '$($entry.path)' more than once. Nothing was changed."
        }

        $file.Add([pscustomobject] @{ path = $entry.path; sha256 = $entry.sha256 })
    }

    [pscustomobject] @{
        schema          = 1
        owner           = $manifest.owner
        canonicalTarget = [string] $manifest.canonicalTarget
        files           = @($file)
    }
}
