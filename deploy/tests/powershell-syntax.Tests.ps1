$checker = Join-Path $PSScriptRoot "..\check-powershell-syntax.ps1"
$pwsh = Join-Path $PSHOME "pwsh.exe"

Describe "PowerShell syntax hook" {
    It "accepts valid PowerShell files" {
        $file = Join-Path $TestDrive "valid.ps1"
        Set-Content $file 'Write-Output "ok"'
        & $pwsh -NoProfile -File $checker $file *> $null
        $LASTEXITCODE | Should Be 0
    }

    It "rejects invalid PowerShell files" {
        $file = Join-Path $TestDrive "invalid.ps1"
        Set-Content $file 'if ('
        $output = & $pwsh -NoProfile -File $checker $file 2>&1 | Out-String
        $LASTEXITCODE | Should Not Be 0
        $output | Should Match "Parse error"
    }

    It "checks every file supplied by the hook" {
        $valid = Join-Path $TestDrive "first.ps1"
        $invalid = Join-Path $TestDrive "second.psm1"
        Set-Content $valid 'Write-Output "ok"'
        Set-Content $invalid 'if ('
        $output = & $pwsh -NoProfile -File $checker $valid $invalid 2>&1 | Out-String
        $LASTEXITCODE | Should Not Be 0
        $output | Should Match "second.psm1"
    }
}
