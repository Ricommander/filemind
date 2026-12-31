# filemind - Intelligent File Organization with AI

A modern daemon-based file organization system that automatically classifies, processes, and organizes files based on their content and type.

## Requirements

The authoritative product and operational requirements are maintained separately in [REQUIREMENTS.md](REQUIREMENTS.md). This README is the guide for installation, configuration, and use.

## Architecture

The required processing flow and integrations are defined in [REQUIREMENTS.md](REQUIREMENTS.md).

## Installation

### Prerequisites
- Python 3.9+
- pip or poetry
- [Ollama](https://ollama.com) with a vision model for AI naming (optional):
  ```bash
  ollama pull llava:7b
  ```

### Setup

1. **Clone the repository**
```bash
git clone https://github.com/Ricommander/filemind.git
cd filemind
```

2. **Install dependencies**
```bash
pip install -r requirements.txt
```

3. **Configure filemind**
```bash
cp config.yaml config.yaml.example
nano config.yaml  # Edit with your settings
```

4. **Create input directory**
```bash
mkdir input
```

### Install as a systemd Service (Linux Server)

filemind is designed to run as a daemon that starts with the server.
The repository ships a systemd unit and an installer:

```bash
sudo ./deploy/install.sh
```

The installer:
1. creates the system user `filemind`,
2. copies the project to `/opt/filemind` and creates a virtualenv there,
3. installs the configuration to `/etc/filemind/config.yaml` (existing config is kept),
4. creates a protected release, installs and enables the systemd unit
   `filemind` (autostart on boot).

Run it with `sudo` from the non-root SSH account that will deploy updates.
It preserves the existing configuration and shared state, retains unrelated
files in the installation directory, and reports an inactive service as an error.
Configured input and storage paths and their permissions are not yet provisioned
automatically. The installer has not been verified end to end on a real server.

Useful commands:

```bash
journalctl -u filemind -f          # follow logs
systemctl status filemind          # service status
```

The unit file lives in [deploy/filemind.service](deploy/filemind.service).
`ProtectSystem` and `ProtectHome` can restrict configured paths; the shipped
unit does not automatically grant access to arbitrary storage paths.

## Configuration

Edit the documented settings in [config.yaml](config.yaml) for the target
machine. Review input paths, `move` actions, storage destinations, and
`daemon.reprocess_processed` carefully before starting the daemon: these
settings can cause existing files to be processed or moved.

## Usage

### Run the Daemon

```bash
# Start filemind daemon in foreground
python main.py

# With debug logging
python main.py --log-level DEBUG

# With custom input directory
python main.py --input-dir /path/to/watch

# Rebuild the persistent duplicate index before starting
python main.py --reinit-hash-store

# Reprocess files already stored in the configured destinations once
python main.py --reprocess-processed
```

### Remote Update and Logs

Create the local target file once from the example, then set `Server` and
`RemoteLogDirectory` in `deploy/target.json` for the target server:

```powershell
Copy-Item .\deploy\target.example.json .\deploy\target.json -NoClobber
```

The local file is ignored by Git. The installer, updater, log downloader, and daily audit
use it by default. `Server` is an SSH host or configured SSH alias; the log
directory must be an absolute Linux path. The updater and downloader also accept
`-Server` and `-TargetConfigPath` overrides, and the downloader accepts
`-RemoteLogDirectory`.

The secured updater stages an isolated release and asks the root-owned server
wrapper to switch releases. It replaces `/etc/filemind/config.yaml` with the
bundled local `config.yaml`; the hash database, logs, storage, and previous
releases are preserved. After the one-time server setup below, a manual update is:

```powershell
.\deploy\update-server.ps1
```

Download active and rotated application logs (`filemind.log*`) and performance
logs (`performance.jsonl*`):

```powershell
.\deploy\download-logs.ps1
```

The downloader uses no sudo by default; `-UseSudo` enables it when needed.
Logs can include personal filenames and paths; do not share them without
considering their contents.

### Remote Installation from Windows

The new remote entry point uploads the runtime and invokes the Ubuntu installer
over SSH. It displays the local `config.yaml` and asks for `YES` before
contacting the server. It then displays any existing server configuration and
requires another confirmation before uploading or starting the service. Review
all file-processing paths and actions first.
SSH host keys must already be trusted, SSH key authentication must work, and
the non-root SSH account must be able to run `sudo`; its password is entered in
the PowerShell terminal when prompted, potentially more than once.
The installer reports each phase; SSH uses connection and liveness timeouts,
and the Ubuntu prerequisite check is bounded. Dependency installation may
still take several minutes. Noninteractive SSH steps do not read terminal
input; sudo prompts remain interactive.

```powershell
.\deploy\install-remote.ps1
```

This path is not yet a complete generic installation: configured data
directories and access rights still need verification and setup, and it has
not yet been verified end to end on a real Ubuntu server. On existing installations the
installer retains the server's existing application configuration.
Dependency installation runs as the `filemind` service user rather than root.
An existing virtual environment must be writable by that user.
If `current` is a directory containing only `.venv`, the installer preserves
it as `current.before-filemind-<release>` before creating the release link.
If starting the new service fails, it attempts to restore the original
directory. A `current` directory with other content is left untouched and
requires inspection. The bootstrap release uses the uploaded source rather
than carrying forward unrelated files from the older installation.

### Existing Server Migration

The root installer migrates the existing service to `/opt/filemind/current`,
preserves `/opt/filemind/.filemind` and `/etc/filemind/config.yaml`, installs
ExifTool if needed, creates a non-login build user, and adds a `sudoers` rule
that permits only the validated release wrapper. It briefly stops/restarts the
service but does not replace the active config or modify `.filemind` data. Run
these commands from the repository in PowerShell. This migration requires an
existing installation.

```powershell
$server = (Get-Content .\deploy\target.json -Raw | ConvertFrom-Json).Server
scp.exe -o BatchMode=yes .\deploy\install-auto-deploy.sh .\deploy\filemind-deploy-wrapper.sh .\deploy\deploy_archive.py .\deploy\filemind.service "${server}:/tmp/"
ssh.exe -tt $server "sudo bash /tmp/install-auto-deploy.sh"
```

The second command asks for the server sudo password in the terminal. It is used
only for this one-time installation and is neither saved nor given to Copilot.
Afterward, verify the wrapper without changing server state:

```powershell
ssh.exe -o BatchMode=yes $server "sudo -n /usr/local/sbin/filemind-deploy --check"
```

### Daily Audit Runner

`deploy/run-daily-audit.ps1` downloads recent logs and audits them in a
persistent isolated Git worktree. For a finding it asks the agent to add new
`tests/test_*.py` regression tests without changing existing tests or the
implementation, runs those tests expecting a failure, and only then requests a
repair. It subsequently attempts pre-commit hooks and the Python and
PowerShell test suites. Hooks run in a disposable local checkout so formatters
cannot modify the audit worktree. A failed stage stops the run. With no new tests it
reports that no repair or tests were performed. The agent's findings are in
`audit-agent.log` in the run directory.

Changes are not committed or pushed. Reports and the worktree live under
`%LOCALAPPDATA%\filemind\daily-audit`.

The audit worktree has a detached HEAD; it is separate from the main checkout
and does not have an audit branch. If the main commit advances and the old
worktree contains changes or ignored files, the runner preserves it as
`preserved-worktree-<run-id>` and copies its state to
`preserved-state-<run-id>.json` in that directory. It reports both paths and
starts a fresh worktree on the current commit. Review preserved changes
separately: they are not automatically merged or deployed. An entirely clean
old worktree is replaced. A dirty main checkout prevents creating a new one.

The audit snapshots the configured server and log directory at startup, so a
configuration change during the run cannot redirect its download. This flow
has not yet been validated end to end and only supports Python regression
tests and fixes. If the agent reports an existing test that conflicts with a
requirement, the run stops for correction; it does not yet correct such tests
automatically. Automatic deployment and its task registration remain disabled.

Install the standalone Copilot CLI and authenticate once. The runner recognizes
the per-user binary at `%LOCALAPPDATA%\Programs\CopilotCLI\copilot.exe`:

```powershell
& "$env:LOCALAPPDATA\Programs\CopilotCLI\copilot.exe" login
```

Set the additional Copilot usage budget to `$0`; if included credits run out,
the run stops without a paid fallback. The runner sends recent redacted log
excerpts and test failures to Copilot, so register it only if you accept that
upload. Redaction is best-effort. The agent has no shell or MCP tools; the
outer runner executes the tests and hooks. Automatic deployment is disabled.

Before the first run, commit the reviewed repository changes so the main checkout
is clean. Then perform a manual audit:

```powershell
pwsh -NoProfile -File .\deploy\run-daily-audit.ps1 -AllowLogUpload
```

The daily 02:00 audit can be registered without deployment:

```powershell
pwsh -NoProfile -File .\deploy\register-daily-audit.ps1
```

The task uses the currently signed-in Windows account with an interactive token;
the installer does not ask for or store a Windows password. Keep that account
signed in at the scheduled time (the screen may be locked). This allows the task
to use the account's Copilot CLI sign-in and SSH key. Run it once manually and
check `Get-ScheduledTaskInfo -TaskName 'filemind daily audit'` for a successful
`LastTaskResult` of `0`.

### File Classification

Required file categories and their handling are specified in [REQUIREMENTS.md](REQUIREMENTS.md). Extension lists are configurable in `config.yaml`.

### Output Structure

Files are organized in the following structure:

```
base_media_path/
├── 2026/
│   ├── Deutschland/
│   │   └── Hodenhagen/               # Photos with GPS: Country/City
│   │       └── 2026-06-10_nashorn_grasen_wiese.jpg
│   └── 2026-06-10_audio_xyz.aac      # Media without location: directly in year folder
├── 2026_1/                           # Overflow when a target folder exceeds
│   └── Deutschland/Hodenhagen/       # max_files_per_folder (direct files only)
└── ...

base_documents_path/                  # Documents are stored flat
├── scan001.pdf
└── ...
```

The `max_files_per_folder` limit (default 3000) counts only files lying directly
in the target folder - files in subfolders don't count. When a target folder is
full, storage overflows to the next year suffix folder (`2026` → `2026_1` → ...).

## Module Overview

### Core Modules

- **`classification.classifier`**: File type detection and classification
- **`routing.router`**: Main routing logic, orchestrates all processing (incl. directory structure)
- **`storage.hash_store`**: SHA-256 deduplication with SQLite persistence

### Integration Modules

- **`integrations.ocr`**: OCR interface
- **`integrations.ai_naming`**: Smart file naming
- **`integrations.metadata_extractor`**: Metadata extraction for various file types

## Logging

Application logs are written to `filemind.log` in the configured
`logging.log_dir`; rotated logs are retained according to the logging settings.

## Performance Diagnostics

When enabled (the default), filemind writes hardware details and structured stage measurements to `.filemind/logs/performance.jsonl` (or the configured `logging.log_dir`). The file rotates at `performance.max_log_mb`; up to `performance.backup_count` older files are kept. Records include run/file correlation IDs, a sanitized snapshot of effective configuration, wall and process CPU time, and process RSS changes. Paths, filenames, file contents, AI prompts, and secrets are excluded. Long reprocessing passes emit periodic path-free counters and a final summary. Share this JSONL file and its rotations to compare OCR, hashing, AI, metadata, storage, and daemon timings.

## Development

### Run Tests

```powershell
.\.venv\Scripts\python.exe -m pytest tests\ -q
$result = Invoke-Pester -Script .\deploy\tests -PassThru
if ($result.FailedCount -gt 0) { throw "PowerShell tests failed." }
```

### Check Code Style

```powershell
.\.venv\Scripts\pre-commit.exe run --all-files
```

The hooks include private-key detection and PowerShell syntax checking. The
whitespace and line-ending fixers exclude raw test fixtures so their contents
remain intact; security checks still include them. The Ubuntu installer
integration tests require WSL with Ubuntu on Windows.

## Troubleshooting

### "Duplicate not recognized"
- Check `.filemind/hash_store.db` exists
- Inspect the configured hash-store path and logs before changing the index.
- Reinitialization causes files to be processed again; preserve the existing
  database and logs unless their removal is explicitly intended.

### "Files not being processed"
- Check input directory path is correct
- Verify permissions: `chmod 755 input`
- Check logs in `.filemind/logs/filemind.log`
- Increase `poll_interval` in config if system is slow

### "Import errors on startup"
- Ensure you're running from the project directory
- Reinstall dependencies: `pip install --force-reinstall -r requirements.txt`
- Check Python version: `python --version` (must be 3.9+)

## Performance Considerations

- **Poll Interval**: Lower = faster detection, higher = less CPU
- **Max Files per Folder**: 3000 is safe for most systems; counts only direct files per folder, adjust based on your needs
- **Logging Level**: Set to WARNING in production to reduce I/O
- **Hash Store**: Uses SQLite with WAL mode for concurrent access

## Security

Security requirements for integrations and local data are maintained in [REQUIREMENTS.md](REQUIREMENTS.md).

## License

MIT License - See LICENSE file for details

## Contributing

Contributions welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Commit with clear messages
4. Submit a pull request

## Support

- 📖 [Documentation](https://github.com/Ricommander/filemind/wiki)
- 💬 [Discussions](https://github.com/Ricommander/filemind/discussions)
- 🐛 [Issue Tracker](https://github.com/Ricommander/filemind/issues)

---

Made with ❤️ for intelligent file organization
- Zielordner:
  - Bilder → Pictures
  - Videos → Videos
  - Sonstiges → Other
- Rollierende Log-Datei (7 Tage, konfigurierbar).
- Viele Tests, saubere Architektur, klare Module.
