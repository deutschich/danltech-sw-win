#Requires -RunAsAdministrator
# DT Phone Tools Installer - Fully automated, no winget
# Updated: 20.12.2026 - Fixed LibreOffice, Samsung USB Driver, Odin, Cleanup

$ErrorActionPreference = "Continue"
$ProgressPreference = "SilentlyContinue"

$ToolsRoot = "C:\DT-Phone-Tools"
$TempDir   = Join-Path $env:TEMP "DT-Phone-Tools-Temp"
$Desktop   = [Environment]::GetFolderPath("Desktop")

# Create folders
New-Item -ItemType Directory -Force -Path $ToolsRoot | Out-Null
New-Item -ItemType Directory -Force -Path $TempDir   | Out-Null
New-Item -ItemType Directory -Force -Path "$ToolsRoot\Odin" | Out-Null
New-Item -ItemType Directory -Force -Path "$ToolsRoot\Zadig" | Out-Null
New-Item -ItemType Directory -Force -Path "$ToolsRoot\VSCodium" | Out-Null

function Write-Section($title) {
    Write-Host ""
    Write-Host ("=" * 60) -ForegroundColor Cyan
    Write-Host " $title" -ForegroundColor Cyan
    Write-Host ("=" * 60) -ForegroundColor Cyan
}

function Download-File {
    param(
        [string[]]$Urls,
        [string]$OutFile,
        [string]$Name = "Datei"
    )
    foreach ($url in $Urls) {
        try {
            Write-Host "  Versuche: $url" -ForegroundColor DarkGray
            Invoke-WebRequest -Uri $url -OutFile $OutFile -UseBasicParsing -TimeoutSec 90
            if (Test-Path $OutFile -PathType Leaf) {
                $size = (Get-Item $OutFile).Length
                if ($size -gt 10000) {
                    Write-Host "  [OK] $Name heruntergeladen ($([math]::Round($size/1MB,1)) MB)" -ForegroundColor Green
                    return $true
                }
            }
        } catch {
            Write-Host "  [!] Fehlgeschlagen: $($_.Exception.Message)" -ForegroundColor Yellow
        }
    }
    Write-Host "  [!] Alle Quellen für $Name fehlgeschlagen" -ForegroundColor Red
    return $false
}

function Add-ToPath($folder) {
    $current = [Environment]::GetEnvironmentVariable("Path", "Machine")
    if ($current -notlike "*$folder*") {
        [Environment]::SetEnvironmentVariable("Path", "$current;$folder", "Machine")
        $env:Path += ";$folder"
        Write-Host "  [OK] PATH erweitert: $folder" -ForegroundColor Green
    }
}

