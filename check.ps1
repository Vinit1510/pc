# Refurbished Laptop Hardware Audit Script
Clear-Host
$Host.UI.RawUI.WindowTitle = "Refurbished Laptop Hardware Audit"

function Write-Header($title) {
    Write-Host "`n============================================================" -ForegroundColor Cyan
    Write-Host "  $title" -ForegroundColor Yellow
    Write-Host "============================================================" -ForegroundColor Cyan
}

# 1. SYSTEM, BIOS & SERIAL NUMBER (Anti-Spoof Hardware Check)
Write-Header "1. SYSTEM, SERIAL & BIOS VERIFICATION"
$cs = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$bb = Get-CimInstance Win32_BaseBoard

[PSCustomObject]@{
    Manufacturer   = $cs.Manufacturer
    Model          = $cs.Model
    SystemSKU      = $cs.SystemSKUNumber
    BIOS_Serial    = $bios.SerialNumber
    Board_Serial   = $bb.SerialNumber
    BIOS_Version   = $bios.SMBIOSBIOSVersion
    BIOS_Date      = $bios.ReleaseDate.ToString("yyyy-MM-dd")
} | Format-List

# 2. REAL PROCESSOR & GPU (Reads Direct Hardware Registry/CIM)
Write-Header "2. PROCESSOR & GRAPHICS (REAL HARDWARE)"
$cpu = Get-CimInstance Win32_Processor
foreach ($c in $cpu) {
    [PSCustomObject]@{
        CPU_Name      = $c.Name.Trim()
        Cores         = $c.NumberOfCores
        Threads       = $c.NumberOfLogicalProcessors
        BaseClock_MHz = $c.MaxClockSpeed
        Socket        = $c.SocketDesignation
    } | Format-List
}

$gpu = Get-CimInstance Win32_VideoController
foreach ($g in $gpu) {
    [PSCustomObject]@{
        GPU_Name       = $g.Name
        DriverVersion  = $g.DriverVersion
        Dedicated_MB   = [math]::Round($g.AdapterRAM / 1MB, 0)
        Resolution     = "$($g.CurrentHorizontalResolution) x $($g.CurrentVerticalResolution) @ $($g.CurrentRefreshRate)Hz"
    } | Format-List
}

# 3. RAM SLOTS, SPEED & UPGRADEABILITY
Write-Header "3. RAM SLOTS & SPEED CHECK"
$memArray = Get-CimInstance Win32_PhysicalMemoryArray
$ram = Get-CimInstance Win32_PhysicalMemory
Write-Host "Total Physical Slots on Motherboard: $($memArray.MemoryDevices) | Slots Used: $($ram.Count)" -ForegroundColor Green
$ram | Select-Object DeviceLocator, Manufacturer, PartNumber,
    @{N="Capacity_GB";E={[math]::Round($_.Capacity/1GB,2)}},
    @{N="Speed_MHz";E={$_.ConfiguredClockSpeed}},
    @{N="FormFactor";E={if($_.FormFactor -eq 12){"SODIMM (Upgradable)"}else{"Soldered/Other ($($_.FormFactor))"}}} | Format-Table -AutoSize

# 4. STORAGE HEALTH & CAPACITY
Write-Header "4. SSD / STORAGE HEALTH"
Get-PhysicalDisk | Select-Object FriendlyName, MediaType, BusType, HealthStatus, OperationalStatus,
    @{N="Size_GB";E={[math]::Round($_.Size/1GB,1)}} | Format-Table -AutoSize

Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | Select-Object DeviceID, VolumeName,
    @{N="Total_GB";E={[math]::Round($_.Size/1GB,1)}},
    @{N="Free_GB";E={[math]::Round($_.FreeSpace/1GB,1)}} | Format-Table -AutoSize

# 5. BATTERY HEALTH & CYCLE COUNT
Write-Header "5. BATTERY HEALTH REPORT"
$bat = Get-CimInstance Win32_Battery
$batStatic = Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction SilentlyContinue
$batFull = Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction SilentlyContinue
$batCycle = Get-CimInstance -Namespace root\wmi -ClassName BatteryCycleCount -ErrorAction SilentlyContinue

if ($bat) {
    $design = $batStatic.DesignedCapacity
    $full = $batFull.FullChargedCapacity
    $health = if ($design -gt 0) { [math]::Round(($full / $design) * 100, 1) } else { "N/A" }
    $cycles = if ($batCycle) { $batCycle.CycleCount } else { "N/A" }

    [PSCustomObject]@{
        Battery_Name        = $bat.Name
        Current_Charge_Pct  = "$($bat.EstimatedChargeRemaining)%"
        Design_Capacity_mWh = $design
        Full_Charge_mWh     = $full
        Battery_Health_Pct  = "$health %"
        Cycle_Count         = $cycles
    } | Format-List

    if ($health -ne "N/A" -and $health -lt 75) {
        Write-Host "WARNING: Battery health is below 75%! Negotiate a discount or battery replacement." -ForegroundColor Red
    } elseif ($health -ne "N/A") {
        Write-Host "PASS: Battery health is good ($health%)." -ForegroundColor Green
    }
} else {
    Write-Host "No battery detected (running on AC power only or dead battery)." -ForegroundColor Red
}

# 6. WINDOWS LICENSE, ACTIVATION & INSTALL DATE
Write-Header "6. WINDOWS EDITION & ACTIVATION"
$os = Get-CimInstance Win32_OperatingSystem
$lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" | Select-Object -First 1
$statusMap = @{0="Unlicensed"; 1="Licensed (Activated)"; 2="OOBGrace"; 3="OOTGrace"; 5="Notification"}

[PSCustomObject]@{
    OS_Edition       = $os.Caption
    OS_Version       = $os.Version
    Install_Date     = $os.InstallDate.ToString("yyyy-MM-dd")
    ActivationStatus = $statusMap[[int]$lic.LicenseStatus]
    Partial_Key      = $lic.PartialProductKey
} | Format-List

# 7. TOUCHSCREEN, TPM & WIFI CHECK
Write-Header "7. TPM, WI-FI & TOUCHSCREEN"
$tpm = Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm -ErrorAction SilentlyContinue
$wifi = Get-NetAdapter | Where-Object {$_.InterfaceDescription -match "Wi-Fi|Wireless|802.11"} | Select-Object -First 1
$touch = Get-PnpDevice -Class HIDClass -Status OK -ErrorAction SilentlyContinue | Where-Object {$_.FriendlyName -match "touch screen"}

[PSCustomObject]@{
    TPM_2_0_Ready   = if ($tpm) { $tpm.IsActivated_InitialValue } else { "Not Found" }
    WiFi_Card       = if ($wifi) { $wifi.InterfaceDescription } else { "Not Detected" }
    Touchscreen_HID = if ($touch) { "Detected (Working Driver)" } else { "Not Detected / Non-Touch" }
} | Format-List

Write-Host "Audit Complete! Press Enter to exit..." -ForegroundColor Cyan
Read-Host
