param(
    [switch]$SelfTest
)

$ErrorActionPreference = "Continue"

function Test-IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p = New-Object Security.Principal.WindowsPrincipal($id)
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

# Self-elevate. Keeping elevation inside the PS1 makes the BAT launcher reliable
# even if the USB/folder path contains spaces.
if (-not (Test-IsAdmin)) {
    try {
        $scriptPath = $MyInvocation.MyCommand.Path
        $args = @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", "`"$scriptPath`""
        )
        if ($SelfTest) { $args += "-SelfTest" }

        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $args
        exit 0
    } catch {
        Write-Host "Gagal meminta hak Administrator: $($_.Exception.Message)" -ForegroundColor Red
        Read-Host "Tekan Enter untuk keluar"
        exit 5
    }
}

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$LogDir = Join-Path $Root "Logs"
$ReportDir = Join-Path $Root "Reports"

try {
    New-Item -ItemType Directory -Path $LogDir -Force -ErrorAction Stop | Out-Null
    New-Item -ItemType Directory -Path $ReportDir -Force -ErrorAction Stop | Out-Null
} catch {
    Write-Host "ERROR: Tidak boleh menulis ke folder toolkit: $Root" -ForegroundColor Red
    Write-Host "Semak sama ada pendrive write-protected atau permission disekat." -ForegroundColor Yellow
    Read-Host "Tekan Enter untuk keluar"
    exit 6
}

$Stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$LogFile = Join-Path $LogDir "Cleaning_$env:COMPUTERNAME`_$Stamp.log"

function Log([string]$Text) {
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Text
    try { Add-Content -Path $LogFile -Value $line -ErrorAction Stop } catch {}
}

function Pause-Menu {
    Write-Host ""
    Read-Host "Tekan Enter untuk kembali ke menu"
}

function Banner {
    Clear-Host
    Write-Host "==============================================================" -ForegroundColor Cyan
    Write-Host "      DZUL TOOLKIT - PC CLEANING V2.3" -ForegroundColor Cyan
    Write-Host "==============================================================" -ForegroundColor Cyan
    Write-Host " PC      : $env:COMPUTERNAME"
    Write-Host " User    : $env:USERNAME"
    Write-Host " Log     : $LogFile"
    Write-Host " Reports : $ReportDir"
    Write-Host ""
}

function Run-Step {
    param(
        [string]$Activity,
        [int]$Percent,
        [scriptblock]$Action
    )
    Write-Progress -Activity "Dzul Toolkit - PC Cleaning V2.3" -Status $Activity -PercentComplete $Percent
    Write-Host ("[{0,3}%] {1}" -f $Percent, $Activity) -ForegroundColor Yellow
    Log $Activity
    try {
        & $Action
    } catch {
        Log ("ERROR: " + $_.Exception.Message)
        Write-Host ("  Amaran: " + $_.Exception.Message) -ForegroundColor Yellow
    }
}

