Set-StrictMode -Version Latest
function Get-GeoOnlineOrigin {
    param([Parameter(Mandatory = $true)][string]$BaseUrl)
    $geoUri = $null
    if (![Uri]::TryCreate($BaseUrl.Trim(), [UriKind]::Absolute, [ref]$geoUri) -or
            $geoUri.Scheme -ne 'https' -or $geoUri.UserInfo -ne '' -or
            $geoUri.AbsolutePath -ne '/' -or $geoUri.Query -ne '' -or $geoUri.Fragment -ne '' -or
            !$geoUri.IsDefaultPort -or $geoUri.IsLoopback -or $geoUri.HostNameType -ne [UriHostNameType]::Dns -or
            !$geoUri.Host.Contains('.') -or $geoUri.Host -match '(?i)\.(local|localhost|internal|invalid|test)$') {
        throw 'API_BASE_URL must be a public HTTPS origin, for example https://your-service.onrender.com. Localhost, IP addresses, paths and development certificates are not used for this build.'
    }
    return $geoUri.GetLeftPart([UriPartial]::Authority)
}
function Read-GeoOnlineConfig {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (!(Test-Path -LiteralPath $Path)) { throw 'Copy config/production.example.json to config/production.json and enter your deployed HTTPS URL.' }
    $geoConfig = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $geoNames = @($geoConfig.PSObject.Properties.Name)
    if ($geoNames.Count -ne 1 -or $geoNames[0] -cne 'API_BASE_URL') {
        throw 'production.json must contain API_BASE_URL only. Do not put passwords or development TLS settings in this file.'
    }
    return Get-GeoOnlineOrigin ([string]$geoConfig.API_BASE_URL)
}