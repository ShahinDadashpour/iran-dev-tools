<#
Android Fix (Windows) - unbreak Gradle/Android/Flutter builds on Iranian
networks. dl.google.com, maven.google.com and pub.dev storage reject Iranian
IPs, so Gradle sync and 'flutter pub get' fail with 403. This script installs
a USER-LEVEL Gradle init script (%USERPROFILE%\.gradle\init.d\iran-mirrors.gradle)
that adds Iranian/Aliyun mirrors to every project on the machine without
touching any project files, and can point Flutter at an Iranian pub mirror via
the PUB_HOSTED_URL / FLUTTER_STORAGE_BASE_URL user environment variables.
Also offers: pointing a project's gradle-wrapper.properties at a distribution
mirror (Myket/TarazERP), a Gradle-only proxy (gradle.properties), and a Maven
(%USERPROFILE%\.m2\settings.xml) central mirror. Everything is reversible.
Usage: powershell -ExecutionPolicy Bypass -File android-fix.ps1
#>

$InitFile  = "$env:USERPROFILE\.gradle\init.d\iran-mirrors.gradle"
$PropsFile = "$env:USERPROFILE\.gradle\gradle.properties"
$M2File    = "$env:USERPROFILE\.m2\settings.xml"
$BackupDir = "$env:USERPROFILE\.android-fix-backups"
$PropsMarkS = "# >>> android-fix proxy >>>"
$PropsMarkE = "# <<< android-fix proxy <<<"
# proxy-switch manages the same file with its own markers - recognize and
# replace/remove its block too, so the two scripts stay in sync.
$PropsPsMarkS = "# >>> proxy-switch gradle >>>"
$PropsPsMarkE = "# <<< proxy-switch gradle <<<"
$WrapperOfficial = "services.gradle.org/distributions"
$MavenMirrors = @(
    @{ Name = 'Kargadan'; Url = 'https://mirror.kargadan.ir/repository/maven-central-group/' }
    @{ Name = 'Runflare'; Url = 'https://mirror-maven.runflare.com/maven2' }
    @{ Name = 'TarazERP'; Url = 'https://maven.tarazerp.ir' }
    @{ Name = 'PUB-AZS';  Url = 'https://pub-azs.ir/api/mavens/' }
)

$Mirrors = @(
    @{ Name = 'Myket';         Url = 'https://maven.myket.ir' }
    @{ Name = 'DevNeeds';      Url = 'https://maven.devneeds.ir' }
    @{ Name = 'IranRepo';      Url = 'https://gradle.iranrepo.ir' }
    @{ Name = 'Kargadan';      Url = 'https://mirror.kargadan.ir/repository/gradle-group/' }
    @{ Name = 'Runflare';      Url = 'https://mirror-maven.runflare.com/maven2' }
    @{ Name = 'TarazERP';      Url = 'https://maven.tarazerp.ir' }
    @{ Name = 'PUB-AZS';       Url = 'https://pub-azs.ir/api/mavens/' }
    @{ Name = 'ITO';           Url = 'https://archive.ito.gov.ir/gradle/maven-plugin/' }
    @{ Name = 'Aliyun-public'; Url = 'https://maven.aliyun.com/repository/public' }
    @{ Name = 'Aliyun-google'; Url = 'https://maven.aliyun.com/repository/google' }
    @{ Name = 'Aliyun-plugin'; Url = 'https://maven.aliyun.com/repository/gradle-plugin' }
)

$PubMirrors = @(
    @{ Name = 'Runflare-pub'; Url = 'https://mirror-flutter.runflare.com'; Storage = 'https://storage.flutter-io.cn' }
    @{ Name = 'TarazERP';     Url = 'https://pub.tarazerp.ir';             Storage = 'https://flutter.tarazerp.ir' }
    @{ Name = 'PUB-AZS';      Url = 'https://pub-azs.ir';                  Storage = 'https://pub-azs.ir' }
)
$StorageDefault = 'https://storage.flutter-io.cn'

