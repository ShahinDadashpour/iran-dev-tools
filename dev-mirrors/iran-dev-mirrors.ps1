# =============================================================================
# Iran dev mirrors helper for npm, Composer, pip, Go, and NuGet (Windows).
# Configures each tool's own mirror setting via its native config command -
# no system files touched, no admin rights required. Each tool has its own
# mirror list (see the $*Mirrors arrays below); restore-to-official is always
# offered.
# Usage: powershell -File iran-dev-mirrors.ps1
#
# Adding a mirror: append one @{ Name=...; Url=... } entry to the relevant
# tool's array (add Host=... for a pip mirror that needs a trusted-host).
# A mirror that only exists for one tool just goes in that one array.
# =============================================================================

function Test-Cmd {
    param([string]$Name)
    return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Test-DotnetSdk {
    if (-not (Test-Cmd "dotnet")) { return $false }
    $sdks = dotnet --list-sdks 2>$null
    return -not [string]::IsNullOrWhiteSpace($sdks)
}

$PipCmd = $null
if (Test-Cmd "pip3") {
    $PipCmd = "pip3"
} elseif (Test-Cmd "pip") {
    $PipCmd = "pip"
}

function Read-Choice {
    param([string]$Prompt, [string]$Default = "")
    $value = Read-Host -Prompt $Prompt
    if ([string]::IsNullOrWhiteSpace($value)) {
        return $Default
    }
    return $value
}

$NpmMirrors = @(
    @{ Name = "Liara";    Url = "https://package-mirror.liara.ir/repository/npm/" },
    @{ Name = "Runflare"; Url = "https://mirror-npm.runflare.com" },
    @{ Name = "ParsPack"; Url = "https://mirror.abrha.net/repository/npm/" },
    @{ Name = "PardisCo"; Url = "https://mirrors.pardisco.co/npm" },
    @{ Name = "Chabokan"; Url = "https://mirror2.chabokan.net/npm/" },
    @{ Name = "Kargadan"; Url = "https://mirror.kargadan.ir/repository/npm-group/" },
    @{ Name = "ITO";      Url = "https://archive.ito.gov.ir/npm/" }
)
$ComposerMirrors = @(
    @{ Name = "Liara";    Url = "https://package-mirror.liara.ir/repository/composer/" },
    @{ Name = "Runflare"; Url = "https://mirror-composer.runflare.com/" },
    @{ Name = "ParsPack"; Url = "https://mirror.abrha.net/repository/composer/" },
    @{ Name = "Chabokan"; Url = "https://mirror2.chabokan.net/composer/" },
    @{ Name = "Kargadan"; Url = "https://mirror.kargadan.ir/repository/composer-jamko/" },
    @{ Name = "ITO";      Url = "https://archive.ito.gov.ir/composer" }
)
$PipMirrors = @(
    @{ Name = "Liara";    Url = "https://package-mirror.liara.ir/repository/pypi/simple" },
    @{ Name = "Runflare"; Url = "https://mirror-pypi.runflare.com/simple"; Host = "mirror-pypi.runflare.com" },
    @{ Name = "ParsPack"; Url = "https://mirror.abrha.net/repository/pypi/simple"; Host = "mirror.abrha.net" },
    @{ Name = "PardisCo"; Url = "https://mirrors.pardisco.co/pip/simple/" },
    @{ Name = "Chabokan"; Url = "https://mirror2.chabokan.net/pypi/simple/"; Host = "mirror2.chabokan.net" },
    @{ Name = "Kargadan"; Url = "https://mirror.kargadan.ir/repository/pypi-group/simple/" },
    @{ Name = "ITO";      Url = "https://archive.ito.gov.ir/python"; Host = "archive.ito.gov.ir" }
)
$GoMirrors = @(
    @{ Name = "Liara";    Url = "https://package-mirror.liara.ir/repository/go/" },
    @{ Name = "Runflare"; Url = "https://mirror-go.runflare.com" },
    @{ Name = "ParsPack"; Url = "https://mirror.abrha.net/repository/go/,direct" },
    @{ Name = "PardisCo"; Url = "https://mirrors.pardisco.co/go" },
    @{ Name = "Kargadan"; Url = "https://mirror.kargadan.ir/repository/go-group/" },
    @{ Name = "ITO";      Url = "https://archive.ito.gov.ir/mirror2/go" }
)
$NugetMirrors = @(
    @{ Name = "Liara";    Url = "https://package-mirror.liara.ir/repository/nuget/index.json" },
    @{ Name = "Runflare"; Url = "https://mirror-nuget.runflare.com/v3/index.json" },
    @{ Name = "ParsPack"; Url = "https://mirror.abrha.net/repository/nuget/index.json" },
    @{ Name = "PardisCo"; Url = "https://mirrors.pardisco.co/nugetv3/index.json" },
    @{ Name = "Chabokan"; Url = "https://mirror2.chabokan.net/nuget/v3/index.json" },
    @{ Name = "Kargadan"; Url = "https://mirror.kargadan.ir/repository/nuget-group/index.json" },
    @{ Name = "ITO";      Url = "https://archive.ito.gov.ir/mirror2/nuget/index.json" }
)

$NugetSrc = "iran-dev-mirror"

function Set-NpmMirror {
    param([hashtable]$Mirror)
    npm.cmd config set registry $Mirror.Url --global 2>$null
    if ($LASTEXITCODE -ne 0) {
        npm.cmd config set registry $Mirror.Url
    }
    Write-Host "npm registry set to $($Mirror.Name) ($($Mirror.Url))." -ForegroundColor Green
}

function Restore-Npm {
    npm.cmd config set registry "https://registry.npmjs.org/" --global 2>$null
    if ($LASTEXITCODE -ne 0) {
        npm.cmd config set registry "https://registry.npmjs.org/"
    }
    Write-Host "npm registry restored to official (https://registry.npmjs.org/)." -ForegroundColor Green
}

function Set-ComposerMirror {
    param([hashtable]$Mirror)
    composer config -g repos.packagist composer $Mirror.Url
    Write-Host "Composer mirror set to $($Mirror.Name) ($($Mirror.Url))." -ForegroundColor Green
}

function Restore-Composer {
    composer config -g --unset repos.packagist 2>$null
    Write-Host "Composer restored to official Packagist." -ForegroundColor Green
}

function Set-PipMirror {
    param([hashtable]$Mirror)
    & $PipCmd config --user set global.index-url $Mirror.Url
    if ($Mirror.Host) {
        & $PipCmd config --user set global.trusted-host $Mirror.Host
    }
    Write-Host "pip index set to $($Mirror.Name) ($($Mirror.Url))." -ForegroundColor Green
}

function Restore-Pip {
    & $PipCmd config --user unset global.index-url 2>$null
    & $PipCmd config --user unset global.trusted-host 2>$null
    Write-Host "pip restored to official PyPI." -ForegroundColor Green
}

function Set-GoMirror {
    param([hashtable]$Mirror)
    go env -w "GOPROXY=$($Mirror.Url)"
    go env -w "GOSUMDB=off"
    Write-Host "Go proxy set to $($Mirror.Name) ($($Mirror.Url)). GOSUMDB disabled." -ForegroundColor Green
}

function Restore-Go {
    go env -w "GOPROXY=https://proxy.golang.org,direct"
    go env -w "GOSUMDB=sum.golang.org"
    Write-Host "Go proxy restored to official, GOSUMDB re-enabled." -ForegroundColor Green
}

function Set-NugetMirror {
    param([hashtable]$Mirror)
    dotnet nuget remove source $NugetSrc 2>$null | Out-Null
    dotnet nuget add source $Mirror.Url --name $NugetSrc 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Failed to set NuGet source - is the .NET SDK actually installed? (dotnet --list-sdks)" -ForegroundColor Red
        return
    }
    dotnet nuget disable source nuget.org 2>$null | Out-Null
    Write-Host "NuGet source set to $($Mirror.Name) ($($Mirror.Url)). nuget.org disabled." -ForegroundColor Green
}

