$auditRunner = (Resolve-Path (Join-Path $PSScriptRoot "..\run-daily-audit.ps1")).Path
$auditModule = (Resolve-Path (Join-Path $PSScriptRoot "..\filemind-audit-loop.psm1")).Path
$auditPython = (Resolve-Path (Join-Path $PSScriptRoot "..\..\.venv\Scripts\python.exe")).Path

function New-AuditWorktreeFixture {
    param([string]$Root, [ValidateSet("dirty", "ignored", "clean")][string]$Mode)

    $repo = Join-Path $Root "repo"
    $deploy = Join-Path $repo "deploy"
    $automation = Join-Path $Root "automation"
    $worktree = Join-Path $automation "worktree"
    New-Item -ItemType Directory -Path $deploy, (Join-Path $repo "tests"), $automation -Force | Out-Null
    Copy-Item $auditRunner (Join-Path $deploy "run-daily-audit.ps1")
    Copy-Item $auditModule (Join-Path $deploy "filemind-audit-loop.psm1")
    @'
function Get-FilemindTarget { return @{ Server = "fixture"; RemoteLogDirectory = "/logs" } }
Export-ModuleMember -Function Get-FilemindTarget
'@ | Set-Content (Join-Path $deploy "filemind-target.psm1")
    'throw "FIXTURE_DOWNLOAD_STOP"' | Set-Content (Join-Path $deploy "download-logs.ps1")
    "ignored.dat" | Set-Content (Join-Path $repo ".gitignore")
    "original" | Set-Content (Join-Path $repo "sample.txt")
    "def test_fixture(): pass" | Set-Content (Join-Path $repo "tests\test_fixture.py")
    & git.exe -C $repo init --quiet
    & git.exe -C $repo add .
    & git.exe -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m initial
    if ($LASTEXITCODE -ne 0) { throw "Could not create fixture repository." }
    $oldHead = (& git.exe -C $repo rev-parse HEAD).Trim()
    & git.exe -C $repo worktree add --quiet --detach $worktree $oldHead
    if ($LASTEXITCODE -ne 0) { throw "Could not create fixture worktree." }

    if ($Mode -eq "dirty") {
        "staged" | Set-Content (Join-Path $worktree "sample.txt")
        & git.exe -C $worktree add sample.txt
        Add-Content (Join-Path $worktree "sample.txt") "unstaged"
        "untracked" | Set-Content (Join-Path $worktree "untracked.txt")
    }
    if ($Mode -ne "clean") {
        "ignored data" | Set-Content (Join-Path $worktree "ignored.dat")
    }
    $oldStatus = @(& git.exe -C $worktree status --porcelain --untracked-files=all --ignored=matching)
    $stagedDiff = (& git.exe -C $worktree diff --cached --binary | Out-String)
    $hashes = @{}
    foreach ($name in @("sample.txt", "untracked.txt", "ignored.dat")) {
        $path = Join-Path $worktree $name
        if (Test-Path $path) { $hashes[$name] = (Get-FileHash $path -Algorithm SHA256).Hash }
    }
    "advanced" | Set-Content (Join-Path $repo "advanced.txt")
    & git.exe -C $repo add advanced.txt
    & git.exe -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m advance
    if ($LASTEXITCODE -ne 0) { throw "Could not advance fixture repository." }
    $newHead = (& git.exe -C $repo rev-parse HEAD).Trim()
    [pscustomobject]@{ BaseCommit = $oldHead; ApprovedTests = @{}; LastDeployedDigest = "preserve-digest" } |
        ConvertTo-Json | Set-Content (Join-Path $automation "state.json")
    return [pscustomobject]@{
        Repo = $repo; Automation = $automation; Worktree = $worktree
        OldHead = $oldHead; NewHead = $newHead; OldStatus = $oldStatus
        StagedDiff = $stagedDiff; Hashes = $hashes
    }
}

