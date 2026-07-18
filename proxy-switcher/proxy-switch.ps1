<#
Proxy Switch (Windows) - one place to turn a local proxy on/off for every dev tool.
Detects the local proxy app (v2rayN, Nekoray, Clash, ...) by scanning common ports
and verifying each with curl.exe, then applies or removes it for: User-scope shell
env vars (curl.exe, most CLI tools, go, cargo, flutter), the WinINET system proxy
(Edge, installers, .NET apps), git, npm, pip, yarn (classic v1), VS Code
(settings.json), Gradle (gradle.properties), Maven (settings.xml), any installed
JetBrains IDE / Android Studio (proxy.settings.xml, auto-discovered), NuGet.Config,
SSH (ProxyCommand for github.com/gitlab.com/etc, needs ncat or corkscrew), the
Docker CLI client, and (as instructions only) Docker Desktop's own proxy, since
it has no systemd-style drop-in on Windows. Also offers to push the proxy into
a WSL distro's ~/.bashrc.
No admin/UAC needed anywhere.
Usage: powershell -ExecutionPolicy Bypass -File proxy-switch.ps1
#>

if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
    Write-Host "curl.exe is required but not found (ships with Windows 10 1803+ / Windows 11)." -ForegroundColor Red
    exit 1
}

$ConfigDir  = Join-Path $env:APPDATA 'proxy-switch'
$ConfigFile = Join-Path $ConfigDir 'config.json'
$NoProxy    = "localhost,127.0.0.1,::1,.ir"
$ProbeUrl   = "https://api.github.com"
$InetPath   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$GradleProps = "$env:USERPROFILE\.gradle\gradle.properties"
$GradleMarkS = "# >>> proxy-switch gradle >>>"
$GradleMarkE = "# <<< proxy-switch gradle <<<"
# android-fix manages the same file with its own markers - recognize and
# replace/remove its block too, so the two scripts stay in sync.
$GradleAfMarkS = "# >>> android-fix proxy >>>"
$GradleAfMarkE = "# <<< android-fix proxy <<<"
$MavenSettings = "$env:USERPROFILE\.m2\settings.xml"
$NuGetConfig = "$env:APPDATA\NuGet\NuGet.Config"
$SshConfig = "$env:USERPROFILE\.ssh\config"
$SshMarkS = "# >>> proxy-switch ssh >>>"
$SshMarkE = "# <<< proxy-switch ssh <<<"
$SshHosts = @('github.com', 'gitlab.com', 'bitbucket.org', 'codeberg.org', 'ssh.dev')
# Windows PowerShell profile (CurrentUser, all hosts). Computed from Documents
# rather than $PROFILE so it targets Windows PowerShell 5.1 even if this
# script happens to run under pwsh, and OneDrive-redirected Documents works.
$PsProfileFile  = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell\profile.ps1'
$PsProfileMarkS = "# >>> proxy-switch powershell >>>"
$PsProfileMarkE = "# <<< proxy-switch powershell <<<"

$VsEditors = @(
    @{ Name = 'VS Code';          Path = "$env:APPDATA\Code\User\settings.json" }
    @{ Name = 'VS Code Insiders'; Path = "$env:APPDATA\Code - Insiders\User\settings.json" }
    @{ Name = 'VSCodium';         Path = "$env:APPDATA\VSCodium\User\settings.json" }
)

$Candidates = @(
    @{ Port = 10809; Type = 'http';  App = 'v2rayN (http)' }
    @{ Port = 10808; Type = 'socks'; App = 'v2rayN (socks)' }
    @{ Port = 2080;  Type = 'mixed'; App = 'NekoRay' }
    @{ Port = 7890;  Type = 'mixed'; App = 'Clash / Mihomo' }
    @{ Port = 1080;  Type = 'socks'; App = 'generic SOCKS' }
    @{ Port = 8118;  Type = 'http';  App = 'Privoxy' }
    @{ Port = 9050;  Type = 'socks'; App = 'Tor' }
)

$ProxyUrl = ""
if (Test-Path $ConfigFile) {
    try { $ProxyUrl = (Get-Content $ConfigFile -Raw | ConvertFrom-Json).ProxyUrl } catch {}
}

$PipCmd = $null
foreach ($c in @('pip', 'pip3')) {
    if (Get-Command $c -ErrorAction SilentlyContinue) { $PipCmd = $c; break }
}

function Save-Config {
    if (-not (Test-Path $ConfigDir)) { New-Item -ItemType Directory -Path $ConfigDir -Force | Out-Null }
    @{ ProxyUrl = $script:ProxyUrl } | ConvertTo-Json | Set-Content -Path $ConfigFile -Encoding UTF8
}

function Test-IsSocks { $script:ProxyUrl -like 'socks*' }

function Confirm-ProxySet {
    if (-not $script:ProxyUrl) {
        Write-Host "No proxy address is set yet. Run 'Detect / set proxy address' first." -ForegroundColor Yellow
        return $false
    }
    return $true
}

function Test-ProxyPort {
    param([int]$Port, [int]$TimeoutMs = 300)
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $task = $client.ConnectAsync('127.0.0.1', $Port)
        $ok = $task.Wait($TimeoutMs) -and $client.Connected
        $client.Close()
        return $ok
    } catch { return $false }
}

function Test-ProxyUrl {
    param([string]$Url)
    $code = & curl.exe -sS -m 8 -o NUL -x $Url -w "%{http_code}" $ProbeUrl 2>$null
    return ($code -and $code -ne "000")
}

function Get-ProxyPublicIp {
    $ip = & curl.exe -sS -m 6 -x $script:ProxyUrl https://icanhazip.com 2>$null
    if ($ip) { return $ip.Trim() } else { return "unreachable" }
}

function Write-StateLine {
    param([string]$Label, [string]$Value)
    if ($Value) {
        Write-Host ("  {0,-18} on  ({1})" -f $Label, $Value) -ForegroundColor Green
    } else {
        Write-Host ("  {0,-18} off" -f $Label)
    }
}

function Get-EnvProxyState { [Environment]::GetEnvironmentVariable('HTTPS_PROXY', 'User') }

function Enable-EnvProxy {
    foreach ($name in @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY')) {
        [Environment]::SetEnvironmentVariable($name, $script:ProxyUrl, 'User')
        Set-Item -Path "Env:$name" -Value $script:ProxyUrl
    }
    [Environment]::SetEnvironmentVariable('NO_PROXY', $NoProxy, 'User')
    $env:NO_PROXY = $NoProxy
    Write-Host "Shell env proxy enabled (User scope: cmd, curl.exe, most CLI tools)." -ForegroundColor Green
    Write-Host "Applied to this session too. Other terminals already open need a restart," -ForegroundColor Yellow
    Write-Host "or run this in them (open windows don't refresh User env vars):" -ForegroundColor Yellow
    Write-Host "  `$env:HTTP_PROXY = `$env:HTTPS_PROXY = `$env:ALL_PROXY = `"$script:ProxyUrl`"; `$env:NO_PROXY = `"$NoProxy`""
    # Windows PowerShell's Invoke-WebRequest/irm (and its curl/wget aliases)
    # ignore these env vars, so cover PowerShell via its profile too.
    Enable-PsProfileProxy
}

function Disable-EnvProxy {
    foreach ($name in @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'NO_PROXY')) {
        [Environment]::SetEnvironmentVariable($name, $null, 'User')
        Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
    }
    Write-Host "Shell env proxy removed (this session included)." -ForegroundColor Green
    Write-Host "Other terminals already open need a restart, or run this in them:" -ForegroundColor Yellow
    Write-Host "  Remove-Item Env:HTTP_PROXY, Env:HTTPS_PROXY, Env:ALL_PROXY, Env:NO_PROXY -ErrorAction SilentlyContinue"
    Disable-PsProfileProxy
}

