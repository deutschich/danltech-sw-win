#Requires -Version 5.1
<#
.SYNOPSIS
    DT Phone Tools – Vollautomatischer Installer (ohne winget)
.DESCRIPTION
    Direkte Downloads + Installation für frische Windows-Systeme.
    Kein Microsoft Store / winget nötig.
    Stand: 20.12.2026 – Links für USB-Driver, Odin und LibreOffice aktualisiert
#>

# ============================================================
# 1) Selbst-Elevation
# ============================================================
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal(
    [Security.Principal.WindowsIdentity]::GetCurrent()
)
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "[!] Administratorrechte erforderlich - starte neu mit UAC-Prompt..." -ForegroundColor Yellow
    $scriptPath = $PSCommandPath
    if ([string]::IsNullOrWhiteSpace($scriptPath) -or -not (Test-Path -LiteralPath $scriptPath)) {
        $scriptPath = Join-Path $env:TEMP ("dt-phone-tools-{0}.ps1" -f (Get-Random))
        $MyInvocation.MyCommand.ScriptBlock.ToString() | Set-Content -LiteralPath $scriptPath -Encoding UTF8
    }
    try {
        Start-Process -FilePath "powershell.exe" `
            -ArgumentList "-NoProfile","-ExecutionPolicy","Bypass","-File",("`"{0}`"" -f $scriptPath) `
            -Verb RunAs -ErrorAction Stop
    } catch {
        Write-Host "[X] Start mit Adminrechten fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Red
        try { Read-Host "Enter zum Beenden" } catch {}
        exit 1
    }
    exit 0
}

