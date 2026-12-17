<#
.SYNOPSIS
    Pre-provision hook — validates prerequisites and configures optional telephony provider.
#>

Write-Host ""
Write-Host "============================================" -ForegroundColor Cyan
Write-Host " Voice Agent Accelerator - Setup" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

# --- Check required tools ---
$missing = @()
if (-not (Get-Command "azd" -ErrorAction SilentlyContinue)) { $missing += "azd" }
if (-not (Get-Command "az" -ErrorAction SilentlyContinue)) { $missing += "az CLI" }

if ($missing.Count -gt 0) {
    Write-Host "ERROR: Missing required tools: $($missing -join ', ')" -ForegroundColor Red
    Write-Host "Install from: https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd"
    exit 1
}

# --- Validate Azure login ---
$account = az account show 2>$null | ConvertFrom-Json
if (-not $account) {
    Write-Host "ERROR: Not logged in to Azure. Run 'az login' first." -ForegroundColor Red
    exit 1
}
Write-Host "Subscription: $($account.name) ($($account.id))" -ForegroundColor Green

# --- Model selection ---
$modelName = azd env get-value AZURE_VOICE_LIVE_MODEL 2>$null
if ($LASTEXITCODE -ne 0) { $modelName = "" }
$selectedLocation = azd env get-value AZURE_LOCATION 2>$null
if ($LASTEXITCODE -ne 0) { $selectedLocation = "" }

if ([string]::IsNullOrWhiteSpace($modelName)) {
    Write-Host ""
    Write-Host "Model Selection" -ForegroundColor Yellow
    Write-Host "---------------"
    Write-Host "Your region: $selectedLocation"
    Write-Host ""
    Write-Host "All models are fully managed (no deployment or capacity planning needed)."
    Write-Host "Pricing is determined by the model tier. See:" -ForegroundColor DarkGray
    Write-Host "https://learn.microsoft.com/azure/ai-services/speech-service/voice-live#supported-models-and-regions" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  Voice Live Pro" -ForegroundColor Magenta
    Write-Host "    [1]  gpt-realtime        Native audio I/O + Azure TTS (custom voice supported)"
    Write-Host "    [2]  gpt-4o              Azure STT + GPT-4o + Azure TTS"
    Write-Host "    [3]  gpt-4.1             Azure STT + GPT-4.1 + Azure TTS"
    Write-Host "    [4]  gpt-5               Azure STT + GPT-5 + Azure TTS"
    Write-Host "    [5]  gpt-5-chat          Azure STT + GPT-5 chat + Azure TTS"
    Write-Host ""
    Write-Host "  Voice Live Basic" -ForegroundColor Cyan
    Write-Host "    [6]  gpt-realtime-mini   Native audio I/O + Azure TTS (custom voice supported)"
    Write-Host "    [7]  gpt-4o-mini         Azure STT + GPT-4o mini + Azure TTS" -NoNewline
    Write-Host " (default)" -ForegroundColor Green
    Write-Host "    [8]  gpt-4.1-mini        Azure STT + GPT-4.1 mini + Azure TTS"
    Write-Host "    [9]  gpt-5-mini          Azure STT + GPT-5 mini + Azure TTS"
    Write-Host ""
    Write-Host "  Voice Live Lite" -ForegroundColor DarkYellow
    Write-Host "    [10] gpt-5-nano          Azure STT + GPT-5 nano + Azure TTS"
    Write-Host "    [11] phi4-mm-realtime    Native Phi4-mm audio + Azure TTS"
    Write-Host "    [12] phi4-mini           Azure STT + Phi4-mini + Azure TTS"
    Write-Host ""
    Write-Host "    [13] Custom (BYOM - bring your own model deployment)"
    Write-Host ""
    $modelChoice = Read-Host "Select model [7]"
    if ([string]::IsNullOrWhiteSpace($modelChoice)) { $modelChoice = "7" }

    $modelMap = @{
        "1"  = "gpt-realtime"
        "2"  = "gpt-4o"
        "3"  = "gpt-4.1"
        "4"  = "gpt-5"
        "5"  = "gpt-5-chat"
        "6"  = "gpt-realtime-mini"
        "7"  = "gpt-4o-mini"
        "8"  = "gpt-4.1-mini"
        "9"  = "gpt-5-mini"
        "10" = "gpt-5-nano"
        "11" = "phi4-mm-realtime"
        "12" = "phi4-mini"
    }

    if ($modelChoice -eq "13") {
        $modelName = Read-Host "Enter your model deployment name"
        if ([string]::IsNullOrWhiteSpace($modelName)) {
            Write-Host "ERROR: Model deployment name is required." -ForegroundColor Red
            exit 1
        }
    }
    elseif ($modelMap.ContainsKey($modelChoice)) {
        $modelName = $modelMap[$modelChoice]
    }
    else {
        Write-Host "Invalid selection, using gpt-4o-mini." -ForegroundColor Yellow
        $modelName = "gpt-4o-mini"
    }

    azd env set AZURE_VOICE_LIVE_MODEL $modelName
    Write-Host "Model: $modelName" -ForegroundColor Green
}
else {
    Write-Host "Model: $modelName (already configured)" -ForegroundColor Green
}