function Get-SystemProxyState {
    $enabled = (Get-ItemProperty -Path $InetPath -Name ProxyEnable -ErrorAction SilentlyContinue).ProxyEnable
    if ($enabled -eq 1) {
        return (Get-ItemProperty -Path $InetPath -Name ProxyServer -ErrorAction SilentlyContinue).ProxyServer
    }
    return ""
}

function Enable-SystemProxy {
    $bare = $script:ProxyUrl -replace '^\w+://', ''
    $server = if (Test-IsSocks) { "socks=$bare" } else { $bare }
    Set-ItemProperty -Path $InetPath -Name ProxyServer -Value $server
    Set-ItemProperty -Path $InetPath -Name ProxyOverride -Value $NoProxy
    Set-ItemProperty -Path $InetPath -Name ProxyEnable -Value 1
    Write-Host "System proxy (WinINET) enabled: $server" -ForegroundColor Green
    Write-Host "Affects apps that read the system proxy (Edge, installers, .NET WebRequest)." -ForegroundColor Yellow
}

function Disable-SystemProxy {
    Set-ItemProperty -Path $InetPath -Name ProxyEnable -Value 0
    Write-Host "System proxy (WinINET) disabled." -ForegroundColor Green
}

# Windows PowerShell 5.1's Invoke-WebRequest/irm (and its curl/wget aliases)
# ignore HTTP(S)_PROXY env vars and follow the WinINET system proxy instead.
# A profile block that sets [System.Net.WebRequest]::DefaultWebProxy scopes
# the proxy to PowerShell sessions only - no system-wide change.
function Get-PsProfileBypassRegexes {
    $re = @()
    foreach ($h in $NoProxy -split ',') {
        if ($h.StartsWith('.')) { $re += ([regex]::Escape($h) + '$') }
        else { $re += ('^' + [regex]::Escape($h) + '$') }
    }
    return $re
}

function Get-PsProfileProxyState {
    if (-not (Test-Path $PsProfileFile)) { return "" }
    if (-not (Select-String -Path $PsProfileFile -SimpleMatch $PsProfileMarkS -Quiet)) { return "" }
    $m = Select-String -Path $PsProfileFile -Pattern "WebProxy\('([^']+)'" | Select-Object -First 1
    if ($m) { return $m.Matches.Groups[1].Value } else { return "on" }
}

function Remove-PsProfileProxyBlock {
    if (-not (Test-Path $PsProfileFile)) { return }
    $out = @()
    $skip = $false
    foreach ($line in @(Get-Content $PsProfileFile)) {
        if ($line -eq $PsProfileMarkS) { $skip = $true; continue }
        if ($line -eq $PsProfileMarkE) { $skip = $false; continue }
        if (-not $skip) { $out += $line }
    }
    Set-Content -Path $PsProfileFile -Value $out -Encoding UTF8
}

# The policy a NEW session will have: Process scope must be ignored, because
# this script is normally launched with -ExecutionPolicy Bypass (run.ps1 and
# the download-and-review instructions both do), which masks the real answer.
function Get-PsProfileNewSessionPolicy {
    foreach ($scope in @('MachinePolicy', 'UserPolicy', 'CurrentUser', 'LocalMachine')) {
        $p = Get-ExecutionPolicy -Scope $scope
        if ($p -ne 'Undefined') { return $p }
    }
    return 'Restricted'  # all Undefined = Restricted on Windows clients
}

function Enable-PsProfileProxy {
    if (Test-IsSocks) { Write-Host "PowerShell's WebProxy is HTTP-only - skipped. Use your proxy app's HTTP port." -ForegroundColor Yellow; return }
    $pol = Get-PsProfileNewSessionPolicy
    if ($pol -in @('Restricted', 'AllSigned')) {
        Write-Host "New PowerShell sessions run with execution policy '$pol', which blocks" -ForegroundColor Yellow
        Write-Host "profile scripts - the proxy block would only print a red error at every" -ForegroundColor Yellow
        Write-Host "PowerShell startup instead of working." -ForegroundColor Yellow
        $ans = Read-Host "Set CurrentUser policy to RemoteSigned so local scripts can run? [y/N]"
        if ($ans -eq 'y' -or $ans -eq 'Y') {
            try { Set-ExecutionPolicy -Scope CurrentUser RemoteSigned -Force } catch {}
            $pol = Get-PsProfileNewSessionPolicy
        }
        if ($pol -in @('Restricted', 'AllSigned')) {
            Write-Host "PowerShell profile part skipped (policy is still '$pol'). Invoke-WebRequest/" -ForegroundColor Yellow
            Write-Host "irm won't use the proxy; cmd and curl.exe still will via the env vars." -ForegroundColor Yellow
            return
        }
    }
    $dir = Split-Path $PsProfileFile -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (-not (Test-Path $PsProfileFile)) { New-Item -ItemType File -Path $PsProfileFile -Force | Out-Null }
    Remove-PsProfileProxyBlock
    $bypassRe = Get-PsProfileBypassRegexes
    $bypassLit = ($bypassRe | ForEach-Object { "'$_'" }) -join ', '
    $block = @(
        $PsProfileMarkS
        "# Makes Invoke-WebRequest/irm (and every .NET web call) in Windows PowerShell"
        "# use this proxy. They ignore HTTP_PROXY env vars and would otherwise only"
        "# follow the system (WinINET) proxy."
        "[System.Net.WebRequest]::DefaultWebProxy = New-Object System.Net.WebProxy('$script:ProxyUrl', `$true, @($bypassLit))"
        $PsProfileMarkE
    )
    Add-Content -Path $PsProfileFile -Value $block -Encoding UTF8
    try { [System.Net.WebRequest]::DefaultWebProxy = New-Object System.Net.WebProxy($script:ProxyUrl, $true, $bypassRe) } catch {}
    Write-Host "PowerShell profile proxy set: Invoke-WebRequest/irm (and the curl/wget" -ForegroundColor Green
    Write-Host "aliases) now use the proxy in new Windows PowerShell sessions, and this" -ForegroundColor Green
    Write-Host "one - PowerShell-only, the system (WinINET) proxy is untouched." -ForegroundColor Green
}

function Disable-PsProfileProxy {
    if (-not (Test-Path $PsProfileFile) -or -not (Select-String -Path $PsProfileFile -SimpleMatch $PsProfileMarkS -Quiet)) {
        Write-Host "PowerShell profile proxy already off." -ForegroundColor Green
        return
    }
    Remove-PsProfileProxyBlock
    try { [System.Net.WebRequest]::DefaultWebProxy = [System.Net.WebRequest]::GetSystemWebProxy() } catch {}
    Write-Host "PowerShell profile proxy removed (new sessions; this one reset too)." -ForegroundColor Green
}

function Get-GitProxyState {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return "" }
    git config --global --get http.proxy 2>$null
}

function Enable-GitProxy {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Write-Host "git not found - skipped." -ForegroundColor Yellow; return }
    git config --global http.proxy $script:ProxyUrl
    git config --global https.proxy $script:ProxyUrl
    Write-Host "git proxy set." -ForegroundColor Green
}

function Disable-GitProxy {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return }
    git config --global --unset http.proxy 2>$null
    git config --global --unset https.proxy 2>$null
    Write-Host "git proxy removed." -ForegroundColor Green
}

