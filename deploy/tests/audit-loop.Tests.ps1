$modulePath = Join-Path $PSScriptRoot "..\filemind-audit-loop.psm1"
Import-Module $modulePath -Force

Describe "Assert-FilemindAuditTestConsistency" {
    It "stops when the audit identifies a test that contradicts a requirement" {
        $message = $null
        try {
            Assert-FilemindAuditTestConsistency -AgentOutput "REQUIREMENT_TEST_CONFLICT: tests/test_example.py"
        }
        catch { $message = $_.Exception.Message }
        $message | Should Match "requirement"
        $message | Should Match "audit-agent.log"
    }

    It "allows an audit that does not report such a conflict" {
        $result = Assert-FilemindAuditTestConsistency -AgentOutput "No conflicting test was found."
        $result | Should BeNullOrEmpty
    }
}

Describe "Invoke-FilemindValidatedRepair" {
    It "is used by the audit runner rather than the unvalidated repair loop" {
        $runner = Get-Content (Join-Path $PSScriptRoot "..\run-daily-audit.ps1") -Raw
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput($runner, [ref]$tokens, [ref]$parseErrors)
        $commands = $ast.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.CommandAst]
        }, $true) | ForEach-Object { $_.GetCommandName() }
        (@($commands) -contains "Invoke-FilemindValidatedRepair") | Should Be $true
        (@($commands) -contains "Invoke-FilemindTestRepairLoop") | Should Be $false
    }

    It "does not repair or run gates without a confirmed finding" {
        $result = Invoke-FilemindValidatedRepair `
            -PrepareTests { [pscustomobject]@{ Tests = @() } } `
            -RunRedTests { throw "unexpected test" } `
            -Repair { throw "unexpected repair" } `
            -RunQualityGates { throw "unexpected quality" }
        $result.Repaired | Should Be $false
    }

    It "runs failing regression tests before repair and all gates afterward" {
        $state = [pscustomobject]@{ Steps = @() }
        $prepare = { $state.Steps += "prepare"; [pscustomobject]@{ Tests = @("tests/test_new.py") } }
        $red = { param($tests) $state.Steps += "red"; [pscustomobject]@{ ExitCode = 1; Output = "FAILED tests/test_new.py" } }
        $repair = { $state.Steps += "repair"; [pscustomobject]@{ ExitCode = 0 } }
        $quality = { $state.Steps += "quality"; [pscustomobject]@{ ExitCode = 0 } }

        $result = Invoke-FilemindValidatedRepair -PrepareTests $prepare -RunRedTests $red `
            -Repair $repair -RunQualityGates $quality

        ($state.Steps -join ",") | Should Be "prepare,red,repair,quality"
        $result.Repaired | Should Be $true
    }

    It "refuses to repair when the new tests do not fail first" {
        $state = [pscustomobject]@{ Repaired = $false }
        $prepare = { [pscustomobject]@{ Tests = @("tests/test_new.py") } }
        $red = { [pscustomobject]@{ ExitCode = 0; Output = "passed" } }
        $repair = { $state.Repaired = $true; [pscustomobject]@{ ExitCode = 0 } }
        $quality = { [pscustomobject]@{ ExitCode = 0 } }
        $message = $null
        try {
            Invoke-FilemindValidatedRepair -PrepareTests $prepare -RunRedTests $red `
                -Repair $repair -RunQualityGates $quality
        }
        catch { $message = $_.Exception.Message }

        $message | Should Match "fail before"
        $state.Repaired | Should Be $false
    }

    It "rejects collection errors instead of treating them as a failing regression" {
        $prepare = { [pscustomobject]@{ Tests = @("tests/test_new.py") } }
        $red = { [pscustomobject]@{ ExitCode = 2; Output = "ERROR collecting" } }
        $message = $null
        try {
            Invoke-FilemindValidatedRepair -PrepareTests $prepare -RunRedTests $red `
                -Repair { throw "unexpected repair" } -RunQualityGates { throw "unexpected quality" }
        }
        catch { $message = $_.Exception.Message }
        $message | Should Match "fail before"
    }

    It "stops when any required quality gate fails" {
        $prepare = { [pscustomobject]@{ Tests = @("tests/test_new.py") } }
        $red = { [pscustomobject]@{ ExitCode = 1; Output = "FAILED tests/test_new.py" } }
        $repair = { [pscustomobject]@{ ExitCode = 0 } }
        $quality = { [pscustomobject]@{ ExitCode = 1; Output = "hook failed" } }
        $message = $null
        try {
            Invoke-FilemindValidatedRepair -PrepareTests $prepare -RunRedTests $red `
                -Repair $repair -RunQualityGates $quality
        }
        catch { $message = $_.Exception.Message }
        $message | Should Match "quality gates"
    }
}

