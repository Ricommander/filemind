function Assert-FilemindAuditTestConsistency {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$AgentOutput)

    if ($AgentOutput -match '(?im)^\s*REQUIREMENT_TEST_CONFLICT:') {
        throw "The audit reported a test contradicting a requirement; review audit-agent.log and correct the test against the requirement."
    }
}

function Invoke-FilemindValidatedRepair {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][scriptblock]$PrepareTests,
        [Parameter(Mandatory = $true)][scriptblock]$RunRedTests,
        [Parameter(Mandatory = $true)][scriptblock]$Repair,
        [Parameter(Mandatory = $true)][scriptblock]$RunQualityGates
    )

    $plan = & $PrepareTests
    if ($null -eq $plan -or $null -eq $plan.Tests) {
        throw "The audit returned no regression test plan."
    }
    $tests = @($plan.Tests)
    if ($tests.Count -eq 0) {
        return [pscustomobject]@{ Repaired = $false; Tests = @() }
    }
    $red = & $RunRedTests $tests
    if ($null -eq $red -or $null -eq $red.ExitCode -or
        [int]$red.ExitCode -ne 1 -or [string]$red.Output -notmatch '(?m)^FAILED\b') {
        throw "Regression tests must fail before implementation with a test failure, not a collection error."
    }
    $repairResult = & $Repair
    if ($null -eq $repairResult -or $null -eq $repairResult.ExitCode -or
        [int]$repairResult.ExitCode -ne 0) {
        throw "The repair agent failed."
    }
    $quality = & $RunQualityGates
    if ($null -eq $quality -or $null -eq $quality.ExitCode -or [int]$quality.ExitCode -ne 0) {
        throw "Required quality gates failed: $($quality.Output)"
    }
    return [pscustomobject]@{ Repaired = $true; Tests = $tests }
}

function Invoke-FilemindIsolatedPreCommit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$RepositoryPath,
        [Parameter(Mandatory = $true)][string]$ScratchPath,
        [Parameter(Mandatory = $true)][string]$PythonExecutable,
        [Parameter(Mandatory = $true)][string]$GitExecutable
    )

    $repository = (Resolve-Path -LiteralPath $RepositoryPath).Path
    $scratch = (Resolve-Path -LiteralPath $ScratchPath).Path
    $checkout = Join-Path $scratch "checkout"
    if (Test-Path -LiteralPath $checkout) {
        throw "The quality checkout already exists; refusing to replace it."
    }
    $cloneCreated = $false
    try {
        $cloneOutput = & $GitExecutable -c core.autocrlf=false clone --quiet --no-hardlinks --no-checkout -- $repository $checkout 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) {
            throw "Could not create the isolated quality checkout: $cloneOutput"
        }
        $cloneCreated = $true
        $checkoutOutput = & $GitExecutable -C $checkout -c core.autocrlf=false checkout --quiet --detach HEAD 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) {
            throw "Could not prepare the isolated quality checkout: $checkoutOutput"
        }
        $changed = @(& $GitExecutable -C $repository -c core.quotepath=false diff --name-only HEAD)
        if ($LASTEXITCODE -ne 0) { throw "Could not inspect tracked changes for pre-commit." }
        $untracked = @(& $GitExecutable -C $repository -c core.quotepath=false ls-files --others --exclude-standard)
        if ($LASTEXITCODE -ne 0) { throw "Could not inspect untracked files for pre-commit." }
        foreach ($file in @($changed + $untracked | Sort-Object -Unique)) {
            if ($file -notmatch '^[A-Za-z0-9_./-]+$' -or $file -match '(^|/)\.\.(/|$)') {
                throw "Unsupported path in audit changes: $file"
            }
            $source = Join-Path $repository $file
            if (-not (Test-Path -LiteralPath $source -PathType Leaf) -or
                ((Get-Item -LiteralPath $source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "Audit changes contain a missing file or symlink: $file"
            }
            $destination = Join-Path $checkout $file
            New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force | Out-Null
            Copy-Item -LiteralPath $source -Destination $destination -Force
        }
        $addOutput = & $GitExecutable -C $checkout add --all 2>&1 | Out-String
        if ($LASTEXITCODE -ne 0) {
            throw "Could not stage files in the isolated quality checkout: $addOutput"
        }
        Push-Location $checkout
        try {
            $output = & $PythonExecutable -m pre_commit run --all-files 2>&1 | Out-String
            $exitCode = $LASTEXITCODE
        }
        finally {
            Pop-Location
        }
        return [pscustomobject]@{ ExitCode = $exitCode; Output = $output }
    }
    finally {
        if ($cloneCreated -and (Test-Path -LiteralPath $checkout)) {
            $item = Get-Item -LiteralPath $checkout -Force
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                $item.FullName -ne $checkout) {
                throw "The quality checkout changed unexpectedly; refusing cleanup: $checkout"
            }
            $resolvedCheckout = (Resolve-Path -LiteralPath $checkout).Path
            Remove-Item -LiteralPath $resolvedCheckout -Recurse -Force
        }
    }
}