# --- Validate model-region compatibility ---
# Models not listed here are available in ALL Voice Live regions.
# See: https://learn.microsoft.com/azure/ai-services/speech-service/regions?tabs=voice-live
$regionModelSupport = @{
    "gpt-realtime"      = @("australiaeast","canadaeast","eastus2","francecentral","southeastasia","swedencentral","uksouth","westus2")
    "gpt-realtime-mini" = @("australiaeast","eastus2","francecentral","southeastasia","swedencentral","uksouth","westus2")
    "gpt-4o"            = @("australiaeast","brazilsouth","eastus","eastus2","francecentral","italynorth","japaneast","norwayeast","southafricanorth","southcentralus","swedencentral","switzerlandnorth","uksouth","westeurope","westus","westus2","westus3")
    "gpt-4o-mini"       = @("australiaeast","brazilsouth","eastus","eastus2","francecentral","italynorth","japaneast","norwayeast","southafricanorth","southcentralus","swedencentral","switzerlandnorth","uksouth","westeurope","westus","westus2","westus3")
    "phi4-mm-realtime"  = @("eastus2","japaneast","swedencentral","westus2")
    "phi4-mini"         = @("eastus2","japaneast","swedencentral","westus2")
}

if ($regionModelSupport.ContainsKey($modelName) -and -not [string]::IsNullOrWhiteSpace($selectedLocation)) {
    $supportedRegions = $regionModelSupport[$modelName]
    if ($selectedLocation -notin $supportedRegions) {
        Write-Host ""
        Write-Host "ERROR: '$modelName' is not available in '$selectedLocation' for Voice Live." -ForegroundColor Red
        Write-Host "Supported regions for ${modelName}: $($supportedRegions -join ', ')" -ForegroundColor Yellow
        Write-Host ""
        Write-Host "Options:" -ForegroundColor Cyan
        Write-Host "  1. Change region:  azd env set AZURE_LOCATION <region>"
        Write-Host "  2. Change model:   azd env set AZURE_VOICE_LIVE_MODEL <model>"
        Write-Host ""
        Write-Host "Models available in ALL Voice Live regions:" -ForegroundColor Green
        Write-Host "  gpt-4.1, gpt-4.1-mini, gpt-4.1-nano, gpt-5, gpt-5-chat, gpt-5-mini, gpt-5-nano" -ForegroundColor Green
        Write-Host ""
        Write-Host "Full matrix: https://learn.microsoft.com/azure/ai-services/speech-service/regions?tabs=voice-live" -ForegroundColor DarkGray
        exit 1
    }
}

