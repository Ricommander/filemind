$wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue

function Invoke-BootstrapFixture {
    param([bool]$ExistingCurrent, [bool]$FailStart, [bool]$UnknownCurrentData = $false)

        $paths = @(
            (Resolve-Path (Join-Path $PSScriptRoot "..\install.sh")).Path,
            (Resolve-Path (Join-Path $PSScriptRoot "..\install-auto-deploy.sh")).Path,
            (Resolve-Path (Join-Path $PSScriptRoot "..\filemind.service")).Path
        ) | ForEach-Object { (& $wsl.Source --exec wslpath -a $_).Trim() }
        $fixture = @'
set -eu
root="$(mktemp -d -t filemind-bootstrap-test.XXXXXXXX)"
trap 'rm -rf -- "$root"' EXIT
mkdir -p "$root/bin" "$root/repo/deploy" "$root/repo/filemind" \
    "$root/opt/filemind/user-data" "$root/etc/filemind" "$root/etc/systemd/system" \
    "$root/etc/sudoers.d" "$root/usr/local/sbin" "$root/usr/local/libexec" \
    "$root/var/backups/filemind-deploy/config"
chmod 0700 "$root/repo"
if [ "$4" = yes ]; then
    mkdir -p "$root/opt/filemind/current/.venv"
    mkdir -p "$root/opt/filemind/filemind"
    printf 'legacy file\n' > "$root/opt/filemind/filemind/stale.py"
    printf 'preserve environment\n' > "$root/opt/filemind/current/.venv/marker"
    if [ "$6" = yes ]; then
        printf 'runtime data\n' > "$root/opt/filemind/current/unknown-data"
    fi
fi
printf 'important\n' > "$root/opt/filemind/user-data/keep.txt"
touch "$root/repo/main.py" "$root/repo/requirements.txt" "$root/repo/config.yaml" \
    "$root/repo/filemind/__init__.py" "$root/repo/deploy/filemind-deploy-wrapper.sh" \
    "$root/repo/deploy/deploy_archive.py"
sed -e "s@/opt/filemind@$root/opt/filemind@g" \
    -e "s@/media/@$root/media/@g" "$3" > "$root/repo/deploy/filemind.service"
for command in id getent exiftool visudo; do
    printf '#!/bin/sh\nexit 0\n' > "$root/bin/$command"
    chmod +x "$root/bin/$command"
done
printf '#!/bin/sh\necho "Unexpected package installation" >&2\nexit 1\n' > "$root/bin/apt-get"
chmod +x "$root/bin/apt-get"
cat > "$root/bin/chown" <<'SCRIPT'
#!/bin/bash
if [[ "${*: -1}" == "$FIXTURE_ROOT/opt/filemind" ]]; then
    touch "$FIXTURE_ROOT/install-root-changed"
fi
exit 0
SCRIPT
chmod +x "$root/bin/chown"
cat > "$root/bin/rsync" <<'SCRIPT'
#!/bin/bash
[[ -f "$FIXTURE_ROOT/install-root-changed" ]] || {
    echo "Install root was not secured before rsync" >&2
    exit 91
}
exec /usr/bin/rsync "$@"
SCRIPT
chmod +x "$root/bin/rsync"
cat > "$root/bin/install" <<'SCRIPT'
#!/bin/bash
args=()
while (($#)); do
    case "$1" in -o|-g) shift 2;; *) args+=("$1"); shift;; esac
done
exec /usr/bin/install "${args[@]}"
SCRIPT
cat > "$root/bin/python3" <<'SCRIPT'
#!/bin/bash
if [[ "$1" == -m && "$2" == venv ]]; then
    mkdir -p "$3/bin"
    printf '#!/bin/sh\nexit 0\n' > "$3/bin/python"
    printf '#!/bin/sh\ntouch "$FIXTURE_ROOT/privileged-pip"\nexit 0\n' > "$3/bin/pip"
    chmod +x "$3/bin/python" "$3/bin/pip"
    exit 0
fi
exit 1
SCRIPT
cat > "$root/bin/runuser" <<'SCRIPT'
#!/bin/bash
[[ "$1" == -u && "$2" == filemind && "$3" == -- ]] || exit 1
[[ "$(stat -c '%a' "$FIXTURE_ROOT/opt/filemind")" == 755 ]] || {
    echo "Install root permissions were replaced by source permissions" >&2
    exit 1
}
[[ "$PWD" == "$FIXTURE_ROOT/opt/filemind" ]] || {
    echo "Service-user command inherited an inaccessible working directory" >&2
    exit 1
}
shift 3
if [[ "$*" == *" -m pip "* ]]; then
    touch "$FIXTURE_ROOT/unprivileged-pip"
fi
exec "$@"
SCRIPT
cat > "$root/bin/systemctl" <<'SCRIPT'
#!/bin/bash
case "$*" in
    *start*|*restart*)
        if [[ "$FIXTURE_FAIL_START" == yes ]]; then
            touch "$FIXTURE_ROOT/start-attempted"
            exit 7
        fi
        [[ -L "$FIXTURE_ROOT/opt/filemind/current" ]] || exit 3
        paths="$(sed -n 's/^ReadWritePaths=//p' "$FIXTURE_ROOT/etc/systemd/system/filemind.service")"
        for path in $paths; do
            [[ -d "$path" ]] || { echo "Missing systemd writable path: $path" >&2; exit 4; }
        done;;
