# Proxy Switch

One place to turn a local proxy (v2rayN, Nekoray, Clash, ...) on or off for every dev tool, instead of hunting down each tool's own settings. Detects the proxy by scanning common local ports and verifying each with a real request, then applies or removes it everywhere at once — or one tool at a time.

## Usage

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

Prefer to download and review the script first?
```bash
# Linux/macOS
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/proxy-switcher/proxy-switch.sh -o proxy-switch.sh
bash proxy-switch.sh
```
```powershell
# Windows — local .ps1 files are blocked by default (ExecutionPolicy), so bypass it for this one run:
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/proxy-switcher/proxy-switch.ps1 -OutFile proxy-switch.ps1
powershell -ExecutionPolicy Bypass -File proxy-switch.ps1
```
```cmd
:: Same command from cmd.exe — -ExecutionPolicy Bypass already handles cmd.exe too, no wrapping needed
powershell -ExecutionPolicy Bypass -File proxy-switch.ps1
```

On start it shows what's currently active for every tool, plus the proxy's own public IP (via icanhazip.com) so you can confirm it's actually exiting where you expect.

## What it covers

| Tool | Notes |
|---|---|
| Shell environment | `http_proxy`/`https_proxy`/etc, marked block in `~/.bashrc`/`~/.zshrc`. On Windows: User env vars (cmd, `curl.exe`, CLI tools) **plus** a marked block in the PowerShell profile so `Invoke-WebRequest`/`irm` follow it too (they ignore env vars; profile part is HTTP only) |
| git | `http.proxy` / `https.proxy` |
| npm | HTTP only |
| pip | HTTP only |
| yarn (classic v1) | HTTP only — Berry keeps proxy config per-project |
| VS Code / Insiders / VSCodium | `settings.json`, HTTP or SOCKS |
| Gradle | `gradle.properties`, HTTP only |
| Maven | `~/.m2/settings.xml`, HTTP only |
| JetBrains IDEs / Android Studio | `options/proxy.settings.xml` in every installed product's config dir (auto-discovered), HTTP or SOCKS — confirmed working live against PhpStorm. **The IDE must be fully closed while you run this**: JetBrains reads the file once at startup and keeps everything in memory after that, so exiting normally flushes its in-memory state back over the file and silently undoes a change made while it was open. The script warns if it detects a JetBrains process running. |
| SSH | `ProxyCommand` for github.com/gitlab.com/bitbucket.org/codeberg.org/ssh.dev — needs `ncat` (HTTP+SOCKS) or `corkscrew` (HTTP only) |
| apt / dnf / yum | whichever is present (sudo) |
| Docker client | `~/.docker/config.json` |
| Docker daemon (Linux) | systemd drop-in (sudo; restarts Docker) |
| System proxy — WinINET (Windows) | affects Edge, installers, .NET apps |
| NuGet (Windows) | `NuGet.Config`, HTTP only |
| Docker Desktop (Windows) | instructions only — no systemd-style drop-in to automate |
| WSL passthrough (Windows) | pushes the proxy into a WSL distro's `~/.bashrc` |

Everything is idempotent and reversible — re-running "enable" replaces the previous block instead of duplicating it, and "disable" cleanly removes only what this tool added.

## Menu

1. Detect / set proxy address
2. Show status
3. Per-tool enable/disable
4. Enable proxy for all tools
5. Disable proxy for all tools
6. WSL proxy passthrough (Windows only)
- `t` Test proxy connectivity — checks Docker Hub, PyPI, npm, YouTube, and Telegram through the proxy
0. Exit

## Notes

- No root/admin needed anywhere, except: apt/dnf/yum and the Docker daemon (Linux, sudo, confirmed separately) — everything else is per-user config.
- SOCKS proxies aren't supported by npm, pip, yarn v1, Gradle, Maven, or NuGet — if your proxy app also exposes an HTTP port, prefer that one for full coverage. JetBrains IDEs are the exception among the build/IDE tools — they do support SOCKS.
- **Windows PowerShell:** in Windows PowerShell `curl`/`wget` are aliases of `Invoke-WebRequest`, and `Invoke-WebRequest`/`irm` ignore `HTTP(S)_PROXY` env vars entirely — they follow the WinINET system proxy instead, so env vars alone would proxy cmd but not PowerShell. That's why **Shell environment** on Windows also writes a marked block into the PowerShell profile setting `[System.Net.WebRequest]::DefaultWebProxy` — PowerShell-scoped, no system-wide change (skipped for SOCKS proxies; WebProxy is HTTP-only). If new sessions' execution policy is `Restricted` (the Windows default), profile scripts can't load, so the tool offers to run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` first — if you decline (or a GPO enforces the policy), the profile part is skipped entirely rather than leaving a block that errors at every PowerShell startup.
- `.ir` hosts are excluded from every proxy block.
