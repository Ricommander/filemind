Describe "Daily audit task logon mode" {
    It "uses an interactive token and does not request or save a password" {
        $script = Get-Content (Join-Path $PSScriptRoot "..\register-daily-audit.ps1") -Raw
        $principal = New-ScheduledTaskPrincipal `
            -UserId $env:USERNAME `
            -LogonType Interactive `
            -RunLevel Limited
        $script = Get-Content (Join-Path $PSScriptRoot "..\register-daily-audit.ps1") -Raw

        $principal.LogonType | Should Be "Interactive"
        $script | Should Match "-LogonType Interactive"
        $script | Should Not Match "Get-Credential|GetNetworkCredential|-Password"
        $script | Should Match "AutomationRoot"
        $script | Should Match "Commit the reviewed repository changes"
    }

    It "rejects deployment registration while required quality gates are unavailable" {
        $pwsh = Join-Path $PSHOME "pwsh.exe"
        $script = Join-Path $PSScriptRoot "..\register-daily-audit.ps1"
        $output = & $pwsh -NoProfile -File $script -RepositoryPath $TestDrive -EnableDeploy 2>&1 |
            Out-String

        $LASTEXITCODE | Should Not Be 0
        $output | Should Match "required quality gates"
    }
}
