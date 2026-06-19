# Watch WoW / Hearthstone processes and auto-pause Leigod accelerator when they exit
# Usage: powershell -File watch-wow.ps1
#   or double-click watch-wow.bat

param(
    [int]$CheckInterval = 5
)

# ============================================
# === 雷神加速器配置 (从文件读取) ===
# ============================================
$configFile = Join-Path $PSScriptRoot "watch-wow.config.json"
$leigodUsername = ""
$leigodPassword = ""

if (Test-Path $configFile) {
    try {
        $config = Get-Content $configFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $leigodUsername = $config.leigod_username
        $leigodPassword = $config.leigod_password
    }
    catch {
        Write-Host "WARNING: Failed to parse config file: $_" -ForegroundColor Yellow
    }
} else {
    # Create template config file on first run
    $exampleConfig = @"
{
    "leigod_username": "",
    "leigod_password": ""
}
"@
    try {
        Set-Content -Path $configFile -Value $exampleConfig -Encoding UTF8
        Write-Host "Config file created: $configFile" -ForegroundColor Cyan
        Write-Host "Please edit it and fill in your Leigod credentials." -ForegroundColor Cyan
    }
    catch {
        Write-Host "WARNING: Could not create config file at $configFile" -ForegroundColor Yellow
    }
}
# ============================================

$acceleratorPath = "D:\LeiGod_Acc\leigod_launcher.exe"

# Games to monitor: process name and display title
$gamesToMonitor = @(
    @{ ProcessName = "Wow";        Title = "魔兽世界" },
    @{ ProcessName = "Hearthstone"; Title = "炉石传说" }
)

# ============================================
# === Leigod API Functions ===
# ============================================
$leigodApiKey = "5C5A639C20665313622F51E93E3F2783"
$leigodLoginUrl = "https://webapi.leigod.com/api/auth/login/v1"
$leigodPauseUrl = "https://webapi.leigod.com/api/user/pause"
$cachedToken = $null

# Load System.Web for URL encoding
Add-Type -AssemblyName System.Web -ErrorAction SilentlyContinue

function Get-UrlEncode {
    param([string]$Str)
    $encoded = [System.Web.HttpUtility]::UrlEncode($Str)
    # Return raw bytes from encoding (no extra Unicode escaping)
    return $encoded
}

function Get-MD5Hash {
    param([string]$InputString)
    $md5 = [System.Security.Cryptography.MD5]::Create()
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($InputString)
    $hash = $md5.ComputeHash($bytes)
    return [System.BitConverter]::ToString($hash).Replace("-", "").ToLower()
}

function Get-LeigodSign {
    param([hashtable]$Body)

    # Add timestamp
    $Body['ts'] = [DateTimeOffset]::Now.ToUnixTimeSeconds().ToString()

    # Sort keys and build query string
    $sortedKeys = $Body.Keys | Sort-Object
    $pairs = foreach ($k in $sortedKeys) {
        $ek = Get-UrlEncode $k
        $ev = Get-UrlEncode $Body[$k].ToString()
        "$ek=$ev"
    }
    $signStr = ($pairs -join "&") + "&key=" + $leigodApiKey
    $Body['sign'] = Get-MD5Hash $signStr
    return $Body
}

function Invoke-LeigodApi {
    param(
        [string]$Url,
        [hashtable]$Body
    )

    $signedBody = Get-LeigodSign $Body
    $formData = ($signedBody.Keys | ForEach-Object {
        "$_=" + [System.Web.HttpUtility]::UrlEncode($signedBody[$_].ToString())
    }) -join "&"

    $headers = @{
        "User-Agent" = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"
        "Content-Type" = "application/x-www-form-urlencoded; charset=UTF-8"
        "Accept" = "application/json, text/javascript, */*; q=0.01"
        "Referer" = "https://www.legod.com/"
    }

    try {
        $response = Invoke-WebRequest -Uri $Url -Method Post -Body $formData -Headers $headers -UseBasicParsing -TimeoutSec 15
        $json = $response.Content | ConvertFrom-Json
        return $json
    }
    catch {
        Write-Host "API request failed: $_" -ForegroundColor Red
        return $null
    }
}

function Invoke-LeigodLogin {
    Write-Host "Logging into Leigod..." -ForegroundColor Cyan

    $body = @{
        account_token = "null"
        country_code  = "86"
        lang          = "zh_CN"
        mobile_num    = $leigodUsername
        os_type       = "4"
        password      = Get-MD5Hash $leigodPassword
        region_code   = "1"
        src_channel   = "guanwang"
        username      = $leigodUsername
    }

    $result = Invoke-LeigodApi -Url $leigodLoginUrl -Body $body

    if ($result -and $result.code -eq 0) {
        $script:cachedToken = $result.data.login_info.account_token
        Write-Host "Leigod login successful!" -ForegroundColor Green
        return $true
    }
    else {
        $msg = if ($result) { $result.msg } else { "Network error" }
        Write-Host "Leigod login failed: $msg" -ForegroundColor Red
        return $false
    }
}

