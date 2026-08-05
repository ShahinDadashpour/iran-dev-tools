<#
Get (Windows) - download the latest version of common dev tools in one command.
Resolves the newest release from each tool's official source, follows redirects
to the real file, downloads with curl.exe and resume support (a dropped
connection continues where it stopped - re-run the same choice), and prints the
SHA-256 of the finished file. curl.exe honors HTTP_PROXY/HTTPS_PROXY from the
environment, which matters for the sources that reject Iranian IPs - those
entries are marked and the script reminds you to turn the proxy on first.
Files land in the current directory.
Usage: powershell -ExecutionPolicy Bypass -File get.ps1
#>

if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
    Write-Host "curl.exe is required but not found (ships with Windows 10 1803+ / Windows 11)." -ForegroundColor Red
    exit 1
}

# Entries are grouped by Cat and the menu prints a header whenever it changes,
# so the array order IS the menu order - keep new tools next to their
# category's existing entries.
$Tools = @(
    @{ Name = 'Node.js (LTS, msi)';              Resolver = 'Resolve-Node';     Iran = $false; Cat = 'Languages & runtimes'
       Hint = 'Double-click the .msi to install (or: msiexec /i <file>)'; Sha = 'Get-NodeSha' }
    @{ Name = 'Go (msi)';                        Resolver = 'Resolve-Go';       Iran = $true;  Cat = 'Languages & runtimes'
       Hint = 'Double-click the .msi to install (or: msiexec /i <file>)'; Sha = 'Get-GoSha' }
    @{ Name = 'Java JDK (Temurin LTS, msi)';     Resolver = 'Resolve-Jdk';      Iran = $false; Cat = 'Languages & runtimes'
       Hint = 'Double-click the .msi to install (or: msiexec /i <file>)'; Sha = 'Get-JdkSha' }
    @{ Name = 'Maven (zip)';                     Resolver = 'Resolve-Maven';    Iran = $false; Cat = 'Languages & runtimes'
       Hint = 'Extract to C:\dev, add apache-maven-<ver>\bin to your PATH (needs a JDK)'; Sha = 'Get-MavenSha' }
    @{ Name = 'Gradle (zip)';                    Resolver = 'Resolve-Gradle';   Iran = $false; Cat = 'Languages & runtimes'
       Hint = 'Extract to C:\dev, add gradle-<ver>\bin to your PATH (needs a JDK)'; Sha = 'Get-GradleSha' }
    @{ Name = 'PHP (nts x64 zip)';               Resolver = 'Resolve-Php';      Iran = $false; Cat = 'Languages & runtimes'
       Hint = 'Extract to C:\php and add that folder to your PATH' }
    @{ Name = 'Python (installer)';              Resolver = 'Resolve-Python';   Iran = $false; Cat = 'Languages & runtimes' }
    @{ Name = 'Flutter SDK (zip)';               Resolver = 'Resolve-Flutter';  Iran = $true;  Cat = 'Languages & runtimes'
       Hint = 'Extract to a path without spaces (e.g. C:\dev, NOT Program Files), add flutter\bin to your PATH'; Sha = 'Get-FlutterSha' }
    @{ Name = 'VS Code (user installer)';        Resolver = 'Resolve-VsCode';   Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'IntelliJ IDEA Community (exe)';   Resolver = 'Resolve-IdeaCE';   Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'PhpStorm (exe)';                  Resolver = 'Resolve-PhpStorm'; Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'WebStorm (exe)';                  Resolver = 'Resolve-WebStorm'; Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'PyCharm Community (exe)';         Resolver = 'Resolve-PyCharm';  Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'Android Studio (zip)';            Resolver = 'Resolve-AndroidStudio'; Iran = $true; Cat = 'Editors & IDEs'
       Hint = 'Extract the zip, then run android-studio\bin\studio64.exe' }
    @{ Name = 'JetBrains Toolbox (installer)';   Resolver = 'Resolve-Toolbox';  Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'Zed (installer)';                 Resolver = 'Resolve-Zed';      Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'Sublime Text (setup exe)';        Resolver = 'Resolve-Sublime';  Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'Cursor (user installer)';         Resolver = 'Resolve-Cursor';   Iran = $true;  Cat = 'Editors & IDEs' }
    @{ Name = 'Eclipse IDE installer (exe)';     Resolver = 'Resolve-Eclipse';  Iran = $true;  Cat = 'Editors & IDEs' }
    @{ Name = 'Atom (installer, discontinued)';  Resolver = 'Resolve-Atom';     Iran = $false; Cat = 'Editors & IDEs' }
    @{ Name = 'v2rayN (zip, self-contained)';    Resolver = 'Resolve-V2rayN';   Iran = $false; Cat = 'VPN & proxy'
       Hint = 'Extract anywhere and run v2rayN.exe - self-contained, no install step' }
    @{ Name = 'Hiddify (installer)';             Resolver = 'Resolve-Hiddify';  Iran = $false; Cat = 'VPN & proxy' }
    @{ Name = 'sing-box (zip)';                  Resolver = 'Resolve-Singbox';  Iran = $false; Cat = 'VPN & proxy'
       Hint = 'Extract anywhere; sing-box.exe is a single CLI binary (add the folder to PATH if you like)' }
    @{ Name = 'nekoray (zip, discontinued)';     Resolver = 'Resolve-Nekoray';  Iran = $false; Cat = 'VPN & proxy'
       Hint = 'Extract anywhere and run nekoray.exe - self-contained, no install step' }
    @{ Name = 'Google Chrome (msi)';             Resolver = 'Resolve-Chrome';   Iran = $false; Cat = 'Browsers'
       Hint = 'Double-click the .msi to install (or: msiexec /i <file>)' }
    @{ Name = 'Firefox (installer)';             Resolver = 'Resolve-Firefox';  Iran = $false; Cat = 'Browsers' }
    @{ Name = 'Brave Browser (installer)';       Resolver = 'Resolve-Brave';    Iran = $false; Cat = 'Browsers' }
    @{ Name = 'DBeaver CE (installer)';          Resolver = 'Resolve-DBeaver';  Iran = $false; Cat = 'Databases, servers & APIs' }
    @{ Name = 'Beekeeper Studio (installer)';    Resolver = 'Resolve-Beekeeper'; Iran = $false; Cat = 'Databases, servers & APIs' }
    @{ Name = 'MongoDB Compass (installer)';     Resolver = 'Resolve-Compass';  Iran = $false; Cat = 'Databases, servers & APIs' }
    @{ Name = 'pgAdmin 4 (installer)';           Resolver = 'Resolve-PgAdmin';  Iran = $false; Cat = 'Databases, servers & APIs' }
    @{ Name = 'Postman (installer)';             Resolver = 'Resolve-Postman';  Iran = $false; Cat = 'Databases, servers & APIs' }
    @{ Name = 'Bruno (installer)';               Resolver = 'Resolve-Bruno';    Iran = $false; Cat = 'Databases, servers & APIs' }
    @{ Name = 'Insomnia (installer)';            Resolver = 'Resolve-Insomnia'; Iran = $false; Cat = 'Databases, servers & APIs' }
    @{ Name = 'XAMPP (installer)';               Resolver = 'Resolve-Xampp';    Iran = $true;  Cat = 'Databases, servers & APIs' }
    @{ Name = 'Docker Desktop (installer)';      Resolver = 'Resolve-Docker';   Iran = $true;  Cat = 'Databases, servers & APIs' }
    @{ Name = 'Git for Windows (installer)';     Resolver = 'Resolve-Git';      Iran = $false; Cat = 'Terminal & CLI' }
    @{ Name = 'GitHub CLI (msi)';                Resolver = 'Resolve-Gh';       Iran = $false; Cat = 'Terminal & CLI'
       Hint = 'Double-click the .msi to install (or: msiexec /i <file>)'; Sha = 'Get-GhSha' }
    @{ Name = 'Tabby terminal (installer)';      Resolver = 'Resolve-Tabby';    Iran = $false; Cat = 'Terminal & CLI' }
    @{ Name = 'Bitvise SSH Client (installer)';  Resolver = 'Resolve-Bitvise';  Iran = $false; Cat = 'Terminal & CLI' }
    @{ Name = 'Android platform-tools (zip)';    Resolver = 'Resolve-Adb';      Iran = $true;  Cat = 'Terminal & CLI'
       Hint = 'Extract to C:\Android, add platform-tools to your PATH (adb, fastboot)' }
    @{ Name = 'Telegram Desktop (installer)';    Resolver = 'Resolve-Telegram'; Iran = $true;  Cat = 'Other apps' }
    @{ Name = 'Slack (installer)';               Resolver = 'Resolve-Slack';    Iran = $false; Cat = 'Other apps' }
    @{ Name = 'Discord (installer)';             Resolver = 'Resolve-Discord';  Iran = $true;  Cat = 'Other apps' }
    @{ Name = 'Bitwarden (installer)';           Resolver = 'Resolve-Bitwarden'; Iran = $false; Cat = 'Other apps' }
    @{ Name = 'Obsidian (installer)';            Resolver = 'Resolve-Obsidian'; Iran = $false; Cat = 'Other apps' }
    @{ Name = '7-Zip (installer)';               Resolver = 'Resolve-SevenZip'; Iran = $false; Cat = 'Other apps' }
    @{ Name = 'WinRAR (installer, trialware)';   Resolver = 'Resolve-WinRAR';   Iran = $false; Cat = 'Other apps' }
)

