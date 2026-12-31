$config = (Resolve-Path (Join-Path $PSScriptRoot "..\..\.pre-commit-config.yaml")).Path
$preCommit = (Resolve-Path (Join-Path $PSScriptRoot "..\..\.venv\Scripts\pre-commit.exe")).Path

Describe "Secret detection hook" {
    It "accepts ordinary files and rejects private-key markers" {
        $repo = Join-Path $TestDrive "security-repo"
        New-Item -ItemType Directory -Path $repo -Force | Out-Null
        Copy-Item $config (Join-Path $repo ".pre-commit-config.yaml")
        & git.exe -C $repo init --quiet
        $sample = Join-Path $repo "sample.txt"
        Set-Content $sample "ordinary test text"
        Push-Location $repo
        try {
            $ordinary = & $preCommit run detect-private-key --files sample.txt 2>&1 | Out-String
            $ordinaryExit = $LASTEXITCODE
            Set-Content $sample ("-----BEGIN " + "PRIVATE KEY-----")
            $secret = & $preCommit run detect-private-key --files sample.txt 2>&1 | Out-String
            $secretExit = $LASTEXITCODE
        }

        finally {
            Pop-Location
        }
        if ($ordinaryExit -ne 0) { throw $ordinary }
        $secretExit | Should Not Be 0
        $secret | Should Match "Private key"
    }
}

Describe "Fixture-safe formatting hooks" {
    It "preserves raw fixture bytes while still formatting ordinary files" {
        $repo = Join-Path $TestDrive "fixture-format-repo"
        $fixtureDir = Join-Path $repo "tests\input\generated"
        New-Item -ItemType Directory -Path $fixtureDir -Force | Out-Null
        Copy-Item $config (Join-Path $repo ".pre-commit-config.yaml")
        & git.exe -C $repo init --quiet
        $fixture = Join-Path $fixtureDir "sample.txt"
        $normal = Join-Path $repo "ordinary.txt"
        $bytes = [Text.Encoding]::UTF8.GetBytes("example  ")
        [IO.File]::WriteAllBytes($fixture, $bytes)
        [IO.File]::WriteAllBytes($normal, $bytes)
        Push-Location $repo
        try {
            foreach ($hook in @("trailing-whitespace", "end-of-file-fixer", "mixed-line-ending")) {
                & $preCommit run $hook --files tests/input/generated/sample.txt ordinary.txt *> $null
            }
        }
        finally {
            Pop-Location
        }
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($fixture)) | Should Be ([Convert]::ToBase64String($bytes))
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($normal)) | Should Not Be ([Convert]::ToBase64String($bytes))
    }
}