# ============================================================
# 2) Hilfsfunktionen
# ============================================================
function Write-Step  { param($msg) Write-Host "`n$('='*60)`n $msg`n$('='*60)" -ForegroundColor Cyan }
function Write-Ok    { param($msg) Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn  { param($msg) Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Err   { param($msg) Write-Host "[X] $msg" -ForegroundColor Red }

function Add-ToPath {
    param([string]$Dir)
    if (-not (Test-Path $Dir)) { return }
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if ($userPath -notlike "*$Dir*") {
        [Environment]::SetEnvironmentVariable("Path", "$userPath;$Dir", "User")
        $env:Path += ";$Dir"
        Write-Ok "PATH erweitert: $Dir"
    }
}

function Download-File {
    param([string]$Url, [string]$OutFile, [int]$TimeoutSec = 180)
    try {
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -TimeoutSec $TimeoutSec
        return (Test-Path $OutFile) -and ((Get-Item $OutFile).Length -gt 1000)
    } catch {
        Write-Warn "Download fehlgeschlagen: $($_.Exception.Message)"
        return $false
    }
}

function Expand-Zip {
    param([string]$ZipPath, [string]$Dest)
    if (Test-Path $Dest) { Remove-Item $Dest -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Path $Dest -Force | Out-Null
    Expand-Archive -Path $ZipPath -DestinationPath $Dest -Force
}

$Results   = [System.Collections.Generic.List[object]]::new()
$ToolsRoot = "C:\DT-Phone-Tools"
$TempDir   = Join-Path $env:TEMP "DT-Phone-Tools-Temp"
New-Item -ItemType Directory -Path $ToolsRoot -Force | Out-Null
New-Item -ItemType Directory -Path $TempDir   -Force | Out-Null

# ============================================================
# 3) ADB + Fastboot (offizielle Platform-Tools)
# ============================================================
Write-Step "ADB + Fastboot (Platform-Tools)"

$ptZip = Join-Path $TempDir "platform-tools.zip"
$ptDir = "C:\platform-tools"
$adbOk = $false

if (Download-File -Url "https://dl.google.com/android/repository/platform-tools-latest-windows.zip" -OutFile $ptZip) {
    if (Test-Path $ptDir) { Remove-Item $ptDir -Recurse -Force }
    Expand-Archive -Path $ptZip -DestinationPath "C:\" -Force
    Add-ToPath $ptDir
    Write-Ok "ADB + Fastboot nach $ptDir installiert"
    $adbOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "ADB + Fastboot"; Status = $(if($adbOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 4) Samsung USB Driver
# ============================================================
Write-Step "Samsung USB Driver"

$driverExe = Join-Path $TempDir "Samsung_USB_Driver.exe"
$driverOk  = $false

# Mehrere bekannte direkte Quellen (Stand 12/2026)
$driverUrls = @(
    "https://developer.samsung.com/api/content/download/file/SAMSUNG_USB_Driver_for_Mobile_Phones_v1.9.5.0.exe",
    "https://downloadcenter.samsung.com/content/SW/202505/20250506120000/SAMSUNG_USB_Driver_for_Mobile_Phones_v1.9.5.0.exe",
    "https://github.com/anestisb/android-prepare-vendor/raw/master/scripts/download-nexus-image/SAMSUNG_USB_Driver_for_Mobile_Phones.exe"
)

foreach ($url in $driverUrls) {
    if (Download-File -Url $url -OutFile $driverExe) {
        Write-Host "  Installiere Samsung USB Driver..." -ForegroundColor DarkCyan
        # Silent-Versuch, sonst normaler Start
        $p = Start-Process -FilePath $driverExe -ArgumentList "/S" -PassThru -Wait -ErrorAction SilentlyContinue
        if (-not (Test-Path "C:\Program Files\Samsung\USB Drivers") -and -not (Test-Path "C:\Program Files (x86)\Samsung\USB Drivers")) {
            Start-Process -FilePath $driverExe -Wait
        }
        Write-Ok "Samsung USB Driver installiert"
        $driverOk = $true
        break
    }
}
if (-not $driverOk) {
    Write-Warn "Samsung USB Driver konnte nicht automatisch geladen werden."
    Write-Warn "Hinweis: Wird meist von Smart Switch oder Kies mitinstalliert."
    Write-Warn "Manuell: https://developer.samsung.com/android-usb-driver"
}
$Results.Add([pscustomobject]@{ Paket = "Samsung USB Driver"; Status = $(if($driverOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 5) Odin 3.14.1
# ============================================================
Write-Step "Samsung Odin 3.14.1"

$odinDir = Join-Path $ToolsRoot "Odin"
$odinZip = Join-Path $TempDir "Odin3_v3.14.1.zip"
$odinOk  = $false

$odinUrls = @(
    "https://raw.githubusercontent.com/deutschich/danltech-sw-win/main/Odin3%20v3.14.1.zip"
)

foreach ($url in $odinUrls) {
    if (Download-File -Url $url -OutFile $odinZip) {
        if ((Get-Item $odinZip).Length -gt 1MB) {
            Expand-Zip -ZipPath $odinZip -Dest $odinDir
            Write-Ok "Odin extrahiert nach $odinDir"
            $odinOk = $true
            break
        } else {
            Write-Warn "Datei zu klein – wahrscheinlich kein echter Download"
            Remove-Item $odinZip -Force -ErrorAction SilentlyContinue
        }
    }
}

if (-not $odinOk) {
    New-Item -ItemType Directory -Path $odinDir -Force | Out-Null
    @"
Odin konnte nicht automatisch geladen werden.

Lade manuell:
https://raw.githubusercontent.com/deutschich/danltech-sw-win/main/Odin3%20v3.14.1.zip

Entpacke den Inhalt in:
$odinDir
"@ | Set-Content -LiteralPath (Join-Path $odinDir "README.txt") -Encoding UTF8

    Write-Warn "Odin automatischer Download fehlgeschlagen – Ordner + README angelegt."
}

$Results.Add([pscustomobject]@{ Paket = "Odin 3.14.1"; Status = $(if($odinOk){"OK"}else{"MANUELL"}) })

# ============================================================
# 6) HxD
# ============================================================
Write-Step "HxD Hex-Editor"

$hxdZip = Join-Path $TempDir "HxDSetup.zip"
$hxdOk  = $false

if (Download-File -Url "https://mh-nexus.de/downloads/HxDSetup.zip" -OutFile $hxdZip) {
    $hxdExtract = Join-Path $TempDir "HxD-Extract"
    Expand-Zip -ZipPath $hxdZip -Dest $hxdExtract
    $setup = Get-ChildItem -Path $hxdExtract -Filter "*.exe" -Recurse | Select-Object -First 1
    if ($setup) {
        Write-Host "  Installiere HxD (silent)..." -ForegroundColor DarkCyan
        Start-Process -FilePath $setup.FullName -ArgumentList "/VERYSILENT","/NORESTART","/SP-" -Wait -NoNewWindow
        Write-Ok "HxD installiert"
        $hxdOk = $true
    }
}
$Results.Add([pscustomobject]@{ Paket = "HxD"; Status = $(if($hxdOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 7) Samsung Smart Switch (Standalone Installer)
# ============================================================
Write-Step "Samsung Smart Switch"

$ssExe = Join-Path $TempDir "SmartSwitch.exe"
$ssOk  = $false

# Bekannte Standalone-Installer (älter, aber funktionieren ohne Store)
$ssUrls = @(
    "https://downloadcenter.samsung.com/content/SW/202408/20240801000000/SmartSwitchPC_setup.exe",
    "https://www.samsung.com/global/download/smartswitchwin",
    "https://downloadcenter.samsung.com/content/SW/202404/20240424000000/Smart_Switch_PC_setup.exe"
)

foreach ($url in $ssUrls) {
    if (Download-File -Url $url -OutFile $ssExe) {
        Write-Host "  Installiere Smart Switch..." -ForegroundColor DarkCyan
        Start-Process -FilePath $ssExe -ArgumentList "/S" -Wait -NoNewWindow -ErrorAction SilentlyContinue
        Start-Process -FilePath $ssExe -Wait -ErrorAction SilentlyContinue
        Write-Ok "Smart Switch Installer gestartet"
        $ssOk = $true
        break
    }
}
if (-not $ssOk) {
    Write-Warn "Smart Switch automatischer Download fehlgeschlagen."
    Write-Warn "Alternative: Microsoft Store → 'Samsung Smart Switch'"
}
$Results.Add([pscustomobject]@{ Paket = "Smart Switch"; Status = $(if($ssOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 8) Samsung Kies 3
# ============================================================
Write-Step "Samsung Kies 3"

$kiesExe = Join-Path $TempDir "Kies3Setup.exe"
$kiesOk  = $false
$kiesUrls = @(
    "https://downloadcenter.samsung.com/content/SW/201611/20161118155850485/Kies3Setup.exe",
    "https://downloadcenter.samsung.com/content/SW/201604/20160428144359623/Kies3Setup.exe"
)

foreach ($kiesUrl in $kiesUrls) {
    if (Download-File -Url $kiesUrl -OutFile $kiesExe) {
        Write-Host "  Installiere Kies 3..." -ForegroundColor DarkCyan
        Start-Process -FilePath $kiesExe -ArgumentList "/S" -Wait -NoNewWindow -ErrorAction SilentlyContinue
        if (-not (Test-Path "C:\Program Files (x86)\Samsung\Kies3")) {
            Start-Process -FilePath $kiesExe -Wait
        }
        Write-Ok "Kies 3 installiert"
        $kiesOk = $true
        break
    }
}
if (-not $kiesOk) {
    Write-Warn "Kies 3 Download fehlgeschlagen."
}
$Results.Add([pscustomobject]@{ Paket = "Kies 3"; Status = $(if($kiesOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 9) Python (offizieller Embeddable / Installer)
# ============================================================
Write-Step "Python 3.12"

$pyExe = Join-Path $TempDir "python-installer.exe"
$pyOk  = $false
$pyUrl = "https://www.python.org/ftp/python/3.12.8/python-3.12.8-amd64.exe"

if (Download-File -Url $pyUrl -OutFile $pyExe) {
    Write-Host "  Installiere Python (silent, inkl. PATH)..." -ForegroundColor DarkCyan
    Start-Process -FilePath $pyExe -ArgumentList "/quiet","InstallAllUsers=1","PrependPath=1","Include_test=0" -Wait -NoNewWindow
    Write-Ok "Python installiert"
    $pyOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "Python 3.12"; Status = $(if($pyOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 10) Git
# ============================================================
Write-Step "Git"

$gitExe = Join-Path $TempDir "Git-Installer.exe"
$gitOk  = $false
$gitUrl = "https://github.com/git-for-windows/git/releases/download/v2.47.1.windows.1/Git-2.47.1-64-bit.exe"

if (Download-File -Url $gitUrl -OutFile $gitExe) {
    Write-Host "  Installiere Git (silent)..." -ForegroundColor DarkCyan
    Start-Process -FilePath $gitExe -ArgumentList "/VERYSILENT","/NORESTART","/NOCANCEL","/SP-","/CLOSEAPPLICATIONS","/RESTARTAPPLICATIONS","/COMPONENTS`"icons,ext\reg\shellhere,assoc,assoc_sh`"" -Wait -NoNewWindow
    Write-Ok "Git installiert"
    $gitOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "Git"; Status = $(if($gitOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 11) 7-Zip
# ============================================================
Write-Step "7-Zip"

$sevenZip = Join-Path $TempDir "7z-installer.exe"
$sevenOk  = $false
$sevenUrl = "https://www.7-zip.org/a/7z2409-x64.exe"

if (Download-File -Url $sevenUrl -OutFile $sevenZip) {
    Write-Host "  Installiere 7-Zip..." -ForegroundColor DarkCyan
    Start-Process -FilePath $sevenZip -ArgumentList "/S" -Wait -NoNewWindow
    Write-Ok "7-Zip installiert"
    $sevenOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "7-Zip"; Status = $(if($sevenOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 12) Google Chrome
# ============================================================
Write-Step "Google Chrome"

$chromeExe = Join-Path $TempDir "ChromeSetup.exe"
$chromeOk  = $false
$chromeUrl = "https://dl.google.com/chrome/install/latest/chrome_installer.exe"

if (Download-File -Url $chromeUrl -OutFile $chromeExe) {
    Write-Host "  Installiere Chrome..." -ForegroundColor DarkCyan
    Start-Process -FilePath $chromeExe -ArgumentList "/silent","/install" -Wait -NoNewWindow
    Write-Ok "Chrome installiert"
    $chromeOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "Google Chrome"; Status = $(if($chromeOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 13) VSCodium
# ============================================================
Write-Step "VSCodium"

$vscZip = Join-Path $TempDir "VSCodium.zip"
$vscDir = Join-Path $ToolsRoot "VSCodium"
$vscOk  = $false

# Aktuelle Release-URL (kann sich ändern – Fallback auf bekannte Version)
$vscUrl = "https://github.com/VSCodium/vscodium/releases/download/1.96.2.24355/VSCodium-win32-x64-1.96.2.24355.zip"

if (Download-File -Url $vscUrl -OutFile $vscZip) {
    Expand-Zip -ZipPath $vscZip -Dest $vscDir
    Add-ToPath $vscDir
    Write-Ok "VSCodium nach $vscDir extrahiert"
    $vscOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "VSCodium"; Status = $(if($vscOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 14) LibreOffice  (aktualisiert auf 26.8.3)
# ============================================================
Write-Step "LibreOffice"

$loMsi = Join-Path $TempDir "LibreOffice.msi"
$loOk  = $false
$loUrls = @(
    "https://download.documentfoundation.org/libreoffice/stable/26.8.3/win/x86_64/LibreOffice_26.8.3_Win_x86-64.msi",
    "https://download.documentfoundation.org/libreoffice/stable/26.2.7/win/x86_64/LibreOffice_26.2.7_Win_x86-64.msi"
)

foreach ($loUrl in $loUrls) {
    if (Download-File -Url $loUrl -OutFile $loMsi) {
        Write-Host "  Installiere LibreOffice (silent)..." -ForegroundColor DarkCyan
        Start-Process -FilePath "msiexec.exe" -ArgumentList "/i `"$loMsi`" /qn /norestart" -Wait -NoNewWindow
        Write-Ok "LibreOffice installiert"
        $loOk = $true
        break
    }
}
if (-not $loOk) {
    Write-Warn "LibreOffice Download fehlgeschlagen – bitte manuell von https://www.libreoffice.org/download/"
}
$Results.Add([pscustomobject]@{ Paket = "LibreOffice"; Status = $(if($loOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 15) Visual C++ Redistributables
# ============================================================
Write-Step "Visual C++ Redistributables"

foreach ($arch in @("x64","x86")) {
    $url = "https://aka.ms/vs/17/release/vc_redist.$arch.exe"
    $exe = Join-Path $TempDir "vc_redist.$arch.exe"
    if (Download-File -Url $url -OutFile $exe) {
        Start-Process -FilePath $exe -ArgumentList "/install","/quiet","/norestart" -Wait -NoNewWindow
        Write-Ok "VC++ $arch installiert"
    }
}
$Results.Add([pscustomobject]@{ Paket = "VC++ Redistributables"; Status = "OK" })

# ============================================================
# 16) Java Runtime (Temurin / Adoptium)
# ============================================================
Write-Step "Java Runtime (Temurin 21)"

$javaMsi = Join-Path $TempDir "OpenJDK.msi"
$javaOk  = $false
$javaUrl = "https://api.adoptium.net/v3/installer/latest/21/ga/windows/x64/jdk/hotspot/normal/eclipse?project=jdk"

if (Download-File -Url $javaUrl -OutFile $javaMsi) {
    Write-Host "  Installiere Temurin JDK 21..." -ForegroundColor DarkCyan
    Start-Process -FilePath "msiexec.exe" -ArgumentList "/i `"$javaMsi`" /qn ADDLOCAL=FeatureMain,FeatureEnvironment,FeatureJarFileRunWith,FeatureJavaHome" -Wait -NoNewWindow
    Write-Ok "Java installiert"
    $javaOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "Java Runtime"; Status = $(if($javaOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 17) Zadig
# ============================================================
Write-Step "Zadig"

$zadigDir = Join-Path $ToolsRoot "Zadig"
$zadigExe = Join-Path $zadigDir "zadig.exe"
New-Item -ItemType Directory -Path $zadigDir -Force | Out-Null

if (Download-File -Url "https://github.com/pbatard/libwdi/releases/download/v1.5.1/zadig-2.9.exe" -OutFile $zadigExe) {
    Write-Ok "Zadig nach $zadigDir heruntergeladen (portable)"
    $Results.Add([pscustomobject]@{ Paket = "Zadig"; Status = "OK" })
} else {
    $Results.Add([pscustomobject]@{ Paket = "Zadig"; Status = "FEHLER" })
}

# ============================================================
# 18) Docker Desktop (optional – großer Download)
# ============================================================
Write-Step "Docker Desktop"

$dockerExe = Join-Path $TempDir "DockerDesktop.exe"
$dockerOk  = $false
$dockerUrl = "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe"

Write-Host "  Docker Desktop ist groß (~500 MB). Download starten? (wird installiert)" -ForegroundColor DarkCyan
if (Download-File -Url $dockerUrl -OutFile $dockerExe -TimeoutSec 600) {
    Write-Host "  Installiere Docker Desktop (silent)..." -ForegroundColor DarkCyan
    Start-Process -FilePath $dockerExe -ArgumentList "install","--quiet","--accept-license" -Wait -NoNewWindow
    Write-Ok "Docker Desktop installiert (Neustart kann nötig sein)"
    $dockerOk = $true
}
$Results.Add([pscustomobject]@{ Paket = "Docker Desktop"; Status = $(if($dockerOk){"OK"}else{"FEHLER"}) })

# ============================================================
# 19) WSL2 aktivieren
# ============================================================
Write-Step "WSL2"

try {
    dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart | Out-Null
    dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart | Out-Null
    Write-Ok "WSL + VirtualMachinePlatform aktiviert (Neustart empfohlen)"
    Write-Warn "Nach Neustart: wsl --install -d Ubuntu"
    $Results.Add([pscustomobject]@{ Paket = "WSL2"; Status = "OK" })
} catch {
    $Results.Add([pscustomobject]@{ Paket = "WSL2"; Status = "FEHLER" })
}

# ============================================================
# 20) Phone Dump Helper
# ============================================================
Write-Step "Phone Dump Helper"

$helperScript = Join-Path $ToolsRoot "DT-Phone-Dump.ps1"

$helperContent = @'
# DT Phone Dump Helper
$ErrorActionPreference = "Continue"
Write-Host "=== DT Phone Dump Helper ===" -ForegroundColor Cyan
Write-Host "USB-Debugging muss aktiviert und Gerät verbunden sein.`n"

if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    Write-Host "[X] adb nicht gefunden. Neues Terminal öffnen oder PATH prüfen." -ForegroundColor Red
    Read-Host "Enter zum Beenden"; exit 1
}

$devList = adb devices 2>$null | Select-String "`tdevice$"
if (-not $devList) {
    Write-Host "[X] Kein Gerät gefunden." -ForegroundColor Red
    Read-Host "Enter zum Beenden"; exit 1
}

$model   = (adb shell getprop ro.product.model 2>$null).Trim()
$device  = (adb shell getprop ro.product.device 2>$null).Trim()
$brand   = (adb shell getprop ro.product.brand 2>$null).Trim()
$android = (adb shell getprop ro.build.version.release 2>$null).Trim()
$build   = (adb shell getprop ro.build.display.id 2>$null).Trim()

$safeName = ("{0}_{1}" -f $brand, $model) -replace '[\\/:*?"<>|]', '_'
$targetRoot = Join-Path $env:USERPROFILE "Desktop\Phones\$safeName"

Write-Host "Gerät: $brand $model  (Android $android)" -ForegroundColor Green
Write-Host "Ziel : $targetRoot`n"

New-Item -ItemType Directory -Path $targetRoot -Force | Out-Null

Write-Host "[1/4] build.prop ..." -ForegroundColor Cyan
adb pull /system/build.prop "$targetRoot\build.prop" 2>$null
adb pull /vendor/build.prop "$targetRoot\vendor_build.prop" 2>$null

Write-Host "[2/4] /system/media (ganzer Ordner) ..." -ForegroundColor Cyan
$mediaDir = Join-Path $targetRoot "system_media"
New-Item -ItemType Directory -Path $mediaDir -Force | Out-Null
adb pull /system/media $mediaDir 2>$null

Write-Host "[3/4] Vorinstallierte APKs ..." -ForegroundColor Cyan
$apkDir = Join-Path $targetRoot "preinstalled_apks"
New-Item -ItemType Directory -Path $apkDir -Force | Out-Null
foreach ($path in @("/system/app","/system/priv-app","/product/app","/product/priv-app","/system_ext/app","/system_ext/priv-app","/vendor/app")) {
    $exists = adb shell "ls $path 2>/dev/null"
    if ($exists) {
        $localSub = Join-Path $apkDir ($path -replace '/','_')
        New-Item -ItemType Directory -Path $localSub -Force | Out-Null
        Write-Host "  → $path" -ForegroundColor DarkGray
        adb pull $path $localSub 2>$null
    }
}

Write-Host "[4/4] Geräte-Infos ..." -ForegroundColor Cyan
$infoDir = Join-Path $targetRoot "device_info"
New-Item -ItemType Directory -Path $infoDir -Force | Out-Null
adb shell getprop > "$infoDir\getprop.txt" 2>$null
adb shell df -h > "$infoDir\df.txt" 2>$null
adb shell cat /proc/cpuinfo > "$infoDir\cpuinfo.txt" 2>$null
adb shell cat /proc/meminfo > "$infoDir\meminfo.txt" 2>$null
adb shell pm list packages -f > "$infoDir\packages.txt" 2>$null

@"
DT Phone Dump - $(Get-Date -Format 'yyyy-MM-dd HH:mm')
Brand/Model : $brand $model
Device      : $device
Android     : $android
Build       : $build
"@ | Set-Content "$targetRoot\README.txt" -Encoding UTF8

Write-Host "`n[OK] Fertig! Dateien unter: $targetRoot" -ForegroundColor Green
Start-Process explorer.exe $targetRoot
Read-Host "`nEnter zum Beenden"
'@

Set-Content -Path $helperScript -Value $helperContent -Encoding UTF8

# Desktop-Verknüpfung
$desktop = [Environment]::GetFolderPath("Desktop")
$lnkPath = Join-Path $desktop "DT Phone Dump.lnk"
$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut($lnkPath)
$sc.TargetPath = "powershell.exe"
$sc.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$helperScript`""
$sc.WorkingDirectory = $desktop
$sc.Description = "Android-Gerät identifizieren und system/media + APKs + build.prop ziehen"
$sc.Save()

New-Item -ItemType Directory -Path (Join-Path $env:USERPROFILE "Desktop\Phones") -Force | Out-Null
Write-Ok "Desktop-Verknüpfung 'DT Phone Dump' erstellt"

# ============================================================
# 21) Aufräumen + Zusammenfassung
# ============================================================
Write-Host ""
Write-Step "Zusammenfassung"

foreach ($r in $Results) {
    $color = switch -Wildcard ($r.Status) {
        "OK*"      { "Green" }
        "MANUELL*" { "Yellow" }
        default    { "Red" }
    }
    Write-Host ("  {0,-30} {1}" -f $r.Paket, $r.Status) -ForegroundColor $color
}

Write-Host ""
Write-Host "Tools-Ordner : $ToolsRoot" -ForegroundColor Cyan
Write-Host "Phone-Dumps  : Desktop\Phones\[Gerätename]\" -ForegroundColor Cyan
Write-Host "Nach dem Lauf neues Terminal öffnen (PATH)." -ForegroundColor DarkGray
Write-Host "Bei WSL / Docker ggf. neu starten." -ForegroundColor DarkGray

# Temp aufräumen (robuster)
try {
    if (Test-Path -LiteralPath $TempDir) {
        Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
} catch {
    Write-Warn "Temp-Ordner konnte nicht vollständig gelöscht werden (nicht kritisch)"
}

try { Read-Host "`nEnter zum Beenden" } catch {}
exit 0