function Resolve-Node {
    # entries with a non-false "lts" field are LTS releases, newest first;
    # /dist/latest/ would give the *current* line, not LTS.
    try {
        $r = Invoke-RestMethod -Uri "https://nodejs.org/dist/index.json" -TimeoutSec 30
        $lts = $r | Where-Object { $_.lts } | Select-Object -First 1
        if (-not $lts) { return $null }
        return "https://nodejs.org/dist/$($lts.version)/node-$($lts.version)-x64.msi"
    } catch { return $null }
}

function Resolve-Go {
    try {
        $r = Invoke-RestMethod -Uri "https://go.dev/dl/?mode=json" -TimeoutSec 30
        $ver = $r[0].version
        if (-not $ver) { return $null }
        return "https://go.dev/dl/$ver.windows-amd64.msi"
    } catch { return $null }
}

function Resolve-VsCode {
    return "https://update.code.visualstudio.com/latest/win32-x64-user/stable"
}

function Get-GitHubLatestAsset {
    param([string]$Repo, [string]$Pattern)
    try {
        $r = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -TimeoutSec 30
        return ($r.assets | Where-Object { $_.name -match $Pattern } | Select-Object -First 1).browser_download_url
    } catch { return $null }
}

function Get-JetBrainsWindowsLink {
    param([string]$Code)
    try {
        $r = Invoke-RestMethod -Uri "https://data.services.jetbrains.com/products/releases?code=$Code&latest=true&type=release" -TimeoutSec 30
        return $r.$Code[0].downloads.windows.link
    } catch { return $null }
}