function Pause-LeigodAccelerator {
    if (-not $script:cachedToken) {
        Write-Host "No cached token, attempting login first..." -ForegroundColor Yellow
        $ok = Invoke-LeigodLogin
        if (-not $ok) { return $false }
    }

    Write-Host "Pausing Leigod accelerator..." -ForegroundColor Cyan

    $body = @{
        account_token = $script:cachedToken
        lang          = "zh_CN"
        os_type       = "4"
    }

    $result = Invoke-LeigodApi -Url $leigodPauseUrl -Body $body

    if ($result -and $result.code -eq 0) {
        Write-Host "Accelerator paused successfully!" -ForegroundColor Green
        return $true
    }
    elseif ($result -and $result.code -eq 400006) {
        # Token expired, re-login and retry once
        Write-Host "Token expired, re-logging in..." -ForegroundColor Yellow
        $ok = Invoke-LeigodLogin
        if ($ok) {
            Write-Host "Retrying pause..." -ForegroundColor Cyan
            $body.account_token = $script:cachedToken
            $result = Invoke-LeigodApi -Url $leigodPauseUrl -Body $body
            if ($result -and $result.code -eq 0) {
                Write-Host "Accelerator paused successfully!" -ForegroundColor Green
                return $true
            }
        }
        Write-Host "Pause failed after re-login." -ForegroundColor Red
        return $false
    }
    else {
        $msg = if ($result) { "$($result.code): $($result.msg)" } else { "Network error" }
        Write-Host "Pause failed: $msg" -ForegroundColor Red
        return $false
    }
}

# ============================================
# === Main Script ===
# ============================================

# Use WScript.Shell COM for popup (always available, no assembly needed)
$wshell = New-Object -ComObject Wscript.Shell

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Game Process Monitor + Leigod Auto-Pause" -ForegroundColor Green
foreach ($g in $gamesToMonitor) {
    Write-Host "  Monitoring: $($g.ProcessName).exe ($($g.Title))" -ForegroundColor Green
}
Write-Host "========================================" -ForegroundColor Cyan

# Launch accelerator
if (Test-Path $acceleratorPath) {
    Write-Host "Launching accelerator..." -ForegroundColor Cyan
    Start-Process -FilePath $acceleratorPath
    Write-Host "Accelerator launched: $acceleratorPath" -ForegroundColor Green
} else {
    Write-Host "WARNING: Accelerator not found at $acceleratorPath" -ForegroundColor Red
    Write-Host "Please update `$acceleratorPath in the script." -ForegroundColor Red
}

# Pre-login to Leigod (if credentials configured)
if ($leigodUsername -and $leigodPassword) {
    Start-Sleep -Seconds 3  # Wait for accelerator to initialize
    Invoke-LeigodLogin | Out-Null
} else {
    Write-Host "WARNING: Leigod credentials not configured." -ForegroundColor Yellow
    Write-Host "Auto-pause will not work. Please edit: $configFile" -ForegroundColor Yellow
}

Write-Host "Press Ctrl+C to stop monitoring"
Write-Host ""

# Track which games we are currently waiting for
$waitingFor = @{}

while ($true) {
    foreach ($game in $gamesToMonitor) {
        $proc = Get-Process -Name $game.ProcessName -ErrorAction SilentlyContinue
        $key = $game.ProcessName

        if ($proc -and -not $waitingFor[$key]) {
            # Game just started running
            $waitingFor[$key] = $true
            $time = Get-Date -Format 'HH:mm:ss'
            Write-Host "[$time] $($game.Title) ($($game.ProcessName).exe) detected - waiting for exit..." -ForegroundColor Yellow
        }
        elseif (-not $proc -and $waitingFor[$key]) {
            # Game just exited
            $waitingFor[$key] = $false
            $time = Get-Date -Format 'HH:mm:ss'
            Write-Host "[$time] $($game.Title) has exited!" -ForegroundColor Red

            # Auto-pause Leigod accelerator
            $paused = $false
            if ($leigodUsername -and $leigodPassword) {
                $paused = Pause-LeigodAccelerator
            }

            # Show popup with result
            if ($paused) {
                $popupResult = $wshell.Popup(
                    "$($game.Title)已退出！`n`n雷神加速器已自动暂停。",  # text
                    5,        # auto-close after 5 seconds
                    "提醒",    # title
                    64 + 0    # 64=Info icon, 0=OK button only
                )
            } else {
                $popupResult = $wshell.Popup(
                    "$($game.Title)已退出！`n`n暂停加速器失败，请手动暂停。",  # text
                    0,        # wait forever until user clicks OK
                    "提醒",    # title
                    48 + 0    # 48=Warning icon, 0=OK button only
                )
            }
        }
    }
    Start-Sleep -Seconds $CheckInterval
}
