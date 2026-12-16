
# ==========================================================
# GOVEE COMPUTER RENAMING AND REGISTRATION UTILITY
# ==========================================================

# ---------------- CONFIGURATION ---------------------------

$ApiUrl = "https://script.google.com/macros/s/AKfycbz5l-XduE48sPFNAWxhk-R4ahzvxCcc4KQhEZ5XxWxRrkqeYcB42dbMDvk_av_u8V7-/exec"
$ApiKey = "FBAAROSHGOEGZHMLQRHGAJECBGUERJPRWIRXWVRVYZXDGMXX"

# ---------------- ADMINISTRATOR CHECK ---------------------


# Check whether the current PowerShell session is elevated
$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$Principal = [Security.Principal.WindowsPrincipal]::new($Identity)

$IsAdmin = $Principal.IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

if (-not $IsAdmin) {

    Write-Host "Administrator privileges are required." -ForegroundColor Yellow
    Write-Host "Requesting elevation..." -ForegroundColor Yellow

    # Obtain the complete script content.
    # When running through iex, this must be provided by the launcher.
    if (-not $env:GOVEE_SCRIPT_CONTENT) {
        throw "Script content is unavailable for administrator elevation."
    }

    $ScriptContent = $env:GOVEE_SCRIPT_CONTENT

    # Encode the script for execution in the elevated PowerShell process
    $EncodedCommand = [Convert]::ToBase64String(
        [Text.Encoding]::Unicode.GetBytes($ScriptContent)
    )

    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-EncodedCommand", $EncodedCommand
        ) -ErrorAction Stop
    }
    catch {
        Write-Host "Elevation was cancelled or failed." -ForegroundColor Red
        Write-Host $_.Exception.Message
    }

    return
}

Write-Host "Administrator privileges confirmed." -ForegroundColor Green


# ---------------- COLLECT INFORMATION ---------------------

