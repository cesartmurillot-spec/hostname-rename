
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

# Check administrator privileges
$IsAdmin = ([Security.Principal.WindowsPrincipal] `
    [Security.Principal.WindowsIdentity]::GetCurrent()
).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

if (-not $IsAdmin) {
    Write-Host ""
    Write-Host "Requesting administrator privileges..." -ForegroundColor Yellow

    $Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""

    Start-Process powershell.exe -Verb RunAs -ArgumentList $Arguments
    exit
}

# Rename computer
try {
    Rename-Computer -NewName $NewHostname -Force -ErrorAction Stop

    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Green
    Write-Host "          RENAMING SUCCESSFUL"
    Write-Host "==========================================" -ForegroundColor Green

    Write-Host "Device Name       : $DeviceName"
    Write-Host "Representative    : $Representative"
    Write-Host "New Hostname      : $NewHostname"
    Write-Host ""
    Write-Host "A Windows restart is required to apply the new hostname." -ForegroundColor Yellow

}
catch {
    Write-Host ""
    Write-Host "RENAMING FAILED!" -ForegroundColor Red
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
}

Write-Host ""
Read-Host "Press Enter to exit"
