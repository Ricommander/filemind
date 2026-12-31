[CmdletBinding()]
param(
    [string]$Server,
    [string]$RepositoryPath,
    [string]$TargetConfigPath = (Join-Path $PSScriptRoot "target.json")
)

$ErrorActionPreference = "Stop"
if (-not $PSBoundParameters.ContainsKey("Server")) {
    Import-Module (Join-Path $PSScriptRoot "filemind-target.psm1") -Force
    $Server = (Get-FilemindTarget -Path $TargetConfigPath).Server
}
if ($Server -notmatch '^[^\s-][^\s]*$') {
    throw "A valid SSH server is required."
}
$repoRoot = if ($RepositoryPath) {
    (Resolve-Path -LiteralPath $RepositoryPath).Path
} else {
    (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
}
$config = Join-Path $repoRoot "config.yaml"
Write-Host "Review the application configuration before installing on ${Server}:"
Get-Content -LiteralPath $config | Write-Host
if ((Read-Host "Type YES to confirm installation and service startup") -cne "YES") {
    throw "Installation cancelled: configuration confirmation was not given."
}

foreach ($command in @("ssh.exe", "scp.exe", "tar.exe")) {
    if (-not (Get-Command $command -ErrorAction SilentlyContinue)) {
        throw "Required command not found: $command"
    }
}
$files = @(
    "main.py", "requirements.txt", "config.yaml",
    "deploy/install.sh", "deploy/install-auto-deploy.sh",
    "deploy/filemind-deploy-wrapper.sh", "deploy/deploy_archive.py", "deploy/filemind.service"
)
$files += Get-ChildItem (Join-Path $repoRoot "filemind") -Filter "*.py" -File -Recurse |
    ForEach-Object { [System.IO.Path]::GetRelativePath($repoRoot, $_.FullName).Replace("\", "/") }
foreach ($file in $files) {
    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot $file) -PathType Leaf)) {
        throw "Installation file is missing: $file"
    }
}

$id = [guid]::NewGuid().ToString("N")
$archive = Join-Path $env:TEMP "filemind-install-$id.tar.gz"
$remote = "/tmp/filemind-install-$id"
$remoteCreated = $false
$sshOptions = @(
    "-o", "BatchMode=yes",
    "-o", "StrictHostKeyChecking=yes",
    "-o", "ConnectTimeout=15",
    "-o", "ServerAliveInterval=5",
    "-o", "ServerAliveCountMax=3"
)
try {
    Write-Host "Preparing the local installation archive..."
    & tar.exe -czf $archive -C $repoRoot @files
    if ($LASTEXITCODE -ne 0) { throw "Could not create installation archive." }

    Write-Host "Checking SSH connection and Ubuntu prerequisites..."
    $probe = 'timeout 20s bash -c ''test -r /etc/os-release && . /etc/os-release && test "$ID" = ubuntu && command -v sudo >/dev/null'''
    & ssh.exe @sshOptions -n -T $Server $probe
    if ($LASTEXITCODE -ne 0) {
        throw "SSH/Ubuntu preflight failed (exit code $LASTEXITCODE): check connectivity, trusted host key, Ubuntu, and sudo."
    }

    Write-Host "Review the existing server configuration, if present; it will be retained:"
    $inspectConfig = 'sudo -v && if sudo test -L /etc/filemind/config.yaml; then echo "Server configuration is a symlink; refusing installation." >&2; exit 1; elif sudo test -e /etc/filemind/config.yaml; then sudo test -f /etc/filemind/config.yaml && sudo cat /etc/filemind/config.yaml; else echo "No existing server configuration."; fi'
    & ssh.exe @sshOptions -tt $Server $inspectConfig
    if ($LASTEXITCODE -ne 0) { throw "Could not inspect the existing server configuration." }
    if ((Read-Host "Type YES to confirm the displayed server configuration and service startup") -cne "YES") {
        throw "Installation cancelled: server configuration confirmation was not given."
    }

    Write-Host "Creating private remote staging directory..."
    & ssh.exe @sshOptions -n -T $Server "umask 077; mkdir -m 700 -- '$remote'"
    if ($LASTEXITCODE -ne 0) { throw "Could not create the private remote staging directory." }
    $remoteCreated = $true
    Write-Host "Uploading installation archive..."
    & scp.exe @sshOptions $archive "${Server}:$remote/source.tar.gz"
    if ($LASTEXITCODE -ne 0) { throw "Could not upload the installation archive." }
    Write-Host "Installing on the server; sudo and package installation may take several minutes..."
    & ssh.exe @sshOptions -tt $Server "tar -xzf '$remote/source.tar.gz' -C '$remote' && sudo bash '$remote/deploy/install.sh'"
    if ($LASTEXITCODE -ne 0) { throw "Remote installation failed (exit code $LASTEXITCODE)." }
    Write-Output "Installation completed on $Server."
}
finally {
    if (Test-Path -LiteralPath $archive) {
        Remove-Item -LiteralPath $archive -Force
    }
    if ($remoteCreated) {
        Write-Host "Cleaning the remote staging directory..."
        & ssh.exe @sshOptions -n -T $Server "rm -rf -- '$remote'"
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Could not remove the remote staging directory $remote."
        }
    }
}