function Invoke-AuditWorktreeFixture {
    param($Fixture)
    $pwsh = Join-Path $PSHOME "pwsh.exe"
    $copilot = Join-Path $env:SystemRoot "System32\where.exe"
    $mutex = "Local\filemind-worktree-test-$([guid]::NewGuid().ToString('N'))"
    & $pwsh -NoProfile -File (Join-Path $Fixture.Repo "deploy\run-daily-audit.ps1") `
        -RepositoryPath $Fixture.Repo -AutomationRoot $Fixture.Automation `
        -PythonExecutable $auditPython -CopilotCommand $copilot -MutexName $mutex -AllowLogUpload *> $null
    $report = Get-ChildItem (Join-Path $Fixture.Automation "runs") -Filter "report.txt" -Recurse |
        Select-Object -First 1
    return Get-Content $report.FullName -Raw
}

Describe "Audit worktree renewal" {
    It "preserves staged, unstaged, untracked and ignored data before continuing on main" {
        $fixture = New-AuditWorktreeFixture -Root (Join-Path $TestDrive "dirty") -Mode dirty
        $report = Invoke-AuditWorktreeFixture $fixture
        $archives = @(Get-ChildItem $fixture.Automation -Directory -Filter "preserved-worktree-*")

        $report | Should Match "FIXTURE_DOWNLOAD_STOP"
        $archives.Count | Should Be 1
        $archive = $archives[0].FullName
        $report | Should Match ([regex]::Escape($archive))
        (& git.exe -C $archive rev-parse HEAD).Trim() | Should Be $fixture.OldHead
        $status = @(& git.exe -C $archive status --porcelain --untracked-files=all --ignored=matching)
        ($status -join "`n") | Should Be ($fixture.OldStatus -join "`n")
        (& git.exe -C $archive diff --cached --binary | Out-String) | Should Be $fixture.StagedDiff
        foreach ($name in $fixture.Hashes.Keys) {
            (Get-FileHash (Join-Path $archive $name) -Algorithm SHA256).Hash | Should Be $fixture.Hashes[$name]
        }
        $backups = @(Get-ChildItem $fixture.Automation -File -Filter "preserved-state-*.json")
        $backups.Count | Should Be 1
        (Get-Content $backups[0].FullName -Raw | ConvertFrom-Json).BaseCommit | Should Be $fixture.OldHead
        (& git.exe -C $fixture.Worktree rev-parse HEAD).Trim() | Should Be $fixture.NewHead
        $newState = Get-Content (Join-Path $fixture.Automation "state.json") -Raw | ConvertFrom-Json
        $newState.BaseCommit | Should Be $fixture.NewHead
        $newState.LastDeployedDigest | Should Be "preserve-digest"
        $newState.ApprovedTests."tests/test_fixture.py" |
            Should Be (Get-FileHash (Join-Path $fixture.Worktree "tests\test_fixture.py") -Algorithm SHA256).Hash
    }

    It "preserves ignored files even when git status would otherwise be clean" {
        $fixture = New-AuditWorktreeFixture -Root (Join-Path $TestDrive "ignored") -Mode ignored
        $report = Invoke-AuditWorktreeFixture $fixture
        $archives = @(Get-ChildItem $fixture.Automation -Directory -Filter "preserved-worktree-*")

        $report | Should Match "FIXTURE_DOWNLOAD_STOP"
        $archives.Count | Should Be 1
        (Get-FileHash (Join-Path $archives[0].FullName "ignored.dat") -Algorithm SHA256).Hash |
            Should Be $fixture.Hashes["ignored.dat"]
    }

    It "replaces an entirely clean old worktree without making an archive" {
        $fixture = New-AuditWorktreeFixture -Root (Join-Path $TestDrive "clean") -Mode clean
        $report = Invoke-AuditWorktreeFixture $fixture

        $report | Should Match "FIXTURE_DOWNLOAD_STOP"
        @(Get-ChildItem $fixture.Automation -Directory -Filter "preserved-worktree-*").Count | Should Be 0
        (& git.exe -C $fixture.Worktree rev-parse HEAD).Trim() | Should Be $fixture.NewHead
    }

    It "leaves the old worktree untouched if the main checkout is dirty" {
        $fixture = New-AuditWorktreeFixture -Root (Join-Path $TestDrive "dirty-main") -Mode clean
        "uncommitted" | Set-Content (Join-Path $fixture.Repo "local.txt")
        $report = Invoke-AuditWorktreeFixture $fixture

        $report | Should Match "main repository must be clean"
        (Test-Path $fixture.Worktree) | Should Be $true
        (& git.exe -C $fixture.Worktree rev-parse HEAD).Trim() | Should Be $fixture.OldHead
    }
}
