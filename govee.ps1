# =============================================================================
# GOVEE-Rename.ps1
# Renames this computer to GOVEE-<identifier> and registers it in Google Sheets.
#
# Run from an ELEVATED PowerShell window (Windows PowerShell 5.1 or PowerShell 7):
#   IEX (irm "https://YOUR-DOMAIN/GOVEE-Rename.ps1")
#
# - No files are written to disk.
# - The computer is NOT restarted automatically.
# - Keep this file ASCII-only (plain English characters) so it downloads
#   correctly in Windows PowerShell 5.1.
# =============================================================================

# ------------------------------ CONFIGURATION --------------------------------
$GoveeConfig = @{
    # Web App URL from Apps Script (Deploy > Manage deployments). Ends in /exec.
    AppsScriptUrl           = 'https://script.google.com/macros/s/AKfycbwCGXegzNusE05hCfAgr-q6frVbgLxvUw0jGYZ9q8QDQ5pGlpuzHU33RgV4vC2X0Jo1/exec'

    # Must match the API_KEY Script Property in Apps Script.
    # Leave as '' (empty) to be prompted for the key each run instead.
    ApiKey                  = 'FBAAROSHGOEGZHMLQRHGAJECBGUERJPRWIRXWVRVYZXDGMXX'

    BusinessProgram         = 'GOVEE'
    HostnamePrefix          = 'GOVEE-LP'
    MaxHostnameLength       = 15     # Windows computer name limit
    MaxRepresentativeLength = 100
    RequestTimeoutSeconds   = 30
}
# ---------------------------- END CONFIGURATION ------------------------------


