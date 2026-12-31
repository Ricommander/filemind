[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, ValueFromRemainingArguments = $true)]
    [string[]]$Paths
)

$ErrorActionPreference = "Stop"
$failed = $false
foreach ($path in $Paths) {
    $tokens = $null
    $errors = $null
    $resolvedPath = (Resolve-Path -LiteralPath $path -ErrorAction Stop).Path
    [void][System.Management.Automation.Language.Parser]::ParseFile(
        $resolvedPath, [ref]$tokens, [ref]$errors
    )
    foreach ($parseError in $errors) {
        [Console]::Error.WriteLine("Parse error in ${path}: $($parseError.Message)")
        $failed = $true
    }
}
if ($failed) { exit 1 }