$WrapperMirrors = @(
    @{ Name = 'Myket';    Url = 'maven.myket.ir/gradle/distributions' }
    @{ Name = 'TarazERP'; Url = 'flutter.tarazerp.ir/gradle/distributions' }
)

function Confirm-Action {
    param([string]$Prompt)
    $ans = Read-Host "$Prompt [y/N]"
    return ($ans -eq 'y' -or $ans -eq 'Y')
}

function Backup-File {
    param([string]$Src, [string]$Label)
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $dest = Join-Path $BackupDir "$Label.$stamp.bak"
    Copy-Item $Src $dest -Force
    Write-Host "Backed up your existing file to: $dest" -ForegroundColor Green
}

function Get-Backups {
    param([string]$Label)
    if (-not (Test-Path $BackupDir)) { return @() }
    # sort by filename, not LastWriteTime: Copy-Item carries the *source*
    # file's mtime onto the backup, so it doesn't reflect backup order. The
    # filename's zero-padded timestamp sorts correctly as plain text.
    return @(Get-ChildItem -Path $BackupDir -Filter "$Label.*.bak" -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
}

function Restore-Backup {
    param([string]$Label, [string]$Dest)
    $backups = Get-Backups -Label $Label
    if ($backups.Count -eq 0) {
        Write-Host "No backups found for $Label." -ForegroundColor Green
        return
    }
    for ($i = 0; $i -lt $backups.Count; $i++) {
        $stamp = ($backups[$i].Name -replace '\.bak$', '') -replace '^.*\.', ''
        $ts = [datetime]::ParseExact($stamp, 'yyyyMMdd-HHmmss', $null)
        Write-Host ("{0}) {1}  ({2})" -f ($i + 1), $backups[$i].Name, $ts.ToString('yyyy-MM-dd HH:mm'))
    }
    $choice = Read-Host "Backup number to restore (0 = cancel)"
    if ($choice -eq '0') { return }
    if ($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $backups.Count) {
        Write-Host "Invalid choice." -ForegroundColor Red
        return
    }
    $picked = $backups[[int]$choice - 1]
    $dir = Split-Path $Dest -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Copy-Item $picked.FullName $Dest -Force
    Write-Host "Restored $Dest from $($picked.Name)." -ForegroundColor Green
}

function Test-ProxyBlockInstalled {
    if (-not (Test-Path $PropsFile)) { return $false }
    if (Select-String -Path $PropsFile -SimpleMatch $PropsMarkS -Quiet) { return $true }
    return [bool](Select-String -Path $PropsFile -SimpleMatch $PropsPsMarkS -Quiet)
}

function Get-GradleProxyHostLine {
    # Marker-independent: report the actual systemProp line, whoever set it
    # (this script, proxy-switch, or by hand).
    if (-not (Test-Path $PropsFile)) { return $null }
    Select-String -Path $PropsFile -Pattern '^systemProp\.https\.proxyHost=(.*)$' | Select-Object -First 1
}

function Show-Status {
    Write-Host ""
    Write-Host "--- Status -----------------------------------------------" -ForegroundColor Cyan
    if (Test-Path $InitFile) {
        Write-Host "  Gradle mirrors (init script):  installed" -ForegroundColor Green
    } else {
        Write-Host "  Gradle mirrors (init script):  not installed"
    }
    $proxyLine = Get-GradleProxyHostLine
    if ($proxyLine) {
        $hostLine = $proxyLine.Matches.Groups[1].Value
        $portLine = (Select-String -Path $PropsFile -Pattern '^systemProp\.https\.proxyPort=(.*)$' | Select-Object -First 1).Matches.Groups[1].Value
        Write-Host "  Gradle proxy:                  on  ($hostLine`:$portLine)" -ForegroundColor Green
    } else {
        Write-Host "  Gradle proxy:                  off"
    }
    if ((Test-Path $M2File) -and (Select-String -Path $M2File -Pattern 'android-fix-central' -Quiet)) {
        Write-Host "  Maven central mirror:          installed" -ForegroundColor Green
    } else {
        Write-Host "  Maven central mirror:          not installed"
    }
    $pub = [Environment]::GetEnvironmentVariable('PUB_HOSTED_URL', 'User')
    if ($pub) {
        Write-Host "  Flutter pub mirror:            on  ($pub)" -ForegroundColor Green
    } else {
        Write-Host "  Flutter pub mirror:            off"
    }
    Write-Host "-----------------------------------------------------------" -ForegroundColor Cyan
}

function Enable-FlutterMirror {
    Write-Host ""
    Write-Host "Pick a pub mirror ('flutter pub get' downloads through it):"
    for ($i = 0; $i -lt $PubMirrors.Count; $i++) {
        Write-Host ("{0}) {1,-13} {2}" -f ($i + 1), $PubMirrors[$i].Name, $PubMirrors[$i].Url)
    }
    Write-Host "m) Enter a pub mirror URL manually"
    Write-Host "0) Back"
    $choice = Read-Host "Your choice"
    if ($choice -eq '0') { return }
    $pub = $null
    $sdef = $StorageDefault
    if ($choice -eq 'm' -or $choice -eq 'M') {
        $pub = Read-Host "Pub mirror URL"
        if (-not $pub) { return }
    } elseif ($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $PubMirrors.Count) {
        $pub = $PubMirrors[[int]$choice - 1].Url
        $sdef = $PubMirrors[[int]$choice - 1].Storage
    } else {
        Write-Host "Invalid choice." -ForegroundColor Red
        return
    }
    $storage = Read-Host "Storage mirror for SDK/engine artifacts (Enter = $sdef)"
    if (-not $storage) { $storage = $sdef }
    [Environment]::SetEnvironmentVariable('PUB_HOSTED_URL', $pub, 'User')
    [Environment]::SetEnvironmentVariable('FLUTTER_STORAGE_BASE_URL', $storage, 'User')
    Write-Host "Flutter mirror set:" -ForegroundColor Green
    Write-Host "  PUB_HOSTED_URL=$pub"
    Write-Host "  FLUTTER_STORAGE_BASE_URL=$storage"
    Write-Host "Open a new terminal (and restart Android Studio / VS Code) to pick it up." -ForegroundColor Yellow
    Write-Host "Packages already fetched from pub.dev stay cached; only new fetches use the mirror." -ForegroundColor Yellow
}

function Disable-FlutterMirror {
    $pub = [Environment]::GetEnvironmentVariable('PUB_HOSTED_URL', 'User')
    $storage = [Environment]::GetEnvironmentVariable('FLUTTER_STORAGE_BASE_URL', 'User')
    if (-not $pub -and -not $storage) {
        Write-Host "Flutter mirror is not set." -ForegroundColor Green
        return
    }
    [Environment]::SetEnvironmentVariable('PUB_HOSTED_URL', $null, 'User')
    [Environment]::SetEnvironmentVariable('FLUTTER_STORAGE_BASE_URL', $null, 'User')
    Write-Host "Flutter mirror removed. Open a new terminal to pick it up; terminals already" -ForegroundColor Green
    Write-Host "open keep the old values." -ForegroundColor Yellow
}

function Remove-OldBackups {
    if (-not (Test-Path $BackupDir)) {
        Write-Host "No backups to clean." -ForegroundColor Green
        return
    }
    $all = Get-ChildItem -Path $BackupDir -Filter '*.bak' -ErrorAction SilentlyContinue
    if (-not $all -or $all.Count -eq 0) {
        Write-Host "No backups to clean." -ForegroundColor Green
        return
    }
    $labels = $all | ForEach-Object { $_.BaseName -replace '\.[^.]+$', '' } | Select-Object -Unique
    $keepInput = Read-Host "Backups to keep per type, most recent first (Enter = 3, 0 = delete all)"
    if (-not $keepInput) { $keepInput = '3' }
    if ($keepInput -notmatch '^\d+$') {
        Write-Host "Invalid number." -ForegroundColor Red
        return
    }
    $keep = [int]$keepInput
    $toDelete = @()
    foreach ($label in $labels) {
        $group = Get-Backups -Label $label
        if ($group.Count -gt $keep) {
            $toDelete += $group[$keep..($group.Count - 1)]
        }
    }
    if ($toDelete.Count -eq 0) {
        Write-Host "Nothing to clean - every backup type has $keep or fewer backups." -ForegroundColor Green
        return
    }
    Write-Host "Will delete:"
    foreach ($f in $toDelete) { Write-Host "  $($f.Name)" }
    if (-not (Confirm-Action "Delete these $($toDelete.Count) backup file(s)? This cannot be undone.")) {
        Write-Host "Skipped."
        return
    }
    foreach ($f in $toDelete) { Remove-Item $f.FullName -Force }
    Write-Host "Deleted $($toDelete.Count) backup file(s)." -ForegroundColor Green
}

function Install-Mirrors {
    $dir = Split-Path $InitFile -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $urlLines = ($Mirrors | ForEach-Object { "    '$($_.Url)'," }) -join "`n"
    $groovy = @"
def MIRRORS = [
$urlLines
]

// mirrors first, project's own repos as fallback
def injectFirst = { repos ->
    def added = []
    MIRRORS.each { m ->
        added << repos.maven { setUrl(m) }
    }
    repos.removeAll(added)
    repos.addAll(0, added)
}

settingsEvaluated { settings ->
    injectFirst(settings.pluginManagement.repositories)
    try {
        // adding any repository to pluginManagement removes the implicit
        // plugin-portal default, so re-add the portal as a fallback
        settings.pluginManagement.repositories.gradlePluginPortal()
    } catch (Throwable ignored) {
        // the build already declares it
    }
    try {
        injectFirst(settings.dependencyResolutionManagement.repositories)
    } catch (Throwable ignored) {
        // Gradle < 6.8 has no dependencyResolutionManagement
    }
}

// old-style builds without dependencyResolutionManagement
allprojects {
    buildscript {
        repositories {
            MIRRORS.each { m ->
                maven { setUrl(m) }
            }
        }
    }
}
"@
    Set-Content -Path $InitFile -Value $groovy -Encoding ASCII
    Write-Host "Installed: $InitFile" -ForegroundColor Green
    Write-Host "Applies to every Gradle project on this machine on the next sync/build."
    Write-Host "Mirrors are tried first; whatever they don't have falls back to the"
    Write-Host "repositories each project already declares."
    Write-Host "Old projects that declare repositories directly in build.gradle (no" -ForegroundColor Yellow
    Write-Host "dependencyResolutionManagement) only get the buildscript/plugin part; add the" -ForegroundColor Yellow
    Write-Host "mirrors to that project's repositories block manually if it still 403s." -ForegroundColor Yellow
}

function Remove-Mirrors {
    if (-not (Test-Path $InitFile)) {
        Write-Host "Init script is not installed." -ForegroundColor Green
        return
    }
    Remove-Item $InitFile -Force
    Write-Host "Removed $InitFile." -ForegroundColor Green
}

function Get-WrapperFile {
    $proj = Read-Host "Project path (the folder that contains gradlew.bat)"
    if (-not $proj) { return $null }
    $f = Join-Path $proj "gradle\wrapper\gradle-wrapper.properties"
    if (-not (Test-Path $f)) {
        Write-Host "$f not found." -ForegroundColor Red
        return $null
    }
    return $f
}

function Set-WrapperMirror {
    $f = Get-WrapperFile
    if (-not $f) { return }
    # UTF-8 in and out (see Remove-ProxyBlock)
    $content = [System.IO.File]::ReadAllText($f)
    foreach ($w in $WrapperMirrors) {
        if ($content -match [regex]::Escape($w.Url)) {
            Write-Host "Wrapper already points at the $($w.Name) mirror." -ForegroundColor Green
            return
        }
    }
    if ($content -notmatch [regex]::Escape($WrapperOfficial)) {
        Write-Host "distributionUrl does not point at services.gradle.org - left unchanged:" -ForegroundColor Yellow
        Select-String -Path $f -Pattern '^distributionUrl' | ForEach-Object { Write-Host "  $($_.Line)" }
        return
    }
    Write-Host "Pick a distribution mirror:"
    for ($i = 0; $i -lt $WrapperMirrors.Count; $i++) {
        Write-Host ("{0}) {1,-10} https://{2}" -f ($i + 1), $WrapperMirrors[$i].Name, $WrapperMirrors[$i].Url)
    }
    $choice = Read-Host "Your choice [1-$($WrapperMirrors.Count)]"
    if ($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $WrapperMirrors.Count) {
        Write-Host "Invalid choice." -ForegroundColor Red
        return
    }
    $w = $WrapperMirrors[[int]$choice - 1]
    $content = $content -replace [regex]::Escape($WrapperOfficial), $w.Url
    [System.IO.File]::WriteAllText($f, $content)
    Write-Host "Done ($($w.Name)):" -ForegroundColor Green
    Select-String -Path $f -Pattern '^distributionUrl' | ForEach-Object { Write-Host "  $($_.Line)" }
}

function Restore-WrapperOfficial {
    $f = Get-WrapperFile
    if (-not $f) { return }
    $content = [System.IO.File]::ReadAllText($f)
    $found = $false
    foreach ($w in $WrapperMirrors) {
        if ($content -match [regex]::Escape($w.Url)) {
            $found = $true
            $content = $content -replace [regex]::Escape($w.Url), $WrapperOfficial
        }
    }
    if (-not $found) {
        Write-Host "Wrapper does not use a known mirror; nothing to restore." -ForegroundColor Green
        return
    }
    [System.IO.File]::WriteAllText($f, $content)
    Write-Host "Restored to services.gradle.org:" -ForegroundColor Green
    Select-String -Path $f -Pattern '^distributionUrl' | ForEach-Object { Write-Host "  $($_.Line)" }
}

function Remove-ProxyBlock {
    if (-not (Test-Path $PropsFile)) { return }
    # read/write as UTF-8: PS 5.1's Get-Content/Set-Content default to ANSI for
    # BOM-less files and would mangle any non-ASCII the user has in there
    $lines = [System.IO.File]::ReadAllLines($PropsFile)
    $out = @()
    $skip = $false
    foreach ($line in $lines) {
        if ($line -eq $PropsMarkS -or $line -eq $PropsPsMarkS) { $skip = $true; continue }
        if ($line -eq $PropsMarkE -or $line -eq $PropsPsMarkE) { $skip = $false; continue }
        if (-not $skip) { $out += $line }
    }
    [System.IO.File]::WriteAllLines($PropsFile, [string[]]$out)
}

function Enable-GradleProxy {
    Write-Host "This makes Gradle itself use a proxy (covers whatever the mirrors don't,"
    Write-Host "e.g. jitpack or SDK component downloads that go through Gradle)."
    $url = Read-Host "Proxy URL (e.g. http://127.0.0.1:10809)"
    if (-not $url) { return }
    $bare = $url -replace '^\w+://', ''
    $parts = $bare -split ':', 2
    if ($parts.Count -ne 2 -or $parts[1] -notmatch '^\d+$') {
        Write-Host "Could not parse host:port from '$url'." -ForegroundColor Red
        return
    }
    $proxyHost = $parts[0]; $proxyPort = $parts[1]
    $dir = Split-Path $PropsFile -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (-not (Test-Path $PropsFile)) { New-Item -ItemType File -Path $PropsFile -Force | Out-Null }
    Remove-ProxyBlock
    $block = @(
        $PropsMarkS
        "systemProp.http.proxyHost=$proxyHost"
        "systemProp.http.proxyPort=$proxyPort"
        "systemProp.https.proxyHost=$proxyHost"
        "systemProp.https.proxyPort=$proxyPort"
        'systemProp.http.nonProxyHosts=localhost|127.0.0.1|*.ir'
        'systemProp.https.nonProxyHosts=localhost|127.0.0.1|*.ir'
        $PropsMarkE
    )
    Add-Content -Path $PropsFile -Value $block -Encoding ASCII
    Write-Host "Gradle proxy set ($proxyHost`:$proxyPort). Takes effect on the next build; if a" -ForegroundColor Green
    Write-Host "Gradle daemon is running: .\gradlew.bat --stop" -ForegroundColor Green
    if ($url -like 'socks*') {
        Write-Host "Note: Gradle's systemProp proxy is HTTP-only; give it your proxy app's HTTP port." -ForegroundColor Yellow
    }
}

function Disable-GradleProxy {
    if (-not (Test-ProxyBlockInstalled)) {
        if (Get-GradleProxyHostLine) {
            Write-Host "Gradle proxy lines exist in $PropsFile but weren't added by android-fix or proxy-switch - remove them manually." -ForegroundColor Yellow
        } else {
            Write-Host "Gradle proxy is not set." -ForegroundColor Green
        }
        return
    }
    Remove-ProxyBlock
    Write-Host "Gradle proxy removed. If a Gradle daemon is running: .\gradlew.bat --stop" -ForegroundColor Green
}

function Write-MavenSettings {
    param([string]$Url)
    $dir = Split-Path $M2File -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $xml = @"
<settings xmlns="http://maven.apache.org/SETTINGS/1.0.0">
  <mirrors>
    <mirror>
      <id>android-fix-central</id>
      <mirrorOf>central</mirrorOf>
      <url>$Url</url>
    </mirror>
  </mirrors>
</settings>
"@
    # UTF-8, no lossy ASCII fallback if a manually-entered URL has non-ASCII in it
    [System.IO.File]::WriteAllText($M2File, $xml)
}

function Install-MavenMirror {
    $installed = (Test-Path $M2File) -and (Select-String -Path $M2File -Pattern 'android-fix-central' -Quiet)
    Write-Host ""
    if ($installed) {
        $existing = (Select-String -Path $M2File -Pattern '<url>(.*)</url>' | Select-Object -First 1).Matches.Groups[1].Value
        Write-Host "central is currently mirrored to: $existing" -ForegroundColor Cyan
    }
    Write-Host "Maven allows only ONE mirror per repository - it redirects 'central' to the" -ForegroundColor Yellow
    Write-Host "chosen URL with no fallback (unlike Gradle, which tries a list). Pick one:" -ForegroundColor Yellow
    for ($i = 0; $i -lt $MavenMirrors.Count; $i++) {
        Write-Host ("{0}) {1,-10} {2}" -f ($i + 1), $MavenMirrors[$i].Name, $MavenMirrors[$i].Url)
    }
    Write-Host "m) Enter a mirror URL manually"
    Write-Host "0) Back"
    $choice = Read-Host "Your choice"
    if ($choice -eq '0') { return }
    $murl = $null
    if ($choice -eq 'm' -or $choice -eq 'M') {
        $murl = Read-Host "Mirror URL for central"
        if (-not $murl) { return }
    } elseif ($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $MavenMirrors.Count) {
        $murl = $MavenMirrors[[int]$choice - 1].Url
    } else {
        Write-Host "Invalid choice." -ForegroundColor Red
        return
    }
    if ($installed) {
        $mirrorCount = (Select-String -Path $M2File -Pattern '<mirror>' -AllMatches).Matches.Count
        if ($mirrorCount -eq 1) {
            Write-MavenSettings -Url $murl
            Write-Host "Switched central mirror to $murl." -ForegroundColor Green
        } else {
            Write-Host "settings.xml has other <mirror> entries too. Backing it up before" -ForegroundColor Yellow
            Write-Host "rewriting, so nothing is lost:" -ForegroundColor Yellow
            Backup-File -Src $M2File -Label 'm2-settings'
            Write-MavenSettings -Url $murl
            Write-Host "central mirror set to $murl. Restore your other entries with option 9 if needed." -ForegroundColor Green
        }
        return
    }
    if (Test-Path $M2File) {
        Write-Host "$M2File already exists and was not created by this script." -ForegroundColor Yellow
        if (-not (Confirm-Action "Back it up and replace it with a clean android-fix settings.xml?")) { return }
        Backup-File -Src $M2File -Label 'm2-settings'
        Write-MavenSettings -Url $murl
        Write-Host "central mirror set to $murl. Restore your old file anytime with option 9." -ForegroundColor Green
        return
    }
    if (-not (Confirm-Action "Create $M2File pointing central at $murl`?")) { return }
    Write-MavenSettings -Url $murl
    Write-Host "Created $M2File (central -> $murl)." -ForegroundColor Green
}

function Remove-MavenMirror {
    if ((Test-Path $M2File) -and (Select-String -Path $M2File -Pattern 'android-fix-central' -Quiet)) {
        $mirrorCount = (Select-String -Path $M2File -Pattern '<mirror>' -AllMatches).Matches.Count
        if ($mirrorCount -eq 1) {
            Remove-Item $M2File -Force
            Write-Host "Removed $M2File (it only contained the android-fix mirror)." -ForegroundColor Green
        } else {
            Write-Host "settings.xml has other <mirror> entries too. Backing it up before" -ForegroundColor Yellow
            Write-Host "removing, so nothing is lost:" -ForegroundColor Yellow
            Backup-File -Src $M2File -Label 'm2-settings'
            Remove-Item $M2File -Force
            Write-Host "Removed. Restore the backup below if you need those entries." -ForegroundColor Green
        }
    } else {
        Write-Host "Maven central mirror is not installed." -ForegroundColor Green
    }
    if ((Get-Backups -Label 'm2-settings').Count -gt 0) {
        Write-Host ""
        if (Confirm-Action "Restore a previously backed-up settings.xml?") {
            Restore-Backup -Label 'm2-settings' -Dest $M2File
        }
    }
}

function Test-Mirrors {
    if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
        Write-Host "curl.exe not found - cannot test reachability." -ForegroundColor Yellow
        return
    }
    Write-Host ""
    Write-Host "Testing mirror reachability..." -ForegroundColor Cyan
    foreach ($m in ($Mirrors + $PubMirrors)) {
        $res = & curl.exe -sS --insecure -o NUL -m 8 -w "%{http_code} %{time_total}" $m.Url 2>$null
        if ($res) { $parts = $res -split ' '; $code = $parts[0]; $t = $parts[1] } else { $code = "" }
        if ($code -and $code -ne "000") {
            Write-Host ("  {0,-14} reachable   {1}s  (HTTP {2})" -f $m.Name, $t, $code) -ForegroundColor Green
        } else {
            Write-Host ("  {0,-14} unreachable" -f $m.Name) -ForegroundColor Red
        }
    }
}

