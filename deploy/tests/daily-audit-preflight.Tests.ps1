Describe "run-daily-audit preflight" {
    It "records the missing log-upload consent without contacting the server" {
        $pwshPath = Join-Path $PSHOME "pwsh.exe"
        $script = Join-Path $PSScriptRoot "..\run-daily-audit.ps1"
        $root = Join-Path ([System.IO.Path]::GetTempPath()) ("filemind-audit-test-" + [guid]::NewGuid().ToString("N"))
        $mutexName = "Local\filemind-audit-test-$([guid]::NewGuid().ToString('N'))"
        $copilotExecutable = Join-Path $env:SystemRoot "System32\where.exe"

        try {
            & $pwshPath -NoProfile -File $script -AutomationRoot $root `
            -CopilotCommand $copilotExecutable -MutexName $mutexName *> $null
            $exitCode = $LASTEXITCODE
            $report = Get-ChildItem (Join-Path $root "runs") -Filter "report.txt" -Recurse |
                Select-Object -First 1

            $exitCode | Should Be 1
            $report | Should Not BeNullOrEmpty
            (Get-Content $report.FullName -Raw) | Should Match "Pass -AllowLogUpload"
        }
        finally {
            Remove-Item -Path $root -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It "refuses deployment before contacting the server when required quality gates are missing" {
        $deploy = Join-Path $TestDrive "deploy"
        $root = Join-Path $TestDrive "audit"
        New-Item -ItemType Directory -Path $deploy -Force | Out-Null
        foreach ($name in @("run-daily-audit.ps1", "filemind-audit-loop.psm1", "filemind-target.psm1")) {
            Copy-Item (Join-Path $PSScriptRoot "..\$name") (Join-Path $deploy $name)
        }
        '{"Server":"example-host","RemoteLogDirectory":"/var/log/filemind"}' |
            Set-Content (Join-Path $deploy "target.json")
        'throw "PREFLIGHT_CALLED"' | Set-Content (Join-Path $deploy "update-server.ps1")
        $pwsh = Join-Path $PSHOME "pwsh.exe"
        $python = (Resolve-Path (Join-Path $PSScriptRoot "..\..\.venv\Scripts\python.exe")).Path
        $copilot = Join-Path $env:SystemRoot "System32\where.exe"
        $mutex = "Local\filemind-audit-test-$([guid]::NewGuid().ToString('N'))"
        & $pwsh -NoProfile -File (Join-Path $deploy "run-daily-audit.ps1") `
            -RepositoryPath (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path `
            -AutomationRoot $root -PythonExecutable $python -CopilotCommand $copilot `
            -MutexName $mutex -AllowLogUpload -EnableDeploy *> $null

        $LASTEXITCODE | Should Be 1
        $report = Get-ChildItem (Join-Path $root "runs") -Filter "report.txt" -Recurse |
            Select-Object -First 1
        (Get-Content $report.FullName -Raw) | Should Match "required quality gates"
        (Get-Content $report.FullName -Raw) | Should Not Match "PREFLIGHT_CALLED"
    }
}
