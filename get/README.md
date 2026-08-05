# Get

Download the latest version of common dev tools in one command — Node.js, Go, IDEs, browsers, proxy apps, and more. Each entry resolves the newest release from the tool's official source, follows redirects to the real file, downloads with resume support (a dropped connection continues where it stopped — just re-run the same choice), and prints the SHA-256 of the finished file. Sources that reject Iranian IPs are marked in the menu, and downloads honor your `http_proxy`/`https_proxy` environment (set them with proxy-switch). Files land in the current directory. No root/admin needed.

## Usage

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

Prefer to download and review the script first?
```bash
# Linux/macOS
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/get/get.sh -o get.sh
bash get.sh
```
```powershell
# Windows — local .ps1 files are blocked by default (ExecutionPolicy), so bypass it for this one run:
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/get/get.ps1 -OutFile get.ps1
powershell -ExecutionPolicy Bypass -File get.ps1
```
```cmd
:: Same command from cmd.exe — -ExecutionPolicy Bypass already handles cmd.exe too, no wrapping needed
powershell -ExecutionPolicy Bypass -File get.ps1
```

## What it covers

Grouped the same way the menu is, and in the same order.

### Languages & runtimes

| Tool | Linux/macOS | Windows | Notes |
|---|---|---|---|
| Node.js | tar.xz | msi | true LTS (not the "current" line) |
| Go | tar.gz | msi | **needs proxy from Iran** |
| Java JDK (Temurin) | tar.gz | msi | newest LTS from Adoptium |
| Maven | tar.gz | zip | binary distribution — extract, add to PATH (needs a JDK) |
| Gradle | zip | zip | binary distribution — extract, add to PATH (needs a JDK) |
| PHP | — | nts x64 zip | Linux only gets source from php.net — use apt/dnf |
| Python | — | installer | Linux only gets source from python.org — use apt/dnf |
| Flutter SDK | tar.xz | zip | **needs proxy from Iran** |

### Editors & IDEs

| Tool | Linux/macOS | Windows | Notes |
|---|---|---|---|
| VS Code | deb | user installer | |
| IntelliJ IDEA Community | tar.gz | exe | |
| PhpStorm / WebStorm / PyCharm CE | tar.gz | exe | |
| Android Studio | tar.gz | zip | **needs proxy from Iran** |
| JetBrains Toolbox | tar.gz | installer | |
| Zed | tar.gz | installer | |
| Sublime Text | deb | setup exe | |
| Cursor | deb | user installer | **needs proxy from Iran** |
| Eclipse IDE | installer (tar.gz) | installer (exe) | **needs proxy from Iran**; downloads the Eclipse Installer |
| Atom | deb | installer | upstream discontinued (sunset Dec 2022) |

### VPN & proxy

| Tool | Linux/macOS | Windows | Notes |
|---|---|---|---|
| v2rayN | deb | zip (self-contained) | |
| Hiddify | deb | installer | |
| sing-box | tar.gz | zip | single CLI binary |
| nekoray | deb | zip | upstream discontinued (last release Dec 2024) |

### Browsers

| Tool | Linux/macOS | Windows | Notes |
|---|---|---|---|
| Google Chrome | deb | msi | direct dl.google.com download works from Iran |
| Firefox | tar.xz | installer | |
| Brave Browser | deb | offline installer | |

### Databases, servers & APIs

| Tool | Linux/macOS | Windows | Notes |
|---|---|---|---|
| DBeaver CE | deb | installer | |
| Beekeeper Studio | deb | setup exe | |
| MongoDB Compass | deb | installer | |
| pgAdmin 4 | — | installer | Linux ships through pgAdmin's own apt/yum repo, not a direct download |
| Postman | tar.gz | installer | |
| Bruno | deb | installer | |
| Insomnia | deb | installer | x64 only on Linux |
| XAMPP | installer (.run) | installer | **needs proxy from Iran** (SourceForge) |
| Docker Desktop | — | installer | **needs proxy from Iran**; on Linux use the Docker Installer tool |

### Terminal & CLI

| Tool | Linux/macOS | Windows | Notes |
|---|---|---|---|
| Git for Windows | — | installer | on Linux, install git with apt/dnf |
| GitHub CLI | deb | msi | `gh` |
| lazygit | tar.gz | — | |
| Tabby terminal | deb | setup exe | |
| Bitvise SSH Client | — | installer | Windows SSH/SFTP client |
| Android platform-tools | zip | zip | **needs proxy from Iran**; adb + fastboot, from dl.google.com |

### Other apps

| Tool | Linux/macOS | Windows | Notes |
|---|---|---|---|
| Telegram Desktop | tar.xz | installer | **needs proxy from Iran** |
| Slack | deb | installer | |
| Discord | deb | installer | **needs proxy from Iran** |
| Bitwarden | deb | installer | |
| Obsidian | deb | exe | |
| 7-Zip | tar.xz (CLI) | installer | Linux gets the `7zz` command-line binary — 7-Zip has no Linux GUI |
| WinRAR / RAR | tar.gz (CLI) | installer | trialware; Linux gets RARLAB's `rar`/`unrar` CLI, x64 only |

Re-running a finished download verifies the existing file instead of re-fetching it; an interrupted one resumes from where it stopped.

After a successful download the script prints a short **install hint** for that exact file — the formats differ (a `.deb` you `apt install`, a tar you extract and run, a tar that goes on your `PATH`, a `.run` installer you execute), so it tells you the one or two commands that install what you just got. On Windows this appears for anything that isn't a double-click installer (the zips, and `msiexec` for the `.msi`s).

Where the source publishes an **official checksum** (Node.js, Go, Java JDK, Maven, Gradle, Flutter, GitHub CLI), the script fetches it and verifies the downloaded file against it — a green "verified against the official checksum" line, or a loud red warning on mismatch. Everything else still gets its SHA-256 printed for manual comparison.

## Menu

Entries are grouped under category headings — Languages & runtimes, Editors & IDEs, VPN & proxy, Browsers, Databases/servers & APIs, Terminal & CLI, Other apps — but the numbering runs straight through all of them, so you type one number to reach any tool (`1`-`43` on Linux/macOS, `1`-`48` on Windows, where the list differs). Plus:

- `t` Test source reachability — probes every download host once so you can see up front which sources need the proxy
- `0` Exit

## Notes

- Downloads only — nothing is installed and no system config is touched; files are saved to whatever directory you ran the script from.
- The proxy is taken from the standard `http_proxy`/`https_proxy` (Linux/macOS) or `HTTP_PROXY`/`HTTPS_PROXY` (Windows) environment variables — the proxy-switch tool's "Shell environment" toggle sets exactly these.
- The "needs proxy from Iran" markers reflect real-world testing of each host, not guesses.
- x64 by default; on a Linux **arm64** machine the tools that ship an official arm64 build (Node.js, Go, Java JDK, Zed, lazygit, sing-box, Cursor, Bruno, Beekeeper Studio, GitHub CLI, 7-Zip — Maven/Gradle are arch-independent) resolve it automatically, and the script notes that the rest of the list is x64-only. Windows downloads are always x64.
- On Linux/macOS, the Flutter and XAMPP entries need `python3` (to parse their release feeds); everything else needs only `curl`.