function Get-SystemHealth {
    $result = [ordered]@{}
    $result.Computer = $env:COMPUTERNAME

    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $result.Manufacturer = $cs.Manufacturer
        $result.Model = $cs.Model
        $result.RAM_GB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
    } catch {
        $result.Manufacturer = "Unknown"
        $result.Model = "Unknown"
        $result.RAM_GB = 0
    }

    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $usedRam = $os.TotalVisibleMemorySize - $os.FreePhysicalMemory
        $ramPct = if ($os.TotalVisibleMemorySize -gt 0) {
            [math]::Round(($usedRam / $os.TotalVisibleMemorySize) * 100, 0)
        } else { 0 }
        $result.OS = $os.Caption
        $result.OSBuild = $os.BuildNumber
        $result.RAM_Used_Pct = $ramPct
        $result.LastBoot = $os.LastBootUpTime
    } catch {
        $result.OS = "Unknown"
        $result.OSBuild = "Unknown"
        $result.RAM_Used_Pct = 0
    }

    try {
        $cpu = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $result.CPU = $cpu.Name
        $result.CPU_Load_Pct = $cpu.LoadPercentage
    } catch {
        $result.CPU = "Unknown"
        $result.CPU_Load_Pct = 0
    }

    try {
        $vol = Get-Volume -DriveLetter C -ErrorAction Stop
        $sizeGB = [math]::Round($vol.Size/1GB,1)
        $freeGB = [math]::Round($vol.SizeRemaining/1GB,1)
        $freePct = if ($vol.Size -gt 0) {
            [math]::Round(($vol.SizeRemaining/$vol.Size)*100,0)
        } else { 0 }
        $result.C_Size_GB = $sizeGB
        $result.C_Free_GB = $freeGB
        $result.C_Free_Pct = $freePct
    } catch {
        $result.C_Size_GB = 0
        $result.C_Free_GB = 0
        $result.C_Free_Pct = 0
    }

    # Important V2.3 fix: identify the physical disk that actually contains C:
    # instead of simply choosing the first physical disk (which could be the USB).
    try {
        $sysDisk = Get-Partition -DriveLetter C -ErrorAction Stop | Get-Disk -ErrorAction Stop
        $result.DiskNumber = $sysDisk.Number
        $result.DiskName = $sysDisk.FriendlyName
        $result.DiskBus = $sysDisk.BusType
        $result.DiskHealth = [string]$sysDisk.HealthStatus
        $result.DiskOperational = ($sysDisk.OperationalStatus -join ", ")

        try {
            $pd = Get-PhysicalDisk -ErrorAction Stop |
                Where-Object { [string]$_.DeviceId -eq [string]$sysDisk.Number } |
                Select-Object -First 1
            if ($pd) {
                $result.DiskMedia = [string]$pd.MediaType
            } else {
                $result.DiskMedia = "Unknown"
            }
        } catch {
            $result.DiskMedia = "Unknown"
        }
    } catch {
        $result.DiskNumber = "Unknown"
        $result.DiskName = "Unknown"
        $result.DiskBus = "Unknown"
        $result.DiskHealth = "Unknown"
        $result.DiskOperational = "Unknown"
        $result.DiskMedia = "Unknown"
    }

    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $result.DefenderEnabled = $mp.AntivirusEnabled
        $result.RealTimeProtection = $mp.RealTimeProtectionEnabled
        $result.DefenderSignatureAgeDays = $mp.AntivirusSignatureAge
    } catch {
        $result.DefenderEnabled = "Unavailable"
        $result.RealTimeProtection = "Unavailable"
        $result.DefenderSignatureAgeDays = "Unavailable"
    }

    try {
        $av = Get-CimInstance -Namespace "root/SecurityCenter2" -ClassName AntiVirusProduct -ErrorAction Stop
        $names = @($av | ForEach-Object { $_.displayName } | Where-Object { $_ })
        $result.AntivirusProducts = if ($names.Count -gt 0) { $names -join ", " } else { "None detected" }
    } catch {
        $result.AntivirusProducts = "Unknown"
    }

    # Overall performance/storage health. Antivirus status is displayed but is
    # not used to downgrade the score because third-party AV can legitimately
    # disable Microsoft Defender.
    $severity = 0
    $reasons = @()

    if ($result.DiskHealth -and $result.DiskHealth -ne "Healthy" -and $result.DiskHealth -ne "Unknown") {
        $severity = 2
        $reasons += "Disk sistem C: tidak melaporkan status Healthy."
    }

    if ($result.C_Size_GB -gt 0) {
        if ($result.C_Free_Pct -lt 5 -or $result.C_Free_GB -lt 5) {
            $severity = [math]::Max($severity, 2)
            $reasons += "Ruang C: sangat rendah."
        } elseif ($result.C_Free_Pct -lt 20) {
            $severity = [math]::Max($severity, 1)
            $reasons += "Ruang C: kurang 20%."
        }
    } else {
        $severity = [math]::Max($severity, 1)
        $reasons += "Maklumat drive C: tidak dapat dibaca."
    }

    if ($result.RAM_Used_Pct -ge 95) {
        $severity = [math]::Max($severity, 2)
        $reasons += "Penggunaan RAM sangat tinggi semasa semakan."
    } elseif ($result.RAM_Used_Pct -ge 85) {
        $severity = [math]::Max($severity, 1)
        $reasons += "Penggunaan RAM tinggi semasa semakan."
    }

    switch ($severity) {
        0 { $result.Overall = "HEALTHY" }
        1 { $result.Overall = "WARNING" }
        2 { $result.Overall = "CRITICAL" }
    }

    $result.Reasons = if ($reasons.Count) {
        $reasons -join " "
    } else {
        "Tiada isu utama dikesan oleh pemeriksaan asas."
    }

    return [pscustomobject]$result
}

function Show-Health([object]$h) {
    Banner
    $color = "Green"
    if ($h.Overall -eq "WARNING") { $color = "Yellow" }
    if ($h.Overall -eq "CRITICAL") { $color = "Red" }

    Write-Host "================= HEALTH STATUS =================" -ForegroundColor White
    Write-Host ("STATUS KESELURUHAN : " + $h.Overall) -ForegroundColor $color
    Write-Host "-------------------------------------------------" -ForegroundColor DarkGray
    Write-Host ("Model              : {0} {1}" -f $h.Manufacturer, $h.Model)
    Write-Host ("OS                 : {0} (Build {1})" -f $h.OS, $h.OSBuild)
    Write-Host ("CPU                : {0}" -f $h.CPU)
    Write-Host ("CPU Load           : {0}%" -f $h.CPU_Load_Pct)
    Write-Host ("RAM                : {0} GB | Used {1}%" -f $h.RAM_GB, $h.RAM_Used_Pct)
    Write-Host ("Drive C:           : {0} GB | Free {1} GB ({2}%)" -f $h.C_Size_GB, $h.C_Free_GB, $h.C_Free_Pct)
    Write-Host ("System Disk        : Disk {0} | {1}" -f $h.DiskNumber, $h.DiskName)
    Write-Host ("Storage            : Media={0} | Bus={1}" -f $h.DiskMedia, $h.DiskBus)
    Write-Host ("Disk Health        : {0} / {1}" -f $h.DiskHealth, $h.DiskOperational)
    Write-Host ("Defender           : Enabled={0} | RealTime={1}" -f $h.DefenderEnabled, $h.RealTimeProtection)
    Write-Host ("Antivirus products : {0}" -f $h.AntivirusProducts)
    Write-Host "-------------------------------------------------" -ForegroundColor DarkGray
    Write-Host ("Catatan            : " + $h.Reasons) -ForegroundColor $color
    Write-Host ""
}

