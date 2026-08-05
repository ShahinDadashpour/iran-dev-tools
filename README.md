# Iran Dev Tools

Self-contained scripts for the everyday pain points of developing on Iranian networks: proxies, DNS, APT mirrors, package manager registries, Docker installs, and Gradle/Android/Flutter builds.

Unlike static mirror lists, these scripts detect your system, benchmark the options, and apply the fix themselves.

## Quick start

One menu to reach all seven tools — it fetches and runs each one with the right privileges (sudo only when actually needed; everything except Network Helper and Docker Installer runs as your regular user):

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/run.sh | bash
```

**Windows (PowerShell) — covers Proxy Switch, Dev Mirrors, Android Fix, and Get, the tools with Windows versions:**
```powershell
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/run.ps1 | iex
```
```cmd
:: From cmd.exe
powershell -Command "irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/run.ps1 | iex"
```

Or run any tool on its own with the commands below.

## Tools

Listed roughly by how often you'll reach for them — the everyday per-user tools first, one-time machine setup last.

### [Proxy Switch](./proxy-switcher)
One place to turn a local proxy (v2rayN, Nekoray, Clash, ...) on or off for every dev tool: shell environment, git, npm, pip, yarn, VS Code, Gradle, Maven, any installed JetBrains IDE/Android Studio, SSH (github.com/gitlab.com/etc, needs ncat or corkscrew), apt/dnf/yum (whichever is present), the Docker client/daemon, and on Windows also NuGet and the WinINET system proxy. Detects the proxy by scanning common ports and verifying each with a real request. No root/admin needed; sudo (or, on Windows, nothing) is only requested for the package-manager and Docker daemon steps.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/proxy-switcher/proxy-switch.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/proxy-switcher/proxy-switch.ps1 | iex
```
```cmd
:: From cmd.exe
powershell -Command "irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/proxy-switcher/proxy-switch.ps1 | iex"
```

### [Dev Mirrors](./dev-mirrors)
Mirror configuration for npm, Composer, pip, Go, and NuGet. No root/admin needed — settings are per-user. Each tool's menu includes a reachability test for all its mirrors and a one-command restore to official.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/dev-mirrors/iran-dev-mirrors.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/dev-mirrors/iran-dev-mirrors.ps1 | iex
```
```cmd
:: From cmd.exe
powershell -Command "irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/dev-mirrors/iran-dev-mirrors.ps1 | iex"
```

### [Android Fix](./android-fix)
Unbreaks Gradle/Android/Flutter builds — dl.google.com and maven.google.com reject Iranian IPs, so Gradle sync fails with 403. Installs a user-level Gradle init script that puts Iranian/Aliyun mirrors in front of every project on the machine (no project files touched), plus optional Gradle wrapper mirror, Gradle-only proxy, Maven central mirror, and Flutter pub mirror. No root/admin needed, everything reversible.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/android-fix/android-fix.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/android-fix/android-fix.ps1 | iex
```
```cmd
:: From cmd.exe
powershell -Command "irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/android-fix/android-fix.ps1 | iex"
```

### [Get](./get)
Downloads the latest version of common dev tools in one command — Node.js (true LTS), Go, Java/Maven/Gradle, IDEs (IntelliJ/PhpStorm/WebStorm/Android Studio/Zed/Cursor), browsers, database and API clients (DBeaver, MongoDB Compass, Postman, Bruno, Insomnia), proxy apps, CLI tools, and more, grouped by category. Resolves the newest release from each official source, resumable downloads, and verifies the official checksum where one is published (otherwise prints the SHA-256). Sources that reject Iranian IPs are marked, and downloads honor your proxy environment. Downloads only — installs nothing.

**Linux/macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/get/get.sh | bash
```

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/get/get.ps1 | iex
```
```cmd
:: From cmd.exe
powershell -Command "irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/get/get.ps1 | iex"
```

### [Pkg Pack](./pkg-pack)
Bundles packages on a connected machine so you can install them on an offline/air-gapped one. Packs APT packages with their full recursive dependency tree (so the target needs nothing pre-downloaded) and Docker images (`docker save`/`load`) into one self-contained `.tar.gz` with a manifest of the source distro/release/arch; unpacking checks it against the target and warns on a mismatch. Packing is read-only; only the install step uses `sudo`. Linux only.
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/pkg-pack/pkg-pack.sh | bash
```

### [Network Helper](./network-helper)
Benchmarks and switches between DNS providers (anti-sanction, ISP, national, international), manages Iranian APT mirrors, tests real connectivity and separates filtered from refused.
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/network-helper/iran-network-helper.sh | sudo bash
```

### [Docker Installer](./docker-installer)
Installs Docker Engine + Compose + Buildx on Debian/Ubuntu/CentOS/Fedora. Choice of Iranian registry mirrors, optional log rotation and live-restore.
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/docker-installer/install-docker.sh | sudo bash
```

## Requirements

Docker Installer and Network Helper run on Debian/Ubuntu/CentOS/Fedora with `sudo`. Pkg Pack is Linux-only (APT packing needs Debian/Ubuntu) and uses `sudo` only for the install step. Each script is self-contained — review it before running, as always with `curl | sudo bash`.

## Contributing

Found a dead mirror or a better DNS provider? Open an issue or PR.

## License

MIT