function Invoke-FilemindTestRepairLoop {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [scriptblock]$TestRunner,
        [Parameter(Mandatory = $true)]
        [scriptblock]$RepairRunner
    )

    $repairAttempts = 0
    while ($true) {
        $testResult = & $TestRunner
        if ($null -eq $testResult -or $null -eq $testResult.ExitCode) {
            throw "The test runner returned no exit code."
        }

        if ([int]$testResult.ExitCode -eq 0) {
            return [pscustomobject]@{
                RepairAttempts = $repairAttempts
                TestOutput     = [string]$testResult.Output
            }
        }

        $repairAttempts++
        $repairResult = & $RepairRunner ([string]$testResult.Output) $repairAttempts
        if ($null -eq $repairResult -or $null -eq $repairResult.ExitCode) {
            throw "The repair agent returned no exit code after failed tests."
        }
        if ([int]$repairResult.ExitCode -ne 0) {
            throw "The repair agent failed with exit code $($repairResult.ExitCode): $($repairResult.Output)"
        }
    }
}

function Get-FilemindCopilotArguments {
    [CmdletBinding()]
    param()

    return @(
        "--allow-all-tools",
        "--available-tools=view,glob,grep,edit,create,apply_patch,skill",
        "--deny-tool=shell",
        "--disable-builtin-mcps",
        "--no-ask-user",
        "--no-auto-update"
    )
}

function Get-FilemindRuntimePayloadDigest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$RepositoryPath
    )

    $repository = (Resolve-Path $RepositoryPath).Path
    $relativeFiles = @("main.py", "requirements.txt", "config.yaml")
    $relativeFiles += Get-ChildItem -Path (Join-Path $repository "filemind") -Filter "*.py" -File -Recurse |
        ForEach-Object { [System.IO.Path]::GetRelativePath($repository, $_.FullName).Replace("\", "/") }
    $entries = foreach ($relative in $relativeFiles | Sort-Object -Unique) {
        $filePath = Join-Path $repository ($relative.Replace("/", "\"))
        if (-not (Test-Path $filePath -PathType Leaf)) {
            throw "Runtime payload file is missing: $relative"
        }
        "$relative $((Get-FileHash $filePath -Algorithm SHA256).Hash)"
    }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($entries -join "`n")
    $hasher = [System.Security.Cryptography.SHA256]::Create()
    try {
        return [Convert]::ToHexString($hasher.ComputeHash($bytes)).ToLowerInvariant()
    }
    finally {
        $hasher.Dispose()
    }
}

function Invoke-FilemindPromptProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath,
        [Parameter(Mandatory = $true)]
        [string]$WorkingDirectory,
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,
        [Parameter(Mandatory = $true)]
        [string]$Prompt,
        [ValidateRange(1, 7200)]
        [int]$TimeoutSeconds = 1800
    )

    $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $ExecutablePath
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardInput = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $Arguments | ForEach-Object { $startInfo.ArgumentList.Add($_) }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    try {
        if (-not $process.Start()) {
            throw "Could not start process '$ExecutablePath'."
        }
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $process.StandardInput.WriteLine($Prompt)
        $process.StandardInput.Close()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            $process.Kill()
            $process.WaitForExit()
            throw "Process '$ExecutablePath' timed out after $TimeoutSeconds seconds."
        }
        $process.WaitForExit()
        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            Output = $stdout.GetAwaiter().GetResult() + $stderr.GetAwaiter().GetResult()
        }
    }
    finally {
        $process.Dispose()
    }
}

Export-ModuleMember -Function Assert-FilemindAuditTestConsistency, Invoke-FilemindValidatedRepair, Invoke-FilemindIsolatedPreCommit, Invoke-FilemindTestRepairLoop, Get-FilemindCopilotArguments, Get-FilemindRuntimePayloadDigest, Invoke-FilemindPromptProcess