function Save-HealthReport {
    param(
        [object]$Health,
        [string]$Stage = "CHECK"
    )

    $safeStage = ($Stage -replace '[^A-Za-z0-9_-]', '_').ToUpper()
    $reportStamp = Get-Date -Format "yyyyMMdd_HHmmss_fff"
    $reportFile = Join-Path $ReportDir "Health_$env:COMPUTERNAME`_$safeStage`_$reportStamp.html"

    $statusColor = "#198754"
    if ($Health.Overall -eq "WARNING") { $statusColor = "#b7791f" }
    if ($Health.Overall -eq "CRITICAL") { $statusColor = "#b91c1c" }

    $html = @"
<!doctype html>
<html>
<head>
<meta charset="utf-8">
<title>PC Health Report - $($Health.Computer)</title>
<style>
body{font-family:Segoe UI,Arial,sans-serif;background:#f5f7fb;color:#1f2937;margin:0;padding:30px}
.wrap{max-width:900px;margin:auto}
.card{background:white;border-radius:14px;padding:24px;box-shadow:0 3px 16px rgba(0,0,0,.08);margin-bottom:18px}
h1{margin-top:0}.status{font-size:32px;font-weight:700;color:$statusColor}
table{width:100%;border-collapse:collapse}
td{padding:10px;border-bottom:1px solid #e5e7eb}
td:first-child{font-weight:600;width:34%}
.small{color:#6b7280;font-size:13px}
.note{padding:14px;border-left:5px solid $statusColor;background:#f9fafb}
</style>
</head>
<body>
<div class="wrap">
<div class="card">
<div class="small">Dzul Toolkit - PC Cleaning V2.3 | Stage: $safeStage</div>
<h1>PC Health Report</h1>
<div class="status">$($Health.Overall)</div>
<p>$($Health.Reasons)</p>
</div>
<div class="card">
<table>
<tr><td>Computer</td><td>$($Health.Computer)</td></tr>
<tr><td>Manufacturer / Model</td><td>$($Health.Manufacturer) $($Health.Model)</td></tr>
<tr><td>Operating System</td><td>$($Health.OS) (Build $($Health.OSBuild))</td></tr>
<tr><td>CPU</td><td>$($Health.CPU)</td></tr>
<tr><td>CPU Load</td><td>$($Health.CPU_Load_Pct)%</td></tr>
<tr><td>RAM</td><td>$($Health.RAM_GB) GB | Used $($Health.RAM_Used_Pct)%</td></tr>
<tr><td>Drive C:</td><td>$($Health.C_Size_GB) GB | Free $($Health.C_Free_GB) GB ($($Health.C_Free_Pct)%)</td></tr>
<tr><td>System Disk</td><td>Disk $($Health.DiskNumber) | $($Health.DiskName)</td></tr>
<tr><td>Storage</td><td>Media=$($Health.DiskMedia) | Bus=$($Health.DiskBus)</td></tr>
<tr><td>Disk Health</td><td>$($Health.DiskHealth) / $($Health.DiskOperational)</td></tr>
<tr><td>Defender</td><td>Enabled=$($Health.DefenderEnabled), RealTime=$($Health.RealTimeProtection)</td></tr>
<tr><td>AV Products</td><td>$($Health.AntivirusProducts)</td></tr>
</table>
</div>
<div class="card note">
<strong>Interpretasi:</strong><br>
HEALTHY = tiada isu utama dikesan oleh pemeriksaan asas.<br>
WARNING = keadaan patut diperiksa, contohnya ruang C: rendah atau RAM tinggi.<br>
CRITICAL = disk sistem tidak sihat, ruang C: sangat kritikal, atau RAM hampir habis ketika semakan.<br><br>
Status antivirus dipaparkan sebagai maklumat tetapi tidak menurunkan rating prestasi kerana antivirus pihak ketiga boleh mematikan Defender secara sah.
</div>
<div class="small">Generated: $(Get-Date)</div>
</div>
</body>
</html>
"@
    Set-Content -Path $reportFile -Value $html -Encoding UTF8
    Log "Health report [$safeStage]: $reportFile"
    return $reportFile
}

function Clean-Temp {
    $targets = @($env:TEMP, "$env:LOCALAPPDATA\Temp", "$env:WINDIR\Temp") | Select-Object -Unique
    foreach ($t in $targets) {
        if ([string]::IsNullOrWhiteSpace($t) -or !(Test-Path $t)) { continue }
        Log "Cleaning TEMP: $t"
        Get-ChildItem -LiteralPath $t -Force -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop
            } catch {
                # File in use / access denied: safely skip.
            }
        }
    }
}

function Empty-Recycle {
    try {
        Clear-RecycleBin -Force -ErrorAction Stop
        Log "Recycle Bin dibersihkan."
    } catch {
        Log "Recycle Bin kosong / tidak dapat dibersihkan."
    }
}

function Component-Cleanup {
    & dism.exe /Online /Cleanup-Image /StartComponentCleanup 2>&1 |
        Tee-Object -FilePath $LogFile -Append
    Log "DISM StartComponentCleanup exit code: $LASTEXITCODE"
}

function Optimize-C {
    & defrag.exe C: /O /U /V 2>&1 |
        Tee-Object -FilePath $LogFile -Append
    Log "Optimize C: exit code: $LASTEXITCODE"
}

function Defender-Quick {
    # V2.3: run scan in a background job so the shell can show live elapsed time
    # instead of appearing frozen at 90%.
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        if (-not $mp.AntivirusEnabled) {
            Write-Host "  Microsoft Defender tidak aktif. Quick Scan dilangkau." -ForegroundColor DarkYellow
            Log "Defender Quick Scan skipped: AntivirusEnabled=False."
            return
        }
    } catch {
        Write-Host "  Status Microsoft Defender tidak dapat dibaca. Scan dilangkau." -ForegroundColor DarkYellow
        Log "Defender Quick Scan skipped: Get-MpComputerStatus unavailable."
        return
    }

    $choice = Read-Host "  Jalankan Microsoft Defender Quick Scan? [Y/n]"
    if ($choice -and $choice.ToUpper() -eq "N") {
        Write-Host "  Defender Quick Scan dilangkau oleh pengguna." -ForegroundColor DarkYellow
        Log "Defender Quick Scan skipped by user."
        return
    }

    Write-Host ""
    Write-Host "  Microsoft Defender Quick Scan bermula..." -ForegroundColor Cyan
    Write-Host "  Nota: angka 90% ialah tahap workflow, bukan progress sebenar Defender." -ForegroundColor DarkGray
    Write-Host "  Toolkit akan paparkan masa berlalu sementara menunggu scan selesai." -ForegroundColor DarkGray
    Write-Host ""

    $start = Get-Date
    $job = $null

    try {
        $job = Start-Job -ScriptBlock {
            $ErrorActionPreference = "Stop"
            Start-MpScan -ScanType QuickScan -ErrorAction Stop
        }

        $spinner = @("|","/","-","\")
        $i = 0
        $warned30 = $false

        while ($job.State -eq "Running" -or $job.State -eq "NotStarted") {
            Start-Sleep -Seconds 2
            $elapsed = (Get-Date) - $start
            $timeText = "{0:00}:{1:00}:{2:00}" -f [int]$elapsed.TotalHours, $elapsed.Minutes, $elapsed.Seconds

            $cpuText = "n/a"
            $ramText = "n/a"
            try {
                $p = Get-Process -Name MsMpEng -ErrorAction Stop | Select-Object -First 1
                $cpuText = [math]::Round($p.CPU,1)
                $ramText = [math]::Round($p.WorkingSet64/1MB,0)
            } catch {}

            $spin = $spinner[$i % $spinner.Count]
            $i++

            Write-Host ("`r  [{0}] Status: SCANNING...  Elapsed: {1}  Defender CPU(s): {2}  RAM: {3} MB     " -f $spin,$timeText,$cpuText,$ramText) -NoNewline -ForegroundColor Yellow

            if (-not $warned30 -and $elapsed.TotalMinutes -ge 30) {
                Write-Host ""
                Write-Host "  Scan sudah melebihi 30 minit tetapi masih berjalan. Pada HDD/PC lama ini masih boleh berlaku." -ForegroundColor DarkYellow
                Write-Host "  Jika CPU/Disk masih aktif, biarkan scan selesai." -ForegroundColor DarkYellow
                $warned30 = $true
            }

            $job = Get-Job -Id $job.Id
        }

        Write-Host ""

        if ($job.State -eq "Completed") {
            Receive-Job -Job $job -ErrorAction SilentlyContinue | Out-Null
            $elapsed = (Get-Date) - $start
            $timeText = "{0:00}:{1:00}:{2:00}" -f [int]$elapsed.TotalHours, $elapsed.Minutes, $elapsed.Seconds
            Write-Host ("  Defender Quick Scan selesai. Masa: {0}" -f $timeText) -ForegroundColor Green
            Log "Defender Quick Scan completed in $timeText."
        } else {
            $reason = ($job.ChildJobs | Select-Object -First 1).JobStateInfo.Reason
            Write-Host "  Defender Quick Scan tidak selesai dengan normal." -ForegroundColor Yellow
            if ($reason) {
                Write-Host ("  Sebab: " + $reason.Message) -ForegroundColor Yellow
                Log ("Defender Quick Scan job failed: " + $reason.Message)
            } else {
                Log ("Defender Quick Scan job state: " + $job.State)
            }
        }
    } catch {
        Write-Host ""
        Write-Host "  Gagal menjalankan scan melalui background job. Cuba fallback..." -ForegroundColor DarkYellow
        Log "Background Defender job failed: $($_.Exception.Message)"

        try {
            Start-MpScan -ScanType QuickScan -ErrorAction Stop
            Log "Defender Quick Scan fallback completed."
        } catch {
            Write-Host "  Defender Quick Scan tidak tersedia. Toolkit akan teruskan." -ForegroundColor DarkYellow
            Log "Defender Quick Scan fallback unavailable: $($_.Exception.Message)"
        }
    } finally {
        if ($job) {
            try { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue } catch {}
        }
    }
}

function Defender-Full {
    Write-Host ""
    Write-Host "PERHATIAN: Full Scan boleh mengambil masa yang lama." -ForegroundColor Yellow
    $yes = Read-Host "Taip Y untuk teruskan"
    if ($yes.ToUpper() -ne "Y") { return }

    try {
        Start-MpScan -ScanType FullScan -ErrorAction Stop
        Log "Defender Full Scan completed."
    } catch {
        Write-Host "Defender Full Scan tidak tersedia. Semak antivirus yang digunakan." -ForegroundColor Yellow
        Log "Defender Full Scan unavailable: $($_.Exception.Message)"
    }
}

function Deep-Repair {
    Write-Progress -Activity "Deep Repair" -Status "DISM RestoreHealth" -PercentComplete 25
    & dism.exe /Online /Cleanup-Image /RestoreHealth 2>&1 |
        Tee-Object -FilePath $LogFile -Append
    $dismExit = $LASTEXITCODE
    Log "DISM RestoreHealth exit code: $dismExit"

    Write-Progress -Activity "Deep Repair" -Status "SFC /scannow" -PercentComplete 70
    & sfc.exe /scannow 2>&1 |
        Tee-Object -FilePath $LogFile -Append
    $sfcExit = $LASTEXITCODE
    Log "SFC exit code: $sfcExit"

    Write-Progress -Activity "Deep Repair" -Status "Selesai" -PercentComplete 100
    Start-Sleep 1
    Write-Progress -Activity "Deep Repair" -Completed
}

function Quick-Clean {
    Run-Step "Menganalisis sistem (BEFORE)" 5 {
        $h = Get-SystemHealth
        $null = Save-HealthReport -Health $h -Stage "BEFORE_QUICK"
    }
    Run-Step "Membersihkan TEMP" 25 { Clean-Temp }
    Run-Step "Mengosongkan Recycle Bin" 45 { Empty-Recycle }
    Run-Step "Optimize drive C:" 70 { Optimize-C }
    Run-Step "Microsoft Defender Quick Scan (pilihan)" 90 { Defender-Quick }
    Run-Step "Menyediakan laporan AFTER" 98 {
        $h2 = Get-SystemHealth
        $null = Save-HealthReport -Health $h2 -Stage "AFTER_QUICK"
    }
    Run-Step "Selesai" 100 { }
    Write-Progress -Activity "Dzul Toolkit - PC Cleaning V2.3" -Completed
}

function Full-Clean {
    Run-Step "Menganalisis sistem (BEFORE)" 5 {
        $h = Get-SystemHealth
        $null = Save-HealthReport -Health $h -Stage "BEFORE_FULL"
    }
    Run-Step "Membersihkan TEMP" 15 { Clean-Temp }
    Run-Step "Mengosongkan Recycle Bin" 25 { Empty-Recycle }
    Run-Step "Windows Component Cleanup" 45 { Component-Cleanup }
    Run-Step "Optimize drive C:" 65 { Optimize-C }
    Run-Step "Microsoft Defender Quick Scan" 85 { Defender-Quick }
    Run-Step "Menyediakan laporan AFTER" 98 {
        $h2 = Get-SystemHealth
        $null = Save-HealthReport -Health $h2 -Stage "AFTER_FULL"
    }
    Run-Step "Selesai" 100 { }
    Write-Progress -Activity "Dzul Toolkit - PC Cleaning V2.3" -Completed
}


function Invoke-LiveDiagnostic {
    # V2.3 diagnostic: print each section immediately so menu [4] never appears blank
    # even when a Windows storage/Defender cmdlet is unsupported.
    Banner
    Write-Host "================ LIVE DIAGNOSTIC V2.3 ================" -ForegroundColor Cyan
    Write-Host "Paparan dibuat satu demi satu. Jika satu modul gagal, modul lain tetap diteruskan." -ForegroundColor DarkGray
    Write-Host ""

    $d = [ordered]@{
        Computer = $env:COMPUTERNAME
        Manufacturer = "Unknown"
        Model = "Unknown"
        OS = "Unknown"
        OSBuild = "Unknown"
        CPU = "Unknown"
        CPU_Load_Pct = 0
        RAM_GB = 0
        RAM_Used_Pct = 0
        C_Size_GB = 0
        C_Free_GB = 0
        C_Free_Pct = 0
        DiskNumber = "Unknown"
        DiskName = "Unknown"
        DiskMedia = "Unknown"
        DiskBus = "Unknown"
        DiskHealth = "Unknown"
        DiskOperational = "Unknown"
        DefenderEnabled = "Unavailable"
        RealTimeProtection = "Unavailable"
        AntivirusProducts = "Unknown"
        Overall = "WARNING"
        Reasons = ""
    }

    Write-Host "[10%] Computer / Model..." -ForegroundColor Yellow
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $d.Manufacturer = [string]$cs.Manufacturer
        $d.Model = [string]$cs.Model
        $d.RAM_GB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
        Write-Host ("      OK  : {0} {1}" -f $d.Manufacturer,$d.Model) -ForegroundColor Green
    } catch {
        Write-Host ("      WARN: Gagal baca Win32_ComputerSystem - " + $_.Exception.Message) -ForegroundColor Yellow
        Log ("DIAGNOSTIC ComputerSystem failed: " + $_.Exception.Message)
    }

    Write-Host "[20%] Windows / Uptime..." -ForegroundColor Yellow
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $d.OS = [string]$os.Caption
        $d.OSBuild = [string]$os.BuildNumber
        $usedRam = $os.TotalVisibleMemorySize - $os.FreePhysicalMemory
        if ($os.TotalVisibleMemorySize -gt 0) {
            $d.RAM_Used_Pct = [math]::Round(($usedRam / $os.TotalVisibleMemorySize) * 100, 0)
        }
        $uptime = (Get-Date) - $os.LastBootUpTime
        Write-Host ("      OK  : {0} | Build {1} | Uptime {2}d {3}h" -f $d.OS,$d.OSBuild,[int]$uptime.TotalDays,$uptime.Hours) -ForegroundColor Green
    } catch {
        Write-Host ("      WARN: Gagal baca OS - " + $_.Exception.Message) -ForegroundColor Yellow
        Log ("DIAGNOSTIC OS failed: " + $_.Exception.Message)
    }

    Write-Host "[35%] CPU / RAM..." -ForegroundColor Yellow
    try {
        $cpu = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $d.CPU = [string]$cpu.Name
        if ($null -ne $cpu.LoadPercentage) { $d.CPU_Load_Pct = [int]$cpu.LoadPercentage }
        Write-Host ("      CPU : {0}" -f $d.CPU) -ForegroundColor White
        Write-Host ("      Load: {0}% | RAM: {1} GB | RAM Used: {2}%" -f $d.CPU_Load_Pct,$d.RAM_GB,$d.RAM_Used_Pct) -ForegroundColor White
    } catch {
        Write-Host ("      WARN: Gagal baca CPU - " + $_.Exception.Message) -ForegroundColor Yellow
        Log ("DIAGNOSTIC CPU failed: " + $_.Exception.Message)
    }

    Write-Host "[50%] Drive C:..." -ForegroundColor Yellow
    $driveRead = $false
    try {
        # CIM fallback is widely available on Windows 10/11 and avoids a blank display
        # if the Storage module is damaged/unavailable.
        $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
        if ($ld -and $ld.Size -gt 0) {
            $d.C_Size_GB = [math]::Round($ld.Size/1GB,1)
            $d.C_Free_GB = [math]::Round($ld.FreeSpace/1GB,1)
            $d.C_Free_Pct = [math]::Round(($ld.FreeSpace/$ld.Size)*100,0)
            $driveRead = $true
        }
    } catch {
        Log ("DIAGNOSTIC Win32_LogicalDisk failed: " + $_.Exception.Message)
    }
    if (-not $driveRead) {
        try {
            $v = Get-Volume -DriveLetter C -ErrorAction Stop
            $d.C_Size_GB = [math]::Round($v.Size/1GB,1)
            $d.C_Free_GB = [math]::Round($v.SizeRemaining/1GB,1)
            if ($v.Size -gt 0) { $d.C_Free_Pct = [math]::Round(($v.SizeRemaining/$v.Size)*100,0) }
            $driveRead = $true
        } catch {
            Log ("DIAGNOSTIC Get-Volume failed: " + $_.Exception.Message)
        }
    }
    if ($driveRead) {
        $spaceColor = "Green"
        if ($d.C_Free_Pct -lt 20) { $spaceColor = "Yellow" }
        if ($d.C_Free_Pct -lt 5 -or $d.C_Free_GB -lt 5) { $spaceColor = "Red" }
        Write-Host ("      C: {0} GB | Free {1} GB ({2}%)" -f $d.C_Size_GB,$d.C_Free_GB,$d.C_Free_Pct) -ForegroundColor $spaceColor
    } else {
        Write-Host "      WARN: Drive C: tidak dapat dibaca." -ForegroundColor Yellow
    }

    Write-Host "[65%] HDD / SSD system disk..." -ForegroundColor Yellow
    try {
        $sysDisk = Get-Partition -DriveLetter C -ErrorAction Stop | Get-Disk -ErrorAction Stop
        $d.DiskNumber = [string]$sysDisk.Number
        $d.DiskName = [string]$sysDisk.FriendlyName
        $d.DiskBus = [string]$sysDisk.BusType
        $d.DiskHealth = [string]$sysDisk.HealthStatus
        $d.DiskOperational = ($sysDisk.OperationalStatus -join ", ")

        try {
            $pd = Get-PhysicalDisk -ErrorAction Stop |
                Where-Object { [string]$_.DeviceId -eq [string]$sysDisk.Number } |
                Select-Object -First 1
            if ($pd) { $d.DiskMedia = [string]$pd.MediaType }
        } catch {
            Log ("DIAGNOSTIC Get-PhysicalDisk media detection failed: " + $_.Exception.Message)
        }

        Write-Host ("      Disk {0}: {1}" -f $d.DiskNumber,$d.DiskName) -ForegroundColor White
        Write-Host ("      Media={0} | Bus={1} | Health={2} | State={3}" -f $d.DiskMedia,$d.DiskBus,$d.DiskHealth,$d.DiskOperational) -ForegroundColor White
    } catch {
        # Fallback: show disk inventory rather than leaving the screen empty.
        Write-Host "      Storage module mapping gagal. Cuba fallback Win32_DiskDrive..." -ForegroundColor DarkYellow
        Log ("DIAGNOSTIC system disk mapping failed: " + $_.Exception.Message)
        try {
            $wd = Get-CimInstance Win32_DiskDrive -ErrorAction Stop | Select-Object -First 1
            $d.DiskName = [string]$wd.Model
            $d.DiskBus = [string]$wd.InterfaceType
            $d.DiskOperational = [string]$wd.Status
            Write-Host ("      Fallback disk: {0} | Interface={1} | Status={2}" -f $d.DiskName,$d.DiskBus,$d.DiskOperational) -ForegroundColor White
        } catch {
            Write-Host ("      WARN: Disk information tidak dapat dibaca - " + $_.Exception.Message) -ForegroundColor Yellow
        }
    }

    Write-Host "[78%] Antivirus / Defender..." -ForegroundColor Yellow
    try {
        if (Get-Command Get-MpComputerStatus -ErrorAction SilentlyContinue) {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            $d.DefenderEnabled = $mp.AntivirusEnabled
            $d.RealTimeProtection = $mp.RealTimeProtectionEnabled
            Write-Host ("      Defender: Enabled={0} | RealTime={1}" -f $d.DefenderEnabled,$d.RealTimeProtection) -ForegroundColor White
        } else {
            Write-Host "      Defender cmdlet tidak tersedia." -ForegroundColor DarkYellow
        }
    } catch {
        Write-Host ("      Defender status unavailable: " + $_.Exception.Message) -ForegroundColor DarkYellow
        Log ("DIAGNOSTIC Defender failed: " + $_.Exception.Message)
    }
    try {
        $av = Get-CimInstance -Namespace "root/SecurityCenter2" -ClassName AntiVirusProduct -ErrorAction Stop
        $names = @($av | ForEach-Object { $_.displayName } | Where-Object { $_ })
        if ($names.Count -gt 0) {
            $d.AntivirusProducts = $names -join ", "
            Write-Host ("      Antivirus detected: " + $d.AntivirusProducts) -ForegroundColor White
        } else {
            $d.AntivirusProducts = "None detected"
        }
    } catch {
        Log ("DIAGNOSTIC antivirus inventory failed: " + $_.Exception.Message)
    }

    Write-Host "[88%] Top processes..." -ForegroundColor Yellow
    try {
        $topMem = Get-Process -ErrorAction Stop |
            Sort-Object WorkingSet64 -Descending |
            Select-Object -First 5 Name,Id,@{N="RAM_MB";E={[math]::Round($_.WorkingSet64/1MB,0)}},CPU
        Write-Host "      Top 5 penggunaan RAM semasa:" -ForegroundColor White
        foreach ($p in $topMem) {
            $cpuVal = if ($null -eq $p.CPU) { 0 } else { [math]::Round($p.CPU,1) }
            Write-Host ("        - {0,-24} PID {1,-6} RAM {2,6} MB  CPU(s) {3}" -f $p.Name,$p.Id,$p.RAM_MB,$cpuVal) -ForegroundColor Gray
        }
    } catch {
        Write-Host "      WARN: Senarai process tidak dapat dibaca." -ForegroundColor Yellow
    }

    Write-Host "[95%] Menilai status..." -ForegroundColor Yellow
    $severity = 0
    $reasons = @()

    if ($d.DiskHealth -ne "Unknown" -and $d.DiskHealth -ne "" -and $d.DiskHealth -ne "Healthy") {
        $severity = 2
        $reasons += "Disk sistem tidak melaporkan Healthy."
    }

    if ($d.C_Size_GB -gt 0) {
        if ($d.C_Free_Pct -lt 5 -or $d.C_Free_GB -lt 5) {
            $severity = [math]::Max($severity,2)
            $reasons += "Ruang C: sangat rendah."
        } elseif ($d.C_Free_Pct -lt 20) {
            $severity = [math]::Max($severity,1)
            $reasons += "Ruang C: kurang 20%."
        }
    } else {
        $severity = [math]::Max($severity,1)
        $reasons += "Maklumat drive C: tidak lengkap."
    }

    if ($d.RAM_Used_Pct -ge 95) {
        $severity = [math]::Max($severity,2)
        $reasons += "RAM hampir habis semasa diagnostic."
    } elseif ($d.RAM_Used_Pct -ge 85) {
        $severity = [math]::Max($severity,1)
        $reasons += "Penggunaan RAM tinggi semasa diagnostic."
    }

    switch ($severity) {
        0 { $d.Overall = "HEALTHY" }
        1 { $d.Overall = "WARNING" }
        2 { $d.Overall = "CRITICAL" }
    }
    $d.Reasons = if ($reasons.Count -gt 0) { $reasons -join " " } else { "Tiada isu utama dikesan oleh diagnostic asas." }

    $health = [pscustomobject]$d

    Write-Host ""
    Write-Host "================== DIAGNOSTIC RESULT ==================" -ForegroundColor Cyan
    $resultColor = "Green"
    if ($health.Overall -eq "WARNING") { $resultColor = "Yellow" }
    if ($health.Overall -eq "CRITICAL") { $resultColor = "Red" }
    Write-Host (" STATUS : " + $health.Overall) -ForegroundColor $resultColor
    Write-Host (" Catatan: " + $health.Reasons) -ForegroundColor $resultColor

    try {
        $report = Save-HealthReport -Health $health -Stage "DIAGNOSTIC_V23"
        Write-Host (" Report : " + $report) -ForegroundColor Cyan
    } catch {
        Write-Host (" Report HTML gagal disimpan: " + $_.Exception.Message) -ForegroundColor Yellow
        Log ("DIAGNOSTIC report failed: " + $_.Exception.Message)
    }

    Write-Host "=======================================================" -ForegroundColor Cyan
    Write-Host ""
    Log ("DIAGNOSTIC completed. Overall=" + $health.Overall + " Reasons=" + $health.Reasons)
    return $health
}

