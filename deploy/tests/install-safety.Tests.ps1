$installerPath = (Resolve-Path (Join-Path $PSScriptRoot "..\install.sh")).Path
$wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue

function Invoke-InstallerSafetyFixture {
    param([string]$InstallerPath, [bool]$Unhealthy, [bool]$SymlinkVenv = $false)

    $linuxPath = (& $wsl.Source --exec wslpath -a $InstallerPath).Trim()
    if ($LASTEXITCODE -ne 0) { throw "Cannot resolve installer path in WSL." }
    $fixture = @'
set -eu
root="$(mktemp -d -t filemind-install-test.XXXXXXXX)"
trap 'rm -rf -- "$root"' EXIT
mkdir -p "$root/bin" "$root/repo/deploy" "$root/opt/filemind/.venv/bin" \
    "$root/opt/filemind/.filemind" "$root/opt/filemind/user-data" \
    "$root/etc/filemind" "$root/etc/systemd/system"
printf 'important\n' > "$root/opt/filemind/user-data/keep.txt"
printf 'original config\n' > "$root/etc/filemind/config.yaml"
printf 'legacy config\n' > "$root/opt/filemind/config.yaml"
printf 'local config\n' > "$root/repo/config.yaml"
printf 'custom unit\n' > "$root/etc/systemd/system/filemind.service"
printf 'unit\n' > "$root/repo/deploy/filemind.service"
printf 'requirements\n' > "$root/repo/requirements.txt"
printf '#!/bin/sh\nsystemctl restart filemind\n' > "$root/repo/deploy/install-auto-deploy.sh"
printf '#!/bin/sh\nexit 0\n' > "$root/opt/filemind/.venv/bin/pip"
cp "$root/opt/filemind/.venv/bin/pip" "$root/opt/filemind/.venv/bin/python"
chmod +x "$root/opt/filemind/.venv/bin/pip" "$root/opt/filemind/.venv/bin/python"
if [ "$3" = yes ]; then
    mv "$root/opt/filemind/.venv" "$root/external-venv"
    printf 'external data\n' > "$root/external-venv/marker"
    ln -s "$root/external-venv" "$root/opt/filemind/.venv"
fi
for command in id exiftool chown; do
    printf '#!/bin/sh\nexit 0\n' > "$root/bin/$command"
    chmod +x "$root/bin/$command"
done
cat > "$root/bin/runuser" <<'SCRIPT'
#!/bin/bash
[[ "$1" == -u && "$2" == filemind && "$3" == -- ]] || exit 1
shift 3
exec "$@"
SCRIPT
chmod +x "$root/bin/runuser"
printf '#!/bin/sh\ncase "$*" in *status*) exit %s;; esac\nexit 0\n' "$2" > "$root/bin/systemctl"
chmod +x "$root/bin/systemctl"
sed -e "s@/opt/filemind@$root/opt/filemind@g" \
    -e "s@/etc/filemind@$root/etc/filemind@g" \
    -e "s@/etc/systemd/system@$root/etc/systemd/system@g" \
    -e 's/\[\[ $EUID -ne 0 \]\]/[[ 0 -ne 0 ]]/' "$1" > "$root/repo/deploy/install.sh"
status=0
PATH="$root/bin:$PATH" bash "$root/repo/deploy/install.sh" || status=$?
if [ -f "$root/opt/filemind/user-data/keep.txt" ]; then echo "USER_DATA_PRESERVED"; fi
if [ "$(cat "$root/etc/filemind/config.yaml")" = 'original config' ]; then echo "CONFIG_PRESERVED"; fi
if [ "$(cat "$root/opt/filemind/config.yaml")" = 'legacy config' ]; then echo "LEGACY_CONFIG_PRESERVED"; fi
if [ "$(cat "$root/etc/systemd/system/filemind.service")" = 'custom unit' ]; then echo "UNIT_PRESERVED"; fi
if [ "$3" = yes ] && [ "$(cat "$root/external-venv/marker")" = 'external data' ]; then echo "EXTERNAL_DATA_PRESERVED"; fi
printf 'INSTALL_STATUS=%s\n' "$status"
'@
    $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($fixture -replace "`r`n", "`n")))
    $status = if ($Unhealthy) { "3" } else { "0" }
    $symlink = if ($SymlinkVenv) { "yes" } else { "no" }
    $output = & $wsl.Source --exec bash -c "printf '%s' '$encoded' | base64 -d | bash -s -- `"`$1`" `"`$2`" `"`$3`"" fixture $linuxPath $status $symlink 2>&1
    if ($LASTEXITCODE -ne 0) { throw ($output -join "`n") }
    return ($output -join "`n")
}

Describe "Initial installer safety" {
    It "preserves files outside the managed application and existing configuration" -Skip:(!$wsl) {
        $output = Invoke-InstallerSafetyFixture -InstallerPath $installerPath -Unhealthy $false
        $output | Should Match "USER_DATA_PRESERVED"
        $output | Should Match "CONFIG_PRESERVED"
        $output | Should Match "LEGACY_CONFIG_PRESERVED"
        $output | Should Match "UNIT_PRESERVED"
        $output | Should Match "INSTALL_STATUS=0"
    }

    It "reports an unhealthy service as an installation failure" -Skip:(!$wsl) {
        $output = Invoke-InstallerSafetyFixture -InstallerPath $installerPath -Unhealthy $true
        $output | Should Match "INSTALL_STATUS=3"
    }

    It "rejects a virtual environment symlink without changing its target" -Skip:(!$wsl) {
        $output = Invoke-InstallerSafetyFixture -InstallerPath $installerPath -Unhealthy $false -SymlinkVenv $true
        $output | Should Match "EXTERNAL_DATA_PRESERVED"
        $output | Should Match "INSTALL_STATUS=1"
    }

}
