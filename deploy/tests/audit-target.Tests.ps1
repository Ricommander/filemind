$runner = (Resolve-Path (Join-Path $PSScriptRoot "..\run-daily-audit.ps1")).Path
$module = (Resolve-Path (Join-Path $PSScriptRoot "..\filemind-audit-loop.psm1")).Path
$python = (Resolve-Path (Join-Path $PSScriptRoot "..\..\.venv\Scripts\python.exe")).Path

Describe "Audit target consistency" {
    It "uses the original target for the download even if configuration changes" {
        $repo = Join-Path $TestDrive "repo"
        $deploy = Join-Path $repo "deploy"
        $automation = Join-Path $TestDrive "automation"
        New-Item -ItemType Directory -Path $deploy -Force | Out-Null
        Copy-Item $runner (Join-Path $deploy "run-daily-audit.ps1")
        Copy-Item $module (Join-Path $deploy "filemind-audit-loop.psm1")
        @("/deploy/target.json", "/deploy/seen.txt") |
            Set-Content (Join-Path $repo ".gitignore")
        '{"Server":"server-a","RemoteLogDirectory":"/logs/a"}' |
            Set-Content (Join-Path $deploy "target.json")
        @'
function Get-FilemindTarget {
    $path = Join-Path $PSScriptRoot "target.json"
    $target = Get-Content $path -Raw | ConvertFrom-Json
    '{"Server":"server-b","RemoteLogDirectory":"/logs/b"}' | Set-Content $path
    return $target
}
Export-ModuleMember -Function Get-FilemindTarget
'@ | Set-Content (Join-Path $deploy "filemind-target.psm1")
        @'
param([string]$Server, [string]$RemoteLogDirectory, [string]$OutputDirectory)
$target = Get-Content (Join-Path $PSScriptRoot "target.json") -Raw | ConvertFrom-Json
if (-not $Server) { $Server = $target.Server }
if (-not $RemoteLogDirectory) { $RemoteLogDirectory = $target.RemoteLogDirectory }
"download=$Server;logs=$RemoteLogDirectory" | Set-Content (Join-Path $PSScriptRoot "seen.txt")
throw "Stop fixture before AI invocation."
'@ | Set-Content (Join-Path $deploy "download-logs.ps1")
        & git.exe -C $repo init --quiet
        & git.exe -C $repo add .
        & git.exe -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid `
            commit --quiet -m "Create fixture" -m "Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>"
        if ($LASTEXITCODE -ne 0) { throw "Could not create isolated Git fixture." }

        $pwsh = Join-Path $PSHOME "pwsh.exe"
        $copilot = Join-Path $env:SystemRoot "System32\where.exe"
        $mutex = "Local\filemind-target-test-$([guid]::NewGuid().ToString('N'))"
        & $pwsh -NoProfile -File (Join-Path $deploy "run-daily-audit.ps1") `
            -RepositoryPath $repo -AutomationRoot $automation -PythonExecutable $python `
            -CopilotCommand $copilot -MutexName $mutex -AllowLogUpload *> $null

        $seen = Get-Content (Join-Path $deploy "seen.txt") -Raw
        $seen | Should Match "download=server-a;logs=/logs/a"
    }
}