Show-Status

while ($true) {
    Write-Host ""
    Write-Host "Android Fix" -ForegroundColor Cyan
    Write-Host "===========" -ForegroundColor Cyan
    Write-Host "1) Show status"
    Write-Host "2) Install Gradle mirrors (all projects, no project files touched)"
    Write-Host "3) Remove Gradle mirrors"
    Write-Host "4) Point a project's gradle-wrapper at a distribution mirror"
    Write-Host "5) Restore a project's gradle-wrapper to official"
    Write-Host "6) Set Gradle proxy (gradle.properties)"
    Write-Host "7) Remove Gradle proxy"
    Write-Host "8) Maven central mirror (.m2\settings.xml)"
    Write-Host "9) Remove Maven central mirror"
    Write-Host "10) Set Flutter pub mirror (PUB_HOSTED_URL)"
    Write-Host "11) Remove Flutter pub mirror"
    Write-Host "12) Clean old backups"
    Write-Host "t) Test mirror reachability"
    Write-Host "0) Exit"
    $MAIN_CHOICE = Read-Host "Your choice [0-12, t]"
    switch ($MAIN_CHOICE) {
        '1' { Show-Status }
        '2' { Install-Mirrors }
        '3' { Remove-Mirrors }
        '4' { Set-WrapperMirror }
        '5' { Restore-WrapperOfficial }
        '6' { Enable-GradleProxy }
        '7' { Disable-GradleProxy }
        '8' { Install-MavenMirror }
        '9' { Remove-MavenMirror }
        '10' { Enable-FlutterMirror }
        '11' { Disable-FlutterMirror }
        '12' { Remove-OldBackups }
        't' { Test-Mirrors }
        '0' { Write-Host "Bye."; exit }
        default { Write-Host "Invalid choice." -ForegroundColor Red }
    }
}
