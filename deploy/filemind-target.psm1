function Get-FilemindTarget {
    [CmdletBinding()]
    param(
        [string]$Path = (Join-Path $PSScriptRoot "target.json")
    )

    $target = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    if ($target.Server -isnot [string] -or $target.Server -notmatch '^[^\s-][^\s]*$') {
        throw "Target configuration must contain a non-empty SSH server without whitespace."
    }
    if ($target.RemoteLogDirectory -isnot [string] -or
        $target.RemoteLogDirectory -notmatch '^/[^\r\n]*$') {
        throw "Target configuration must contain an absolute Linux log directory."
    }
    return $target
}

Export-ModuleMember -Function Get-FilemindTarget
