<#
.SYNOPSIS
    Post-deploy: Plivo — sets the Application's Answer URL and assigns the
    Application to a phone number via the Plivo REST API.

.DESCRIPTION
    If PLIVO_APPLICATION_ID is set, that Application's Answer URL is updated.
    If it is not set, a new Application is created and its ID is saved back to
    the azd environment as PLIVO_APPLICATION_ID.

    The script then assigns one voice-capable number to the Application. Set
    PLIVO_PHONE_NUMBER to choose the number. If it is not set, the script uses
    the only unassigned number, or prompts when there are several. A number
    that another application uses is only moved when PLIVO_PHONE_NUMBER names it.

    The deployment stays green (exit 0) if a step fails; the script prints what
    to do instead.

    References:
      - https://www.plivo.com/docs/account/api/application
      - https://www.plivo.com/docs/numbers/account-phone-numbers
#>

function Get-AzdValue {
    param([Parameter(Mandatory)][string]$Name)
    $value = azd env get-value $Name 2>$null
    if ($LASTEXITCODE -ne 0) { return "" }
    return "$value".Trim()
}

function Get-ErrorReason {
    param([Parameter(Mandatory)]$ErrorRecord)
    $response = $ErrorRecord.Exception.Response
    if (-not $response) { return $ErrorRecord.Exception.Message }
    $status = [int]$response.StatusCode
    if ($status -eq 401) { return "HTTP 401 — check PLIVO_AUTH_ID and PLIVO_AUTH_TOKEN" }
    return "HTTP $status"
}

# Get the Answer URL (provider endpoint mapping resolves to /plivo/answer)
$answerUrl = ""
$endpoints = Get-AzdValue "SERVICE_API_ENDPOINTS"
if ($endpoints) { $answerUrl = @($endpoints | ConvertFrom-Json)[0] }
if ([string]::IsNullOrWhiteSpace($answerUrl)) {
    Write-Host "ACTION REQUIRED: Could not determine the Answer URL from SERVICE_API_ENDPOINTS, so Plivo was not configured." -ForegroundColor Yellow
    Write-Host "  Re-run 'azd provision', then: azd hooks run postdeploy" -ForegroundColor Yellow
    exit 0
}

# The deployment is ready; only the Plivo setup failed. Print both ways to fix it.
function Exit-ConfigIncomplete {
    param([Parameter(Mandatory)][string]$Reason)
    Write-Host ""
    Write-Host "ACTION REQUIRED: The Plivo Application was NOT configured, so inbound calls will not reach the voice agent." -ForegroundColor Yellow
    Write-Host "  Reason: $Reason" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Fix the problem and re-run 'azd hooks run postdeploy', or configure it in the Plivo console:" -ForegroundColor Cyan
    Write-Host "  1. Open https://cx.plivo.com and go to Voice > Applications." -ForegroundColor Gray
    Write-Host "  2. Create or edit an application and set 'Answer URL' (POST) to: $answerUrl" -ForegroundColor Gray
    Write-Host "  3. Go to Phone Numbers and assign the application to your number." -ForegroundColor Gray
    Write-Host ""
    exit 0
}

function Write-NumberInstructions {
    Write-Host "  To choose a number (this moves it from any application that uses it now):" -ForegroundColor Cyan
    Write-Host "    azd env set PLIVO_PHONE_NUMBER <number>" -ForegroundColor Gray
    Write-Host "    azd hooks run postdeploy" -ForegroundColor Gray
}

$authId = Get-AzdValue "PLIVO_AUTH_ID"
$plivoAuth = Get-AzdValue "PLIVO_AUTH_TOKEN"
$appId = Get-AzdValue "PLIVO_APPLICATION_ID"

if (-not $authId -or -not $plivoAuth) {
    Exit-ConfigIncomplete -Reason "PLIVO_AUTH_ID and PLIVO_AUTH_TOKEN must both be set (azd env set PLIVO_AUTH_ID <id>)."
}

# Plivo REST API — HTTP Basic auth with Auth ID + Auth Token, JSON bodies.
$apiBase = "https://api.plivo.com/v1/Account/$authId"
$basic = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${authId}:${plivoAuth}"))
$headers = @{ Authorization = "Basic $basic" }

# --- Create or update the Application ---
$appSettings = @{ answer_url = $answerUrl; answer_method = "POST" }

if ($appId) {
    Write-Host "Updating Plivo Application $appId..." -ForegroundColor White
    try {
        Invoke-RestMethod -Uri "$apiBase/Application/$appId/" -Headers $headers -Method Post `
            -Body ($appSettings | ConvertTo-Json -Compress) -ContentType "application/json" -ErrorAction Stop | Out-Null
    }
    catch {
        Exit-ConfigIncomplete -Reason "Could not update Application '$appId' ($(Get-ErrorReason $_))."
    }
}
else {
    # Plivo allows only letters, digits, hyphens and underscores in app_name.
    $envName = (Get-AzdValue "AZURE_ENV_NAME") -replace '[^A-Za-z0-9_-]', '-'
    $appSettings.app_name = "voice-agent-accelerator-$envName".TrimEnd('-')

    Write-Host "Creating Plivo Application '$($appSettings.app_name)'..." -ForegroundColor White
    try {
        $created = Invoke-RestMethod -Uri "$apiBase/Application/" -Headers $headers -Method Post `
            -Body ($appSettings | ConvertTo-Json -Compress) -ContentType "application/json" -ErrorAction Stop
    }
    catch {
        Exit-ConfigIncomplete -Reason "Could not create an Application ($(Get-ErrorReason $_))."
    }
    $appId = "$($created.app_id)"
    if (-not $appId) {
        Exit-ConfigIncomplete -Reason "Plivo's create-application response did not contain an app_id."
    }
    # Save the ID so later deploys update this Application instead of creating another.
    azd env set PLIVO_APPLICATION_ID $appId | Out-Null
}

