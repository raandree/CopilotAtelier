#requires -Version 7.0
<#
.SYNOPSIS
    Copies every Skill folder under -SkillRoot into -Destination, with each folded frontmatter scalar of its SKILL.md
    flattened onto one line, so ShellPilot's single-line frontmatter reader sees the real description instead of '>-'.

.DESCRIPTION
    The body after the closing frontmatter fence, and every other file of the Skill, such as its scripts and
    references, is copied byte for byte, so a run uses the Skill's own scripts from the catalogue. A link inside a
    Skill folder is not followed. -Exclude leaves named Skills out, which builds the without-skill catalogue.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $SkillRoot,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $Destination,

    [Parameter()]
    [string[]] $Exclude = @()
)

$ErrorActionPreference = 'Stop'
Import-Module powershell-yaml -ErrorAction Stop

$utf8 = [System.Text.UTF8Encoding]::new($false)
$null = New-Item -ItemType Directory -Path $Destination -Force
$result = foreach ($file in Get-ChildItem -LiteralPath $SkillRoot -Filter 'SKILL.md' -Recurse -Depth 1 -File) {
    $name = $file.Directory.Name
    if ($name -in $Exclude) { continue }

    $raw = [System.IO.File]::ReadAllText($file.FullName, $utf8)
    $m = [regex]::Match($raw, '(?s)\A---\r?\n(.*?)\r?\n---(\r?\n)')
    if (-not $m.Success) { throw "No frontmatter: $($file.FullName)" }

    $fm = ConvertFrom-Yaml $m.Groups[1].Value -Ordered
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('---')
    foreach ($key in $fm.Keys) {
        $value = $fm[$key]
        if ($value -is [string]) {
            $flat = ($value -replace '\s*\r?\n\s*', ' ').Trim()
            $lines.Add("${key}: $flat")
        }
        else {
            # Non-scalar keys keep a JSON rendering on one line; ShellPilot
            # reads only name and description, so this is informational.
            $lines.Add("${key}: $(ConvertTo-Json -InputObject $value -Compress -Depth 5)")
        }
    }
    $lines.Add('---')

    $body = $raw.Substring($m.Index + $m.Length)
    $target = Join-Path $Destination $name
    $null = New-Item -ItemType Directory -Path $target -Force
    $text = ($lines -join "`n") + "`n" + $body
    [System.IO.File]::WriteAllText((Join-Path $target 'SKILL.md'), $text, $utf8)

    # Every other file of the Skill, byte for byte; a link is skipped, never followed.
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($file.Directory.FullName)
    $files = 0
    while ($stack.Count -gt 0) {
        $directory = $stack.Pop()
        foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($directory)) {
            $attributes = [System.IO.File]::GetAttributes($entry)
            if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
            $relative = [System.IO.Path]::GetRelativePath($file.Directory.FullName, $entry)
            if (($attributes -band [System.IO.FileAttributes]::Directory) -ne 0) { $stack.Push($entry); continue }
            if ($relative -eq 'SKILL.md') { continue }
            $copyPath = Join-Path $target $relative
            $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($copyPath))
            [System.IO.File]::Copy($entry, $copyPath, $true)
            $files++
        }
    }

    [pscustomobject]@{
        Name           = $name
        SourceSha256   = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        BodySha256     = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($utf8.GetBytes($body))).ToLowerInvariant()
        CopySha256     = (Get-FileHash -LiteralPath (Join-Path $target 'SKILL.md') -Algorithm SHA256).Hash.ToLowerInvariant()
        OtherFiles     = $files
        DescriptionLen = ([string]$fm['description']).Length
    }
}

$result | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $Destination 'catalogue.manifest.json') -Encoding utf8NoBOM
$result
