# Установка:  irm https://raw.githubusercontent.com/maks-gargamel/code-reviewer-1/main/install.ps1 | iex
# Параметры через переменные окружения (задать перед запуском):
#   $env:CR_VERSION      - версия (по умолчанию latest)
#   $env:CR_INSTALL_DIR  - папка установки
#   $env:CR_LOCAL_BINARY - путь к локальному exe вместо скачивания
#   $env:CR_UNINSTALL=1  - удалить

$ErrorActionPreference = "Stop"

$Version     = if ($env:CR_VERSION)      { $env:CR_VERSION }      else { "latest" }
$InstallDir  = if ($env:CR_INSTALL_DIR)  { $env:CR_INSTALL_DIR }  else { "$env:LOCALAPPDATA\Programs\code-reviewer" }
$LocalBinary = if ($env:CR_LOCAL_BINARY) { $env:CR_LOCAL_BINARY } else { "" }
$Uninstall   = [bool]$env:CR_UNINSTALL

$Repo      = "maks-gargamel/code-reviewer-1"
$Asset     = "code-reviewer-windows-x86_64.exe"
$TargetExe = Join-Path $InstallDir "code-reviewer.exe"
$AliasCmd  = Join-Path $InstallDir "cr.cmd"

if ($Uninstall) {
    foreach ($file in @($TargetExe, $AliasCmd)) {
        if (Test-Path $file) {
            Remove-Item -Force $file
            Write-Host "Удалено: $file"
        }
    }
}
else {
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

    if ($LocalBinary -ne "") {
        if (-not (Test-Path $LocalBinary)) {
            throw "Файл не найден: $LocalBinary"
        }
        Copy-Item -Force $LocalBinary $TargetExe
    }
    else {
        if ($Version -eq "latest") {
            $BaseUrl = "https://github.com/$Repo/releases/latest/download/$Asset"
        } else {
            $BaseUrl = "https://github.com/$Repo/releases/download/$Version/$Asset"
        }

        $TempExe = Join-Path ([System.IO.Path]::GetTempPath()) $Asset
        $TempSum = "$TempExe.sha256"

        Write-Host "Скачивание $Asset ($Version)..."
        Invoke-WebRequest -Uri $BaseUrl -OutFile $TempExe

        try {
            Invoke-WebRequest -Uri "$BaseUrl.sha256" -OutFile $TempSum
            $Expected = ((Get-Content $TempSum -Raw).Trim().Split()[0]).ToLowerInvariant()
            $Actual   = (Get-FileHash -Path $TempExe -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($Expected -and ($Actual -ne $Expected)) {
                throw "Не совпала контрольная сумма SHA-256!"
            }
        } catch {
            if ($_.Exception.Message -like "*SHA-256*") { throw }
        } finally {
            if (Test-Path $TempSum) { Remove-Item -Force $TempSum }
        }

        Move-Item -Force $TempExe $TargetExe
    }

    Set-Content -Path $AliasCmd -Value "@echo off`r`n`"%~dp0code-reviewer.exe`" %*`r`n" -Encoding Ascii

    $UserPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if (-not $UserPath) { $UserPath = "" }
    $Parts = $UserPath -split ";" | Where-Object { $_ -ne "" }
    if ($Parts -notcontains $InstallDir) {
        $NewPath = ($Parts + $InstallDir) -join ";"
        [Environment]::SetEnvironmentVariable("Path", $NewPath, "User")
        $env:Path = "$env:Path;$InstallDir"
        Write-Host "Добавлено в пользовательский PATH: $InstallDir (перезапустите терминал при необходимости)"
    }

    Write-Host "Установлено: $TargetExe (и алиас $AliasCmd)"
    & $TargetExe --version
}