function Open-Reports {
    if (Test-Path $ReportDir) {
        Start-Process explorer.exe $ReportDir
    }
}

function Invoke-SelfTest {
    Banner
    Write-Host "================ PILOT / SELF TEST ================" -ForegroundColor Cyan
    Write-Host "Tiada fail TEMP dipadam dan tiada repair/scan/optimize dijalankan." -ForegroundColor Gray
    Write-Host ""

    $pass = 0
    $warn = 0
    $fail = 0

    function Result([string]$Name, [string]$State, [string]$Detail) {
        $c = "Green"
        if ($State -eq "WARN") { $c = "Yellow" }
        if ($State -eq "FAIL") { $c = "Red" }
        Write-Host ("[{0}] {1} - {2}" -f $State, $Name, $Detail) -ForegroundColor $c
        Log ("SELFTEST [$State] $Name - $Detail")
    }

    if ($env:OS -eq "Windows_NT") {
        Result "Windows platform" "PASS" $env:OS; $pass++
    } else {
        Result "Windows platform" "FAIL" "Bukan Windows_NT"; $fail++
    }

    if (Test-IsAdmin) {
        Result "Administrator" "PASS" "Elevated"; $pass++
    } else {
        Result "Administrator" "FAIL" "Tidak elevated"; $fail++
    }

    if ($PSVersionTable.PSVersion.Major -ge 5) {
        Result "PowerShell" "PASS" $PSVersionTable.PSVersion.ToString(); $pass++
    } else {
        Result "PowerShell" "FAIL" ("Versi " + $PSVersionTable.PSVersion); $fail++
    }

    $requiredCmds = @(
        "Get-CimInstance", "Get-Volume", "Get-Partition", "Get-Disk",
        "dism.exe", "sfc.exe", "defrag.exe"
    )

    foreach ($cmd in $requiredCmds) {
        if (Get-Command $cmd -ErrorAction SilentlyContinue) {
            Result $cmd "PASS" "Available"; $pass++
        } else {
            Result $cmd "FAIL" "Not found"; $fail++
        }
    }

    if (Get-Command "Get-PhysicalDisk" -ErrorAction SilentlyContinue) {
        Result "Get-PhysicalDisk" "PASS" "MediaType detection available"; $pass++
    } else {
        Result "Get-PhysicalDisk" "WARN" "Optional; MediaType may show Unknown"; $warn++
    }

    if (Get-Command "Start-MpScan" -ErrorAction SilentlyContinue) {
        Result "Microsoft Defender cmdlet" "PASS" "Start-MpScan available"; $pass++
    } else {
        Result "Microsoft Defender cmdlet" "WARN" "May be disabled by third-party antivirus"; $warn++
    }

    try {
        $probe = Join-Path $Root ".__write_test.tmp"
        Set-Content -Path $probe -Value "write-test" -ErrorAction Stop
        Remove-Item -LiteralPath $probe -Force -ErrorAction Stop
        Result "USB/folder write" "PASS" "Writable"; $pass++
    } catch {
        Result "USB/folder write" "FAIL" $_.Exception.Message; $fail++
    }

    try {
        $v = Get-Volume -DriveLetter C -ErrorAction Stop
        Result "Drive C:" "PASS" ("Size " + [math]::Round($v.Size/1GB,1) + " GB"); $pass++
    } catch {
        Result "Drive C:" "FAIL" $_.Exception.Message; $fail++
    }

    try {
        $d = Get-Partition -DriveLetter C -ErrorAction Stop | Get-Disk -ErrorAction Stop
        Result "System disk mapping" "PASS" ("C: -> Disk " + $d.Number + " " + $d.FriendlyName); $pass++
    } catch {
        Result "System disk mapping" "FAIL" $_.Exception.Message; $fail++
    }

    try {
        $h = Get-SystemHealth
        $report = Save-HealthReport -Health $h -Stage "SELFTEST"
        if (Test-Path $report) {
            Result "HTML report" "PASS" $report; $pass++
        } else {
            Result "HTML report" "FAIL" "Report not created"; $fail++
        }
    } catch {
        Result "HTML report" "FAIL" $_.Exception.Message; $fail++
    }

    Write-Host ""
    Write-Host "----------------------------------------------------"
    Write-Host ("PASS: {0}   WARN: {1}   FAIL: {2}" -f $pass, $warn, $fail)
    if ($fail -eq 0) {
        Write-Host "PILOT RESULT: PASS - toolkit sesuai untuk ujian cleaning pada PC ini." -ForegroundColor Green
        Log "SELFTEST RESULT PASS"
        return 0
    } else {
        Write-Host "PILOT RESULT: FAIL - jangan jalankan cleaning sebelum isu FAIL disemak." -ForegroundColor Red
        Log "SELFTEST RESULT FAIL"
        return 10
    }
}

