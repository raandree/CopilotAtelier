function Get-CopilotAtelierCliHomeManifest
{
    <#
        .SYNOPSIS
            Reads and validates the ownership manifest of the Copilot CLI home.

        .DESCRIPTION
            The manifest records each composed client variant this module wrote
            into the agents folder of the Copilot CLI home, with its SHA-256, so
            a later installation refreshes only those files and Uninstall removes
            only those still byte for byte what it wrote. An entry may also carry
            pendingSha256, the hash of a variant a run was about to write: a run
            records it before the write, so a file that run left behind is still
            recognised as the module's when the run was interrupted. It may also
            carry keptLinks: each instructions or skills link of the user's own
            that an installation already reported, with the reason it gave, so
            the next installation reports the same link as information instead
            of warning again. An entry of keptLinks that is not one of those
            names with a reason as text is ignored, so its warning comes again.

            Returns nothing when the home has no manifest. A manifest that is not
            a single object, has another schema or owner, has no files list,
            does not name the Canonical target it serves as a full path, or
            lists a path outside the agents folder, a malformed hash, or a path
            twice is refused with an error that names the manifest and how to
            recover, before anything is written or removed. The Canonical
            target is returned as a full path without a trailing separator.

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

    $recovery = "Fix or remove '$manifestPath', then run the command again; without it the module no longer refreshes or removes the home's variants. Nothing was changed."

    Assert-CopilotAtelierRegularPath -LiteralPath $manifestPath -RootPath $Path

    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf))
    {
        throw "The Copilot CLI home manifest '$manifestPath' is not a file. $recovery"
    }

    $text = [System.IO.File]::ReadAllText($manifestPath)

    # A top-level array would be unrolled by ConvertFrom-Json into its element.
    if ($text.TrimStart() -notmatch '\A\{')
    {
        throw "The Copilot CLI home manifest '$manifestPath' is not a JSON object. $recovery"
    }

    try
    {
        $manifest = ConvertFrom-Json -InputObject $text -ErrorAction Stop
    }
    catch
    {
        throw "The Copilot CLI home manifest '$manifestPath' is not valid JSON: $($_.Exception.Message) $recovery"
    }

    if (($manifest.schema -isnot [System.Int64] -and $manifest.schema -isnot [System.Int32]) -or $manifest.schema -ne 1)
    {
        throw "The Copilot CLI home manifest '$manifestPath' declares schema '$($manifest.schema)', but this module reads schema 1. $recovery"
    }

    if ($manifest.owner -isnot [System.String] -or $manifest.owner -cne 'CopilotAtelier/Install-CopilotAtelier')
    {
        throw "The Copilot CLI home manifest '$manifestPath' names the owner '$($manifest.owner)', not CopilotAtelier/Install-CopilotAtelier. $recovery"
    }

    if ($manifest.PSObject.Properties.Name -notcontains 'files' -or $null -eq $manifest.files)
    {
        throw "The Copilot CLI home manifest '$manifestPath' has no files list. $recovery"
    }

    if ($manifest.files -isnot [System.Array])
    {
        throw "The Copilot CLI home manifest '$manifestPath' does not list its files as an array. $recovery"
    }

    $comparer = Get-CopilotAtelierPathComparer -Path $Path
    $seen = [System.Collections.Generic.HashSet[string]]::new($comparer)
    $file = [System.Collections.Generic.List[psobject]]::new()

    foreach ($entry in @($manifest.files))
    {
        if ($entry -isnot [System.Management.Automation.PSCustomObject] -or
            $entry.path -isnot [System.String] -or $entry.sha256 -isnot [System.String] -or
            $entry.path -cnotmatch '\Aagents/[A-Za-z][A-Za-z0-9._-]*\.agent\.md\z' -or
            $entry.sha256 -cnotmatch '\A[0-9a-f]{64}\z')
        {
            throw "The Copilot CLI home manifest '$manifestPath' holds an entry that is not an agents/<name>.agent.md path with a lowercase SHA-256. $recovery"
        }

        $pending = $null
        if ($entry.PSObject.Properties.Name -contains 'pendingSha256')
        {
            if ($entry.pendingSha256 -isnot [System.String] -or $entry.pendingSha256 -cnotmatch '\A[0-9a-f]{64}\z')
            {
                throw "The Copilot CLI home manifest '$manifestPath' records a pending SHA-256 for '$($entry.path)' that is not 64 lowercase hex digits. $recovery"
            }

            $pending = $entry.pendingSha256
        }

        if (-not $seen.Add($entry.path))
        {
            throw "The Copilot CLI home manifest '$manifestPath' lists '$($entry.path)' more than once. $recovery"
        }

        $file.Add([pscustomobject] @{ path = $entry.path; sha256 = $entry.sha256; pendingSha256 = $pending })
    }

    $canonicalTarget = $manifest.canonicalTarget

    # IsPathRooted accepts C:folder and \folder, which GetFullPath resolves against the current directory.
    $isFullPath = $canonicalTarget -is [System.String] -and $(
        if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
        {
            $canonicalTarget -match '\A(?:[A-Za-z]:[\\/]|[\\/]{2})'
        }
        else
        {
            $canonicalTarget.StartsWith('/')
        }
    )

    if (-not $isFullPath)
    {
        throw "The Copilot CLI home manifest '$manifestPath' does not name the Canonical target it serves as a full path. $recovery"
    }

    try
    {
        $canonicalTarget = [System.IO.Path]::GetFullPath($canonicalTarget)
    }
    catch
    {
        throw "The Copilot CLI home manifest '$manifestPath' names a Canonical target that is not a valid path: $($_.Exception.Message) $recovery"
    }

    if ($canonicalTarget.Length -gt [System.IO.Path]::GetPathRoot($canonicalTarget).Length)
    {
        $canonicalTarget = $canonicalTarget.TrimEnd([char[]] '\/')
    }

    # keptLinks only turns a repeated warning into information, so an entry this cannot read is dropped rather than refused.
    $keptLink = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::Ordinal)

    if ($manifest.PSObject.Properties.Name -contains 'keptLinks' -and $manifest.keptLinks -is [System.Management.Automation.PSCustomObject])
    {
        foreach ($property in $manifest.keptLinks.PSObject.Properties)
        {
            if ($property.Name -cin @('instructions', 'skills') -and $property.Value -is [System.String])
            {
                $keptLink[$property.Name] = $property.Value
            }
        }
    }

    [pscustomobject] @{
        schema          = 1
        owner           = $manifest.owner
        canonicalTarget = $canonicalTarget
        files           = @($file)
        keptLinks       = $keptLink
    }
}
