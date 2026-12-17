<#
.SYNOPSIS
    Pre-deploy hook — ensures TELEPHONY_PROVIDER is set based on existing credentials.
#>

$telephony = azd env get-value TELEPHONY_PROVIDER 2>$null
if ($LASTEXITCODE -ne 0) { $telephony = "" }

if ([string]::IsNullOrWhiteSpace($telephony)) {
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

    if (-not [string]::IsNullOrWhiteSpace($twilioToken)) {
        azd env set TELEPHONY_PROVIDER twilio
        Write-Host "TELEPHONY_PROVIDER set to: twilio" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($infobipKey)) {
        azd env set TELEPHONY_PROVIDER infobip
        Write-Host "TELEPHONY_PROVIDER set to: infobip" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($genesysKey)) {
        azd env set TELEPHONY_PROVIDER genesys
        Write-Host "TELEPHONY_PROVIDER set to: genesys" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($sinchKey)) {
        azd env set TELEPHONY_PROVIDER sinch
        Write-Host "TELEPHONY_PROVIDER set to: sinch" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($bandwidthToken)) {
        azd env set TELEPHONY_PROVIDER bandwidth
        Write-Host "TELEPHONY_PROVIDER set to: bandwidth" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($vonageKey)) {
        azd env set TELEPHONY_PROVIDER vonage
        Write-Host "TELEPHONY_PROVIDER set to: vonage" -ForegroundColor Green
    }
    elseif (-not [string]::IsNullOrWhiteSpace($plivoToken)) {
        azd env set TELEPHONY_PROVIDER plivo
        Write-Host "TELEPHONY_PROVIDER set to: plivo" -ForegroundColor Green
    }
    else {
        azd env set TELEPHONY_PROVIDER acs
        Write-Host "TELEPHONY_PROVIDER set to: acs (default)" -ForegroundColor Green
    }
}