function Get-NpmProxyState {
    if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { return "" }
    $v = npm config get proxy 2>$null
    if ($v -eq 'null' -or $v -eq 'undefined') { return "" }
    return $v
}

function Enable-NpmProxy {
    if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { Write-Host "npm not found - skipped." -ForegroundColor Yellow; return }
    if (Test-IsSocks) { Write-Host "npm does not support SOCKS proxies - skipped. Use your proxy app's HTTP port." -ForegroundColor Yellow; return }
    npm config set proxy $script:ProxyUrl
    npm config set https-proxy $script:ProxyUrl
    Write-Host "npm proxy set." -ForegroundColor Green
}

function Disable-NpmProxy {
    if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { return }
    npm config delete proxy 2>$null
    npm config delete https-proxy 2>$null
    Write-Host "npm proxy removed." -ForegroundColor Green
}

function Get-PipProxyState {
    if (-not $PipCmd) { return "" }
    & $PipCmd config --user get global.proxy 2>$null
}

function Enable-PipProxy {
    if (-not $PipCmd) { Write-Host "pip not found - skipped." -ForegroundColor Yellow; return }
    if (Test-IsSocks) { Write-Host "pip needs the PySocks package for SOCKS proxies - skipped. Use your proxy app's HTTP port." -ForegroundColor Yellow; return }
    & $PipCmd config --user set global.proxy $script:ProxyUrl | Out-Null
    Write-Host "pip proxy set." -ForegroundColor Green
}

function Disable-PipProxy {
    if (-not $PipCmd) { return }
    & $PipCmd config --user unset global.proxy 2>$null | Out-Null
    Write-Host "pip proxy removed." -ForegroundColor Green
}

function Get-YarnProxyState {
    if (-not (Get-Command yarn -ErrorAction SilentlyContinue)) { return "" }
    $v = yarn config get proxy 2>$null
    if ($v -eq 'null' -or $v -eq 'undefined') { return "" }
    return $v
}

function Enable-YarnProxy {
    if (-not (Get-Command yarn -ErrorAction SilentlyContinue)) { Write-Host "yarn not found - skipped." -ForegroundColor Yellow; return }
    $ver = (yarn --version 2>$null)
    if ($ver -like '1.*') {
        if (Test-IsSocks) { Write-Host "yarn v1 does not support SOCKS proxies - skipped. Use your proxy app's HTTP port." -ForegroundColor Yellow; return }
        yarn config set proxy $script:ProxyUrl 2>$null | Out-Null
        yarn config set https-proxy $script:ProxyUrl 2>$null | Out-Null
        Write-Host "yarn proxy set (immediate - no new terminal needed)." -ForegroundColor Green
    } else {
        Write-Host "yarn $ver (berry) keeps config per-project - run inside the project:" -ForegroundColor Yellow
        Write-Host "  yarn config set httpProxy $script:ProxyUrl" -ForegroundColor Yellow
        Write-Host "Skipped here." -ForegroundColor Yellow
    }
}

function Disable-YarnProxy {
    if (-not (Get-Command yarn -ErrorAction SilentlyContinue)) { return }
    if ((yarn --version 2>$null) -like '1.*') {
        yarn config delete proxy 2>$null | Out-Null
        yarn config delete https-proxy 2>$null | Out-Null
        Write-Host "yarn proxy removed." -ForegroundColor Green
    }
}

function Get-VsFound { @($VsEditors | Where-Object { Test-Path (Split-Path $_.Path -Parent) }) }

function Get-VsCodeProxyState {
    foreach ($e in (Get-VsFound)) {
        if (-not (Test-Path $e.Path)) { continue }
        try {
            $raw = Get-Content $e.Path -Raw
            if (-not $raw.Trim()) { continue }
            $v = ($raw | ConvertFrom-Json).'http.proxy'
            if ($v) { return $v }
        } catch {}
    }
    return ""
}

function Enable-VsCodeProxy {
    $found = Get-VsFound
    if ($found.Count -eq 0) { Write-Host "VS Code not found - skipped." -ForegroundColor Yellow; return }
    foreach ($e in $found) {
        $data = [PSCustomObject]@{}
        $ok = $true
        if (Test-Path $e.Path) {
            try {
                $raw = Get-Content $e.Path -Raw
                if ($raw.Trim()) { $data = $raw | ConvertFrom-Json }
            } catch {
                $ok = $false
                Write-Host "$($e.Name): could not parse settings.json (comments/trailing commas?) - add manually:" -ForegroundColor Red
                Write-Host "  `"http.proxy`": `"$script:ProxyUrl`","
            }
        }
        if (-not $ok) { continue }
        if ($data.PSObject.Properties.Name -contains 'http.proxy') { $data.'http.proxy' = $script:ProxyUrl }
        else { $data | Add-Member -NotePropertyName 'http.proxy' -NotePropertyValue $script:ProxyUrl }
        if ($data.PSObject.Properties.Name -contains 'http.proxySupport') { $data.'http.proxySupport' = 'on' }
        else { $data | Add-Member -NotePropertyName 'http.proxySupport' -NotePropertyValue 'on' }
        $data | ConvertTo-Json -Depth 10 | Set-Content -Path $e.Path -Encoding UTF8
        Write-Host "$($e.Name): proxy set." -ForegroundColor Green
    }
    Write-Host "Restart the editor windows to apply." -ForegroundColor Yellow
}

