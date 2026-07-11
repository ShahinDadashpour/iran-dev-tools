# Dev Mirrors

Configure npm, Composer, pip, Go, and NuGet to use faster mirrors from inside Iran — no root, no admin, no system files touched. Each tool keeps its own per-user config, so this only changes settings for the current user.

Multiple mirror providers (**Liara**, **Runflare**, **ParsPack**, **PardisCo**, **Chabokan**, **Kargadan**, **ITO**) — not every provider mirrors every tool, so each menu lists only the ones that do. The only two exceptions: PardisCo doesn't mirror Composer, and Chabokan doesn't mirror Go. Every tool has a one-command restore back to the official registry.

## Usage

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
```cmd
:: Same command from cmd.exe — -ExecutionPolicy Bypass already handles cmd.exe too, no wrapping needed
powershell -ExecutionPolicy Bypass -File iran-dev-mirrors.ps1
```

On start, it shows your current registry/proxy/index config for every tool it finds installed. Tools not installed are skipped (no crash, no error) — just a notice.

## Menu

Each tool has a submenu with:

- one entry per available mirror for that tool
- **Restore to official**
- **Test reachability of all mirrors** (option `t`) — probes every mirror for that tool in parallel and reports reachable/unreachable with latency and HTTP status. Any HTTP response counts as reachable (mirrors often return 403/404 on the base URL); only a connection failure or timeout is unreachable.

After a test, the same tool menu is redrawn. The main menu's "Show current status" screen displays the active mirror's name and its URL in parentheses for each tool.

## What it touches

| Tool     | Setting                                  | Restore command run                          |
|----------|-------------------------------------------|-----------------------------------------------|
| npm      | `registry`                                | `https://registry.npmjs.org/`                |
| Composer | `repos.packagist` (global)                | unset → falls back to Packagist               |
| pip      | `global.index-url`, `global.trusted-host` | unset → falls back to PyPI                    |
| Go       | `GOPROXY`, `GOSUMDB`                      | `proxy.golang.org,direct` / `sum.golang.org`  |
| NuGet    | named source `iran-dev-mirror`, `nuget.org` disabled | remove source → re-enable `nuget.org`  |

Go mirror mode disables `GOSUMDB` (`GOSUMDB=off`) since the mirrored proxy isn't in the official sumdb. Restoring re-enables it.

## Notes

- **Scope**: every setting here is global-per-user, not per-project — but a project can still override it locally. npm checks a project's own `.npmrc` first, Composer checks a project's `composer.json` `repositories` entry, pip checks a venv's own `pip.conf` (or `--index-url` on the command line), and Go checks `GOPROXY` if it's set in the shell or CI environment. Whichever is more specific wins.
- NuGet is source-based rather than a single registry swap: the tool adds one named source (`iran-dev-mirror`) and disables `nuget.org`. Restore removes the source and re-enables `nuget.org`. Requires the `dotnet` CLI (not just the runtime — the SDK specifically). Same global-per-user scope as above — a project's own `nuget.config` can override it.
- Kargadan publishes a 4-route Composer fallback chain; this tool sets only its primary route (`composer-jamko`). The other routes can be added manually if needed.
- pip mirrors that need an explicit `trusted-host` get one automatically; the rest don't.
- If a mirror seems slow or down, check it with the reachability test (`t`), switch to another provider, or run "Restore to official" — this tool doesn't benchmark or auto-failover between mirrors.

## Adding a mirror

Mirrors are defined in arrays at the top of each script. To add one, append a single line to the relevant tool's array:

```bash
# bash — e.g. npm
"ProviderName|https://mirror-url/|"   # third column is the pip trusted-host (blank otherwise)
```
```powershell
# powershell — add Host only for a pip mirror that needs a trusted-host
@{ Name = "ProviderName"; Url = "https://mirror-url/"; Host = "host-if-needed" }
```

A mirror that only exists for one tool just goes in that one tool's array.