function Resolve-Git {
    return Get-GitHubLatestAsset -Repo 'git-for-windows/git' -Pattern '^Git-.*-64-bit\.exe$'
}

function Resolve-Docker {
    return "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe"
}

function Resolve-DBeaver {
    return "https://dbeaver.io/files/dbeaver-ce-latest-x86_64-setup.exe"
}

function Resolve-Postman {
    return "https://dl.pstmn.io/download/latest/win64"
}

function Resolve-Bruno {
    # bruno_<ver>_arm64_win.exe and a .blockmap ship in the same release.
    return Get-GitHubLatestAsset -Repo 'usebruno/bruno' -Pattern '_x64_win\.exe$'
}

function Resolve-Insomnia {
    # Insomnia.Core-nsis-<ver>.exe ships in the same release - the [\d.]+ after
    # the dash keeps this on the plain installer.
    return Get-GitHubLatestAsset -Repo 'Kong/insomnia' -Pattern '^Insomnia\.Core-[\d.]+\.exe$'
}

function Resolve-Beekeeper {
    # -portable.exe and a .blockmap ship in the same release.
    return Get-GitHubLatestAsset -Repo 'beekeeper-studio/beekeeper-studio' -Pattern '^Beekeeper-Studio-Setup-[\d.]+\.exe$'
}

function Resolve-Compass {
    # The download-center feed lists the readonly and isolated editions plus the
    # next beta alongside the stable build; only the stable one has a plain
    # numeric _id. The download URL is predictable from that version.
    try {
        $r = Invoke-RestMethod -Uri "https://info-mongodb-com.s3.amazonaws.com/com-download-center/compass.json" -TimeoutSec 30
        $v = @($r.versions._id | Where-Object { $_ -match '^\d+\.\d+\.\d+$' } | Sort-Object { [version]$_ } | Select-Object -Last 1)[0]
        if (-not $v) { return $null }
        return "https://downloads.mongodb.com/compass/mongodb-compass-$v-win32-x64.exe"
    } catch { return $null }
}