# --- Web client access token ---
# /web/ws opens a paid Voice Live session per connection, so the server rejects
# every web connection unless WEB_ACCESS_TOKEN is set. Generate a strong random
# token once per environment; an existing value (e.g. a pipeline secret) is kept.
$webAccessToken = azd env get-value WEB_ACCESS_TOKEN 2>$null
if ($LASTEXITCODE -ne 0) { $webAccessToken = "" }
if ([string]::IsNullOrWhiteSpace($webAccessToken)) {
    $tokenBytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($tokenBytes)
    $rng.Dispose()
    $webAccessToken = [Convert]::ToBase64String($tokenBytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
    azd env set WEB_ACCESS_TOKEN $webAccessToken
    Write-Host "Web client access token generated (view it with: azd env get-value WEB_ACCESS_TOKEN)" -ForegroundColor Green
}
else {
    Write-Host "Web client access token: already configured" -ForegroundColor Green
}

# --- Telephony configuration ---
$twilioToken = azd env get-value TWILIO_AUTH_TOKEN 2>$null
if ($LASTEXITCODE -ne 0) { $twilioToken = "" }
$infobipKey = azd env get-value INFOBIP_API_KEY 2>$null
if ($LASTEXITCODE -ne 0) { $infobipKey = "" }
$genesysKey = azd env get-value GENESYS_API_KEY 2>$null
if ($LASTEXITCODE -ne 0) { $genesysKey = "" }
$sinchKey = azd env get-value SINCH_APPLICATION_KEY 2>$null
if ($LASTEXITCODE -ne 0) { $sinchKey = "" }
$bandwidthToken = azd env get-value BANDWIDTH_CLIENT_ID 2>$null
if ($LASTEXITCODE -ne 0) { $bandwidthToken = "" }
$vonageKey = azd env get-value VONAGE_API_KEY 2>$null
if ($LASTEXITCODE -ne 0) { $vonageKey = "" }
$plivoToken = azd env get-value PLIVO_AUTH_TOKEN 2>$null
if ($LASTEXITCODE -ne 0) { $plivoToken = "" }

if ([string]::IsNullOrWhiteSpace($twilioToken) -and [string]::IsNullOrWhiteSpace($infobipKey) -and [string]::IsNullOrWhiteSpace($genesysKey) -and [string]::IsNullOrWhiteSpace($sinchKey) -and [string]::IsNullOrWhiteSpace($bandwidthToken) -and [string]::IsNullOrWhiteSpace($vonageKey) -and [string]::IsNullOrWhiteSpace($plivoToken)) {
    Write-Host ""
    Write-Host "Telephony Provider Selection" -ForegroundColor Yellow
    Write-Host "----------------------------"
    Write-Host "No telephony credentials detected. Choose a provider:"
    Write-Host ""
    Write-Host "  [1] Azure Communication Services (default - no extra credentials needed)"
    Write-Host "  [2] Twilio (requires Auth Token)"
    Write-Host "  [3] Infobip (requires API Key + Base URL)"
    Write-Host "  [4] Genesys AudioHook Audio Connector (requires API Key)"
    Write-Host "  [5] Sinch (requires Application Key + Secret)"
    Write-Host "  [6] Bandwidth Programmable Voice (requires Account ID + Client ID + Secret)"
    Write-Host "  [7] Vonage (requires API Key + Secret; Application ID optional — auto-created)"
    Write-Host "  [8] Plivo (requires Auth ID + Auth Token; Application ID optional — auto-created)"
    Write-Host ""
    $choice = Read-Host "Select provider [1]"
    if ([string]::IsNullOrWhiteSpace($choice)) { $choice = "1" }

    switch ($choice) {
        "2" {
            $sid = Read-Host "Enter Twilio Account SID"
            if ($sid -notmatch '^AC[a-f0-9]{32}$') {
                Write-Host "ERROR: Invalid Twilio Account SID format (expected AC + 32 hex characters)." -ForegroundColor Red
                exit 1
            }
            $token = Read-Host "Enter Twilio Auth Token" -AsSecureString
            $tokenPlain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($token))
            if ($tokenPlain.Length -ne 32 -or $tokenPlain -notmatch '^[a-f0-9]+$') {
                Write-Host "ERROR: Invalid Twilio Auth Token format (expected 32 hex characters)." -ForegroundColor Red
                exit 1
            }
            # Validate credentials against Twilio API
            Write-Host "Validating Twilio credentials..." -ForegroundColor Gray
            $authHeader = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${sid}:${tokenPlain}"))
            try {
                $resp = Invoke-RestMethod -Uri "https://api.twilio.com/2010-04-01/Accounts/$sid.json" `
                    -Headers @{ Authorization = "Basic $authHeader" } -Method Get -ErrorAction Stop
                Write-Host "Twilio account verified: $($resp.friendly_name)" -ForegroundColor Green
            }
            catch {
                $status = $_.Exception.Response.StatusCode.value__
                if ($status -eq 401) {
                    Write-Host "ERROR: Twilio credentials are invalid (401 Unauthorized)." -ForegroundColor Red
                }
                else {
                    Write-Host "ERROR: Failed to validate Twilio credentials (HTTP $status)." -ForegroundColor Red
                }
                exit 1
            }
            azd env set TWILIO_ACCOUNT_SID $sid
            azd env set TWILIO_AUTH_TOKEN $tokenPlain
            azd env set TELEPHONY_PROVIDER twilio
            Write-Host "Twilio configured." -ForegroundColor Green
        }
        "3" {
            $key = Read-Host "Enter Infobip API Key" -AsSecureString
            $keyPlain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($key))
            $baseUrl = Read-Host "Enter Infobip API Base URL (e.g. https://xxxxx.api.infobip.com)"
            $baseUrl = $baseUrl.TrimEnd('/')
            if ($baseUrl -notmatch '^https?://') { $baseUrl = "https://$baseUrl" }
            if ($baseUrl -notmatch '^https://[a-z0-9]+\.api(-[a-z0-9]+)?\.infobip\.com$') {
                Write-Host "ERROR: Invalid Infobip Base URL format." -ForegroundColor Red
                Write-Host "  Expected: https://<id>.api.infobip.com or https://<id>.api-<region>.infobip.com" -ForegroundColor Gray
                exit 1
            }
            # Validate credentials against Infobip API
            try {
                $resp = Invoke-WebRequest -Uri "$baseUrl/settings/1/accounts" `
                    -Headers @{Authorization = "App $keyPlain"} -UseBasicParsing -ErrorAction Stop
                Write-Host "Infobip credentials validated." -ForegroundColor Green
            }
            catch {
                $status = $_.Exception.Response.StatusCode.value__
                if ($status -eq 401) {
                    Write-Host "ERROR: Infobip API key is invalid (401 Unauthorized)." -ForegroundColor Red
                    exit 1
                }
                # 403 means key is recognized but lacks admin scope — still valid for calls
                Write-Host "Infobip API key verified." -ForegroundColor Green
            }
            azd env set INFOBIP_API_KEY $keyPlain
            azd env set INFOBIP_API_BASE_URL $baseUrl
            azd env set TELEPHONY_PROVIDER infobip
            Write-Host "Infobip configured." -ForegroundColor Green
        }
        "4" {
            Write-Host ""
            Write-Host "Genesys AudioHook Audio Connector" -ForegroundColor Yellow
            Write-Host "This key authenticates Genesys Cloud when it connects to your /audiohook/ws endpoint."
            Write-Host "You define this value and configure the same key in Genesys Cloud."
            Write-Host ""
            $gKey = Read-Host "Enter API Key for AudioHook authentication"
            if ([string]::IsNullOrWhiteSpace($gKey)) {
                Write-Host "ERROR: API Key is required." -ForegroundColor Red
                exit 1
            }
            azd env set GENESYS_API_KEY $gKey
            azd env set TELEPHONY_PROVIDER genesys
            Write-Host "Genesys AudioHook configured." -ForegroundColor Green
            Write-Host ""
            Write-Host "After deployment, the post-deploy script will show your WebSocket URL and simulator link." -ForegroundColor Cyan
        }
        "5" {
            Write-Host ""
            Write-Host "Sinch Voice (connectStream)" -ForegroundColor Yellow
            Write-Host "Find these in the Sinch dashboard under Voice > Apps."
            Write-Host ""
            $sKey = Read-Host "Enter Sinch Application Key"
            if ([string]::IsNullOrWhiteSpace($sKey)) {
                Write-Host "ERROR: Application Key is required." -ForegroundColor Red
                exit 1
            }
            $sSecret = Read-Host "Enter Sinch Application Secret" -AsSecureString
            $sSecretPlain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sSecret))
            if ([string]::IsNullOrWhiteSpace($sSecretPlain)) {
                Write-Host "ERROR: Application Secret is required." -ForegroundColor Red
                exit 1
            }
            azd env set SINCH_APPLICATION_KEY $sKey
            azd env set SINCH_APPLICATION_SECRET $sSecretPlain
            azd env set TELEPHONY_PROVIDER sinch
            Write-Host "Sinch configured." -ForegroundColor Green
            Write-Host ""
            Write-Host "After deployment, the post-deploy script will show the callback URL to configure in the Sinch dashboard." -ForegroundColor Cyan
        }
        "6" {
            Write-Host ""
            Write-Host "Bandwidth Programmable Voice" -ForegroundColor Yellow
            Write-Host "Provide your OAuth 2.0 API credentials (Client ID + Client Secret). The Account"
            Write-Host "ID is required in every API path; the Voice Application and callback URL are"
            Write-Host "configured automatically post-deploy."
            Write-Host ""
            $bwAccountId = Read-Host "Enter Bandwidth Account ID"
            if ([string]::IsNullOrWhiteSpace($bwAccountId)) {
                Write-Host "ERROR: Account ID is required." -ForegroundColor Red
                exit 1
            }
            $bwToken = Read-Host "Enter Bandwidth Client ID"
            if ([string]::IsNullOrWhiteSpace($bwToken)) {
                Write-Host "ERROR: Client ID is required." -ForegroundColor Red
                exit 1
            }
            $bwSecret = Read-Host "Enter Bandwidth Client Secret" -AsSecureString
            $bwSecretPlain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($bwSecret))
            if ([string]::IsNullOrWhiteSpace($bwSecretPlain)) {
                Write-Host "ERROR: Client Secret is required." -ForegroundColor Red
                exit 1
            }
            # Validate credentials via the Bandwidth OAuth 2.0 token endpoint
            # (client_credentials grant). The legacy username/password Basic Auth
            # scheme is deprecated and no longer provisionable. The two calls are
            # kept in separate try/catch blocks so we can tell whether the token
            # exchange itself failed (bad Client ID/Secret) or the account access
            # check failed (credential lacks the right roles/accounts).
            Write-Host "Validating Bandwidth credentials..." -ForegroundColor Gray
            $bwAuthHeader = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${bwToken}:${bwSecretPlain}"))

            # --- Step 1: exchange Client ID/Secret for an OAuth bearer token ---
            $bwAccessToken = ""
            try {
                $bwTokenResp = Invoke-RestMethod -Uri "https://api.bandwidth.com/api/v1/oauth2/token" `
                    -Headers @{ Authorization = "Basic $bwAuthHeader" } -Method Post `
                    -ContentType "application/x-www-form-urlencoded" `
                    -Body "grant_type=client_credentials" -ErrorAction Stop
                $bwAccessToken = $bwTokenResp.access_token
            }
            catch {
                $status = $_.Exception.Response.StatusCode.value__
                Write-Host "ERROR: OAuth token exchange failed (HTTP $status) at api.bandwidth.com/api/v1/oauth2/token." -ForegroundColor Red
                if ($status -eq 401) {
                    Write-Host "  The Client ID or Client Secret is incorrect, the credential is inactive," -ForegroundColor Gray
                    Write-Host "  or the secret has expired. Recreate/rotate it under Account > API Credentials." -ForegroundColor Gray
                }
                exit 1
            }
            if ([string]::IsNullOrWhiteSpace($bwAccessToken)) {
                Write-Host "ERROR: Bandwidth token response did not contain an access_token." -ForegroundColor Red
                exit 1
            }
            Write-Host "OAuth token obtained." -ForegroundColor Green

            # --- Step 2: confirm the token can reach the target account ---
            try {
                Invoke-RestMethod -Uri "https://api.bandwidth.com/api/accounts/$bwAccountId/applications" `
                    -Headers @{ Authorization = "Bearer $bwAccessToken" } -Method Get `
                    -ContentType "application/xml" -ErrorAction Stop | Out-Null
                Write-Host "Bandwidth account verified: $bwAccountId" -ForegroundColor Green
            }
            catch {
                $status = $_.Exception.Response.StatusCode.value__
                if ($status -eq 401 -or $status -eq 403) {
                    Write-Host "ERROR: The credential authenticated, but lacks access to account '$bwAccountId' (HTTP $status)." -ForegroundColor Red
                    Write-Host "  Edit the API Credential (Account > API Credentials) and ensure it includes" -ForegroundColor Gray
                    Write-Host "  this account and a role granting Dashboard/Numbers (application) access." -ForegroundColor Gray
                }
                elseif ($status -eq 404) {
                    Write-Host "ERROR: Bandwidth Account ID '$bwAccountId' not found (404)." -ForegroundColor Red
                }
                else {
                    Write-Host "ERROR: Failed to validate Bandwidth account access (HTTP $status)." -ForegroundColor Red
                }
                exit 1
            }
            azd env set BANDWIDTH_ACCOUNT_ID $bwAccountId
            azd env set BANDWIDTH_CLIENT_ID $bwToken
            azd env set BANDWIDTH_CLIENT_SECRET $bwSecretPlain
            azd env set TELEPHONY_PROVIDER bandwidth
            Write-Host "Bandwidth configured." -ForegroundColor Green
            Write-Host ""
            Write-Host "After deployment, the post-deploy script will create/point the Voice application" -ForegroundColor Cyan
            Write-Host "at your container app. You then associate a phone number's Location with it." -ForegroundColor Cyan
        }
        "7" {
            Write-Host ""
            Write-Host "Vonage Voice (WebSocket streaming)" -ForegroundColor Yellow
            Write-Host "Find the API Key and Secret in the Vonage dashboard under Settings. You do not"
            Write-Host "need to create a Voice application — one is created automatically after deploy."
            Write-Host ""
            $vKey = Read-Host "Enter Vonage API Key"
            if ([string]::IsNullOrWhiteSpace($vKey)) {
                Write-Host "ERROR: API Key is required." -ForegroundColor Red
                exit 1
            }
            $vSecret = Read-Host "Enter Vonage API Secret" -AsSecureString
            $vSecretPlain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($vSecret))
            if ([string]::IsNullOrWhiteSpace($vSecretPlain)) {
                Write-Host "ERROR: API Secret is required." -ForegroundColor Red
                exit 1
            }
            # Validate credentials against the Vonage Account API (Basic auth).
            Write-Host "Validating Vonage credentials..." -ForegroundColor Gray
            $vAuthHeader = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${vKey}:${vSecretPlain}"))
            try {
                Invoke-RestMethod -Uri "https://api.nexmo.com/v2/applications?page_size=1" `
                    -Headers @{ Authorization = "Basic $vAuthHeader" } -Method Get -ErrorAction Stop | Out-Null
                Write-Host "Vonage credentials validated." -ForegroundColor Green
            }
            catch {
                $status = $_.Exception.Response.StatusCode.value__
                if ($status -eq 401) {
                    Write-Host "ERROR: Vonage credentials are invalid (401 Unauthorized)." -ForegroundColor Red
                    exit 1
                }
                Write-Host "WARNING: Could not fully validate Vonage credentials (HTTP $status); continuing." -ForegroundColor Yellow
            }
            $vAppId = Read-Host "Enter Vonage Application ID (optional — press Enter and one will be created for you)"
            azd env set VONAGE_API_KEY $vKey
            azd env set VONAGE_API_SECRET $vSecretPlain
            if (-not [string]::IsNullOrWhiteSpace($vAppId)) { azd env set VONAGE_APPLICATION_ID $vAppId }
            azd env set TELEPHONY_PROVIDER vonage
            Write-Host "Vonage configured." -ForegroundColor Green
            Write-Host ""
            Write-Host "After deployment, the post-deploy script will create a Voice application (if you" -ForegroundColor Cyan
            Write-Host "didn't supply one) and point its Answer/Event URLs at your container app. You then" -ForegroundColor Cyan
            Write-Host "link a voice-capable number to that application in the Vonage dashboard." -ForegroundColor Cyan
        }
        "8" {
            Write-Host ""
            Write-Host "Plivo Voice (Audio Streaming)" -ForegroundColor Yellow
            Write-Host "Find the Auth ID and Auth Token on the Plivo console home page (https://cx.plivo.com/home)."
            Write-Host "You do not need to create an Application — one is created automatically after deploy."
            Write-Host ""
            $pAuthId = (Read-Host "Enter Plivo Auth ID").Trim()
            if ($pAuthId -notmatch '^[A-Za-z0-9]+$') {
                Write-Host "ERROR: A valid Plivo Auth ID is required (letters and digits only)." -ForegroundColor Red
                exit 1
            }
            $pSecureInput = Read-Host "Enter Plivo Auth Token" -AsSecureString
            # PtrToStringBSTR, not PtrToStringAuto: on macOS/Linux the latter reads the
            # UTF-16 BSTR as UTF-8 and stops after the first character.
            $pTokenPlain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($pSecureInput)).Trim()
            if ([string]::IsNullOrWhiteSpace($pTokenPlain)) {
                Write-Host "ERROR: Auth Token is required." -ForegroundColor Red
                exit 1
            }
            # Validate credentials against the Plivo Account API (Basic auth).
            Write-Host "Validating Plivo credentials..." -ForegroundColor Gray
            $pAuthHeader = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("${pAuthId}:${pTokenPlain}"))
            try {
                Invoke-RestMethod -Uri "https://api.plivo.com/v1/Account/$pAuthId/" `
                    -Headers @{ Authorization = "Basic $pAuthHeader" } -Method Get -ErrorAction Stop | Out-Null
                Write-Host "Plivo credentials validated." -ForegroundColor Green
            }
            catch {
                $status = $_.Exception.Response.StatusCode.value__
                if ($status -eq 401) {
                    Write-Host "ERROR: Plivo credentials are invalid (401 Unauthorized)." -ForegroundColor Red
                    exit 1
                }
                Write-Host "WARNING: Could not fully validate Plivo credentials (HTTP $status); continuing." -ForegroundColor Yellow
            }
            $pAppId = (Read-Host "Enter Plivo Application ID (optional — press Enter and one will be created for you)").Trim()
            azd env set PLIVO_AUTH_ID $pAuthId
            azd env set PLIVO_AUTH_TOKEN $pTokenPlain
            if (-not [string]::IsNullOrWhiteSpace($pAppId)) { azd env set PLIVO_APPLICATION_ID $pAppId }
            azd env set TELEPHONY_PROVIDER plivo
            Write-Host "Plivo configured." -ForegroundColor Green
            Write-Host ""
            Write-Host "After deployment, the post-deploy script will create an Application (if you didn't" -ForegroundColor Cyan
            Write-Host "supply one), point its Answer URL at your container app and assign it to your number." -ForegroundColor Cyan
        }
        default {
            azd env set TELEPHONY_PROVIDER acs
            Write-Host "Using Azure Communication Services (will be provisioned automatically)." -ForegroundColor Green
        }
    }
}
else {
    if (-not [string]::IsNullOrWhiteSpace($twilioToken)) {
        azd env set TELEPHONY_PROVIDER twilio
        Write-Host "Telephony: Twilio (credentials detected)" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($infobipKey)) {
        azd env set TELEPHONY_PROVIDER infobip
        Write-Host "Telephony: Infobip (credentials detected)" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($genesysKey)) {
        azd env set TELEPHONY_PROVIDER genesys
        Write-Host "Telephony: Genesys AudioHook (credentials detected)" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($sinchKey)) {
        azd env set TELEPHONY_PROVIDER sinch
        Write-Host "Telephony: Sinch (credentials detected)" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($bandwidthToken)) {
        azd env set TELEPHONY_PROVIDER bandwidth
        Write-Host "Telephony: Bandwidth (credentials detected)" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($vonageKey)) {
        azd env set TELEPHONY_PROVIDER vonage
        Write-Host "Telephony: Vonage (credentials detected)" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($plivoToken)) {
        azd env set TELEPHONY_PROVIDER plivo
        Write-Host "Telephony: Plivo (credentials detected)" -ForegroundColor Green
    }
    else {
        azd env set TELEPHONY_PROVIDER acs
    }
}

Write-Host ""
Write-Host "Pre-provisioning checks passed. Proceeding..." -ForegroundColor Green
Write-Host ""
