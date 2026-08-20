<#
Iran Dev Tools Plus - unified dispatcher for the tools in this repo (Windows).
Fetches each tool fresh from GitHub and runs it. All tools currently in this
dispatcher are user-level (no admin rights needed).
Usage:
  irm https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main/run.ps1 | iex
#>

$BaseUrl = "https://raw.githubusercontent.com/miladagh/iran-dev-tools-plus/main"

try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}

function Get-Tool {
    param([string]$Rel, [string]$Dest)
    if (Get-Command curl.exe -ErrorAction SilentlyContinue) {
        & curl.exe -fsSL "$BaseUrl/$Rel" -o $Dest 2>$null
        return ($LASTEXITCODE -eq 0)
    }
    try {
        Invoke-WebRequest -UseBasicParsing -Uri "$BaseUrl/$Rel" -OutFile $Dest
        return $true
    } catch {
        return $false
    }
}

function Invoke-Tool {
    param([string]$Name, [string]$Rel)
    $tmp = Join-Path $env:TEMP "$([guid]::NewGuid()).ps1"
    if (-not (Get-Tool -Rel $Rel -Dest $tmp) -or (Get-Item $tmp -ErrorAction SilentlyContinue).Length -eq 0) {
        Write-Host "Failed to download $Name. Check your connection, or that the repo and branch are public." -ForegroundColor Red
        Remove-Item $tmp -ErrorAction SilentlyContinue
        return
    }
    powershell -ExecutionPolicy Bypass -File $tmp
    Remove-Item $tmp -ErrorAction SilentlyContinue
}

while ($true) {
    Write-Host ""
    Write-Host "Iran Dev Tools Plus" -ForegroundColor Cyan
    Write-Host "===============" -ForegroundColor Cyan
    Write-Host "1) Proxy Switch   (per-user, no admin)"
    Write-Host "2) Dev Mirrors    (per-user, no admin)"
    Write-Host "3) Android Fix    (per-user, no admin)"
    Write-Host "4) Get            (per-user, no admin)"
    Write-Host "0) Exit"
    $choice = Read-Host "Your choice [0-4]"

    switch ($choice) {
        "1" { Invoke-Tool "Proxy Switch" "proxy-switcher/proxy-switch.ps1" }
        "2" { Invoke-Tool "Dev Mirrors" "dev-mirrors/iran-dev-mirrors.ps1" }
        "3" { Invoke-Tool "Android Fix" "android-fix/android-fix.ps1" }
        "4" { Invoke-Tool "Get" "get/get.ps1" }
        "0" { Write-Host "Bye."; exit }
        default { Write-Host "Invalid choice." -ForegroundColor Red }
    }
}
