# Docker Installer

Installs Docker Engine, Compose, and Buildx on Debian/Ubuntu/CentOS/Fedora (and common derivatives), with Iranian registry mirrors and production-ready daemon settings — no manual repo setup needed.

## Usage

Run directly:
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/docker-installer/install-docker.sh | sudo bash
```

Or download and review first:
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/docker-installer/install-docker.sh -o install-docker.sh
sudo bash install-docker.sh
```

## Features

- Detects your distro (Debian, Ubuntu, CentOS, Fedora, and common derivatives like Linux Mint, Pop!_OS, Kali) and installs accordingly
- Two install methods on Debian/Ubuntu: official APT repo, or direct `.deb` download via `wget` for restricted networks
- Adds your user to the `docker` group automatically
- Optional Iranian registry mirror: ArvanCloud, Liara, docker.ir, Runflare, Parspack, or HamDocker
- Optional production settings: MTU, log rotation (10MB × 3 files), and `live-restore` (DNS is left to the Network Helper)
- If Docker is already installed, skips the install and lets you just (re)configure the registry mirror — showing the current one first
- Verifies the daemon is actually running before declaring success

## Requirements

- Root or `sudo`
- Debian/Ubuntu/CentOS/Fedora or a close derivative

## What it asks you

1. (Debian/Ubuntu only) Install method: official repo or direct download
2. Username to add to the `docker` group (auto-detected from `sudo` if possible)
3. Whether to configure a registry mirror, and which one (current mirror shown first)
4. Whether to apply all production daemon settings (default: registry mirror only)