function Disable-VsCodeProxy {
    $found = Get-VsFound
    if ($found.Count -eq 0) { return }
    foreach ($e in $found) {
        if (-not (Test-Path $e.Path)) { continue }
        try {
            $data = Get-Content $e.Path -Raw | ConvertFrom-Json
            if ($data.PSObject.Properties.Name -contains 'http.proxy') { $data.PSObject.Properties.Remove('http.proxy') }
            if ($data.PSObject.Properties.Name -contains 'http.proxySupport') { $data.PSObject.Properties.Remove('http.proxySupport') }
            $data | ConvertTo-Json -Depth 10 | Set-Content -Path $e.Path -Encoding UTF8
            Write-Host "$($e.Name): proxy removed." -ForegroundColor Green
        } catch {
            Write-Host "$($e.Name): could not parse settings.json - remove the `"http.proxy`" line manually." -ForegroundColor Red
        }
    }
    Write-Host "Restart the editor windows to apply." -ForegroundColor Yellow
}

function Get-GradleProxyState {
    # Marker-independent: report the actual systemProp lines, whoever set them
    # (this script, android-fix, or by hand).
    if (-not (Test-Path $GradleProps)) { return "" }
    $h = (Select-String -Path $GradleProps -Pattern '^systemProp\.https\.proxyHost=(.*)$' | Select-Object -First 1)
    $p = (Select-String -Path $GradleProps -Pattern '^systemProp\.https\.proxyPort=(.*)$' | Select-Object -First 1)
    if ($h) { return "$($h.Matches.Groups[1].Value):$($p.Matches.Groups[1].Value)" }
    return ""
}

function Test-GradleProxyBlock {
    if (-not (Test-Path $GradleProps)) { return $false }
    if (Select-String -Path $GradleProps -SimpleMatch $GradleMarkS -Quiet) { return $true }
    return [bool](Select-String -Path $GradleProps -SimpleMatch $GradleAfMarkS -Quiet)
}

function Remove-GradleProxyBlock {
    if (-not (Test-Path $GradleProps)) { return }
    $lines = Get-Content $GradleProps
    $out = @()
    $skip = $false
    foreach ($line in $lines) {
        if ($line -eq $GradleMarkS -or $line -eq $GradleAfMarkS) { $skip = $true; continue }
        if ($line -eq $GradleMarkE -or $line -eq $GradleAfMarkE) { $skip = $false; continue }
        if (-not $skip) { $out += $line }
    }
    Set-Content -Path $GradleProps -Value $out -Encoding ASCII
}

function Enable-GradleProxy {
    if (Test-IsSocks) { Write-Host "Gradle's systemProp proxy is HTTP-only - skipped. Use your proxy app's HTTP port." -ForegroundColor Yellow; return }
    $bare = $script:ProxyUrl -replace '^\w+://', ''
    $parts = $bare -split ':', 2
    if ($parts.Count -ne 2 -or $parts[1] -notmatch '^\d+$') {
        Write-Host "Could not parse host:port from '$script:ProxyUrl' - Gradle skipped." -ForegroundColor Red
        return
    }
    $dir = Split-Path $GradleProps -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (-not (Test-Path $GradleProps)) { New-Item -ItemType File -Path $GradleProps -Force | Out-Null }
    Remove-GradleProxyBlock
    $block = @(
        $GradleMarkS
        "systemProp.http.proxyHost=$($parts[0])"
        "systemProp.http.proxyPort=$($parts[1])"
        "systemProp.https.proxyHost=$($parts[0])"
        "systemProp.https.proxyPort=$($parts[1])"
        'systemProp.http.nonProxyHosts=localhost|127.0.0.1|*.ir'
        'systemProp.https.nonProxyHosts=localhost|127.0.0.1|*.ir'
        $GradleMarkE
    )
    Add-Content -Path $GradleProps -Value $block -Encoding ASCII
    Write-Host "Gradle proxy set (takes effect on the next build; if a daemon is running: .\gradlew.bat --stop)." -ForegroundColor Green
}

function Disable-GradleProxy {
    if (-not (Test-GradleProxyBlock)) {
        if (Get-GradleProxyState) {
            Write-Host "Gradle proxy lines exist in $GradleProps but weren't added by proxy-switch or android-fix - remove them manually." -ForegroundColor Yellow
        } else {
            Write-Host "Gradle proxy already off." -ForegroundColor Green
        }
        return
    }
    Remove-GradleProxyBlock
    Write-Host "Gradle proxy removed (next build; stop a running daemon with .\gradlew.bat --stop)." -ForegroundColor Green
}

function Get-XmlChild {
    param($Node, [string]$Name)
    if (-not $Node) { return $null }
    $Node.ChildNodes | Where-Object { $_.LocalName -eq $Name } | Select-Object -First 1
}

function Save-XmlDocument {
    param($Xml, [string]$Path)
    $sw = New-Object System.IO.StringWriter
    $writer = New-Object System.Xml.XmlTextWriter($sw)
    $writer.Formatting = [System.Xml.Formatting]::Indented
    $Xml.WriteContentTo($writer)
    Set-Content -Path $Path -Value $sw.ToString() -Encoding UTF8
}

function Find-ProxySwitchProxyNodes {
    param($Proxies)
    if (-not $Proxies) { return @() }
    @($Proxies.ChildNodes | Where-Object {
        $_.LocalName -eq 'proxy' -and (Get-XmlChild $_ 'id').InnerText -eq 'proxy-switch'
    })
}

function Get-MavenProxyState {
    if (-not (Test-Path $MavenSettings)) { return "" }
    try { [xml]$xml = Get-Content $MavenSettings -Raw } catch { return "" }
    $proxies = Get-XmlChild $xml.DocumentElement 'proxies'
    $proxy = (Find-ProxySwitchProxyNodes $proxies) | Select-Object -First 1
    if (-not $proxy) { return "" }
    return "$((Get-XmlChild $proxy 'host').InnerText):$((Get-XmlChild $proxy 'port').InnerText)"
}

function Enable-MavenProxy {
    if (Test-IsSocks) { Write-Host "Maven's proxy is HTTP-only - skipped. Use your proxy app's HTTP port." -ForegroundColor Yellow; return }
    $bare = $script:ProxyUrl -replace '^\w+://', ''
    $parts = $bare -split ':', 2
    if ($parts.Count -ne 2 -or $parts[1] -notmatch '^\d+$') {
        Write-Host "Could not parse host:port from '$script:ProxyUrl' - Maven skipped." -ForegroundColor Red
        return
    }
    $dir = Split-Path $MavenSettings -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path $MavenSettings) {
        try { [xml]$xml = Get-Content $MavenSettings -Raw }
        catch { Write-Host "Could not parse $MavenSettings - fix or remove it and retry." -ForegroundColor Red; return }
    } else {
        [xml]$xml = "<settings></settings>"
    }
    $root = $xml.DocumentElement
    if (-not $root) {
        Write-Host "Could not parse $MavenSettings - missing root element - fix or remove it and retry." -ForegroundColor Red
        return
    }
    $proxies = Get-XmlChild $root 'proxies'
    if (-not $proxies) {
        $proxies = $xml.CreateElement('proxies')
        [void]$root.AppendChild($proxies)
    }
    foreach ($old in (Find-ProxySwitchProxyNodes $proxies)) { [void]$proxies.RemoveChild($old) }
    $proxy = $xml.CreateElement('proxy')
    $fields = [ordered]@{
        id = 'proxy-switch'; active = 'true'; protocol = 'http'
        host = $parts[0]; port = $parts[1]; nonProxyHosts = 'localhost|127.0.0.1|*.ir'
    }
    foreach ($k in $fields.Keys) {
        $node = $xml.CreateElement($k)
        $node.InnerText = $fields[$k]
        [void]$proxy.AppendChild($node)
    }
    [void]$proxies.AppendChild($proxy)
    Save-XmlDocument -Xml $xml -Path $MavenSettings
    Write-Host "Maven proxy set (immediate - no new terminal needed)." -ForegroundColor Green
}

function Disable-MavenProxy {
    if (-not (Test-Path $MavenSettings)) { Write-Host "Maven proxy already off." -ForegroundColor Green; return }
    try { [xml]$xml = Get-Content $MavenSettings -Raw }
    catch { Write-Host "Could not parse $MavenSettings - remove the proxy-switch <proxy> block manually." -ForegroundColor Red; return }
    $root = $xml.DocumentElement
    $proxies = Get-XmlChild $root 'proxies'
    if ($proxies) {
        foreach ($old in (Find-ProxySwitchProxyNodes $proxies)) { [void]$proxies.RemoveChild($old) }
        if ($proxies.ChildNodes.Count -eq 0) { [void]$root.RemoveChild($proxies) }
    }
    Save-XmlDocument -Xml $xml -Path $MavenSettings
    Write-Host "Maven proxy removed." -ForegroundColor Green
}

function Get-JetBrainsConfigDirs {
    $dirs = @()
    $jb = Join-Path $env:APPDATA 'JetBrains'
    if (Test-Path $jb) {
        $dirs += @(Get-ChildItem -Path $jb -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    $googleBase = Join-Path $env:APPDATA 'Google'
    if (Test-Path $googleBase) {
        $dirs += @(Get-ChildItem -Path $googleBase -Directory -Filter 'AndroidStudio*' -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
    }
    return $dirs
}

# JetBrains IDEs load proxy.settings.xml once at startup and keep everything
# in memory from then on; a normal exit flushes that in-memory state back
# over the file, silently undoing edits made while the IDE was open.
function Test-JetBrainsRunning {
    $pattern = 'idea|pycharm|phpstorm|webstorm|clion|rider|goland|rubymine|datagrip|studio64'
    return [bool](Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match $pattern })
}

function Warn-IfJetBrainsRunning {
    if (Test-JetBrainsRunning) {
        Write-Host "A JetBrains IDE / Android Studio appears to be running - it will overwrite this change with its own settings when you exit it normally. Close it fully first, then reopen after this script finishes." -ForegroundColor Yellow
    }
}

function Get-HttpConfigurableComponent {
    param($Xml, [switch]$Create)
    $root = $Xml.DocumentElement
    if (-not $root) {
        if (-not $Create) { return $null }
        $root = $Xml.CreateElement('application')
        [void]$Xml.AppendChild($root)
    }
    $comp = $root.ChildNodes | Where-Object { $_.LocalName -eq 'component' -and $_.GetAttribute('name') -eq 'HttpConfigurable' } | Select-Object -First 1
    if (-not $comp -and $Create) {
        $comp = $Xml.CreateElement('component')
        $comp.SetAttribute('name', 'HttpConfigurable')
        [void]$root.AppendChild($comp)
    }
    return $comp
}

function Get-JetBrainsOption {
    param($Comp, [string]$Name)
    if (-not $Comp) { return $null }
    $Comp.ChildNodes | Where-Object { $_.LocalName -eq 'option' -and $_.GetAttribute('name') -eq $Name } | Select-Object -First 1
}

function Set-JetBrainsOption {
    param($Xml, $Comp, [string]$Name, [string]$Value)
    $opt = Get-JetBrainsOption -Comp $Comp -Name $Name
    if (-not $opt) {
        $opt = $Xml.CreateElement('option')
        $opt.SetAttribute('name', $Name)
        [void]$Comp.AppendChild($opt)
    }
    $opt.SetAttribute('value', $Value)
}

function Get-JetBrainsProxyState {
    foreach ($dir in (Get-JetBrainsConfigDirs)) {
        $f = Join-Path $dir 'options\proxy.settings.xml'
        if (-not (Test-Path $f)) { continue }
        try { [xml]$xml = Get-Content $f -Raw } catch { continue }
        $comp = Get-HttpConfigurableComponent -Xml $xml
        $useProxy = Get-JetBrainsOption -Comp $comp -Name 'USE_HTTP_PROXY'
        if ($useProxy -and $useProxy.GetAttribute('value') -eq 'true') {
            $h = Get-JetBrainsOption -Comp $comp -Name 'PROXY_HOST'
            $p = Get-JetBrainsOption -Comp $comp -Name 'PROXY_PORT'
            return "$($h.GetAttribute('value')):$($p.GetAttribute('value'))"
        }
    }
    return ""
}

function Enable-JetBrainsProxy {
    $dirs = Get-JetBrainsConfigDirs
    if ($dirs.Count -eq 0) { Write-Host "No JetBrains IDE / Android Studio found - skipped." -ForegroundColor Yellow; return }
    Warn-IfJetBrainsRunning
    $bare = $script:ProxyUrl -replace '^\w+://', ''
    $parts = $bare -split ':', 2
    if ($parts.Count -ne 2 -or $parts[1] -notmatch '^\d+$') {
        Write-Host "Could not parse host:port from '$script:ProxyUrl' - JetBrains skipped." -ForegroundColor Red
        return
    }
    $isSocks = if (Test-IsSocks) { 'true' } else { 'false' }
    $ok = $true
    foreach ($dir in $dirs) {
        $f = Join-Path $dir 'options\proxy.settings.xml'
        $optDir = Split-Path $f -Parent
        if (-not (Test-Path $optDir)) { New-Item -ItemType Directory -Path $optDir -Force | Out-Null }
        if (Test-Path $f) {
            try { [xml]$xml = Get-Content $f -Raw }
            catch { Write-Host "Could not parse $f - fix or remove it and retry." -ForegroundColor Red; $ok = $false; continue }
        } else {
            [xml]$xml = "<application></application>"
        }
        $comp = Get-HttpConfigurableComponent -Xml $xml -Create
        Set-JetBrainsOption -Xml $xml -Comp $comp -Name 'USE_HTTP_PROXY' -Value 'true'
        Set-JetBrainsOption -Xml $xml -Comp $comp -Name 'PROXY_HOST' -Value $parts[0]
        Set-JetBrainsOption -Xml $xml -Comp $comp -Name 'PROXY_PORT' -Value $parts[1]
        Set-JetBrainsOption -Xml $xml -Comp $comp -Name 'PROXY_EXCEPTIONS' -Value $NoProxy
        Set-JetBrainsOption -Xml $xml -Comp $comp -Name 'PROXY_TYPE_IS_SOCKS' -Value $isSocks
        Save-XmlDocument -Xml $xml -Path $f
    }
    if (-not $ok) { return }
    $names = ($dirs | ForEach-Object { Split-Path $_ -Leaf }) -join ', '
    Write-Host "JetBrains/Android Studio proxy set ($names). Restart the IDE to apply." -ForegroundColor Green
}

function Disable-JetBrainsProxy {
    $dirs = Get-JetBrainsConfigDirs
    Warn-IfJetBrainsRunning
    $any = $false
    foreach ($dir in $dirs) {
        $f = Join-Path $dir 'options\proxy.settings.xml'
        if (-not (Test-Path $f)) { continue }
        $any = $true
        try { [xml]$xml = Get-Content $f -Raw }
        catch { Write-Host "Could not parse $f - set USE_HTTP_PROXY to false manually." -ForegroundColor Red; continue }
        $comp = Get-HttpConfigurableComponent -Xml $xml
        $opt = Get-JetBrainsOption -Comp $comp -Name 'USE_HTTP_PROXY'
        if ($opt) { $opt.SetAttribute('value', 'false') }
        Save-XmlDocument -Xml $xml -Path $f
    }
    if ($any) {
        Write-Host "JetBrains/Android Studio proxy removed." -ForegroundColor Green
    } else {
        Write-Host "JetBrains/Android Studio proxy already off." -ForegroundColor Green
    }
}

function Get-SshProxyTool {
    if (Get-Command ncat -ErrorAction SilentlyContinue) { return "ncat" }
    if (-not (Test-IsSocks) -and (Get-Command corkscrew -ErrorAction SilentlyContinue)) { return "corkscrew" }
    return $null
}

function Get-SshProxyState {
    if (-not (Test-Path $SshConfig)) { return "" }
    if (-not (Select-String -Path $SshConfig -Pattern ([regex]::Escape($SshMarkS)) -Quiet)) { return "" }
    $m = Select-String -Path $SshConfig -Pattern '^  # proxy-switch: (.*)$' | Select-Object -First 1
    if ($m) { return $m.Matches.Groups[1].Value }
    return ""
}

function Remove-SshProxyBlock {
    if (-not (Test-Path $SshConfig)) { return }
    $lines = Get-Content $SshConfig
    $out = @()
    $skip = $false
    foreach ($line in $lines) {
        if ($line -eq $SshMarkS) { $skip = $true; continue }
        if ($line -eq $SshMarkE) { $skip = $false; continue }
        if (-not $skip) { $out += $line }
    }
    Set-Content -Path $SshConfig -Value $out -Encoding ASCII
}

function Enable-SshProxy {
    $tool = Get-SshProxyTool
    if (-not $tool) {
        Write-Host "Neither ncat nor corkscrew found - SSH proxy skipped. Install ncat (Nmap) for HTTP/SOCKS support, or corkscrew for HTTP-only." -ForegroundColor Yellow
        return
    }
    $bare = $script:ProxyUrl -replace '^\w+://', ''
    $parts = $bare -split ':', 2
    if ($parts.Count -ne 2 -or $parts[1] -notmatch '^\d+$') {
        Write-Host "Could not parse host:port from '$script:ProxyUrl' - SSH skipped." -ForegroundColor Red
        return
    }
    if ($tool -eq 'ncat') {
        $proxyType = if (Test-IsSocks) { 'socks5' } else { 'http' }
        $cmd = "ncat --proxy-type $proxyType --proxy $($parts[0]):$($parts[1]) %h %p"
    } else {
        $cmd = "corkscrew $($parts[0]) $($parts[1]) %h %p"
    }
    $dir = Split-Path $SshConfig -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (-not (Test-Path $SshConfig)) { New-Item -ItemType File -Path $SshConfig -Force | Out-Null }
    Remove-SshProxyBlock
    $block = @(
        $SshMarkS
        "  # proxy-switch: $script:ProxyUrl"
        "Host $($SshHosts -join ' ')"
        "  ProxyCommand $cmd"
        $SshMarkE
    )
    Add-Content -Path $SshConfig -Value $block -Encoding ASCII
    Write-Host "SSH proxy set for: $($SshHosts -join ', ')." -ForegroundColor Green
}

function Disable-SshProxy {
    if (-not (Test-Path $SshConfig) -or -not (Select-String -Path $SshConfig -Pattern ([regex]::Escape($SshMarkS)) -Quiet)) {
        Write-Host "SSH proxy already off." -ForegroundColor Green
        return
    }
    Remove-SshProxyBlock
    Write-Host "SSH proxy removed." -ForegroundColor Green
}

function Get-NuGetProxyState {
    if (-not (Test-Path $NuGetConfig)) { return "" }
    try { [xml]$xml = Get-Content $NuGetConfig -Raw } catch { return "" }
    $config = Get-XmlChild $xml.DocumentElement 'config'
    if (-not $config) { return "" }
    $add = $config.ChildNodes | Where-Object { $_.LocalName -eq 'add' -and $_.GetAttribute('key') -eq 'http_proxy' } | Select-Object -First 1
    if ($add) { return $add.GetAttribute('value') }
    return ""
}

function Enable-NuGetProxy {
    if (Test-IsSocks) { Write-Host "NuGet's proxy is HTTP-only - skipped. Use your proxy app's HTTP port." -ForegroundColor Yellow; return }
    $dir = Split-Path $NuGetConfig -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path $NuGetConfig) {
        try { [xml]$xml = Get-Content $NuGetConfig -Raw }
        catch { Write-Host "Could not parse $NuGetConfig - fix or remove it and retry." -ForegroundColor Red; return }
    } else {
        [xml]$xml = "<configuration></configuration>"
    }
    $root = $xml.DocumentElement
    if (-not $root) {
        Write-Host "Could not parse $NuGetConfig - missing root element - fix or remove it and retry." -ForegroundColor Red
        return
    }
    $config = Get-XmlChild $root 'config'
    if (-not $config) {
        $config = $xml.CreateElement('config')
        [void]$root.AppendChild($config)
    }
    foreach ($e in @($config.ChildNodes | Where-Object { $_.LocalName -eq 'add' -and $_.GetAttribute('key') -eq 'http_proxy' })) {
        [void]$config.RemoveChild($e)
    }
    $add = $xml.CreateElement('add')
    $add.SetAttribute('key', 'http_proxy')
    $add.SetAttribute('value', $script:ProxyUrl)
    [void]$config.AppendChild($add)
    Save-XmlDocument -Xml $xml -Path $NuGetConfig
    Write-Host "NuGet proxy set (immediate - no new terminal needed)." -ForegroundColor Green
}

function Disable-NuGetProxy {
    if (-not (Test-Path $NuGetConfig)) { Write-Host "NuGet proxy already off." -ForegroundColor Green; return }
    try { [xml]$xml = Get-Content $NuGetConfig -Raw }
    catch { Write-Host "Could not parse $NuGetConfig - remove the http_proxy <add> manually." -ForegroundColor Red; return }
    $root = $xml.DocumentElement
    $config = Get-XmlChild $root 'config'
    if ($config) {
        foreach ($e in @($config.ChildNodes | Where-Object { $_.LocalName -eq 'add' -and $_.GetAttribute('key') -eq 'http_proxy' })) {
            [void]$config.RemoveChild($e)
        }
        if ($config.ChildNodes.Count -eq 0) { [void]$root.RemoveChild($config) }
    }
    Save-XmlDocument -Xml $xml -Path $NuGetConfig
    Write-Host "NuGet proxy removed." -ForegroundColor Green
}

function Get-DockerClientProxyState {
    $path = Join-Path $env:USERPROFILE '.docker\config.json'
    if (-not (Test-Path $path)) { return "" }
    try {
        $data = Get-Content $path -Raw | ConvertFrom-Json
        return $data.proxies.default.httpsProxy
    } catch { return "" }
}

function Enable-DockerClientProxy {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Write-Host "docker not found - skipped." -ForegroundColor Yellow; return }
    $dir = Join-Path $env:USERPROFILE '.docker'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $path = Join-Path $dir 'config.json'
    $data = [PSCustomObject]@{}
    if (Test-Path $path) {
        try {
            $raw = Get-Content $path -Raw
            if ($raw.Trim()) { $data = $raw | ConvertFrom-Json }
        } catch {
            Write-Host "Could not parse $path - fix or remove it and retry." -ForegroundColor Red
            return
        }
    }
    $proxyObj = [PSCustomObject]@{
        default = [PSCustomObject]@{ httpProxy = $script:ProxyUrl; httpsProxy = $script:ProxyUrl; noProxy = $NoProxy }
    }
    if ($data.PSObject.Properties.Name -contains 'proxies') {
        $data.proxies = $proxyObj
    } else {
        $data | Add-Member -NotePropertyName 'proxies' -NotePropertyValue $proxyObj
    }
    $data | ConvertTo-Json -Depth 6 | Set-Content -Path $path -Encoding UTF8
    Write-Host "Docker client proxy set (applies to new containers and builds, not pulls)." -ForegroundColor Green
}

function Disable-DockerClientProxy {
    $path = Join-Path $env:USERPROFILE '.docker\config.json'
    if (-not (Test-Path $path)) { Write-Host "Docker client proxy already off." -ForegroundColor Green; return }
    try {
        $data = Get-Content $path -Raw | ConvertFrom-Json
        if ($data.PSObject.Properties.Name -contains 'proxies') { $data.PSObject.Properties.Remove('proxies') }
        $data | ConvertTo-Json -Depth 6 | Set-Content -Path $path -Encoding UTF8
        Write-Host "Docker client proxy removed." -ForegroundColor Green
    } catch {
        Write-Host "Could not parse $path - fix or remove it and retry." -ForegroundColor Red
    }
}

function Show-DockerDaemonInstructions {
    Write-Host ""
    Write-Host "Docker Desktop has no systemd drop-in on Windows. Set its proxy from the app:" -ForegroundColor Yellow
    Write-Host "Settings > Resources > Proxy > Manual proxy configuration, paste:" -ForegroundColor Yellow
    Write-Host "  $script:ProxyUrl" -ForegroundColor Cyan
    Write-Host "then Apply & Restart. This only affects image pulls; new containers/builds" -ForegroundColor Yellow
    Write-Host "still use the Docker client config from option 5 above." -ForegroundColor Yellow
}

function Get-WslDistros {
    if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) { return @() }
    $out = (wsl.exe -l -q 2>$null) -replace "`0", ""
    return @($out | Where-Object { $_.Trim() })
}

function Enable-WslProxy {
    $distros = Get-WslDistros
    if (-not $distros) { Write-Host "WSL not found - skipped." -ForegroundColor Yellow; return }
    Write-Host "WSL distros found: $($distros -join ', ')"
    Write-Host "Mirrored networking (Windows 11 22H2+, networkingMode=mirrored in .wslconfig)" -ForegroundColor Yellow
    Write-Host "lets WSL reach 127.0.0.1 directly. Otherwise get the Windows host IP from" -ForegroundColor Yellow
    Write-Host "inside WSL first: ip route show | grep -i default" -ForegroundColor Cyan
    $hostIp = Read-Host "Host IP/address to use in WSL (Enter = 127.0.0.1)"
    if (-not $hostIp) { $hostIp = "127.0.0.1" }
    $wslUrl = $script:ProxyUrl -replace '127\.0\.0\.1', $hostIp
    $lines = @(
        '# >>> proxy-switch >>>'
        "export http_proxy=`"$wslUrl`""
        "export https_proxy=`"$wslUrl`""
        "export HTTP_PROXY=`"$wslUrl`""
        "export HTTPS_PROXY=`"$wslUrl`""
        "export no_proxy=`"$NoProxy`""
        "export NO_PROXY=`"$NoProxy`""
        '# <<< proxy-switch <<<'
    )
    $tmp = [System.IO.Path]::GetTempFileName()
    Set-Content -Path $tmp -Value $lines -Encoding ASCII
    Get-Content $tmp -Raw | wsl.exe -e bash -c "sed -i '/# >>> proxy-switch >>>/,/# <<< proxy-switch <<</d' ~/.bashrc 2>/dev/null; cat >> ~/.bashrc"
    Remove-Item $tmp
    Write-Host "Added to WSL's ~/.bashrc." -ForegroundColor Green
    Write-Host "Open a new WSL session (or run 'wsl.exe --shutdown' first), or in WSL shells" -ForegroundColor Yellow
    Write-Host "already open run: source ~/.bashrc" -ForegroundColor Yellow
}

function Disable-WslProxy {
    $distros = Get-WslDistros
    if (-not $distros) { return }
    wsl.exe -e bash -c "sed -i '/# >>> proxy-switch >>>/,/# <<< proxy-switch <<</d' ~/.bashrc 2>/dev/null"
    Write-Host "Removed proxy block from WSL's ~/.bashrc." -ForegroundColor Green
}

function Show-Status {
    Write-Host ""
    Write-Host "--- Proxy Status ---------------------------------------" -ForegroundColor Cyan
    Write-Host "  Saved proxy:      $(if ($ProxyUrl) { $ProxyUrl } else { 'none (run Detect first)' })"
    if ($ProxyUrl) { Write-Host "  Public IP:        $(Get-ProxyPublicIp)" }
    Write-StateLine "Shell env" (Get-EnvProxyState)
    Write-StateLine "System (WinINET)" (Get-SystemProxyState)
    Write-StateLine "PowerShell (IWR)" (Get-PsProfileProxyState)
    if (Get-Command git -ErrorAction SilentlyContinue) { Write-StateLine "git" (Get-GitProxyState) } else { Write-Host "  git                not installed" }
    if (Get-Command npm -ErrorAction SilentlyContinue) { Write-StateLine "npm" (Get-NpmProxyState) } else { Write-Host "  npm                not installed" }
    if ($PipCmd) { Write-StateLine "pip" (Get-PipProxyState) } else { Write-Host "  pip                not installed" }
    if (Get-Command yarn -ErrorAction SilentlyContinue) { Write-StateLine "yarn" (Get-YarnProxyState) } else { Write-Host "  yarn               not installed" }
    if ((Get-VsFound).Count -gt 0) { Write-StateLine "VS Code" (Get-VsCodeProxyState) } else { Write-Host "  VS Code            not installed" }
    Write-StateLine "Gradle" (Get-GradleProxyState)
    Write-StateLine "Maven" (Get-MavenProxyState)
    if ((Get-JetBrainsConfigDirs).Count -gt 0) { Write-StateLine "JetBrains/AS" (Get-JetBrainsProxyState) } else { Write-Host "  JetBrains/AS       not installed" }
    Write-StateLine "NuGet" (Get-NuGetProxyState)
    if (Get-SshProxyTool) { Write-StateLine "SSH (git hosts)" (Get-SshProxyState) } else { Write-Host "  SSH (git hosts)    needs ncat or corkscrew" }
    if (Get-Command docker -ErrorAction SilentlyContinue) {
        Write-StateLine "Docker client" (Get-DockerClientProxyState)
        Write-Host "  Docker Desktop     set manually via Settings > Resources > Proxy"
    } else { Write-Host "  Docker             not installed" }
    Write-Host "-----------------------------------------------------------" -ForegroundColor Cyan
}

function Invoke-DetectMenu {
    Write-Host ""
    Write-Host "Scanning common local proxy ports (each hit is verified with curl.exe)..." -ForegroundColor Cyan
    $found = @()
    foreach ($c in $Candidates) {
        if (-not (Test-ProxyPort -Port $c.Port)) { continue }
        $url = if ($c.Type -eq 'socks') { "socks5h://127.0.0.1:$($c.Port)" } else { "http://127.0.0.1:$($c.Port)" }
        if (Test-ProxyUrl -Url $url) {
            $found += [PSCustomObject]@{ Url = $url; App = $c.App }
            Write-Host ("  {0,-16} {1,-30} ({2})" -f "works", $url, $c.App) -ForegroundColor Green
        } elseif ($c.Type -eq 'mixed' -and (Test-ProxyUrl -Url "socks5h://127.0.0.1:$($c.Port)")) {
            $sUrl = "socks5h://127.0.0.1:$($c.Port)"
            $found += [PSCustomObject]@{ Url = $sUrl; App = $c.App }
            Write-Host ("  {0,-16} {1,-30} ({2})" -f "works", $sUrl, $c.App) -ForegroundColor Green
        } else {
            Write-Host ("  open, no reply   127.0.0.1:{0,-10} ({1})" -f $c.Port, $c.App) -ForegroundColor Yellow
        }
    }
    if ($found.Count -eq 0) { Write-Host "No working proxy found on the usual ports." -ForegroundColor Yellow }
    Write-Host ""
    for ($i = 0; $i -lt $found.Count; $i++) {
        Write-Host "$($i + 1)) Use $($found[$i].Url) ($($found[$i].App))"
    }
    Write-Host "m) Enter a proxy address manually"
    Write-Host "0) Back"
    $choice = Read-Host "Your choice"
    if ($choice -eq '0') { return }
    if ($choice -eq 'm' -or $choice -eq 'M') {
        $url = Read-Host "Proxy URL (e.g. http://127.0.0.1:10809 or socks5h://127.0.0.1:10808)"
        if (-not $url) { return }
        if (Test-ProxyUrl -Url $url) { Write-Host "Verified: proxy responds." -ForegroundColor Green }
        else { Write-Host "Warning: no response through this proxy right now; saving anyway." -ForegroundColor Yellow }
        $script:ProxyUrl = $url
        Save-Config
        Write-Host "Saved: $script:ProxyUrl" -ForegroundColor Green
        return
    }
    if ($choice -match '^\d+$' -and [int]$choice -ge 1 -and [int]$choice -le $found.Count) {
        $picked = $found[[int]$choice - 1]
        $script:ProxyUrl = $picked.Url
        Save-Config
        Write-Host "Saved: $script:ProxyUrl" -ForegroundColor Green
        if (Test-IsSocks) {
            Write-Host "Note: npm and pip cannot use SOCKS; if your app also has an HTTP port, prefer that one for full coverage." -ForegroundColor Yellow
        }
        return
    }
    Write-Host "Invalid choice." -ForegroundColor Red
}

function Enable-AllProxies {
    if (-not (Confirm-ProxySet)) { return }
    Enable-EnvProxy
    Enable-SystemProxy
    Enable-GitProxy
    Enable-NpmProxy
    Enable-PipProxy
    Enable-YarnProxy
    Enable-VsCodeProxy
    Enable-GradleProxy
    Enable-MavenProxy
    Enable-JetBrainsProxy
    Enable-NuGetProxy
    Enable-SshProxy
    Enable-DockerClientProxy
    if (Get-Command docker -ErrorAction SilentlyContinue) { Show-DockerDaemonInstructions }
}

function Disable-AllProxies {
    Disable-EnvProxy
    Disable-SystemProxy
    Disable-GitProxy
    Disable-NpmProxy
    Disable-PipProxy
    Disable-YarnProxy
    Disable-VsCodeProxy
    Disable-GradleProxy
    Disable-MavenProxy
    Disable-JetBrainsProxy
    Disable-NuGetProxy
    Disable-SshProxy
    Disable-DockerClientProxy
}

function Invoke-PerToolMenu {
    while ($true) {
        Write-Host ""
        Write-Host "Per-tool control:" -ForegroundColor Cyan
        Write-Host "1) Shell env        [$(if (Get-EnvProxyState) {'on'} else {'off'})]  (cmd, PowerShell, CLI tools)"
        Write-Host "2) System (WinINET) [$(if (Get-SystemProxyState) {'on'} else {'off'})]"
        Write-Host "3) git              [$(if (Get-GitProxyState) {'on'} else {'off'})]"
        Write-Host "4) npm              [$(if (Get-NpmProxyState) {'on'} else {'off'})]"
        Write-Host "5) pip              [$(if (Get-PipProxyState) {'on'} else {'off'})]"
        Write-Host "6) yarn             [$(if (Get-YarnProxyState) {'on'} else {'off'})]"
        Write-Host "7) VS Code          [$(if (Get-VsCodeProxyState) {'on'} else {'off'})]"
        Write-Host "8)  Gradle          [$(if (Get-GradleProxyState) {'on'} else {'off'})]"
        Write-Host "9)  Maven           [$(if (Get-MavenProxyState) {'on'} else {'off'})]"
        Write-Host "10) JetBrains/AS    [$(if (Get-JetBrainsProxyState) {'on'} else {'off'})]"
        Write-Host "11) NuGet           [$(if (Get-NuGetProxyState) {'on'} else {'off'})]"
        Write-Host "12) SSH git hosts   [$(if (Get-SshProxyState) {'on'} else {'off'})]"
        Write-Host "13) Docker client   [$(if (Get-DockerClientProxyState) {'on'} else {'off'})]"
        Write-Host "0)  Back"
        $t = Read-Host "Tool [0-13]"
        if ($t -eq '0') { return }
        if ($t -notin @('1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12', '13')) { Write-Host "Invalid choice." -ForegroundColor Red; continue }
        $a = Read-Host "1) enable  2) disable  0) back"
        if ($a -eq '0') { continue }
        switch ("$t-$a") {
            '1-1' { if (Confirm-ProxySet) { Enable-EnvProxy } }
            '1-2' { Disable-EnvProxy }
            '2-1' { if (Confirm-ProxySet) { Enable-SystemProxy } }
            '2-2' { Disable-SystemProxy }
            '3-1' { if (Confirm-ProxySet) { Enable-GitProxy } }
            '3-2' { Disable-GitProxy }
            '4-1' { if (Confirm-ProxySet) { Enable-NpmProxy } }
            '4-2' { Disable-NpmProxy }
            '5-1' { if (Confirm-ProxySet) { Enable-PipProxy } }
            '5-2' { Disable-PipProxy }
            '6-1' { if (Confirm-ProxySet) { Enable-YarnProxy } }
            '6-2' { Disable-YarnProxy }
            '7-1' { if (Confirm-ProxySet) { Enable-VsCodeProxy } }
            '7-2' { Disable-VsCodeProxy }
            '8-1' { if (Confirm-ProxySet) { Enable-GradleProxy } }
            '8-2' { Disable-GradleProxy }
            '9-1' { if (Confirm-ProxySet) { Enable-MavenProxy } }
            '9-2' { Disable-MavenProxy }
            '10-1' { if (Confirm-ProxySet) { Enable-JetBrainsProxy } }
            '10-2' { Disable-JetBrainsProxy }
            '11-1' { if (Confirm-ProxySet) { Enable-NuGetProxy } }
            '11-2' { Disable-NuGetProxy }
            '12-1' { if (Confirm-ProxySet) { Enable-SshProxy } }
            '12-2' { Disable-SshProxy }
            '13-1' { if (Confirm-ProxySet) { Enable-DockerClientProxy } }
            '13-2' { Disable-DockerClientProxy }
            default { Write-Host "Invalid choice." -ForegroundColor Red }
        }
    }
}

function Invoke-TestMenu {
    if (-not (Confirm-ProxySet)) { return }
    Write-Host "Testing through $ProxyUrl..." -ForegroundColor Cyan
    foreach ($url in @('https://registry-1.docker.io', 'https://pypi.org', 'https://registry.npmjs.org', 'https://www.youtube.com', 'https://web.telegram.org')) {
        $res = & curl.exe -sS -m 10 -o NUL -x $ProxyUrl -w "%{http_code} %{time_total}" $url 2>$null
        if ($res) { $parts = $res -split ' '; $code = $parts[0]; $t = $parts[1] } else { $code = ""; $t = "" }
        if ($code -and $code -ne "000") {
            Write-Host ("  {0,-35} reachable   {1}s  (HTTP {2})" -f $url, $t, $code) -ForegroundColor Green
        } else {
            Write-Host ("  {0,-35} unreachable" -f $url) -ForegroundColor Red
        }
    }
}

function Invoke-WslMenu {
    Write-Host ""
    Write-Host "1) Enable WSL proxy passthrough"
    Write-Host "2) Disable WSL proxy passthrough"
    Write-Host "0) Back"
    $c = Read-Host "Your choice [0-2]"
    switch ($c) {
        '1' { if (Confirm-ProxySet) { Enable-WslProxy } }
        '2' { Disable-WslProxy }
    }
}

Show-Status

while ($true) {
    Write-Host ""
    Write-Host "Proxy Switch" -ForegroundColor Cyan
    Write-Host "============" -ForegroundColor Cyan
    Write-Host "1) Detect / set proxy address"
    Write-Host "2) Show status"
    Write-Host "3) Per-tool enable/disable"
    Write-Host "4) Enable proxy for all tools"
    Write-Host "5) Disable proxy for all tools"
    Write-Host "6) WSL proxy passthrough"
    Write-Host "t) Test proxy connectivity"
    Write-Host "0) Exit"
    $MAIN_CHOICE = Read-Host "Your choice [0-6, t]"
    switch ($MAIN_CHOICE) {
        '1' { Invoke-DetectMenu }
        '2' { Show-Status }
        '3' { Invoke-PerToolMenu }
        '4' { Enable-AllProxies }
        '5' { Disable-AllProxies }
        '6' { Invoke-WslMenu }
        't' { Invoke-TestMenu }
        '0' { Write-Host "Bye."; exit }
        default { Write-Host "Invalid choice." -ForegroundColor Red }
    }
}