function Resolve-PgAdmin {
    # Windows-only: postgresql.org's FTP carries no linux directory, since
    # pgAdmin ships Linux through its own apt/yum repo.
    try {
        $html = Invoke-RestMethod -Uri "https://ftp.postgresql.org/pub/pgadmin/pgadmin4/" -TimeoutSec 30
        $vers = @([regex]::Matches("$html", 'href="v([0-9.]+)/"') | ForEach-Object { $_.Groups[1].Value })
        $v = ($vers | Sort-Object { [version]$_ } | Select-Object -Last 1)
        if (-not $v) { return $null }
        return "https://ftp.postgresql.org/pub/pgadmin/pgadmin4/v$v/windows/pgadmin4-$v-x64.exe"
    } catch { return $null }
}

function Resolve-Telegram {
    return "https://telegram.org/dl/desktop/win64"
}

function Resolve-Toolbox {
    try {
        $r = Invoke-RestMethod -Uri "https://data.services.jetbrains.com/products/releases?code=TBA&latest=true&type=release" -TimeoutSec 30
        return $r.TBA[0].downloads.windows.link
    } catch { return $null }
}

function Resolve-Chrome {
    return "https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi"
}

# Adoptium: newest LTS, then that release's Windows .msi installer entry -
# the same object pairs the link with its official checksum.
function Get-AdoptiumInstaller {
    try {
        $lts = (Invoke-RestMethod -Uri "https://api.adoptium.net/v3/info/available_releases" -TimeoutSec 30).most_recent_lts
        $r = Invoke-RestMethod -Uri "https://api.adoptium.net/v3/assets/latest/$lts/hotspot?os=windows&architecture=x64&image_type=jdk" -TimeoutSec 30
        return @($r)[0].binary.installer
    } catch { return $null }
}
function Resolve-Jdk { return (Get-AdoptiumInstaller).link }
function Get-JdkSha { return (Get-AdoptiumInstaller).checksum }

function Get-MavenVersion {
    # GitHub releases/latest can return an RC (hit live: maven-3.10.0-rc-1);
    # dlcdn only carries real releases, so parse its directory listing.
    try {
        $html = Invoke-RestMethod -Uri "https://dlcdn.apache.org/maven/maven-3/" -TimeoutSec 30
        $vers = @([regex]::Matches($html, 'href="(3\.[0-9.]+)/"') | ForEach-Object { $_.Groups[1].Value })
        return ($vers | Sort-Object { [version]$_ } | Select-Object -Last 1)
    } catch { return $null }
}
function Resolve-Maven {
    $v = Get-MavenVersion
    if (-not $v) { return $null }
    return "https://dlcdn.apache.org/maven/maven-3/$v/binaries/apache-maven-$v-bin.zip"
}
function Get-MavenSha {
    param([string]$Url)
    try {
        $t = Invoke-RestMethod -Uri "$Url.sha512" -TimeoutSec 30
        return ([regex]::Match("$t", '[a-f0-9]{128}')).Value
    } catch { return $null }
}

function Resolve-Gradle {
    # The zip is cross-platform; versions/current pairs URL and checksum.
    try { return (Invoke-RestMethod -Uri "https://services.gradle.org/versions/current" -TimeoutSec 30).downloadUrl } catch { return $null }
}
function Get-GradleSha {
    try { return (Invoke-RestMethod -Uri "https://services.gradle.org/versions/current" -TimeoutSec 30).checksum } catch { return $null }
}

function Resolve-Sublime {
    # The download page carries the build number in the Linux .deb link; the
    # same number names every platform's file.
    try {
        $html = Invoke-RestMethod -Uri "https://www.sublimetext.com/download" -TimeoutSec 30
        $b = ([regex]::Match("$html", 'sublime-text_build-([0-9]+)_amd64\.deb')).Groups[1].Value
        if (-not $b) { return $null }
        return "https://download.sublimetext.com/sublime_text_build_${b}_x64_setup.exe"
    } catch { return $null }
}

function Resolve-Cursor {
    try {
        $r = Invoke-RestMethod -Uri "https://www.cursor.com/api/download?platform=win32-x64-user&releaseTrack=stable" -TimeoutSec 30
        return $r.downloadUrl
    } catch { return $null }
}

