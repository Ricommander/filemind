#!/usr/bin/env bash
# Installs filemind as a systemd service on a Linux server.
#
# Usage: sudo ./deploy/install.sh
#
# What it does:
#   1. Creates the system user "filemind".
#   2. Copies the project to /opt/filemind and creates a virtualenv there.
#   3. Installs the configuration to /etc/filemind/config.yaml (kept on re-runs).
#   4. Creates a protected release and enables the systemd unit.

set -euo pipefail

INSTALL_DIR="/opt/filemind"
CONFIG_DIR="/etc/filemind"
SERVICE_USER="filemind"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ $EUID -ne 0 ]]; then
    echo "Bitte mit sudo/als root ausführen." >&2
    exit 1
fi

if [[ -L "${INSTALL_DIR}" || -L "${CONFIG_DIR}" || -L "${INSTALL_DIR}/.venv" ]]; then
    echo "Installations-, Konfigurations- und virtuelle Environment-Pfade dürfen keine Symlinks sein." >&2
    exit 1
fi

if [[ -e "${INSTALL_DIR}/current" && ! -L "${INSTALL_DIR}/current" ]]; then
    if [[ ! -d "${INSTALL_DIR}/current" ]] ||
        [[ -n "$(find "${INSTALL_DIR}/current" -mindepth 1 -maxdepth 1 ! -name .venv -print -quit)" ]]; then
        echo "Das aktuelle Release enthält unbekannte Daten und muss geprüft werden." >&2
        exit 1
    fi
fi

if ! command -v rsync >/dev/null 2>&1; then
    command -v apt-get >/dev/null 2>&1 || { echo "rsync und apt-get fehlen." >&2; exit 1; }
    apt-get update
    apt-get install -y rsync
fi

echo "==> Erstelle Service-User '${SERVICE_USER}'"
if ! id -u "${SERVICE_USER}" &>/dev/null; then
    useradd --system --home-dir "${INSTALL_DIR}" --shell /usr/sbin/nologin "${SERVICE_USER}"
fi

if ! command -v exiftool >/dev/null 2>&1; then
    if ! command -v apt-get >/dev/null 2>&1; then
        echo "ExifTool fehlt; automatische Installation wird nur auf Debian/Ubuntu unterstützt." >&2
        exit 1
    fi
    echo "==> Installiere ExifTool für vollständige Bildmetadaten"
    apt-get update
    apt-get install -y libimage-exiftool-perl
fi

echo "==> Kopiere Projekt nach ${INSTALL_DIR}"
mkdir -p "${INSTALL_DIR}"
chown root:root "${INSTALL_DIR}"
chmod 0755 "${INSTALL_DIR}"
rsync -a --no-owner --no-group --no-perms \
    --exclude '.git' \
    --exclude '.venv' \
    --exclude '__pycache__' \
    --exclude '.filemind' \
    --exclude 'current' \
    --exclude 'releases' \
    --exclude '/config.yaml' \
    --exclude 'tests' \
    "${REPO_DIR}/" "${INSTALL_DIR}/"

echo "==> Erstelle virtuelles Environment und installiere Abhängigkeiten"
command -v runuser >/dev/null 2>&1 || { echo "runuser fehlt." >&2; exit 1; }
run_as_service() (
    cd "${INSTALL_DIR}"
    runuser -u "${SERVICE_USER}" -- env HOME="${INSTALL_DIR}" PIP_NO_CACHE_DIR=1 "$@"
)
if [[ ! -x "${INSTALL_DIR}/.venv/bin/python" ]]; then
    mkdir -p "${INSTALL_DIR}/.venv"
    chown "${SERVICE_USER}:${SERVICE_USER}" "${INSTALL_DIR}/.venv"
    if ! run_as_service python3 -m venv "${INSTALL_DIR}/.venv"; then
        command -v apt-get >/dev/null 2>&1 || { echo "Python venv und apt-get fehlen." >&2; exit 1; }
        apt-get update
        apt-get install -y python3-venv
        run_as_service python3 -m venv "${INSTALL_DIR}/.venv"
    fi
fi
run_as_service "${INSTALL_DIR}/.venv/bin/python" -m pip install --upgrade pip
run_as_service "${INSTALL_DIR}/.venv/bin/python" -m pip install -r "${INSTALL_DIR}/requirements.txt"

echo "==> Installiere Konfiguration nach ${CONFIG_DIR}"
mkdir -p "${CONFIG_DIR}"
if [[ ! -f "${CONFIG_DIR}/config.yaml" ]]; then
    cp "${REPO_DIR}/config.yaml" "${CONFIG_DIR}/config.yaml"
    echo "    Neue Konfiguration angelegt - bitte ${CONFIG_DIR}/config.yaml prüfen!"
else
    echo "    Bestehende Konfiguration unverändert gelassen."
fi

echo "==> Setze Berechtigungen"
mkdir -p "${INSTALL_DIR}/.filemind"
if [[ -L "${INSTALL_DIR}/.filemind" || -L "${CONFIG_DIR}/config.yaml" ]]; then
    echo "Laufzeitdaten und Konfiguration dürfen keine Symlinks sein." >&2
    exit 1
fi
chown "${SERVICE_USER}:${SERVICE_USER}" "${INSTALL_DIR}/.filemind"
chown "root:${SERVICE_USER}" "${CONFIG_DIR}/config.yaml"
chmod 0640 "${CONFIG_DIR}/config.yaml"

echo "==> Installiere systemd-Unit"
if [[ -L /etc/systemd/system/filemind.service ]]; then
    echo "Die systemd-Unit darf kein Symlink sein." >&2
    exit 1
fi
if [[ ! -f /etc/systemd/system/filemind.service ]]; then
    cp "${REPO_DIR}/deploy/filemind.service" /etc/systemd/system/filemind.service
fi
systemctl daemon-reload
echo "==> Richte geschütztes Release und Service ein"
bash "${REPO_DIR}/deploy/install-auto-deploy.sh" "${REPO_DIR}"
systemctl --no-pager status filemind

echo
echo "Fertig. Nützliche Befehle:"
echo "  journalctl -u filemind -f          # Logs verfolgen"
echo "  systemctl restart filemind         # Service neu starten"
echo "  ${CONFIG_DIR}/config.yaml          # Konfiguration anpassen"