esac
exit 0
SCRIPT
chmod +x "$root/bin/install" "$root/bin/python3" "$root/bin/runuser" "$root/bin/systemctl"
for source in "$1" "$2"; do
    dest="$root/repo/deploy/$(basename "$source")"
    sed -e "s@/opt/filemind@$root/opt/filemind@g" \
        -e "s@/etc/filemind@$root/etc/filemind@g" \
        -e "s@/etc/systemd/system@$root/etc/systemd/system@g" \
        -e "s@/etc/sudoers.d@$root/etc/sudoers.d@g" \
        -e "s@/usr/local/sbin@$root/usr/local/sbin@g" \
        -e "s@/usr/local/libexec@$root/usr/local/libexec@g" \
        -e "s@/var/backups/filemind-deploy@$root/var/backups/filemind-deploy@g" \
        -e 's/\[\[ $EUID -ne 0 \]\]/[[ 0 -ne 0 ]]/' \
        -e 's/\[\[ $EUID -eq 0 \]\]/[[ 0 -eq 0 ]]/' "$source" > "$dest"
done
status=0
PATH="$root/bin:$PATH" FIXTURE_ROOT="$root" FIXTURE_FAIL_START="$5" SUDO_USER=tester \
    bash "$root/repo/deploy/install.sh" || status=$?
if [ "$5" = yes ] || [ "$6" = yes ]; then
    test "$status" -ne 0
    test -d "$root/opt/filemind/current/.venv"
    test ! -L "$root/opt/filemind/current"
    test "$(cat "$root/opt/filemind/current/.venv/marker")" = 'preserve environment'
    if [ "$5" = yes ]; then test -f "$root/start-attempted"; fi
    if [ "$6" = yes ]; then
        test -f "$root/opt/filemind/current/unknown-data"
        test ! -f "$root/install-root-changed"
    fi
    echo ORIGINAL_RESTORED
else
    test "$status" -eq 0
    test ! -f "$root/privileged-pip"
    test -f "$root/unprivileged-pip"
    test -L "$root/opt/filemind/current"
    test -f "$root/opt/filemind/user-data/keep.txt"
    test -f "$root/usr/local/sbin/filemind-deploy"
    if [ "$4" = yes ]; then
        test -f "$root/opt/filemind/filemind/stale.py"
        test ! -e "$root/opt/filemind/current/filemind/stale.py"
        matches=("$root"/opt/filemind/current.before-filemind-*/.venv/marker)
        test "${#matches[@]}" -eq 1
        test "$(cat "${matches[0]}")" = 'preserve environment'
        echo OLD_CURRENT_PRESERVED
    fi
    echo BOOTSTRAP_OK
fi
'@
        $encoded = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($fixture -replace "`r`n", "`n")))
        $existing = if ($ExistingCurrent) { "yes" } else { "no" }
        $failure = if ($FailStart) { "yes" } else { "no" }
        $unknown = if ($UnknownCurrentData) { "yes" } else { "no" }
        $output = & $wsl.Source --exec bash -c "printf '%s' '$encoded' | base64 -d | bash -s -- `"`$1`" `"`$2`" `"`$3`" `"`$4`" `"`$5`" `"`$6`"" fixture $paths[0] $paths[1] $paths[2] $existing $failure $unknown 2>&1
        if ($LASTEXITCODE -ne 0) { throw ($output -join "`n") }
        return ($output -join "`n")
}

Describe "Fresh Ubuntu bootstrap" {
    It "creates a current release and starts the service without deleting unrelated data" -Skip:(!$wsl) {
        Invoke-BootstrapFixture -ExistingCurrent $false -FailStart $false | Should Match "BOOTSTRAP_OK"
    }

    It "preserves an existing current virtual environment and starts the repaired release" -Skip:(!$wsl) {
        Invoke-BootstrapFixture -ExistingCurrent $true -FailStart $false | Should Match "OLD_CURRENT_PRESERVED"
    }

    It "restores the original current directory if the new service cannot start" -Skip:(!$wsl) {
        Invoke-BootstrapFixture -ExistingCurrent $true -FailStart $true | Should Match "ORIGINAL_RESTORED"
    }

    It "leaves an existing current directory with unknown data untouched" -Skip:(!$wsl) {
        Invoke-BootstrapFixture -ExistingCurrent $true -FailStart $false -UnknownCurrentData $true | Should Match "ORIGINAL_RESTORED"
    }
}
