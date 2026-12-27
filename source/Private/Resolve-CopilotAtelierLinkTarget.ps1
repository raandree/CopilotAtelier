function Resolve-CopilotAtelierLinkTarget
{
    <#
        .SYNOPSIS
            Returns the full path a junction or symbolic link addresses.

        .DESCRIPTION
            Resolves a relative link target against the folder that holds the
            link and trims a trailing separator, so the result compares directly
            with a joined path. Returns nothing for a path that is not a link
            with a single target, and for a path that does not exist.

        .PARAMETER LinkPath
            The link to resolve.

        .OUTPUTS
            System.String

        .EXAMPLE
            Resolve-CopilotAtelierLinkTarget -LinkPath ~/.copilot-atelier-cli/hooks

            Returns the folder the hooks link of the Copilot CLI home addresses.
    #>
    [CmdletBinding()]
    [OutputType([System.String])]
    param
    (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $LinkPath
    )

    $link = Get-Item -LiteralPath $LinkPath -Force -ErrorAction SilentlyContinue

    if ($null -eq $link -or -not $link.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint))
    {
        return
    }

    # An app execution alias or a WSL link reports no target; @($null) would still count as one.
    $targets = @(@($link.Target) | Where-Object -FilterScript { -not [string]::IsNullOrEmpty($_) })

    if ($targets.Count -ne 1)
    {
        return
    }

    $target = [string] $targets[0]

    if (-not [System.IO.Path]::IsPathRooted($target))
    {
        $target = Join-Path -Path (Split-Path -Path $LinkPath -Parent) -ChildPath $target
    }

    $target = [System.IO.Path]::GetFullPath($target)

    if ($target.Length -gt [System.IO.Path]::GetPathRoot($target).Length)
    {
        $target = $target.TrimEnd([char[]] '\/')
    }

    $target
}