Log "Dzul Toolkit PC Cleaning V2.3 started."

if ($SelfTest) {
    $rc = Invoke-SelfTest
    Write-Host ""
    Read-Host "Tekan Enter untuk keluar"
    exit $rc
}

do {
    Banner
    Write-Host "PILIH MOD:" -ForegroundColor White
    Write-Host ""
    Write-Host " [1] QUICK CLEAN" -ForegroundColor Green
    Write-Host "     TEMP + Recycle Bin + Optimize + Defender Quick Scan (pilihan)"
    Write-Host ""
    Write-Host " [2] FULL CLEAN" -ForegroundColor Cyan
    Write-Host "     Quick Clean + Windows Component Cleanup + BEFORE/AFTER reports"
    Write-Host ""
    Write-Host " [3] DEEP REPAIR" -ForegroundColor Yellow
    Write-Host "     DISM RestoreHealth + SFC /scannow"
    Write-Host ""
    Write-Host " [4] DIAGNOSTIC / HEALTH CHECK" -ForegroundColor Magenta
    Write-Host "     Live step-by-step + HEALTHY / WARNING / CRITICAL + HTML report"
    Write-Host ""
    Write-Host " [5] DEFENDER FULL SCAN"
    Write-Host " [6] BUKA FOLDER REPORTS"
    Write-Host " [7] PILOT / SELF TEST (tiada cleaning)"
    Write-Host " [Q] KELUAR"
    Write-Host ""
    Write-Host "SAFE DESIGN:" -ForegroundColor DarkGray
    Write-Host " Tidak padam Downloads/Documents, tidak registry clean, tidak disable services," -ForegroundColor DarkGray
    Write-Host " tidak uninstall app, tidak format drive, tidak CHKDSK /F automatik." -ForegroundColor DarkGray
    Write-Host " Defender Quick Scan kini pilihan dan memaparkan elapsed time semasa scan." -ForegroundColor DarkGray
    Write-Host ""

    $choice = Read-Host "Pilihan"

    switch ($choice.ToUpper()) {
        "1" {
            Quick-Clean
            $h = Get-SystemHealth
            Show-Health $h
            Write-Host "QUICK CLEAN selesai. Restart disyorkan." -ForegroundColor Green
            Pause-Menu
        }
        "2" {
            Full-Clean
            $h = Get-SystemHealth
            Show-Health $h
            Write-Host "FULL CLEAN selesai. Restart disyorkan." -ForegroundColor Green
            Pause-Menu
        }
        "3" {
            Banner
            Deep-Repair
            Write-Host ""
            Write-Host "DEEP REPAIR selesai. Restart PC." -ForegroundColor Green
            Pause-Menu
        }
        "4" {
            try {
                $diag = Invoke-LiveDiagnostic
            } catch {
                Write-Host ""
                Write-Host "DIAGNOSTIC mengalami ralat tetapi shell kekal dibuka." -ForegroundColor Red
                Write-Host ("Ralat: " + $_.Exception.Message) -ForegroundColor Red
                Log ("DIAGNOSTIC fatal error: " + $_.Exception.ToString())
            }
            Pause-Menu
        }
        "5" {
            Banner
            Defender-Full
            Pause-Menu
        }
        "6" {
            Open-Reports
            Pause-Menu
        }
        "7" {
            $null = Invoke-SelfTest
            Pause-Menu
        }
        "Q" {
            Log "Dzul Toolkit PC Cleaning V2.3 closed."
        }
        default {
            Write-Host "Pilihan tidak sah." -ForegroundColor Red
            Start-Sleep 1
        }
    }
} while ($choice.ToUpper() -ne "Q")

exit 0