function Resolve-Hiddify {
    return Get-GitHubLatestAsset -Repo 'hiddify/hiddify-app' -Pattern '^Hiddify-Windows-Setup-x64\.exe$'
}

function Resolve-Singbox {
    return Get-GitHubLatestAsset -Repo 'SagerNet/sing-box' -Pattern 'windows-amd64\.zip$'
}

function Resolve-Bitvise {
    return "https://dl.bitvise.com/BvSshClient-Inst.exe"
}

function Resolve-Adb {
    return "https://dl.google.com/android/repository/platform-tools-latest-windows.zip"
}

function Resolve-Slack {
    return "https://slack.com/ssb/download-win64"
}

function Resolve-Discord {
    return "https://discord.com/api/download?platform=win"
}

function Get-NodeSha {
    param([string]$Url)
    try {
        $base = $Url.Substring(0, $Url.LastIndexOf('/'))
        $name = $Url.Substring($Url.LastIndexOf('/') + 1)
        $t = Invoke-RestMethod -Uri "$base/SHASUMS256.txt" -TimeoutSec 30
        return ([regex]::Match("$t", "([a-f0-9]{64})\s+$([regex]::Escape($name))")).Groups[1].Value
    } catch { return $null }
}

function Get-GoSha {
    param([string]$Url)
    try {
        $name = $Url.Substring($Url.LastIndexOf('/') + 1)
        $r = Invoke-RestMethod -Uri "https://go.dev/dl/?mode=json" -TimeoutSec 30
        return ($r[0].files | Where-Object { $_.filename -eq $name } | Select-Object -First 1).sha256
    } catch { return $null }
}

function Get-FlutterSha {
    param([string]$Url)
    try {
        $r = Invoke-RestMethod -Uri "https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json" -TimeoutSec 30
        $rel = $r.releases | Where-Object { $Url.EndsWith($_.archive) } | Select-Object -First 1
        return $rel.sha256
    } catch { return $null }
}

function Resolve-IdeaCE { return Get-JetBrainsWindowsLink -Code 'IIC' }
function Resolve-PhpStorm { return Get-JetBrainsWindowsLink -Code 'PS' }
function Resolve-PyCharm { return Get-JetBrainsWindowsLink -Code 'PCC' }

function Resolve-Zed {
    # Zed-aarch64.exe also exists in the same release - anchor to x86_64.
    return Get-GitHubLatestAsset -Repo 'zed-industries/zed' -Pattern '^Zed-x86_64\.exe$'
}

function Resolve-Eclipse {
    # Stable "latest" path for the Eclipse Installer (bundled JRE).
    return "https://download.eclipse.org/oomph/products/latest/eclipse-inst-jre-win64.exe"
}

function Resolve-Atom {
    # Upstream sunset Dec 2022; the archived repo still serves the last release.
    return Get-GitHubLatestAsset -Repo 'atom/atom' -Pattern '^AtomSetup-x64\.exe$'
}
function Resolve-WebStorm { return Get-JetBrainsWindowsLink -Code 'WS' }

function Resolve-Php {
    try {
        $r = Invoke-RestMethod -Uri "https://windows.php.net/downloads/releases/releases.json" -TimeoutSec 30
        $best = @($r.PSObject.Properties.Name | Sort-Object { [version]$_ } -Descending)[0]
        $b = $r.$best
        $key = @($b.PSObject.Properties.Name | Where-Object { $_ -like 'nts-*-x64' })[0]
        if (-not $key) { return $null }
        return "https://windows.php.net/downloads/releases/$($b.$key.zip.path)"
    } catch { return $null }
}

function Resolve-Python {
    # python.org has no machine-readable "latest" feed; endoflife.date tracks it
    try {
        $r = Invoke-RestMethod -Uri "https://endoflife.date/api/python.json" -TimeoutSec 30
        $v = $r[0].latest
        if (-not $v) { return $null }
        return "https://www.python.org/ftp/python/$v/python-$v-amd64.exe"
    } catch { return $null }
}

function Resolve-Firefox {
    return "https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=en-US"
}

function Resolve-Brave {
    # StandaloneSetup is the full offline installer; BraveBrowserSetup.exe is an online stub
    return Get-GitHubLatestAsset -Repo 'brave/brave-browser' -Pattern '^BraveBrowserStandaloneSetup\.exe$'
}

