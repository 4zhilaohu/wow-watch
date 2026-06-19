# Watch WoW / Hearthstone processes and remind to close accelerator when they exit
# Usage: powershell -File watch-wow.ps1
#   or double-click watch-wow.bat

param(
    [int]$CheckInterval = 5
)

$acceleratorPath = "D:\LeiGod_Acc\leigod_launcher.exe"

# Games to monitor: process name and display title
$gamesToMonitor = @(
    @{ ProcessName = "Wow";        Title = "魔兽世界" },
    @{ ProcessName = "Hearthstone"; Title = "炉石传说" }
)

# Use WScript.Shell COM for popup (always available, no assembly needed)
$wshell = New-Object -ComObject Wscript.Shell

Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Game Process Monitor" -ForegroundColor Green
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

            # Show popup dialog using WScript.Shell (reliable on all Windows)
            $popupResult = $wshell.Popup(
                "$($game.Title)已退出！`n`n请记得关闭加速器！",  # text
                0,        # wait forever until user clicks OK
                "提醒",    # title
                48 + 0    # 48=Warning icon, 0=OK button only
            )
        }
    }
    Start-Sleep -Seconds $CheckInterval
}
