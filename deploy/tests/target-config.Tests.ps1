$modulePath = Join-Path $PSScriptRoot "..\filemind-target.psm1"

Describe "Central server configuration" {
    BeforeAll {
        Import-Module $modulePath -Force
    }

    It "reads the server and log directory from the same configuration" {
        $path = Join-Path $TestDrive "target.json"
        '{"Server":"example-host","RemoteLogDirectory":"/var/log/filemind"}' |
            Set-Content -Path $path -Encoding UTF8

        $target = Get-FilemindTarget -Path $path

        $target.Server | Should Be "example-host"
        $target.RemoteLogDirectory | Should Be "/var/log/filemind"
    }

    It "rejects a missing server instead of choosing another host" {
        $path = Join-Path $TestDrive "invalid.json"
        '{"Server":"","RemoteLogDirectory":"/var/log/filemind"}' |
            Set-Content -Path $path -Encoding UTF8

        $errorMessage = $null
        try { Get-FilemindTarget -Path $path } catch { $errorMessage = $_.Exception.Message }
        $errorMessage | Should Match "SSH server"
    }

    It "rejects a missing log directory" {
        $path = Join-Path $TestDrive "invalid-log.json"
        '{"Server":"example-host","RemoteLogDirectory":""}' |
            Set-Content -Path $path -Encoding UTF8

        $errorMessage = $null
        try { Get-FilemindTarget -Path $path } catch { $errorMessage = $_.Exception.Message }
        $errorMessage | Should Match "absolute Linux log directory"
    }

    It "uses the configured server for the deployment preflight" {
        $path = Join-Path $TestDrive "deploy-target.json"
        '{"Server":"example-host","RemoteLogDirectory":"/var/log/filemind"}' |
            Set-Content -Path $path -Encoding UTF8
        $global:FilemindTestSshArguments = @()
        Mock ssh.exe {
            $global:FilemindTestSshArguments = @($args)
            $global:LASTEXITCODE = 0
        }

        & (Join-Path $PSScriptRoot "..\update-server.ps1") -TargetConfigPath $path -CheckOnly

        ($global:FilemindTestSshArguments -contains "example-host") | Should Be $true
        Remove-Variable -Name FilemindTestSshArguments -Scope Global
    }

    It "keeps local target changes out of the audit worktree cleanliness check" {
        $repository = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
        & git.exe -C $repository check-ignore --quiet --no-index "deploy/target.json"
        $LASTEXITCODE | Should Be 0
    }
}