function Resolve-Bitwarden {
    # bitwarden/clients releases several products from one repo; "latest" may be
    # a browser/CLI release, so scan the list for the newest desktop- tag.
    try {
        $r = Invoke-RestMethod -Uri "https://api.github.com/repos/bitwarden/clients/releases?per_page=20" -TimeoutSec 30
        $rel = $r | Where-Object { $_.tag_name -like 'desktop-*' } | Select-Object -First 1
        if (-not $rel) { return $null }
        return ($rel.assets | Where-Object { $_.name -match '^Bitwarden-Installer-[\d.]+\.exe$' } | Select-Object -First 1).browser_download_url
    } catch { return $null }
}

function Resolve-Obsidian {
    return Get-GitHubLatestAsset -Repo 'obsidianmd/obsidian-releases' -Pattern '^Obsidian-[\d.]+\.exe$'
}

function Resolve-Gh {
    return Get-GitHubLatestAsset -Repo 'cli/cli' -Pattern 'windows_amd64\.msi$'
}
function Get-GhSha {
    param([string]$Url)
    try {
        # checksums.txt sits in the same release, named with the version.
        $base = $Url.Substring(0, $Url.LastIndexOf('/'))
        $name = $Url.Substring($Url.LastIndexOf('/') + 1)
        $ver = ([regex]::Match($name, '\d+\.\d+\.\d+')).Value
        if (-not $ver) { return $null }
        $t = Invoke-RestMethod -Uri "$base/gh_$ver`_checksums.txt" -TimeoutSec 30
        return ([regex]::Match("$t", "([a-f0-9]{64})\s+$([regex]::Escape($name))")).Groups[1].Value
    } catch { return $null }
}
function Resolve-SevenZip {
    try {
        # The download page lists the newest version first and keeps older ones
        # below it, so the first match is the current release.
        $p = Invoke-RestMethod -Uri 'https://www.7-zip.org/download.html' -TimeoutSec 30
        $f = ([regex]::Match("$p", '7z\d+-x64\.exe')).Value
        if (-not $f) { return $null }
        return "https://www.7-zip.org/a/$f"
    } catch { return $null }
}
function Resolve-WinRAR {
    try {
        $p = Invoke-RestMethod -Uri 'https://www.rarlab.com/download.htm' -TimeoutSec 30
        $f = ([regex]::Match("$p", 'winrar-x64-\d+\.exe')).Value
        if (-not $f) { return $null }
        return "https://www.rarlab.com/rar/$f"
    } catch { return $null }
}
function Resolve-Tabby {
    return Get-GitHubLatestAsset -Repo 'Eugeny/tabby' -Pattern 'setup-x64\.exe$'
}

function Resolve-Xampp {
    try {
        $r = Invoke-RestMethod -Uri "https://sourceforge.net/projects/xampp/best_release.json" -TimeoutSec 30
        $u = $r.platform_releases.windows.url
        if (-not $u) { return $null }
        return ($u -replace '^http://', 'https://')
    } catch { return $null }
}

function Resolve-V2rayN {
    return Get-GitHubLatestAsset -Repo '2dust/v2rayN' -Pattern '^v2rayN-windows-64-desktop\.zip$'
}

function Resolve-Nekoray {
    return Get-GitHubLatestAsset -Repo 'MatsuriDayo/nekoray' -Pattern 'windows64\.zip$'
}

function Resolve-AndroidStudio {
    $html = & curl.exe -fsSL -m 30 "https://developer.android.com/studio" 2>$null
    if (-not $html) { return $null }
    $m = [regex]::Match(($html -join "`n"), 'ide-zips/[^"]*-windows\.zip')
    if (-not $m.Success) { return $null }
    return "https://dl.google.com/dl/android/studio/$($m.Value)"
}

function Resolve-Flutter {
    try {
        $r = Invoke-RestMethod -Uri "https://storage.googleapis.com/flutter_infra_release/releases/releases_windows.json" -TimeoutSec 30
        $h = $r.current_release.stable
        $rel = $r.releases | Where-Object { $_.hash -eq $h -and $_.channel -eq 'stable' } | Select-Object -First 1
        if (-not $rel) { return $null }
        return "$($r.base_url)/$($rel.archive)"
    } catch { return $null }
}

function Format-Size {
    param([long]$Bytes)
    if ($Bytes -le 0) { return "unknown size" }
    if ($Bytes -ge 1MB) { return "{0:N0} MB" -f ($Bytes / 1MB) }
    return "{0:N0} KB" -f ($Bytes / 1KB)
}

