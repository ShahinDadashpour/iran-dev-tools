# Iran Dev Tools

Self-contained scripts for the everyday pain points of developing on Iranian networks: Docker installs, DNS, APT mirrors, package manager registries, and Gradle/Android/Flutter builds.

Unlike static mirror lists, these scripts detect your system, benchmark the options, and apply the fix themselves.

## Quick start

One menu to reach all four tools — it fetches and runs each one with the right privileges (sudo only when actually needed, Dev Mirrors and Android Fix as your regular user):
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/run.sh | bash
```
Or run any tool on its own with the commands below.

## Tools

### [Docker Installer](./docker-installer)
Installs Docker Engine + Compose + Buildx on Debian/Ubuntu/CentOS/Fedora. Choice of Iranian registry mirrors, optional log rotation and live-restore.
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/docker-installer/install-docker.sh | sudo bash
```

### [Network Helper](./network-helper)
Benchmarks and switches between DNS providers (anti-sanction, ISP, national, international), manages Iranian APT mirrors, tests real connectivity and separates filtered from refused.
```bash
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/network-helper/iran-network-helper.sh | sudo bash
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

Prefer to download and review the script first?
```bash
# Linux/macOS
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/dev-mirrors/iran-dev-mirrors.sh -o iran-dev-mirrors.sh
bash iran-dev-mirrors.sh
```
```powershell
# Windows — local .ps1 files are blocked by default (ExecutionPolicy), so bypass it for this one run:
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/dev-mirrors/iran-dev-mirrors.ps1 -OutFile iran-dev-mirrors.ps1
powershell -ExecutionPolicy Bypass -File iran-dev-mirrors.ps1
```

| Tool     | Providers                                                       |
|----------|-------------------------------------------------------------------|
| npm      | Liara, Runflare, ParsPack, PardisCo, Chabokan, Kargadan, ITO    |
| Composer | Liara, Runflare, ParsPack, Chabokan, Kargadan, ITO              |
| pip      | Liara, Runflare, ParsPack, PardisCo, Chabokan, Kargadan, ITO    |
| Go       | Liara, Runflare, ParsPack, PardisCo, Kargadan, ITO              |
| NuGet    | Liara, Runflare, ParsPack, PardisCo, Chabokan, Kargadan, ITO    |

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

## Requirements

Docker Installer and Network Helper run on Debian/Ubuntu/CentOS/Fedora with `sudo`. Each script is self-contained — review it before running, as always with `curl | sudo bash`.

## Contributing

Found a dead mirror or a better DNS provider? Open an issue or PR.

## License

MIT

