$installer = Join-Path $PSScriptRoot "..\install-remote.ps1"

Describe "Remote installation confirmation" {
    BeforeEach {
        $script:fixtureRepo = Join-Path $TestDrive ("repo-" + [guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Path $script:fixtureRepo -Force | Out-Null
        Set-Content (Join-Path $script:fixtureRepo "config.yaml") "daemon: {}"
        Set-Content (Join-Path $script:fixtureRepo "main.py") ""
        Set-Content (Join-Path $script:fixtureRepo "requirements.txt") ""
        New-Item -ItemType Directory -Path (Join-Path $script:fixtureRepo "filemind") -Force | Out-Null
        Set-Content (Join-Path $script:fixtureRepo "filemind\__init__.py") ""
        New-Item -ItemType Directory -Path (Join-Path $script:fixtureRepo "deploy") -Force | Out-Null
        foreach ($name in @("install.sh", "install-auto-deploy.sh", "filemind-deploy-wrapper.sh", "deploy_archive.py", "filemind.service")) {
            Set-Content (Join-Path $script:fixtureRepo "deploy\$name") ""
        }
        $global:FilemindInstallSshCalls = @()
        $global:FilemindInstallScpCalls = @()
        Mock ssh.exe {
            $global:FilemindInstallSshCalls += ,@($args)
            $global:LASTEXITCODE = 0
        }
        Mock scp.exe {
            $global:FilemindInstallScpCalls += ,@($args)
            $global:LASTEXITCODE = 0
        }
        Mock tar.exe { $global:LASTEXITCODE = 0 }
    }

    It "stops before contacting a server when configuration is not confirmed" {
        Mock Read-Host { "no" }
        $message = $null
        try {
            & $installer -Server "server-a" -RepositoryPath $script:fixtureRepo
        }
        catch { $message = $_.Exception.Message }

        $message | Should Match "confirmation"
        $global:FilemindInstallSshCalls.Count | Should Be 0
        $global:FilemindInstallScpCalls.Count | Should Be 0
    }

    It "uses the selected target and requires verified SSH host keys when confirmed" {
        Mock Read-Host { "YES" }
        & $installer -Server "server-a" -RepositoryPath $script:fixtureRepo

        $global:FilemindInstallSshCalls.Count | Should BeGreaterThan 0
        $global:FilemindInstallScpCalls.Count | Should Be 1
        foreach ($call in $global:FilemindInstallSshCalls) {
            ($call -contains "server-a") | Should Be $true
            ($call -contains "StrictHostKeyChecking=yes") | Should Be $true
        }
        $upload = $global:FilemindInstallScpCalls[0]
        (($upload -join " ") -match 'server-a:') | Should Be $true
    }

    It "shows progress and bounds stalled SSH connections" {
        Mock Read-Host { "YES" }
        $global:FilemindInstallProgress = @()
        Mock Write-Host {
            param($Object)
            $global:FilemindInstallProgress += [string]$Object
        }
        & $installer -Server "server-a" -RepositoryPath $script:fixtureRepo

        ($global:FilemindInstallProgress -join "`n") | Should Match "Checking.*SSH"
        $probe = $global:FilemindInstallSshCalls | Where-Object { ($_ -join " ") -match '/etc/os-release' } |
            Select-Object -First 1
        ($probe -join " ") | Should Match "ConnectTimeout="
        ($probe -join " ") | Should Match "ServerAliveInterval="
        ($probe -join " ") | Should Match "ServerAliveCountMax="
        ($probe -join " ") | Should Match 'timeout .*bash'
    }

    It "reports a failed SSH preflight before uploading" {
        Mock Read-Host { "YES" }
        Mock ssh.exe {
            $global:FilemindInstallSshCalls += ,@($args)
            $global:LASTEXITCODE = 124
        }
        $message = $null
        try {
            & $installer -Server "server-a" -RepositoryPath $script:fixtureRepo
        }
        catch { $message = $_.Exception.Message }

        $message | Should Match "preflight"
        $global:FilemindInstallScpCalls.Count | Should Be 0
    }

    It "prevents noninteractive SSH steps from consuming terminal input" {
        Mock Read-Host { "YES" }
        & $installer -Server "server-a" -RepositoryPath $script:fixtureRepo

        foreach ($call in $global:FilemindInstallSshCalls) {
            if ($call -contains "-T") {
                ($call -contains "-n") | Should Be $true
            }
            if ($call -contains "-tt") {
                ($call -contains "-n") | Should Be $false
            }
        }
    }

    It "stops before uploading when the server configuration is not confirmed" {
        $script:confirmationCount = 0
        Mock Read-Host {
            $script:confirmationCount++
            if ($script:confirmationCount -eq 1) { "YES" } else { "no" }
        }
        $message = $null
        try {
            & $installer -Server "server-a" -RepositoryPath $script:fixtureRepo
        }
        catch { $message = $_.Exception.Message }

        $message | Should Match "confirmation"
        $global:FilemindInstallScpCalls.Count | Should Be 0
    }
}