Write-Host ""
Write-Host "Plivo Application configured." -ForegroundColor Green
Write-Host "  Application : $appId" -ForegroundColor Gray
Write-Host "  Answer URL  : $answerUrl" -ForegroundColor Gray
Write-Host ""

# --- Assign the Application to a phone number ---
$voiceNumbers = @()
$offset = 0
try {
    do {
        # The Numbers API returns at most 20 results per page.
        $page = Invoke-RestMethod -Uri "$apiBase/Number/?limit=20&offset=$offset" `
            -Headers $headers -Method Get -ErrorAction Stop
        $results = @($page.objects | Where-Object { $_ })
        $voiceNumbers += @($results | Where-Object { $_.voice_enabled })
        $offset += 20
    } while ($results.Count -eq 20)
}
catch {
    Write-Host "ACTION REQUIRED: Could not list Plivo numbers ($(Get-ErrorReason $_))." -ForegroundColor Yellow
    Write-Host "  Assign application $appId to your number in the Plivo console under Phone Numbers." -ForegroundColor Yellow
    exit 0
}

if ($voiceNumbers.Count -eq 0) {
    Write-Host "No voice-capable Plivo numbers found. Buy one at https://cx.plivo.com/phone-numbers/list," -ForegroundColor Yellow
    Write-Host "  then re-run: azd hooks run postdeploy" -ForegroundColor Yellow
    exit 0
}

$requested = (Get-AzdValue "PLIVO_PHONE_NUMBER") -replace '[^0-9]', ''
$linked = @($voiceNumbers | Where-Object { "$($_.application)" -like "*/Application/$appId/" })
$unassigned = @($voiceNumbers | Where-Object { [string]::IsNullOrWhiteSpace($_.application) })
$selected = $null

if ($requested) {
    $selected = $voiceNumbers | Where-Object { "$($_.number)" -eq $requested } | Select-Object -First 1
    if (-not $selected) {
        Write-Host "ACTION REQUIRED: PLIVO_PHONE_NUMBER '$requested' is not a voice-capable number on this account." -ForegroundColor Yellow
        Write-NumberInstructions
        exit 0
    }
}
elseif ($linked.Count -gt 0) {
    $selected = $linked[0]
}
elseif ($unassigned.Count -eq 1) {
    $selected = $unassigned[0]
}
elseif ($unassigned.Count -gt 1 -and -not $env:CI) {
    Write-Host "Found $($unassigned.Count) unassigned voice-capable numbers:" -ForegroundColor White
    for ($i = 0; $i -lt $unassigned.Count; $i++) {
        Write-Host "  [$($i + 1)] $($unassigned[$i].number)" -ForegroundColor Gray
    }
    $pick = Read-Host "Select number to assign [1]"
    if ([string]::IsNullOrWhiteSpace($pick)) { $pick = "1" }
    $index = 0
    if ([int]::TryParse($pick, [ref]$index) -and $index -ge 1 -and $index -le $unassigned.Count) {
        $selected = $unassigned[$index - 1]
    }
}

if (-not $selected) {
    Write-Host "ACTION REQUIRED: No number was assigned to the Application. Voice-capable numbers on this account:" -ForegroundColor Yellow
    foreach ($number in $voiceNumbers) {
        $status = if ($number.application) { "used by $($number.application)" } else { "unassigned" }
        Write-Host "    - $($number.number) ($status)" -ForegroundColor Gray
    }
    Write-NumberInstructions
    exit 0
}

if ("$($selected.application)" -notlike "*/Application/$appId/") {
    if ($selected.application) {
        Write-Host "Moving $($selected.number) from $($selected.application)." -ForegroundColor Yellow
    }
    try {
        Invoke-RestMethod -Uri "$apiBase/Number/$($selected.number)/" -Headers $headers -Method Post `
            -Body (@{ app_id = $appId } | ConvertTo-Json -Compress) -ContentType "application/json" -ErrorAction Stop | Out-Null
    }
    catch {
        Write-Host "ACTION REQUIRED: Could not assign $($selected.number) ($(Get-ErrorReason $_))." -ForegroundColor Yellow
        Write-Host "  Assign application $appId to it in the Plivo console under Phone Numbers." -ForegroundColor Yellow
        exit 0
    }
}

Write-Host "Number $($selected.number) is assigned to the Application." -ForegroundColor Green
Write-Host "Call $($selected.number) to talk to your voice agent!" -ForegroundColor White
Write-Host ""

# Without this, a failed lookup of an unset azd value would leave exit code 1.
exit 0