Describe "Invoke-FilemindIsolatedPreCommit" {
    It "checks untracked tests without allowing hooks to change the audit worktree" {
        $repo = Join-Path $TestDrive ("quality-repo-" + [guid]::NewGuid().ToString("N"))
        $check = Join-Path $TestDrive ("quality-check-" + [guid]::NewGuid().ToString("N"))
        New-Item -ItemType Directory -Path $repo, $check -Force | Out-Null
        @'
repos:
  - repo: local
    hooks:
      - id: mutate
        name: mutate
        entry: pwsh -NoProfile -File mutate.ps1
        language: system
        pass_filenames: false
        always_run: true
'@ | Set-Content (Join-Path $repo ".pre-commit-config.yaml")
        @'
if (-not (Test-Path "tests/test_new.py")) { Write-Output "MISSING_NEW_TEST"; exit 1 }
Set-Content "untouched.txt" "changed"
'@ | Set-Content (Join-Path $repo "mutate.ps1")
        Set-Content (Join-Path $repo "untouched.txt") "original"
        & git.exe -C $repo init --quiet
        & git.exe -C $repo add .
        & git.exe -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid `
            commit --quiet -m "Create fixture" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
        if ($LASTEXITCODE -ne 0) { throw "Could not create quality fixture." }
        New-Item -ItemType Directory -Path (Join-Path $repo "tests") | Out-Null
        Set-Content (Join-Path $repo "tests\test_new.py") "def test_new(): pass"
        $python = (Resolve-Path (Join-Path $PSScriptRoot "..\..\.venv\Scripts\python.exe")).Path
        $git = (Get-Command git.exe).Source

        $result = Invoke-FilemindIsolatedPreCommit -RepositoryPath $repo -ScratchPath $check `
            -PythonExecutable $python -GitExecutable $git

        $result.ExitCode | Should Be 1
        $result.Output | Should Not Match "MISSING_NEW_TEST"
        (Get-Content (Join-Path $repo "untouched.txt") -Raw).Trim() | Should Be "original"
        (Test-Path (Join-Path $check "checkout")) | Should Be $false
    }
}

Describe "Invoke-FilemindTestRepairLoop" {
    It "repairs repeatedly until the test runner succeeds" {
        $state = [pscustomobject]@{ TestIndex = 0; RepairCount = 0 }
        $testResults = @(
            [pscustomobject]@{ ExitCode = 1; Output = "failure one" },
            [pscustomobject]@{ ExitCode = 1; Output = "failure two" },
            [pscustomobject]@{ ExitCode = 0; Output = "all passed" }
        )
        $testRunner = {
            $result = $testResults[$state.TestIndex]
            $state.TestIndex++
            return $result
        }
        $repairRunner = {
            param($failureOutput, $attempt)
            $state.RepairCount++
            [pscustomobject]@{ ExitCode = 0; Output = "repair $attempt for $failureOutput" }
        }

        $result = Invoke-FilemindTestRepairLoop -TestRunner $testRunner -RepairRunner $repairRunner

        $state.TestIndex | Should Be 3
        $state.RepairCount | Should Be 2
        $result.RepairAttempts | Should Be 2
        $result.TestOutput | Should Be "all passed"
    }

    It "stops when the agent cannot run, rather than deploying with failing tests" {
        $testRunner = { [pscustomobject]@{ ExitCode = 1; Output = "test failed" } }
        $repairRunner = { [pscustomobject]@{ ExitCode = 1; Output = "credits exhausted" } }

        {
            Invoke-FilemindTestRepairLoop -TestRunner $testRunner -RepairRunner $repairRunner
        } | Should Throw "The repair agent failed with exit code 1: credits exhausted"
    }
}

Describe "Get-FilemindCopilotArguments" {
    It "uses the current non-interactive CLI with no shell, MCP, or user-question tools" {
        $arguments = Get-FilemindCopilotArguments
        $availableTools = $arguments | Where-Object { $_ -like "--available-tools=*" }

        (@($arguments) -contains "--allow-all-tools") | Should Be $true
        (@($arguments) -contains "--deny-tool=shell") | Should Be $true
        (@($arguments) -contains "--disable-builtin-mcps") | Should Be $true
        (@($arguments) -contains "--no-ask-user") | Should Be $true
        $availableTools | Should Be "--available-tools=view,glob,grep,edit,create,apply_patch,skill"
        (@($arguments) -contains "-p") | Should Be $false
        ($arguments | Where-Object { $_.Length -gt 4096 }).Count | Should Be 0
    }
}

Describe "Get-FilemindRuntimePayloadDigest" {
    It "ignores documentation changes and detects runtime code changes" {
        $root = Join-Path ([System.IO.Path]::GetTempPath()) ("filemind-digest-test-" + [guid]::NewGuid().ToString("N"))
        $package = Join-Path $root "filemind"
        New-Item -ItemType Directory -Path $package -Force | Out-Null
        Set-Content -Path (Join-Path $root "main.py") -Value "main = 1"
        Set-Content -Path (Join-Path $root "requirements.txt") -Value "requests"
        Set-Content -Path (Join-Path $root "config.yaml") -Value "language: en"
        Set-Content -Path (Join-Path $package "__init__.py") -Value "__version__ = '1'"
        try {
            $initial = Get-FilemindRuntimePayloadDigest -RepositoryPath $root
            Set-Content -Path (Join-Path $root "README.md") -Value "docs only"
            $documentationOnly = Get-FilemindRuntimePayloadDigest -RepositoryPath $root
            Set-Content -Path (Join-Path $package "__init__.py") -Value "__version__ = '2'"
            $runtimeChanged = Get-FilemindRuntimePayloadDigest -RepositoryPath $root

            $documentationOnly | Should Be $initial
            ($runtimeChanged -ne $initial) | Should Be $true
        }
        finally {
            Remove-Item -Path $root -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe "Invoke-FilemindPromptProcess" {
    It "streams a large prompt over stdin instead of process arguments" {
        $pwshPath = Join-Path $PSHOME "pwsh.exe"
        $prompt = "x" * 50000
        $arguments = @(
            "-NoLogo"
            "-NoProfile"
            "-NonInteractive"
            "-Command"
            "[Console]::Out.Write([Console]::In.ReadToEnd())"
        )

        $result = Invoke-FilemindPromptProcess `
            -ExecutablePath $pwshPath `
            -WorkingDirectory $PWD.Path `
            -Arguments $arguments `
            -Prompt $prompt `
            -TimeoutSeconds 30

        $result.ExitCode | Should Be 0
        $result.Output.TrimEnd([char[]]"`r`n") | Should Be $prompt
    }
}