function Restore-Nuget {
    dotnet nuget remove source $NugetSrc 2>$null | Out-Null
    dotnet nuget enable source nuget.org 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Failed to restore NuGet - is the .NET SDK actually installed? (dotnet --list-sdks)" -ForegroundColor Red
        return
    }
    Write-Host "NuGet restored to official (nuget.org)." -ForegroundColor Green
}

function Test-Mirrors {
    param([string]$Label, [array]$Mirrors)
    Write-Host ""
    Write-Host "Testing $Label reachability..." -ForegroundColor White
    if (-not (Test-Cmd "curl.exe")) {
        Write-Host "curl.exe not found - cannot test reachability." -ForegroundColor Yellow
        return
    }
    foreach ($m in $Mirrors) {
        $probe = ($m.Url -split ',')[0]
        $result = & curl.exe -s -k -o NUL -m 8 -w "%{http_code} %{time_total}" $probe 2>$null
        if ($result -match '^(\d{3})\s+([\d.]+)') {
            $code = $Matches[1]
            $ms = [math]::Round([double]$Matches[2] * 1000)
            if ($code -ne '000') {
                Write-Host ("  {0,-10} reachable   {1}ms  (HTTP {2})" -f $m.Name, $ms, $code) -ForegroundColor Green
            } else {
                Write-Host ("  {0,-10} unreachable" -f $m.Name) -ForegroundColor Red
            }
        } else {
            Write-Host ("  {0,-10} unreachable" -f $m.Name) -ForegroundColor Red
        }
    }
}