if (-not $env:GOVEE_RENAME_ELEVATED) {

    Clear-Host

    Write-Host "==================================================" -ForegroundColor Cyan
    Write-Host "          GOVEE COMPUTER RENAMING UTILITY" -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor Cyan
    Write-Host ""

    $DeviceName = Read-Host "Enter Device Name or Host"
    $Representative = Read-Host "Enter Representative Name"

    # Validate input
    if ([string]::IsNullOrWhiteSpace($DeviceName) -or
        [string]::IsNullOrWhiteSpace($Representative)) {

        Write-Host "ERROR: Both fields are required." -ForegroundColor Red
        Read-Host "Press Enter to exit"
        exit
    }

    # Generate hostname
    $DeviceName = $DeviceName.Trim()
    $DeviceName = $DeviceName -replace '[^a-zA-Z0-9-]', '-'
    $DeviceName = $DeviceName -replace '-+', '-'
    $DeviceName = $DeviceName.Trim('-')

    $NewHostname = "GOVEE-$DeviceName"

    # Validate hostname
    if ($DeviceName.Length -eq 0 -or $NewHostname.Length -gt 15) {

        Write-Host ""
        Write-Host "ERROR: Invalid hostname." -ForegroundColor Red
        Write-Host "Maximum Windows hostname length: 15 characters."
        Write-Host "Generated hostname: $NewHostname"

        Read-Host "Press Enter to exit"
        exit
    }

    # Display registration details
    Write-Host ""
    Write-Host "================ REGISTRATION DETAILS ================" -ForegroundColor Cyan

    Write-Host "Business Program : GOVEE"
    Write-Host "Device Name      : $DeviceName"
    Write-Host "Representative   : $Representative"
    Write-Host "New Hostname     : $NewHostname" -ForegroundColor Green
    Write-Host "Current Hostname : $env:COMPUTERNAME"

    Write-Host "======================================================" -ForegroundColor Cyan
    Write-Host ""

    $Confirmation = Read-Host "Proceed with renaming? (Y/N)"

    if ($Confirmation -notmatch '^(Y|YES)$') {
        Write-Host "Operation cancelled." -ForegroundColor Yellow
        Read-Host "Press Enter to exit"
        exit
    }

    # Save information for elevated process
    $env:GOVEE_DEVICE = $DeviceName
    $env:GOVEE_REPRESENTATIVE = $Representative
    $env:GOVEE_RENAME_ELEVATED = "1"

    # Ensure script is running from a physical file
    if (-not $PSCommandPath) {
        Write-Host "ERROR: Script must be downloaded to a temporary file." -ForegroundColor Red
        Read-Host "Press Enter to exit"
        exit
    }

    # Request administrator privileges
    if (-not $IsAdmin) {

        Write-Host ""
        Write-Host "Requesting administrator privileges..." -ForegroundColor Yellow

        try {
            Start-Process powershell.exe -Verb RunAs -ArgumentList @(
                "-NoProfile",
                "-ExecutionPolicy", "Bypass",
                "-File", "`"$PSCommandPath`""
            ) -ErrorAction Stop
        }
        catch {
            Write-Host "Administrator elevation failed: $($_.Exception.Message)" -ForegroundColor Red
            Read-Host "Press Enter to exit"
        }

        exit
    }
}

# ---------------- ELEVATED PROCESS ------------------------

if (-not $IsAdmin) {
    Write-Host "ERROR: Administrator privileges required." -ForegroundColor Red
    Read-Host "Press Enter to exit"
    exit
}

$DeviceName = $env:GOVEE_DEVICE
$Representative = $env:GOVEE_REPRESENTATIVE
$NewHostname = "GOVEE-$DeviceName"

Clear-Host

Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "          GOVEE COMPUTER RENAMING UTILITY" -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan

# ---------------- STEP 1: RENAME COMPUTER ----------------

try {

    Write-Host ""
    Write-Host "[1/2] Renaming Windows computer..." -ForegroundColor Yellow

    if ($env:COMPUTERNAME -ne $NewHostname) {
        Rename-Computer -NewName $NewHostname -Force -ErrorAction Stop
    }

    Write-Host "Computer rename command completed." -ForegroundColor Green

}
catch {

    Write-Host ""
    Write-Host "RENAMING FAILED!" -ForegroundColor Red
    Write-Host $_.Exception.Message

    Read-Host "Press Enter to exit"
    exit
}

# ---------------- STEP 2: GOOGLE SHEETS ------------------

try {

    Write-Host ""
    Write-Host "[2/2] Registering computer in Google Sheets..." -ForegroundColor Yellow

    $Payload = @{
        key = $ApiKey
        businessProgram = "GOVEE"
        hostname = $NewHostname
        representative = $Representative
    }

    $Response = Invoke-RestMethod `
        -Uri $ApiUrl `
        -Method POST `
        -ContentType "application/json" `
        -Body ($Payload | ConvertTo-Json) `
        -ErrorAction Stop

    if (-not $Response.success) {
        throw $Response.message
    }

    $RegistrationStatus = "Confirmed"

    Write-Host "Cloud registration completed." -ForegroundColor Green

}
catch {

    $RegistrationStatus = "Failed"

    Write-Host ""
    Write-Host "WARNING: Google Sheets registration failed." -ForegroundColor Red
    Write-Host $_.Exception.Message

}

# ---------------- FINAL RESULTS --------------------------

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host "                 OPERATION RESULTS"
Write-Host "==================================================" -ForegroundColor Cyan

Write-Host "Business Program : GOVEE"
Write-Host "Device Name      : $DeviceName"
Write-Host "Representative   : $Representative"
Write-Host "New Hostname     : $NewHostname"

if ($RegistrationStatus -eq "Confirmed") {

    Write-Host "Cloud Registration: CONFIRMED" -ForegroundColor Green

}
else {

    Write-Host "Cloud Registration: FAILED" -ForegroundColor Red

}

Write-Host "==================================================" -ForegroundColor Cyan

Write-Host ""
Write-Host "A Windows restart is required to apply the new hostname." -ForegroundColor Yellow

$Restart = Read-Host "Restart computer now? (Y/N)"

if ($Restart -match '^(Y|YES)$') {
    Restart-Computer -Force
}

Write-Host ""
Read-Host "Press Enter to exit"
