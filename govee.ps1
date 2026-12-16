
# ==========================================
# GOVEE COMPUTER RENAMING UTILITY
# ==========================================

Clear-Host

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "       GOVEE COMPUTER RENAMING UTILITY" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

# Request information
$DeviceName = Read-Host "Enter Device Name or Host"
$Representative = Read-Host "Enter Representative Name"

# Validate input
if ([string]::IsNullOrWhiteSpace($DeviceName) -or
    [string]::IsNullOrWhiteSpace($Representative)) {

    Write-Host ""
    Write-Host "ERROR: Both fields are required." -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit
}

# Generate hostname
$DeviceName = $DeviceName.Trim()

# Remove invalid Windows hostname characters
$DeviceName = $DeviceName -replace '[^a-zA-Z0-9-]', '-'
$DeviceName = $DeviceName -replace '-+', '-'
$DeviceName = $DeviceName.Trim('-')

$NewHostname = "GOVEE-$DeviceName"

# Validate Windows hostname length
if ($NewHostname.Length -gt 15) {
    Write-Host ""
    Write-Host "ERROR: Hostname exceeds Windows 15-character limit." -ForegroundColor Red
    Write-Host "Generated hostname: $NewHostname"
    Read-Host "Press Enter to exit"
    exit
}

if ($DeviceName.Length -eq 0) {
    Write-Host "ERROR: Invalid device name." -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit
}

# Display information
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "             REGISTRATION DETAILS"
Write-Host "==========================================" -ForegroundColor Cyan

Write-Host "Device Name       : $DeviceName"
Write-Host "Representative    : $Representative"
Write-Host "Generated Hostname: $NewHostname" -ForegroundColor Green
Write-Host "Current Hostname  : $env:COMPUTERNAME"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

# Confirm operation
$Confirmation = Read-Host "Proceed with computer renaming? (Y/N)"

if ($Confirmation -notmatch '^(Y|YES)$') {
    Write-Host ""
    Write-Host "Operation cancelled." -ForegroundColor Yellow
    Read-Host "Press Enter to exit"
    exit
}


# ==========================================
# ADMINISTRATOR PROCESS
# ==========================================

if (-not $IsAdmin) {
    Write-Host "Administrator privileges required." -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit
}

$DeviceName = $env:GOVEE_DEVICE
$Representative = $env:GOVEE_REPRESENTATIVE
$NewHostname = "GOVEE-$DeviceName"

Clear-Host

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "       GOVEE COMPUTER RENAMING UTILITY" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan

try {

    # STEP 1: Rename Windows computer
    Write-Host ""
    Write-Host "[1/2] Renaming computer..." -ForegroundColor Yellow

    Rename-Computer -NewName $NewHostname -Force -ErrorAction Stop

    Write-Host "Computer renamed successfully." -ForegroundColor Green

    # STEP 2: Submit information to Google Sheets
    Write-Host ""
    Write-Host "[2/2] Registering computer in Google Sheets..." -ForegroundColor Yellow

    $Payload = @{
        key = "FBAAROSHGOEGZHMLQRHGAJECBGUERJPRWIRXWVRVYZXDGMXX"
        businessProgram = "GOVEE"
        hostname = $NewHostname
        representative = $Representative
    }

    $Response = Invoke-RestMethod `
        -Uri "https://script.google.com/macros/s/AKfycbz5l-XduE48sPFNAWxhk-R4ahzvxCcc4KQhEZ5XxWxRrkqeYcB42dbMDvk_av_u8V7-/exec" `
        -Method POST `
        -ContentType "application/json" `
        -Body ($Payload | ConvertTo-Json) `
        -ErrorAction Stop

    if (-not $Response.success) {
        throw "Cloud registration failed: $($Response.message)"
    }

    # STEP 3: Display final results
    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Green
    Write-Host "          OPERATION SUCCESSFUL"
    Write-Host "==========================================" -ForegroundColor Green

    Write-Host "Business Program : GOVEE"
    Write-Host "Hostname         : $NewHostname"
    Write-Host "Representative   : $Representative"

    Write-Host ""
    Write-Host "Google Sheets    : Registration confirmed" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Green

    Write-Host ""
    Write-Host "A Windows restart is required to apply the new hostname." -ForegroundColor Yellow

    $Restart = Read-Host "Restart computer now? (Y/N)"

    if ($Restart -match '^(Y|YES)$') {
        Restart-Computer -Force
    }

}
catch {
    Write-Host ""
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host ""
    Write-Host "Check the computer rename and cloud registration status separately." -ForegroundColor Yellow
}

Write-Host ""
Read-Host "Press Enter to exit"