function Invoke-GoveeRegistration {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Config
    )

    $ErrorActionPreference = 'Stop'

    # ----------------------------- Output helpers ----------------------------
    function Write-Step { param([string]$Text) Write-Host $Text -ForegroundColor Cyan }
    function Write-Ok   { param([string]$Text) Write-Host $Text -ForegroundColor Green }
    function Write-Warn { param([string]$Text) Write-Host $Text -ForegroundColor Yellow }
    function Write-Fail { param([string]$Text) Write-Host $Text -ForegroundColor Red }

    # ----------------------------- Helper functions --------------------------
    function Get-PendingComputerName {
        # The name that will be active after the next restart.
        try {
            return (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' -Name 'ComputerName').ComputerName
        }
        catch { return $null }
    }

    function Get-LocalIPAddressStrings {
        $addresses = @()
        foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            foreach ($unicast in $nic.GetIPProperties().UnicastAddresses) {
                $addresses += $unicast.Address.ToString()
            }
        }
        return $addresses
    }

    function Get-IdentifierError {
        param([string]$Identifier)
        if ([string]::IsNullOrWhiteSpace($Identifier)) { return 'The hostname identifier cannot be empty.' }
        if ($Identifier -notmatch '^[A-Za-z0-9-]+$') { return 'Only letters, digits and hyphens are allowed (no spaces or special characters).' }
        if ($Identifier.StartsWith('-') -or $Identifier.EndsWith('-')) { return 'The identifier cannot start or end with a hyphen.' }
        $fullName = $Config.HostnamePrefix + $Identifier
        if ($fullName.Length -gt $Config.MaxHostnameLength) {
            $maxIdentifier = $Config.MaxHostnameLength - $Config.HostnamePrefix.Length
            return "The identifier is too long. Maximum $maxIdentifier characters (Windows limits computer names to $($Config.MaxHostnameLength))."
        }
        return $null
    }

    function Get-RepresentativeError {
        param([string]$Name)
        if ([string]::IsNullOrWhiteSpace($Name)) { return 'The representative name cannot be empty.' }
        if ($Name.Length -gt $Config.MaxRepresentativeLength) { return "The name is too long (maximum $($Config.MaxRepresentativeLength) characters)." }
        if ($Name -match '[\p{Cc}]') { return 'The name contains invalid control characters.' }
        return $null
    }

    function Get-HttpStatusCode {
        param($ErrorRecord)
        try {
            if ($ErrorRecord.Exception.Response) { return [int]$ErrorRecord.Exception.Response.StatusCode }
        }
        catch { }
        return $null
    }

    function Send-Registration {
        param([string]$Hostname, [string]$Representative, [string]$ApiKey)

        # Field names must match GOVEE-Registration.gs exactly.
        $payload = [ordered]@{
            businessProgram = $Config.BusinessProgram
            hostname        = $Hostname
            representative  = $Representative
            apiKey          = $ApiKey
        }
        $json  = $payload | ConvertTo-Json -Compress
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)   # keeps accents intact in PS 5.1

        try {
            $raw = Invoke-RestMethod -Uri $Config.AppsScriptUrl -Method Post -Body $bytes `
                -ContentType 'application/json; charset=utf-8' `
                -TimeoutSec $Config.RequestTimeoutSeconds -ErrorAction Stop
        }
        catch {
            $err        = $_
            $statusCode = Get-HttpStatusCode -ErrorRecord $err
            $detail     = $err.Exception.Message

            if ($statusCode) {
                switch ($statusCode) {
                    { $_ -in 401, 403 } { $text = "Access denied (HTTP $statusCode). The Web App must be deployed with 'Who has access: Anyone'." }
                    404                 { $text = 'Web App not found (HTTP 404). Check the AppsScriptUrl in the script configuration.' }
                    429                 { $text = 'Google rate limit reached (HTTP 429). Wait a few minutes before trying again.' }
                    default             { $text = "The server returned HTTP $statusCode. $detail" }
                }
            }
            elseif ($detail -match 'timed out|timeout|canceled|cancelled') {
                $text = 'The request timed out. The record MAY have been saved - check the spreadsheet before trying again.'
            }
            else {
                $text = "Network error: $detail"
            }
            return [pscustomobject]@{ Status = 'Failed'; Message = $text }
        }

        # Invoke-RestMethod parses JSON automatically. HTML or text means something is wrong.
        $response = $raw
        if ($raw -is [string]) {
            try { $response = $raw | ConvertFrom-Json }
            catch {
                return [pscustomobject]@{
                    Status  = 'Failed'
                    Message = 'The server did not return valid JSON. Check that the URL is the /exec Web App URL and that access is set to Anyone.'
                }
            }
        }
        if ($null -eq $response -or $null -eq $response.PSObject.Properties['success']) {
            return [pscustomobject]@{ Status = 'Failed'; Message = 'The server response has an unexpected format.' }
        }

        if ($response.success -eq $true) {
            if ($response.hostname -ine $Hostname) {
                return [pscustomobject]@{ Status = 'Failed'; Message = 'The server confirmed a different hostname than the one submitted.' }
            }
            return [pscustomobject]@{ Status = 'Success'; Message = [string]$response.message }
        }

        $code = ''
        if ($response.PSObject.Properties['code']) { $code = [string]$response.code }
        switch ($code) {
            'DUPLICATE'            { return [pscustomobject]@{ Status = 'Duplicate'; Message = [string]$response.message } }
            'AUTH_FAILED'          { return [pscustomobject]@{ Status = 'Failed'; Message = 'The API key was rejected. It must match the API_KEY Script Property in Apps Script.' } }
            'SERVER_MISCONFIGURED' { return [pscustomobject]@{ Status = 'Failed'; Message = 'The Apps Script has no API_KEY configured. Set it in Project Settings > Script Properties.' } }
            'SHEET_ACCESS'         { return [pscustomobject]@{ Status = 'Failed'; Message = 'Apps Script cannot open the spreadsheet. Check the spreadsheet ID and that the deploying account can edit it.' } }
            'SHEET_FORMAT'         { return [pscustomobject]@{ Status = 'Failed'; Message = "The worksheet headers are not as expected. $($response.message)" } }
            'BUSY'                 { return [pscustomobject]@{ Status = 'Failed'; Message = 'The server is busy. Wait a moment and run the script again.' } }
            default                { return [pscustomobject]@{ Status = 'Failed'; Message = "Server message: $($response.message)" } }
        }
    }

    # ------------------------------ Banner -----------------------------------
    Write-Host ''
    Write-Host '=== GOVEE Computer Registration ===' -ForegroundColor Cyan
    Write-Host ''

    # ------------------------ 1. Environment checks --------------------------
    if ($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows) {
        Write-Fail 'This script only runs on Windows.'
        return
    }

    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Fail 'This script must run in an elevated PowerShell window (Run as administrator).'
        return
    }

    # Windows PowerShell 5.1 may default to old TLS versions.
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    catch { }

    # ------------------------ 2. Configuration checks ------------------------
    $urlPattern = '^https://script\.google\.com/(macros|a/macros/[^/]+)/s/[^/]+/exec$'
    if ($Config.AppsScriptUrl -match 'REPLACE_WITH' -or $Config.AppsScriptUrl -notmatch $urlPattern) {
        Write-Fail 'The AppsScriptUrl in the script configuration is missing or invalid. It must be the Web App URL ending in /exec.'
        return
    }

    $apiKey = [string]$Config.ApiKey
    if ($apiKey -eq 'REPLACE-WITH-YOUR-API-KEY') {
        Write-Fail 'The ApiKey in the script configuration has not been set.'
        return
    }
    if ([string]::IsNullOrWhiteSpace($apiKey)) {
        $secureKey = Read-Host 'API key' -AsSecureString
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
        try { $apiKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
        finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
        if ([string]::IsNullOrWhiteSpace($apiKey)) {
            Write-Fail 'No API key was provided. No changes were made.'
            return
        }
    }

    # -------------------- 3. Pre-flight connectivity check -------------------
    Write-Step 'Checking connection to the registration service...'
    try {
        $health = Invoke-RestMethod -Uri $Config.AppsScriptUrl -Method Get -TimeoutSec $Config.RequestTimeoutSeconds -ErrorAction Stop
    }
    catch {
        Write-Fail "Cannot reach the registration service: $($_.Exception.Message)"
        Write-Fail 'No changes were made. Check the internet connection and the AppsScriptUrl, then try again.'
        return
    }
    if ($health -is [string] -or $null -eq $health -or $null -eq $health.PSObject.Properties['success']) {
        Write-Fail 'The registration service returned an unexpected response (the Web App may not be deployed with access set to Anyone).'
        Write-Fail 'No changes were made.'
        return
    }
    Write-Ok 'Registration service is reachable.'
    Write-Host ''

    # --------------------------- 4. Collect user input -----------------------
    $currentName = $env:COMPUTERNAME
    $pendingName = Get-PendingComputerName
    Write-Host "Current hostname : $currentName"
    if ($pendingName -and ($pendingName -ine $currentName)) {
        Write-Warn "A rename to '$pendingName' is already pending a restart."
    }
    Write-Host ''

    $identifier = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $candidate = ([string](Read-Host 'Hostname Identifier (example: 023)')).Trim()
        $problem = Get-IdentifierError -Identifier $candidate
        if (-not $problem) { $identifier = $candidate.ToUpper(); break }
        Write-Fail "  $problem"
    }
    if (-not $identifier) {
        Write-Fail 'Too many invalid attempts. No changes were made.'
        return
    }

    <#$representative = $null
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $candidate = (([string](Read-Host 'Representative (full name)')) -replace '\s+', ' ').Trim()
        $problem = Get-RepresentativeError -Name $candidate
        if (-not $problem) { $representative = $candidate; break }
        Write-Fail "  $problem"
    }
    if (-not $representative) {
        Write-Fail 'Too many invalid attempts. No changes were made.'
        return
    }#>

    $requestedHostname = ($Config.HostnamePrefix + $identifier).ToUpper()

    # ------------------------- 5. Hostname conflict checks -------------------
    $renameAlreadyDone = $false
    if ($requestedHostname -ieq $currentName) {
        Write-Warn "This computer is already named $requestedHostname. The rename will be skipped."
        $renameAlreadyDone = $true
    }
    elseif ($pendingName -and ($requestedHostname -ieq $pendingName)) {
        Write-Warn "The rename to $requestedHostname is already pending a restart. The rename will be skipped."
        $renameAlreadyDone = $true
    }
    else {
        # Best-effort network check: does another machine already answer to this name?
        try {
            $resolved = [System.Net.Dns]::GetHostAddresses($requestedHostname)
            $localAddresses = Get-LocalIPAddressStrings
            $foreign = @($resolved | Where-Object { $localAddresses -notcontains $_.ToString() })
            if ($foreign.Count -gt 0) {
                Write-Warn "WARNING: the name $requestedHostname already resolves on the network to: $(($foreign | ForEach-Object { $_.ToString() }) -join ', ')"
                Write-Warn 'Another computer may already use this name (or an old DNS record exists).'
                $answer = Read-Host 'Type YES to continue anyway'
                if ($answer -cne 'YES') {
                    Write-Fail 'Cancelled. No changes were made.'
                    return
                }
            }
        }
        catch {
            # Name does not resolve: no conflict detected.
        }
    }

    # ----------------------------- 6. Confirmation ---------------------------
    Write-Host ''
    Write-Host '------------- Please confirm -------------'
    Write-Host "Current hostname   : $currentName"
    Write-Host "New hostname       : $requestedHostname"
    #Write-Host "Representative     : $representative"
    Write-Host "Business program   : $($Config.BusinessProgram)"
    Write-Host '------------------------------------------'
    $confirm = ([string](Read-Host 'Proceed? (Y/N)')).Trim()
    if ($confirm -notmatch '^(Y|YES)$') {
        Write-Warn 'Cancelled. No changes were made.'
        return
    }
    Write-Host ''

    # ------------------------------ 7. Rename --------------------------------
    if (-not $renameAlreadyDone) {
        Write-Step "Renaming computer to $requestedHostname ..."
        try {
            Rename-Computer -NewName $requestedHostname -Force -WarningAction SilentlyContinue -ErrorAction Stop
        }
        catch {
            Write-Fail "The computer could not be renamed: $($_.Exception.Message)"
            Write-Fail 'No registration was sent to Google Sheets.'
            return
        }

        # Confirm Windows really accepted the new name before reporting success.
        $pendingAfter = Get-PendingComputerName
        if ($pendingAfter -ine $requestedHostname) {
            Write-Fail 'The rename command finished, but Windows did not store the new name. The rename was NOT applied.'
            Write-Fail 'No registration was sent to Google Sheets.'
            return
        }
        Write-Ok 'Rename submitted. It takes effect after the computer is restarted.'
    }

    # --------------------------- 8. Google Sheets registration ---------------
    Write-Step 'Registering the computer in Google Sheets...'
    #$result = Send-Registration -Hostname $requestedHostname -Representative $representative -ApiKey $apiKey
    $result = Send-Registration -Hostname $requestedHostname -ApiKey $apiKey
    
    Write-Host ''
    switch ($result.Status) {
        'Success' {
            Write-Ok "Registration saved in Google Sheets: $($result.Message)"
        }
        'Duplicate' {
            Write-Warn "The computer rename was submitted, but $requestedHostname is already registered in the spreadsheet."
            Write-Warn 'No new row was added. If this is a different computer, choose another identifier.'
        }
        default {
            Write-Fail 'The computer rename was submitted, but the spreadsheet registration FAILED.'
            Write-Fail "Reason: $($result.Message)"
            Write-Warn "Before running again, check the spreadsheet for $requestedHostname."
            Write-Warn 'If it is not listed, run this script again with the same identifier: the pending rename is detected and only the registration is sent.'
        }
    }

    # ------------------------------- 9. Summary ------------------------------
    Write-Host ''
    Write-Host '=============== Summary ===============' -ForegroundColor Cyan
    Write-Host "Current hostname   : $($env:COMPUTERNAME)"
    Write-Host "Requested hostname : $requestedHostname"
    Write-Host '=======================================' -ForegroundColor Cyan
    if ($requestedHostname -ine $env:COMPUTERNAME) {
        Write-Warn 'A RESTART IS REQUIRED for the new hostname to take effect. Restart this computer when ready.'
    }
    Write-Host ''
}

Invoke-GoveeRegistration -Config $GoveeConfig