function Test-OfficialSum {
    param([string]$File, [string]$Expected)
    $algo = if ($Expected.Length -eq 128) { 'SHA512' } else { 'SHA256' }
    $actual = (Get-FileHash $File -Algorithm $algo).Hash.ToLower()
    if ($actual -eq $Expected.ToLower()) {
        Write-Host "  $algo verified against the official checksum" -ForegroundColor Green
    } else {
        Write-Host "  $algo MISMATCH against the official checksum!" -ForegroundColor Red
        Write-Host "  expected: $Expected" -ForegroundColor Red
        Write-Host "  got:      $actual" -ForegroundColor Red
        Write-Host "  The file is corrupt or tampered with - delete it and re-download." -ForegroundColor Red
    }
}

function Invoke-Download {
    param([string]$Url, [string]$Expected = '')
    $script:DlOk = $false
    Write-Host "Resolving final URL..."
    $final = & curl.exe -fsIL -m 30 -o NUL -w "%{url_effective}" $Url 2>$null
    if (-not $final) { $final = $Url }
    $size = 0
    $file = $null
    $headers = & curl.exe -fsIL -m 30 $final 2>$null
    if ($headers) {
        $cl = @($headers | Where-Object { $_ -match '^content-length:\s*(\d+)' } | ForEach-Object { [long]$Matches[1] })
        if ($cl.Count -gt 0) { $size = $cl[-1] }
        # Content-Disposition wins: GitHub asset redirects end in an opaque
        # UUID path, with the real filename only in this header.
        $cd = @($headers | Where-Object { $_ -match '(?i)^content-disposition:.*filename="?([^";]+)' } | ForEach-Object { $Matches[1].Trim() })
        if ($cd.Count -gt 0) { $file = $cd[-1] }
    }
    if (-not $file) {
        $file = ([uri]$final).Segments[-1] -replace '/', ''
        $file = [uri]::UnescapeDataString($file)
    }
    if (-not $file) { $file = "download.bin" }
    Write-Host "  URL:  $final"
    Write-Host "  File: $file  ($(Format-Size $size))"
    if ((Test-Path $file) -and $size -gt 0 -and (Get-Item $file).Length -eq $size) {
        Write-Host "Already fully downloaded: $((Get-Item $file).FullName)" -ForegroundColor Green
        Write-Host "  SHA-256: $((Get-FileHash $file -Algorithm SHA256).Hash)"
        if ($Expected) { Test-OfficialSum -File $file -Expected $Expected }
        $script:DlOk = $true
        return
    }
    & curl.exe -fL -C - --retry 3 --retry-delay 2 -o $file $final
    $rc = $LASTEXITCODE
    if ($rc -eq 33 -and (Test-Path $file)) {
        Write-Host "File was already complete." -ForegroundColor Green
        $rc = 0
    }
    if ($rc -ne 0) {
        Write-Host "Download failed (curl exit $rc). Re-running the same choice resumes" -ForegroundColor Red
        Write-Host "from where it stopped. If the host rejects your IP, turn your proxy on first." -ForegroundColor Red
        return
    }
    Write-Host "Saved: $((Get-Item $file).FullName)" -ForegroundColor Green
    Write-Host "  SHA-256: $((Get-FileHash $file -Algorithm SHA256).Hash)"
    if ($Expected) { Test-OfficialSum -File $file -Expected $Expected }
    $script:DlOk = $true
}

