$installerPath = (Resolve-Path (Join-Path $PSScriptRoot "..\install-auto-deploy.sh")).Path
$wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue

function Invoke-InstallerReconcileFixture {
    param([string]$InstallerPath, [bool]$LegacyFiles, [bool]$BrokenService = $false)

    $linuxPath = (& $wsl.Source --exec wslpath -a $InstallerPath).Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "Cannot resolve installer path in WSL."
    }
    $fixture = @'
set -eu
root="$(mktemp -d -t filemind-reconcile.XXXXXXXX)"
trap 'rm -rf -- "$root"' EXIT
mkdir -p "$root/bin" "$root/deploy" "$root/opt/filemind/releases/r1/filemind" \
    "$root/opt/filemind/.filemind" "$root/opt/filemind/.venv/bin" \
    "$root/etc/filemind" "$root/etc/systemd/system" "$root/etc/sudoers.d" \
    "$root/usr/local/sbin" "$root/usr/local/libexec" "$root/var/backups/filemind-deploy/config"
ln -s releases/r1 "$root/opt/filemind/current"
printf 'WorkingDirectory=%s/opt/filemind/current\n' "$root" > "$root/etc/systemd/system/filemind.service"
printf 'WorkingDirectory=%s/opt/filemind/current\n' "$root" > "$root/deploy/filemind.service"
touch "$root/etc/filemind/config.yaml" "$root/deploy/filemind-deploy-wrapper.sh" \
    "$root/deploy/deploy_archive.py"
if [ "$3" = yes ]; then rm "$root/etc/systemd/system/filemind.service"; fi
printf '#!/bin/sh\nexit 0\n' > "$root/opt/filemind/.venv/bin/python"
chmod +x "$root/opt/filemind/.venv/bin/python"
if [ "$2" = yes ]; then
    mkdir -p "$root/opt/filemind/filemind"
    touch "$root/opt/filemind/main.py" "$root/opt/filemind/requirements.txt"
fi
for command in id getent exiftool visudo; do
    printf '#!/bin/sh\nexit 0\n' > "$root/bin/$command"
    chmod +x "$root/bin/$command"
done
cat > "$root/bin/install" <<'SCRIPT'
#!/bin/bash
args=("$@")
last="${args[${#args[@]}-1]}"
if [[ "$last" == "$FIXTURE_ROOT/etc/systemd/system/filemind.service" ]]; then
    cp "${args[${#args[@]}-2]}" "$last"
fi
exit 0
SCRIPT
cat > "$root/bin/systemctl" <<'SCRIPT'
#!/bin/bash
case "$1" in
    is-active|is-enabled) exit 1;;
    start) touch "$FIXTURE_ROOT/service-started";;
esac
exit 0
SCRIPT
chmod +x "$root/bin/install" "$root/bin/systemctl"
printf '#!/bin/sh\nexit 0\n' > "$root/usr/local/sbin/filemind-deploy"
chmod +x "$root/usr/local/sbin/filemind-deploy"
sed -e "s@/opt/filemind@$root/opt/filemind@g" \
    -e "s@/etc/filemind@$root/etc/filemind@g" \
    -e "s@/etc/systemd/system@$root/etc/systemd/system@g" \
    -e "s@/etc/sudoers.d@$root/etc/sudoers.d@g" \
    -e "s@/usr/local/sbin@$root/usr/local/sbin@g" \
    -e "s@/usr/local/libexec@$root/usr/local/libexec@g" \
    -e "s@/var/backups/filemind-deploy@$root/var/backups/filemind-deploy@g" \
    -e 's/\[\[ $EUID -eq 0 \]\]/[[ 0 -eq 0 ]]/' "$1" > "$root/deploy/install-auto-deploy.sh"
PATH="$root/bin:$PATH" FIXTURE_ROOT="$root" SUDO_USER=tester bash "$root/deploy/install-auto-deploy.sh"
if [ "$3" = yes ]; then
    test -f "$root/etc/systemd/system/filemind.service"
    test -f "$root/service-started"
    echo SERVICE_REPAIRED
fi
'@
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($fixture -replace "`r`n", "`n")))
    $legacy = if ($LegacyFiles) { "yes" } else { "no" }
    $broken = if ($BrokenService) { "yes" } else { "no" }
    $output = & $wsl.Source --exec bash -c "printf '%s' '$encoded' | base64 -d | bash -s -- `"`$1`" `"`$2`" `"`$3`"" fixture $linuxPath $legacy $broken 2>&1
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($output -join "`n") }
}

Describe "Existing release reconciliation" {
    It "updates helpers without requiring legacy runtime files" -Skip:(!$wsl) {
        $result = Invoke-InstallerReconcileFixture -InstallerPath $installerPath -LegacyFiles $false
        if ($result.ExitCode -ne 0) { throw $result.Output }
        $result.ExitCode | Should Be 0
        $result.Output | Should Match "Updated protected deploy helpers"
    }

    It "updates helpers when legacy runtime files still exist" -Skip:(!$wsl) {
        $result = Invoke-InstallerReconcileFixture -InstallerPath $installerPath -LegacyFiles $true
        if ($result.ExitCode -ne 0) { throw $result.Output }
        $result.ExitCode | Should Be 0
        $result.Output | Should Match "Updated protected deploy helpers"
    }

    It "restores a missing service unit and starts the inactive service" -Skip:(!$wsl) {
        $result = Invoke-InstallerReconcileFixture -InstallerPath $installerPath -LegacyFiles $false -BrokenService $true
        if ($result.ExitCode -ne 0) { throw $result.Output }
        $result.Output | Should Match "SERVICE_REPAIRED"
    }
}