function Show-MirrorMenu {
    param(
        [string]$Label,
        [scriptblock]$Setter,
        [scriptblock]$Restorer,
        [array]$Mirrors
    )
    $restoreN = $Mirrors.Count + 1
    while ($true) {
        Write-Host ""
        Write-Host "${Label}:" -ForegroundColor White
        for ($i = 0; $i -lt $Mirrors.Count; $i++) {
            $disp = ([uri]$Mirrors[$i].Url).Host
            Write-Host ("{0}) {1,-10} ({2})" -f ($i + 1), $Mirrors[$i].Name, $disp)
        }
        Write-Host "$restoreN) Restore to official"
        Write-Host "t) Test reachability of all mirrors"
        Write-Host "0) Back"
        $choice = Read-Choice -Prompt "Your choice [0-$restoreN, t]"
        if ($choice -eq "0") { return }
        if ($choice -eq "t" -or $choice -eq "T") { Test-Mirrors -Label $Label -Mirrors $Mirrors; continue }
        if ($choice -eq "$restoreN") { & $Restorer; return }
        $idx = 0
        if ([int]::TryParse($choice, [ref]$idx) -and $idx -ge 1 -and $idx -le $Mirrors.Count) {
            & $Setter $Mirrors[$idx - 1]
            return
        } else {
            Write-Host "Invalid choice."
        }
    }
}

function Show-NpmMenu {
    if (-not (Test-Cmd "npm")) { Write-Host "npm not found on this system." -ForegroundColor Yellow; return }
    Show-MirrorMenu -Label "npm mirror" -Setter { param($m) Set-NpmMirror $m } -Restorer { Restore-Npm } -Mirrors $NpmMirrors
}

function Show-ComposerMenu {
    if (-not (Test-Cmd "composer")) { Write-Host "Composer not found on this system." -ForegroundColor Yellow; return }
    Show-MirrorMenu -Label "Composer mirror" -Setter { param($m) Set-ComposerMirror $m } -Restorer { Restore-Composer } -Mirrors $ComposerMirrors
}

function Show-PipMenu {
    if (-not $PipCmd) { Write-Host "pip not found on this system." -ForegroundColor Yellow; return }
    Show-MirrorMenu -Label "pip mirror" -Setter { param($m) Set-PipMirror $m } -Restorer { Restore-Pip } -Mirrors $PipMirrors
}

function Show-GoMenu {
    if (-not (Test-Cmd "go")) { Write-Host "Go not found on this system." -ForegroundColor Yellow; return }
    Show-MirrorMenu -Label "Go proxy" -Setter { param($m) Set-GoMirror $m } -Restorer { Restore-Go } -Mirrors $GoMirrors
}