# ============================================================
Write-Section "ADB + Fastboot (Platform-Tools)"
# ============================================================
$ptZip = "$TempDir\platform-tools.zip"
$ptUrls = @(
    "https://dl.google.com/android/repository/platform-tools-latest-windows.zip"
)
if (Download-File -Urls $ptUrls -OutFile $ptZip -Name "Platform-Tools") {
    Expand-Archive -Path $ptZip -DestinationPath "C:\" -Force
    Add-ToPath "C:\platform-tools"
    Write-Host "  [OK] ADB + Fastboot nach C:\platform-tools installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "Samsung USB Driver"
# ============================================================
Write-Host "  Hinweis: Wird normalerweise schon von Smart Switch oder Kies mitinstalliert." -ForegroundColor Yellow
Write-Host "  Offizielle Seite: https://developer.samsung.com/android-usb-driver" -ForegroundColor Yellow

$usbExe = "$TempDir\Samsung_USB_Driver.exe"
$usbUrls = @(
    # Direkte Links sind extrem unzuverlässig (häufig 404). 
    # Falls du einen stabilen Spiegel hast, hier eintragen.
)
if ($usbUrls.Count -gt 0 -and (Download-File -Urls $usbUrls -OutFile $usbExe -Name "Samsung USB Driver")) {
    Write-Host "  Installiere Samsung USB Driver..." -ForegroundColor Gray
    Start-Process -FilePath $usbExe -ArgumentList "/S" -Wait -ErrorAction SilentlyContinue
    Write-Host "  [OK] Samsung USB Driver installiert" -ForegroundColor Green
} else {
    Write-Host "  [SKIP] Automatischer Download übersprungen (Links zu unzuverlässig)." -ForegroundColor Yellow
    Write-Host "  Bitte bei Bedarf manuell von der offiziellen Samsung Developer Seite laden." -ForegroundColor Yellow
}

# ============================================================
Write-Section "Samsung Odin 3.14.1"
# ============================================================
Write-Host "  Odin wird von der Community verteilt (kein offizieller Samsung-Download)." -ForegroundColor Yellow
Write-Host "  Empfohlen: XDA Forums → suche nach 'Odin3_v3.14.1'" -ForegroundColor Yellow

$odinDir = "$ToolsRoot\Odin"
New-Item -ItemType Directory -Force -Path $odinDir | Out-Null

$odinZip = "$TempDir\Odin3_v3.14.1.zip"
$odinUrls = @(
    # Hier können stabile Spiegel eingetragen werden, sobald verfügbar.
    # Die meisten direkten Links sterben schnell.
)
if ($odinUrls.Count -gt 0 -and (Download-File -Urls $odinUrls -OutFile $odinZip -Name "Odin 3.14.1")) {
    Expand-Archive -Path $odinZip -DestinationPath $odinDir -Force
    Write-Host "  [OK] Odin nach $odinDir extrahiert" -ForegroundColor Green
} else {
    Write-Host "  [MANUELL] Bitte Odin3_v3.14.1.zip manuell nach $odinDir entpacken." -ForegroundColor Yellow
}

# ============================================================
Write-Section "HxD Hex-Editor"
# ============================================================
$hxdZip = "$TempDir\HxDSetup.zip"
$hxdUrls = @(
    "https://mh-nexus.de/downloads/HxDSetup.zip"
)
if (Download-File -Urls $hxdUrls -OutFile $hxdZip -Name "HxD") {
    Expand-Archive -Path $hxdZip -DestinationPath $TempDir -Force
    $hxdSetup = Get-ChildItem -Path $TempDir -Filter "HxDSetup*.exe" -Recurse | Select-Object -First 1
    if ($hxdSetup) {
        Write-Host "  Installiere HxD (silent)..." -ForegroundColor Gray
        Start-Process -FilePath $hxdSetup.FullName -ArgumentList "/VERYSILENT /NORESTART" -Wait
        Write-Host "  [OK] HxD installiert" -ForegroundColor Green
    }
}

# ============================================================
Write-Section "Samsung Smart Switch"
# ============================================================
$ssExe = "$TempDir\SmartSwitchSetup.exe"
$ssUrls = @(
    "https://www.samsung.com/global/download/smartswitchwin",
    "https://downloadcenter.samsung.com/content/SW/2024/SmartSwitch/SmartSwitchPC.exe"
)
Write-Host "  Versuche Smart Switch..." -ForegroundColor Gray
if (Download-File -Urls $ssUrls -OutFile $ssExe -Name "Smart Switch") {
    Write-Host "  Installiere Smart Switch..." -ForegroundColor Gray
    Start-Process -FilePath $ssExe -ArgumentList "/S" -Wait -ErrorAction SilentlyContinue
    Write-Host "  [OK] Smart Switch Installer gestartet" -ForegroundColor Green
} else {
    Write-Host "  [!] Automatischer Download fehlgeschlagen." -ForegroundColor Yellow
    Write-Host "      Bitte über Microsoft Store installieren: 'Samsung Smart Switch'" -ForegroundColor Yellow
}

# ============================================================
Write-Section "Samsung Kies 3"
# ============================================================
$kiesExe = "$TempDir\Kies3Setup.exe"
$kiesUrls = @(
    "https://downloadcenter.samsung.com/content/SW/201611/20161118155850485/Kies3Setup.exe",
    "https://downloadcenter.samsung.com/content/SW/201604/20160428144359623/Kies3Setup.exe"
)
if (Download-File -Urls $kiesUrls -OutFile $kiesExe -Name "Kies 3") {
    Write-Host "  Installiere Kies 3..." -ForegroundColor Gray
    Start-Process -FilePath $kiesExe -ArgumentList "/S" -Wait -ErrorAction SilentlyContinue
    Write-Host "  [OK] Kies 3 installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "Python 3.12"
# ============================================================
$pyExe = "$TempDir\python-3.12.8-amd64.exe"
$pyUrls = @(
    "https://www.python.org/ftp/python/3.12.8/python-3.12.8-amd64.exe"
)
if (Download-File -Urls $pyUrls -OutFile $pyExe -Name "Python") {
    Write-Host "  Installiere Python (silent, inkl. PATH)..." -ForegroundColor Gray
    Start-Process -FilePath $pyExe -ArgumentList "/quiet InstallAllUsers=1 PrependPath=1 Include_test=0" -Wait
    Write-Host "  [OK] Python installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "Git"
# ============================================================
$gitExe = "$TempDir\Git-64-bit.exe"
$gitUrls = @(
    "https://github.com/git-for-windows/git/releases/download/v2.47.1.windows.1/Git-2.47.1-64-bit.exe"
)
if (Download-File -Urls $gitUrls -OutFile $gitExe -Name "Git") {
    Write-Host "  Installiere Git (silent)..." -ForegroundColor Gray
    Start-Process -FilePath $gitExe -ArgumentList "/VERYSILENT /NORESTART /NOCANCEL /SP- /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS /COMPONENTS=`"icons,ext\reg\shellhere,assoc,assoc_sh`"" -Wait
    Write-Host "  [OK] Git installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "7-Zip"
# ============================================================
$7zExe = "$TempDir\7z2409-x64.exe"
$7zUrls = @(
    "https://www.7-zip.org/a/7z2409-x64.exe"
)
if (Download-File -Urls $7zUrls -OutFile $7zExe -Name "7-Zip") {
    Write-Host "  Installiere 7-Zip..." -ForegroundColor Gray
    Start-Process -FilePath $7zExe -ArgumentList "/S" -Wait
    Write-Host "  [OK] 7-Zip installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "Google Chrome"
# ============================================================
$chromeExe = "$TempDir\ChromeSetup.exe"
$chromeUrls = @(
    "https://dl.google.com/chrome/install/latest/chrome_installer.exe"
)
if (Download-File -Urls $chromeUrls -OutFile $chromeExe -Name "Chrome") {
    Write-Host "  Installiere Chrome..." -ForegroundColor Gray
    Start-Process -FilePath $chromeExe -ArgumentList "/silent /install" -Wait
    Write-Host "  [OK] Chrome installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "VSCodium"
# ============================================================
$vscZip = "$TempDir\VSCodium.zip"
$vscUrls = @(
    "https://github.com/VSCodium/vscodium/releases/download/1.96.2.24355/VSCodium-win32-x64-1.96.2.24355.zip"
)
if (Download-File -Urls $vscUrls -OutFile $vscZip -Name "VSCodium") {
    Expand-Archive -Path $vscZip -DestinationPath "$ToolsRoot\VSCodium" -Force
    Add-ToPath "$ToolsRoot\VSCodium"
    Write-Host "  [OK] VSCodium nach $ToolsRoot\VSCodium extrahiert" -ForegroundColor Green
}

# ============================================================
Write-Section "LibreOffice"
# ============================================================
$loMsi = "$TempDir\LibreOffice.msi"
$loUrls = @(
    "https://download.documentfoundation.org/libreoffice/stable/26.8.3/win/x86_64/LibreOffice_26.8.3_Win_x86-64.msi",
    "https://download.documentfoundation.org/libreoffice/stable/26.2.7/win/x86_64/LibreOffice_26.2.7_Win_x86-64.msi"
)
if (Download-File -Urls $loUrls -OutFile $loMsi -Name "LibreOffice") {
    Write-Host "  Installiere LibreOffice (silent)..." -ForegroundColor Gray
    Start-Process msiexec.exe -ArgumentList "/i `"$loMsi`" /qn /norestart" -Wait
    Write-Host "  [OK] LibreOffice installiert" -ForegroundColor Green
} else {
    Write-Host "  [!] LibreOffice Download fehlgeschlagen – bitte manuell von https://www.libreoffice.org/download/" -ForegroundColor Red
}

# ============================================================
Write-Section "Visual C++ Redistributables"
# ============================================================
$vcx64 = "$TempDir\vc_redist.x64.exe"
$vcx86 = "$TempDir\vc_redist.x86.exe"
$vcUrls64 = @("https://aka.ms/vs/17/release/vc_redist.x64.exe")
$vcUrls86 = @("https://aka.ms/vs/17/release/vc_redist.x86.exe")

if (Download-File -Urls $vcUrls64 -OutFile $vcx64 -Name "VC++ x64") {
    Start-Process -FilePath $vcx64 -ArgumentList "/install /quiet /norestart" -Wait
    Write-Host "  [OK] VC++ x64 installiert" -ForegroundColor Green
}
if (Download-File -Urls $vcUrls86 -OutFile $vcx86 -Name "VC++ x86") {
    Start-Process -FilePath $vcx86 -ArgumentList "/install /quiet /norestart" -Wait
    Write-Host "  [OK] VC++ x86 installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "Java Runtime (Temurin 21)"
# ============================================================
$javaMsi = "$TempDir\OpenJDK21.msi"
$javaUrls = @(
    "https://api.adoptium.net/v3/installer/latest/21/ga/windows/x64/jdk/hotspot/normal/eclipse?project=jdk"
)
if (Download-File -Urls $javaUrls -OutFile $javaMsi -Name "Temurin JDK 21") {
    Write-Host "  Installiere Temurin JDK 21..." -ForegroundColor Gray
    Start-Process msiexec.exe -ArgumentList "/i `"$javaMsi`" /qn ADDLOCAL=FeatureMain,FeatureEnvironment,FeatureJarFileRunWith,FeatureJavaHome" -Wait
    Write-Host "  [OK] Java installiert" -ForegroundColor Green
}

# ============================================================
Write-Section "Zadig"
# ============================================================
$zadigExe = "$ToolsRoot\Zadig\zadig.exe"
$zadigUrls = @(
    "https://github.com/pbatard/libwdi/releases/download/v1.5.1/zadig-2.9.exe"
)
if (Download-File -Urls $zadigUrls -OutFile $zadigExe -Name "Zadig") {
    Write-Host "  [OK] Zadig nach $ToolsRoot\Zadig heruntergeladen (portable)" -ForegroundColor Green
}

# ============================================================
Write-Section "Docker Desktop"
# ============================================================
$dockerExe = "$TempDir\DockerDesktopInstaller.exe"
$dockerUrls = @(
    "https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe"
)
Write-Host "  Docker Desktop ist groß (~500 MB)." -ForegroundColor Yellow
if (Download-File -Urls $dockerUrls -OutFile $dockerExe -Name "Docker Desktop") {
    Write-Host "  Installiere Docker Desktop (silent)..." -ForegroundColor Gray
    Start-Process -FilePath $dockerExe -ArgumentList "install --quiet --accept-license" -Wait
    Write-Host "  [OK] Docker Desktop installiert (Neustart kann nötig sein)" -ForegroundColor Green
}

# ============================================================
Write-Section "WSL2"
# ============================================================
try {
    dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart | Out-Null
    dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart | Out-Null
    Write-Host "  [OK] WSL + VirtualMachinePlatform aktiviert (Neustart empfohlen)" -ForegroundColor Green
    Write-Host "  [!] Nach Neustart: wsl --install -d Ubuntu" -ForegroundColor Yellow
} catch {
    Write-Host "  [!] WSL-Aktivierung fehlgeschlagen" -ForegroundColor Red
}

# ============================================================
Write-Section "Phone Dump Helper"
# ============================================================
$dumpScript = @'
# DT Phone Dump Helper
# Speichert unter Desktop\Phones\[Gerätename]\

$ErrorActionPreference = "Stop"
$Desktop = [Environment]::GetFolderPath("Desktop")
$PhonesRoot = Join-Path $Desktop "Phones"

if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    Write-Host "ADB nicht im PATH gefunden!" -ForegroundColor Red
    pause
    exit 1
}

Write-Host "Warte auf Gerät (USB-Debugging muss an sein)..." -ForegroundColor Cyan
adb wait-for-device

$model = (adb shell getprop ro.product.model).Trim()
$device = (adb shell getprop ro.product.device).Trim()
$safeName = ($model -replace '[\\/:*?"<>|]', '_')

$target = Join-Path $PhonesRoot $safeName
New-Item -ItemType Directory -Force -Path $target | Out-Null
New-Item -ItemType Directory -Force -Path "$target\system_media" | Out-Null
New-Item -ItemType Directory -Force -Path "$target\apks" | Out-Null

Write-Host "Gerät erkannt: $model ($device)" -ForegroundColor Green
Write-Host "Zielordner: $target" -ForegroundColor Green

# build.prop
adb pull /system/build.prop "$target\build.prop" 2>$null
adb shell getprop > "$target\getprop.txt"

# /system/media
Write-Host "Kopiere /system/media ..." -ForegroundColor Cyan
adb pull /system/media "$target\system_media" 2>$null

# Preinstalled APKs
Write-Host "Sammle vorinstallierte APKs ..." -ForegroundColor Cyan
$packages = adb shell pm list packages -f -s
foreach ($line in $packages) {
    if ($line -match 'package:(.+?)=(.+)') {
        $apkPath = $matches[1]
        $pkgName = $matches[2]
        $fileName = Split-Path $apkPath -Leaf
        adb pull $apkPath "$target\apks\$fileName" 2>$null
    }
}

Write-Host ""
Write-Host "Fertig! Alles liegt unter:" -ForegroundColor Green
Write-Host $target -ForegroundColor White
explorer $target
pause
'@

$dumpPath = "$ToolsRoot\DT-Phone-Dump.ps1"
$dumpScript | Out-File -FilePath $dumpPath -Encoding UTF8

# Desktop Shortcut
$WshShell = New-Object -ComObject WScript.Shell
$Shortcut = $WshShell.CreateShortcut("$Desktop\DT Phone Dump.lnk")
$Shortcut.TargetPath = "powershell.exe"
$Shortcut.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$dumpPath`""
$Shortcut.WorkingDirectory = $ToolsRoot
$Shortcut.IconLocation = "C:\platform-tools\adb.exe,0"
$Shortcut.Save()
Write-Host "  [OK] Desktop-Verknüpfung 'DT Phone Dump' erstellt" -ForegroundColor Green

# ============================================================
Write-Section "Zusammenfassung"
# ============================================================
Write-Host ""
Write-Host "  Tools-Ordner : $ToolsRoot" -ForegroundColor White
Write-Host "  Phone-Dumps  : Desktop\Phones\[Gerätename]\" -ForegroundColor White
Write-Host "  Nach dem Lauf neues Terminal öffnen (PATH)." -ForegroundColor Yellow
Write-Host "  Bei WSL / Docker ggf. neu starten." -ForegroundColor Yellow
Write-Host ""

# Cleanup (robuster gegen kurze Pfade / locked files)
try {
    if (Test-Path -LiteralPath $TempDir) {
        Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
} catch {
    Write-Host "  [!] Temp-Ordner konnte nicht vollständig gelöscht werden (nicht kritisch)" -ForegroundColor DarkYellow
}

Write-Host "Installer beendet." -ForegroundColor Cyan
