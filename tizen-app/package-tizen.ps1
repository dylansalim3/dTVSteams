param(
  [string]$TvIp = "",
  [string]$Profile = "",
  [switch]$InstallOnly
)

$ErrorActionPreference = "Stop"
$tizenDir = Split-Path -Parent $MyInvocation.MyCommand.Path

foreach ($sdkRoot in @("$env:USERPROFILE\tizen-studio", "C:\tizen-studio", "D:\tizen-studio")) {
  $ideBin = Join-Path $sdkRoot "tools\ide\bin"
  $toolsDir = Join-Path $sdkRoot "tools"
  if ((Test-Path $ideBin) -and ($env:Path -notlike "*$ideBin*")) {
    $env:Path = "$ideBin;$toolsDir;$env:Path"
  }
}

if (-not (Get-Command tizen -ErrorAction SilentlyContinue)) {
  Write-Error "找不到 'tizen' CLI。請先安裝 Tizen Studio 並將 <TIZEN_STUDIO>/tools/ide/bin 加入 PATH。"
}
if (-not (Get-Command sdb -ErrorAction SilentlyContinue)) {
  Write-Error "找不到 'sdb' CLI。請先將 <TIZEN_STUDIO>/tools 加入 PATH。"
}

Push-Location $tizenDir
try {
  if (-not $InstallOnly) {
    Write-Host "1. 正在建置 Tizen Web 套件..." -ForegroundColor Cyan
    tizen build-web -- .
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "2. 正在打包與簽章 .wgt..." -ForegroundColor Cyan
    if ([string]::IsNullOrWhiteSpace($Profile)) {
      tizen package -t wgt -- .buildResult
    } else {
      tizen package -t wgt -s $Profile -- .buildResult
    }
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
  }

  $wgtFile = Get-ChildItem -Path $tizenDir -Recurse -Filter "*.wgt" |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 1

  if (-not $wgtFile) {
    Write-Error "找不到編譯完成的 .wgt 檔案。"
  }

  Write-Host "已產生套件：$($wgtFile.FullName)" -ForegroundColor Green

  if (-not [string]::IsNullOrWhiteSpace($TvIp)) {
    $endpoint = if ($TvIp.Contains(":")) { $TvIp } else { "$TvIp`:26101" }
    Write-Host "3. 正在連線 Samsung 電視 ($endpoint)..." -ForegroundColor Cyan
    sdb connect $endpoint
    $devices = sdb devices
    Write-Host $devices

    $target = ($devices | Select-String -Pattern "device\s+(\S+)" | ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($target)) {
      Write-Error "找不到已連線的 Samsung 電視裝置，請確認電視已開啟開發者模式 (12345) 並設定此電腦 IP。"
    }
    Write-Host "4. 正在安裝至 $target..." -ForegroundColor Cyan
    tizen install -n $wgtFile.FullName -t $target
  } else {
    Write-Host "提示：傳入 -TvIp 192.168.x.x -Profile <你的憑證名稱> 可自動安裝到電視。" -ForegroundColor Yellow
  }
} finally {
  Pop-Location
}