function Show-NugetMenu {
    if (-not (Test-DotnetSdk)) { Write-Host "dotnet SDK not found (NuGet needs the SDK, not just the runtime)." -ForegroundColor Yellow; return }
    Show-MirrorMenu -Label "NuGet source" -Setter { param($m) Set-NugetMirror $m } -Restorer { Restore-Nuget } -Mirrors $NugetMirrors
}

function Get-MirrorLabel {
    param([string]$Current, [string]$Official, [array]$Mirrors)
    if ([string]::IsNullOrWhiteSpace($Current)) {
        if ($Official) { return "official ($Official)" } else { return "official" }
    }
    $nc = $Current.TrimEnd('/')
    foreach ($m in $Mirrors) {
        if ($m.Url.TrimEnd('/') -eq $nc) { return "$($m.Name) ($Current)" }
    }
    if ($nc -eq $Official.TrimEnd('/')) { return "official ($Current)" }
    return "custom ($Current)"
}

function Show-Status {
    Write-Host ""
    Write-Host "--- Current Configuration ---------------------------" -ForegroundColor Cyan

    if (Test-Cmd "npm") {
        $npmReg = npm.cmd config get registry 2>$null
        Write-Host "  npm:      $(Get-MirrorLabel $npmReg 'https://registry.npmjs.org' $NpmMirrors)"
    } else {
        Write-Host "  npm:      not installed"
    }

    if (Test-Cmd "composer") {
        $composerUrl = composer config -g --list 2>$null |
            Select-String -Pattern '^\[repositories\.[^\]]*\.url\]\s+(.+)$' |
            ForEach-Object { $_.Matches[0].Groups[1].Value } |
            Select-Object -First 1
        Write-Host "  Composer: $(Get-MirrorLabel $composerUrl 'https://repo.packagist.org' $ComposerMirrors)"
    } else {
        Write-Host "  Composer: not installed"
    }

    if ($PipCmd) {
        $pipUrl = & $PipCmd config get global.index-url 2>$null
        Write-Host "  pip:      $(Get-MirrorLabel $pipUrl 'https://pypi.org/simple' $PipMirrors)"
    } else {
        Write-Host "  pip:      not installed"
    }

    if (Test-Cmd "go") {
        $goProxy = go env GOPROXY 2>$null
        Write-Host "  Go:       $(Get-MirrorLabel $goProxy 'https://proxy.golang.org,direct' $GoMirrors)"
    } else {
        Write-Host "  Go:       not installed"
    }

    if (Test-DotnetSdk) {
        $nugetList = dotnet nuget list source 2>$null | Out-String
        $match = [regex]::Match($nugetList, "$NugetSrc[^\n]*\n\s*(\S+)")
        $nugetUrl = if ($match.Success) { $match.Groups[1].Value } else { "" }
        Write-Host "  NuGet:    $(Get-MirrorLabel $nugetUrl 'https://api.nuget.org/v3/index.json' $NugetMirrors)"
    } else {
        Write-Host "  NuGet:    not installed (or SDK missing)"
    }

    Write-Host "-------------------------------------------------------" -ForegroundColor Cyan
}

Show-Status

while ($true) {
    Write-Host ""
    Write-Host "Iran Dev Mirrors" -ForegroundColor Cyan
    Write-Host "================" -ForegroundColor Cyan
    Write-Host "1) npm"
    Write-Host "2) Composer"
    Write-Host "3) pip"
    Write-Host "4) Go"
    Write-Host "5) NuGet"
    Write-Host "6) Show current status"
    Write-Host "0) Exit"
    $mainChoice = Read-Choice -Prompt "Your choice [0-6]"

    switch ($mainChoice) {
        "1" { Show-NpmMenu }
        "2" { Show-ComposerMenu }
        "3" { Show-PipMenu }
        "4" { Show-GoMenu }
        "5" { Show-NugetMenu }
        "6" { Show-Status }
        "0" { Write-Host "Bye."; exit 0 }
        default { Write-Host "Invalid choice." -ForegroundColor Red }
    }
}