# One probe per distinct download host, so you can see up front which sources
# need the proxy. curl.exe honors HTTP_PROXY/HTTPS_PROXY from the environment,
# so this tests whatever path a real download would take.
function Invoke-TestMenu {
    Write-Host "Testing download sources (proxy env vars honored, if set)..." -ForegroundColor Cyan
    $targets = @(
        'https://nodejs.org'
        'https://go.dev'
        'https://update.code.visualstudio.com/api/releases/stable'
        'https://dbeaver.io'
        'https://dl.pstmn.io'
        'https://telegram.org'
        'https://download.jetbrains.com'
        'https://api.github.com'
        'https://dl.google.com'
        'https://storage.googleapis.com'
        'https://download.mozilla.org'
        'https://download.eclipse.org'
        'https://dlcdn.apache.org'
        'https://services.gradle.org'
        'https://download.sublimetext.com'
        'https://downloads.cursor.com'
        'https://downloads.slack-edge.com'
        'https://discord.com'
        'https://downloads.mongodb.com'
        'https://www.7-zip.org'
        'https://www.rarlab.com'
        'https://ftp.postgresql.org'
        'https://dl.bitvise.com'
        'https://downloads.sourceforge.net'
        'https://desktop.docker.com'
        'https://windows.php.net'
        'https://www.python.org'
    )
    foreach ($url in $targets) {
        $res = & curl.exe -sS -m 10 -o NUL -w "%{http_code} %{time_total}" $url 2>$null
        $parts = "$res" -split ' '
        if ($parts.Count -ge 2 -and $parts[0] -ne '000' -and $parts[0]) {
            Write-Host ("  {0,-45} reachable   {1}s  (HTTP {2})" -f $url, $parts[1], $parts[0]) -ForegroundColor Green
        } else {
            Write-Host ("  {0,-45} unreachable" -f $url) -ForegroundColor Red
        }
    }
}

function Invoke-FetchTool {
    param([hashtable]$Tool)
    Write-Host ""
    Write-Host $Tool.Name -ForegroundColor Cyan
    if ($Tool.Iran) {
        Write-Host "This source rejects Iranian IPs. If the download 403s, enable your proxy" -ForegroundColor Yellow
        Write-Host "first (proxy-switch -> shell env), then re-run in a new window." -ForegroundColor Yellow
    }
    Write-Host "Finding the latest version..."
    $url = & $Tool.Resolver
    if (-not $url) {
        Write-Host "Could not resolve the latest version. The source may be unreachable from" -ForegroundColor Red
        Write-Host "your network - try again with the proxy enabled." -ForegroundColor Red
        return
    }
    $expected = ''
    if ($Tool.Sha) {
        Write-Host "Fetching the official checksum..."
        $expected = "$(& $Tool.Sha $url)"
        if ($expected -notmatch '^[a-f0-9]{64}$' -and $expected -notmatch '^[a-f0-9]{128}$') {
            $expected = ''
            Write-Host "Could not fetch the official checksum - downloading without verification." -ForegroundColor Yellow
        }
    }
    Invoke-Download -Url $url -Expected $expected
    if ($script:DlOk -and $Tool.Hint) {
        Write-Host ""
        Write-Host "To install:" -ForegroundColor Cyan
        Write-Host "  $($Tool.Hint)"
    }
}

while ($true) {
    Write-Host ""
    Write-Host "Get - dev tool downloader" -ForegroundColor Cyan
    Write-Host "=========================" -ForegroundColor Cyan
    $prevCat = ''
    for ($i = 0; $i -lt $Tools.Count; $i++) {
        if ($Tools[$i].Cat -ne $prevCat) {
            Write-Host ""
            Write-Host $Tools[$i].Cat -ForegroundColor White
            $prevCat = $Tools[$i].Cat
        }
        if ($Tools[$i].Iran) {
            Write-Host ("  {0,2}) {1,-32} " -f ($i + 1), $Tools[$i].Name) -NoNewline
            Write-Host "(needs proxy from Iran)" -ForegroundColor Yellow
        } else {
            Write-Host ("  {0,2}) {1}" -f ($i + 1), $Tools[$i].Name)
        }
    }
    Write-Host ""
    Write-Host "t) Test source reachability"
    Write-Host "0) Exit"
    $CHOICE = Read-Host "Your choice [0-$($Tools.Count),t]"
    if ($CHOICE -eq '0') { Write-Host "Bye."; exit }
    if ($CHOICE -eq 't' -or $CHOICE -eq 'T') {
        Invoke-TestMenu
    } elseif ($CHOICE -match '^\d+$' -and [int]$CHOICE -ge 1 -and [int]$CHOICE -le $Tools.Count) {
        Invoke-FetchTool -Tool $Tools[[int]$CHOICE - 1]
        # Pause before redrawing the menu, so the install hint and SHA-256
        # don't scroll out of view.
        Write-Host ""
        Write-Host "1) Download another tool"
        Write-Host "0) Exit"
        $next = Read-Host "Your choice [0-1]"
        if ($next -eq '0') { Write-Host "Bye."; exit }
    } else {
        Write-Host "Invalid choice." -ForegroundColor Red
    }
}
