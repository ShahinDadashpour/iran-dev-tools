# Android Fix

Unbreak Gradle/Android/Flutter builds from inside Iran. dl.google.com, maven.google.com and pub.dev's storage backend reject Iranian IPs, so Gradle sync dies with 403 before downloading a single dependency and `flutter pub get` fails too. This tool installs a **user-level Gradle init script** that puts Iranian/Aliyun mirrors in front of every Gradle project on the machine — no project files touched — and can point Flutter's pub at an Iranian mirror. No root, no admin.

## Usage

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

Prefer to download and review the script first?
```bash
# Linux/macOS
curl -fsSL https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/android-fix/android-fix.sh -o android-fix.sh
bash android-fix.sh
```
```powershell
# Windows — local .ps1 files are blocked by default (ExecutionPolicy), so bypass it for this one run:
irm https://raw.githubusercontent.com/ShahinDadashpour/iran-dev-tools/main/android-fix/android-fix.ps1 -OutFile android-fix.ps1
powershell -ExecutionPolicy Bypass -File android-fix.ps1
```
```cmd
:: Same command from cmd.exe — -ExecutionPolicy Bypass already handles cmd.exe too, no wrapping needed
powershell -ExecutionPolicy Bypass -File android-fix.ps1
```

On start it shows what's currently active (Gradle mirrors, Gradle proxy, Maven mirror, Flutter mirror), then a menu. Option `t` probes every mirror in the list and reports latency and HTTP status.

## What it touches

| Feature                | Setting                                                                  | Undo                        |
|------------------------|--------------------------------------------------------------------------|-----------------------------|
| Gradle mirrors         | `~/.gradle/init.d/iran-mirrors.gradle` (`%USERPROFILE%\.gradle\init.d\` on Windows) | delete the file (option 3)  |
| Gradle wrapper mirror  | one project's `gradle/wrapper/gradle-wrapper.properties`                | restore to official (option 5) |
| Gradle proxy           | marked block in `~/.gradle/gradle.properties`                           | remove block (option 7)     |
| Maven central mirror   | `~/.m2/settings.xml`                                                     | remove / restore backup (option 9) |
| Flutter pub mirror     | `PUB_HOSTED_URL` + `FLUTTER_STORAGE_BASE_URL` — marked block in `~/.bashrc`/`~/.zshrc`, user env vars on Windows | remove (option 11) |

Any file the script didn't create itself is backed up to `~/.android-fix-backups` before being replaced, and backups can be restored from the menu. Nothing here is deleted automatically — if you want to prune old ones, option 12 lets you keep the N most recent per file type and removes the rest, after showing you exactly what it's about to delete.

## Notes

- **Gradle wrapper mirror** is for when downloading Gradle *itself* fails: it points a single project's `distributionUrl` at the Myket or TarazERP distribution mirror. Per-project because the wrapper file belongs to the repo.
- **Gradle proxy** is scoped to Gradle only (`systemProp` entries in `~/.gradle/gradle.properties`) — it covers what the mirrors don't, like jitpack. `.ir` hosts are excluded from the proxy, and Gradle only speaks HTTP proxies, so give it your proxy app's HTTP port, not the SOCKS one. Stop the daemon after changing it: `./gradlew --stop`.
- **Maven** allows exactly one mirror per repository — no fallback chain like Gradle — so the script sets a single mirror for `central` and backs up any existing `settings.xml` first.
- **Flutter**: packages already fetched from pub.dev stay cached; only new fetches go through the mirror. On Windows, open a new terminal (and restart Android Studio / VS Code) after switching.
- After installing or removing the Gradle mirrors, just re-sync — the init script applies to every project on the next build.

## Adding a mirror

Mirrors are defined in arrays at the top of each script. Append one line to the relevant array:

```bash
# bash — e.g. Gradle mirrors
"ProviderName|https://mirror-url/"
```
```powershell
# powershell
@{ Name = 'ProviderName'; Url = 'https://mirror-url/' }
```

Pub mirrors take a third column/key for the matching storage mirror; wrapper mirrors are listed host-path only (no scheme).
