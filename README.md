# Iran Dev Tools Plus

Self-contained scripts for the everyday pain points of developing on Iranian networks: proxies, DNS, system mirrors, package manager registries, Docker installs, remote desktop access, and Gradle/Android/Flutter builds.

Unlike static mirror lists, these scripts detect your system, benchmark the options, and apply the fix themselves.

📖 **[راهنمای فارسی — README.fa.md](./README.fa.md)**

> A fork of [ShahinDadashpour/iran-dev-tools](https://github.com/ShahinDadashpour/iran-dev-tools), extended with three new tools — **DNS Doctor**, **Mirror Manager** and **Remote Desktop** — described under [What this fork adds](#what-this-fork-adds).

## Quick start

One menu to reach all ten tools — it fetches and runs each one with the right privileges (sudo only when actually needed):

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/run.sh | bash
```

**Windows (PowerShell) — covers Proxy Switch, Dev Mirrors, Android Fix, and Get, the tools with Windows versions:**
```powershell
irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/run.ps1 | iex
```
```cmd
:: From cmd.exe
powershell -Command "irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/run.ps1 | iex"
```

Or run any tool on its own with the commands below.

## What this fork adds

| Tool | What it does that the originals did not |
|---|---|
| **[DNS Doctor](./dns-doctor)** | Tests UDP/53 **and** TCP/53, timeouts, reliability %, HTTPS reachability of the answer, optional IPv6, JSON output, applies the best with the runner-up as failover — and detects transparent port-53 interception, which silently invalidates every other DNS benchmark. |
| **[Mirror Manager](./mirror-manager)** | System repositories for `apt`, `dnf`/`yum`, `pacman`, `apk` and `zypper` (the original only did APT), verified against the real metadata file for *your* release, ranked by response time, applied with automatic failover, plus Docker registry mirrors. |
| **[Remote Desktop](./remote-desktop)** | x11vnc / TigerVNC / GNOME Remote Desktop / KRFB / AnyDesk / RustDesk / DorsaDesk, chosen from the actual session type (X11 vs Wayland), with desktop-environment installation when the machine is headless. |

## Tools

Listed roughly by how often you'll reach for them — the everyday per-user tools first, one-time machine setup last.

### [Proxy Switch](./proxy-switcher)
One place to turn a local proxy (v2rayN, Nekoray, Clash, ...) on or off for every dev tool: shell environment, git, npm, pip, yarn, VS Code, Gradle, Maven, any installed JetBrains IDE/Android Studio, SSH (github.com/gitlab.com/etc, needs ncat or corkscrew), apt/dnf/yum (whichever is present), the Docker client/daemon, and on Windows also NuGet and the WinINET system proxy. Detects the proxy by scanning common ports and verifying each with a real request. No root/admin needed; sudo (or, on Windows, nothing) is only requested for the package-manager and Docker daemon steps.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/proxy-switcher/proxy-switch.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/proxy-switcher/proxy-switch.ps1 | iex
```

### [Dev Mirrors](./dev-mirrors)
Mirror configuration for npm, Composer, pip, Go, and NuGet. No root/admin needed — settings are per-user. Each tool's menu includes a reachability test for all its mirrors and a one-command restore to official.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dev-mirrors/iran-dev-mirrors.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dev-mirrors/iran-dev-mirrors.ps1 | iex
```

### [Android Fix](./android-fix)
Unbreaks Gradle/Android/Flutter builds — dl.google.com and maven.google.com reject Iranian IPs, so Gradle sync fails with 403. Installs a user-level Gradle init script that puts Iranian/Aliyun mirrors in front of every project on the machine (no project files touched), plus optional Gradle wrapper mirror, Gradle-only proxy, Maven central mirror, and Flutter pub mirror. No root/admin needed, everything reversible.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/android-fix/android-fix.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/android-fix/android-fix.ps1 | iex
```

### [Get](./get)
Downloads the latest version of common dev tools in one command — Node.js (true LTS), Go, Java/Maven/Gradle, IDEs (IntelliJ/PhpStorm/WebStorm/Android Studio/Zed/Cursor), browsers, database and API clients (DBeaver, MongoDB Compass, Postman, Bruno, Insomnia), proxy apps, CLI tools, and more, grouped by category. Resolves the newest release from each official source, resumable downloads, and verifies the official checksum where one is published (otherwise prints the SHA-256). Sources that reject Iranian IPs are marked, and downloads honor your proxy environment. Downloads only — installs nothing.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/get/get.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/get/get.ps1 | iex
```

### [Pkg Pack](./pkg-pack)
Bundles packages on a connected machine so you can install them on an offline/air-gapped one. Packs APT packages with their full recursive dependency tree (so the target needs nothing pre-downloaded) and Docker images (`docker save`/`load`) into one self-contained `.tar.gz` with a manifest of the source distro/release/arch; unpacking checks it against the target and warns on a mismatch. Packing is read-only; only the install step uses `sudo`. Linux only.
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/pkg-pack/pkg-pack.sh | bash
```

### [DNS Doctor](./dns-doctor) — new in this fork
Deep DNS diagnostics: UDP/53 and TCP/53 reachability, query latency, timeout count, reliability %, and whether the answer is actually reachable over HTTPS — because an anti-sanction DNS that resolves but does not unblock is useless. Ranks 28 providers, applies the winner with the runner-up as failover, emits JSON, and detects transparent port-53 interception and fake-ip answers, which make every other DNS benchmark meaningless. Testing needs no root.
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/dns-doctor/dns-doctor.sh | bash
```

### [Mirror Manager](./mirror-manager) — new in this fork
Iranian system repositories for `apt`, `dnf`/`yum`, `pacman`, `apk` and `zypper`, plus Docker/OCI registry mirrors. Health-checks each mirror by fetching the real repository metadata for your exact release, ranks by measured response time, applies the fastest, verifies with the package manager, and fails over automatically. ~90 verified endpoints; dead hosts from the widely-copied Iranian mirror lists were deliberately left out.
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/mirror-manager/mirror-manager.sh | sudo bash
```

### [Remote Desktop](./remote-desktop) — new in this fork
Remote access that starts by detecting what the machine is: desktop installed or not, X11 or Wayland, which display manager. With a desktop present it mirrors the live session without changing anything; headless, it offers a choice of desktop environments (XFCE through GNOME, with sizes) and installs one first. Handles x11vnc, TigerVNC, GNOME Remote Desktop (RDP, Wayland-capable), KRFB, AnyDesk, RustDesk and DorsaDesk.
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/remote-desktop/remote-desktop.sh | sudo bash
```

### [Network Helper](./network-helper)
Benchmarks and switches between DNS providers (anti-sanction, ISP, national, international), manages Iranian APT mirrors, tests real connectivity and separates filtered from refused.
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/network-helper/iran-network-helper.sh | sudo bash
```

### [Docker Installer](./docker-installer)
Installs Docker Engine + Compose + Buildx on Debian/Ubuntu/CentOS/Fedora. Choice of Iranian registry mirrors, optional log rotation and live-restore.
```bash
curl -fsSL https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/docker-installer/install-docker.sh | sudo bash
```

## Requirements

Docker Installer, Network Helper, Mirror Manager and Remote Desktop run with `sudo`. DNS Doctor and Mirror Manager can health-check without root and only escalate when applying. Pkg Pack is Linux-only (APT packing needs Debian/Ubuntu) and uses `sudo` only for the install step. Each script is self-contained — review it before running, as always with `curl | sudo bash`.

## Contributing

Found a dead mirror or a better DNS provider? Open an issue or PR. Mirror entries live in the arrays at the top of each script — one line each.

## Credits

Original work by [Shahin Dadashpour](https://github.com/ShahinDadashpour) in [iran-dev-tools](https://github.com/ShahinDadashpour/iran-dev-tools). This fork adds DNS Doctor, Mirror Manager and Remote Desktop.

## License

MIT
