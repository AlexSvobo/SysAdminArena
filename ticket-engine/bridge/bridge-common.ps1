function Get-BridgeConfig {
    param(
        [string]$ConfigPath = "C:\SysAdminArena\config.ps1"
    )

    if (Test-Path $ConfigPath) {
        . $ConfigPath
    }

    $labRoot = if ($LabRoot) { $LabRoot } else { "C:\SysAdminArena" }
    $servicesIp = if ($IP_SERVICES01) { $IP_SERVICES01 } else { "192.168.100.60" }

    return [pscustomobject]@{
        LabRoot = $labRoot
        ConfigPath = $ConfigPath
        OperatorSeatHost = if ($OperatorSeatHost) { $OperatorSeatHost } else { "CLIENT01" }
        TicketPlatformHost = if ($TicketPlatformHost) { $TicketPlatformHost } else { "SERVICES01" }
        BridgeAutoFinalizePending = if ($null -ne $BridgeAutoFinalizePending) { [bool]$BridgeAutoFinalizePending } else { $true }
        BridgeAutoRefillOnPoll = if ($null -ne $BridgeAutoRefillOnPoll) { [bool]$BridgeAutoRefillOnPoll } else { $false }
        BridgeStopOnOsTicketCreateError = if ($null -ne $BridgeStopOnOsTicketCreateError) { [bool]$BridgeStopOnOsTicketCreateError } else { $true }
        BridgeRecoverOnOsTicketCreateError = if ($null -ne $BridgeRecoverOnOsTicketCreateError) { [bool]$BridgeRecoverOnOsTicketCreateError } else { $true }
        BridgeTemplateCooldownMinutes = if ($null -ne $BridgeTemplateCooldownMinutes) { [int]$BridgeTemplateCooldownMinutes } else { 0 }
        BridgeMaxSameCategoryActive = if ($null -ne $BridgeMaxSameCategoryActive) { [int]$BridgeMaxSameCategoryActive } else { 0 }
        BridgeOsTicketAutomationEnabled = if ($null -ne $BridgeOsTicketAutomationEnabled) { [bool]$BridgeOsTicketAutomationEnabled } else { $false }
        OsTicketAutomationUrl = if ($OsTicketAutomationUrl) { [string]$OsTicketAutomationUrl } else { "" }
        OsTicketAutomationToken = if ($OsTicketAutomationToken) { [string]$OsTicketAutomationToken } else { $env:OSTICKET_AUTOMATION_TOKEN }
        BridgeHintCommandRegex = if ($BridgeHintCommandRegex) { [string]$BridgeHintCommandRegex } else { "^(?:/hint|hint)(?:\\s+[0-9]+)?$" }
        BridgeOsTicketEventCursorPath = if ($BridgeOsTicketEventCursorPath) { [string]$BridgeOsTicketEventCursorPath } else { "$labRoot\ticket-engine\bridge\logs\osticket-events.cursor" }
        BridgeOsTicketEventPollLimit = if ($BridgeOsTicketEventPollLimit) { [int]$BridgeOsTicketEventPollLimit } else { 50 }
        OsTicketApiKey = if ($OsTicketAPIKey) { $OsTicketAPIKey } else { $env:OSTICKET_API_KEY }
        OsTicketApiUrl = if ($OsTicketApiUrl) { $OsTicketApiUrl } else { "http://$servicesIp/osticket/api/tickets.json" }
        OsTicketApiTimeoutSeconds = if ($OsTicketApiTimeoutSeconds) { [int]$OsTicketApiTimeoutSeconds } else { 20 }
        OsTicketCloseMode = if ($OsTicketCloseMode) { $OsTicketCloseMode } else { "manual" }
        OsTicketCloseWebhook = if ($OsTicketCloseWebhook) { $OsTicketCloseWebhook } else { "" }
        BridgeStatePath = if ($BridgeStatePath) { $BridgeStatePath } else { "$labRoot\ticket-engine\bridge\bridge-state.json" }
        BridgeTemplatePath = if ($BridgeTemplatePath) { $BridgeTemplatePath } else { "$labRoot\ticket-engine\bridge\ticket-templates.json" }
        BridgeQueueDepth = if ($BridgeQueueDepth) { [int]$BridgeQueueDepth } else { 3 }
        BridgeLogDirectory = "$labRoot\ticket-engine\bridge\logs"
    }
}

function Ensure-ParentDirectory {
    param([Parameter(Mandatory = $true)][string]$Path)

    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -Path $parent -ItemType Directory -Force | Out-Null
    }
}

function Initialize-BridgeStateFile {
    param([Parameter(Mandatory = $true)][string]$StatePath)

    Ensure-ParentDirectory -Path $StatePath
    if (-not (Test-Path $StatePath)) {
        @{
            version = "1.0"
            updated = ""
            tickets = @()
        } | ConvertTo-Json -Depth 10 | Set-Content -Path $StatePath
    }
}

function Read-BridgeState {
    param([Parameter(Mandatory = $true)][string]$StatePath)

    Initialize-BridgeStateFile -StatePath $StatePath

    $raw = Get-Content -Path $StatePath -Raw
    if ([string]::IsNullOrWhiteSpace($raw)) {
        return [pscustomobject]@{
            version = "1.0"
            updated = ""
            tickets = @()
        }
    }

    $state = $raw | ConvertFrom-Json
    if (-not $state.PSObject.Properties["tickets"]) {
        $state | Add-Member -MemberType NoteProperty -Name tickets -Value @()
    }

    if ($null -eq $state.tickets) {
        $state.tickets = @()
    }

    return $state
}

function Write-BridgeState {
    param(
        [Parameter(Mandatory = $true)]$State,
        [Parameter(Mandatory = $true)][string]$StatePath
    )

    $State.updated = (Get-Date).ToString("s")
    $State | ConvertTo-Json -Depth 20 | Set-Content -Path $StatePath
}

function Read-BridgeTemplates {
    param([Parameter(Mandatory = $true)][string]$TemplatePath)

    if (-not (Test-Path $TemplatePath)) {
        throw "Template file not found: $TemplatePath"
    }

    $raw = Get-Content -Path $TemplatePath -Raw
    $obj = $raw | ConvertFrom-Json
    if (-not $obj.templates) {
        throw "Template file has no templates array: $TemplatePath"
    }

    return @($obj.templates)
}

function Get-BridgeHostAliases {
    param([Parameter(Mandatory = $true)][string]$HostName)

    $upper = $HostName.ToUpperInvariant()
    $aliases = @($upper)

    if ($upper -like "*.*") {
        $aliases += $upper.Split('.')[0]
    }

    $aliasMap = @{
        "DC" = @("DC01")
        "DC01" = @("DC")
        "MEMBERSRV" = @("MEMBERSRV01")
        "MEMBERSRV01" = @("MEMBERSRV")
    }

    foreach ($a in @($aliases)) {
        if ($aliasMap.ContainsKey($a)) {
            $aliases += $aliasMap[$a]
        }
    }

    return @($aliases | Sort-Object -Unique)
}

function Test-BridgeHostLocal {
    param([Parameter(Mandatory = $true)][string]$TargetHost)

    $localAliases = Get-BridgeHostAliases -HostName $env:COMPUTERNAME
    $targetAliases = Get-BridgeHostAliases -HostName $TargetHost
    return [bool](@($targetAliases | Where-Object { $localAliases -contains $_ }).Count -gt 0)
}

function ConvertTo-BridgeHashtable {
    param($InputObject)

    $ht = @{}
    if ($null -eq $InputObject) {
        return $ht
    }

    foreach ($p in $InputObject.PSObject.Properties) {
        $ht[$p.Name] = $p.Value
    }

    return $ht
}

function Convert-BridgeOutputToObject {
    param([string]$RawText)

    if ([string]::IsNullOrWhiteSpace($RawText)) {
        return $null
    }

    $start = $RawText.IndexOf('{')
    $end = $RawText.LastIndexOf('}')

    if ($start -lt 0 -or $end -lt $start) {
        return $null
    }

    $json = $RawText.Substring($start, $end - $start + 1)

    try {
        return ($json | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Invoke-BridgeScript {
    param(
        [Parameter(Mandatory = $true)][string]$TargetHost,
        [Parameter(Mandatory = $true)][string]$ScriptPath,
        [hashtable]$Arguments = @{},
        [switch]$NoRemoting,
        [PSCredential]$Credential
    )

    $raw = ""
    $parsed = $null
    $success = $false
    $errorMessage = ""

    try {
        if (Test-BridgeHostLocal -TargetHost $TargetHost) {
            if (-not (Test-Path $ScriptPath)) {
                throw "Script path not found locally: $ScriptPath"
            }

            if ($Arguments.Count -gt 0) {
                $raw = (& $ScriptPath @Arguments 2>&1 | Out-String)
            } else {
                $raw = (& $ScriptPath 2>&1 | Out-String)
            }
        } else {
            if ($NoRemoting) {
                throw "Target host '$TargetHost' is remote and -NoRemoting was set."
            }

            $argObject = [pscustomobject]$Arguments
            $domainSuffix = $env:USERDNSDOMAIN
            $candidateHosts = @($TargetHost)
            $candidateHosts += Get-BridgeHostAliases -HostName $TargetHost

            if (-not [string]::IsNullOrWhiteSpace($domainSuffix)) {
                foreach ($h in @($candidateHosts)) {
                    if ($h -notlike "*.*") {
                        $candidateHosts += "$h.$domainSuffix"
                    }
                }
            }

            $candidateHosts = @($candidateHosts | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
            $remoteErrors = @()

            foreach ($candidateHost in $candidateHosts) {
                try {
                    $invokeParams = @{
                        ComputerName = $candidateHost
                        ScriptBlock = {
                            param($RemoteScriptPath, $RemoteArgObject)

                            $remoteArgs = @{}
                            if ($RemoteArgObject) {
                                foreach ($p in $RemoteArgObject.PSObject.Properties) {
                                    $remoteArgs[$p.Name] = $p.Value
                                }
                            }

                            if (-not (Test-Path $RemoteScriptPath)) {
                                throw "Script path not found on remote host: $RemoteScriptPath"
                            }

                            if ($remoteArgs.Count -gt 0) {
                                & $RemoteScriptPath @remoteArgs 2>&1 | Out-String
                            } else {
                                & $RemoteScriptPath 2>&1 | Out-String
                            }
                        }
                        ArgumentList = @($ScriptPath, $argObject)
                        ErrorAction = "Stop"
                    }

                    if ($Credential) {
                        $invokeParams.Credential = $Credential
                    }

                    $raw = Invoke-Command @invokeParams | Out-String
                    if (-not [string]::IsNullOrWhiteSpace($raw)) {
                        break
                    }
                } catch {
                    $remoteErrors += "$candidateHost => $($_.Exception.Message)"
                }
            }

            if ([string]::IsNullOrWhiteSpace($raw)) {
                throw "Unable to run remote script on '$TargetHost'. Attempts: $($remoteErrors -join ' || ')"
            }
        }

        $parsed = Convert-BridgeOutputToObject -RawText $raw
        $success = $true
    } catch {
        $errorMessage = $_.Exception.Message
        $success = $false
    }

    return [pscustomobject]@{
        Success = $success
        RawOutput = $raw
        Parsed = $parsed
        Error = $errorMessage
    }
}

function Write-BridgeEvent {
    param(
        [Parameter(Mandatory = $true)]$Config,
        [Parameter(Mandatory = $true)][string]$EventType,
        [Parameter(Mandatory = $true)]$Data
    )

    $logDir = $Config.BridgeLogDirectory
    if (-not (Test-Path $logDir)) {
        New-Item -Path $logDir -ItemType Directory -Force | Out-Null
    }

    $logPath = Join-Path $logDir ("bridge-events-" + (Get-Date -Format "yyyyMMdd") + ".jsonl")

    $entry = [ordered]@{
        at = (Get-Date).ToString("s")
        host = $env:COMPUTERNAME
        type = $EventType
        data = $Data
    }

    ($entry | ConvertTo-Json -Depth 20 -Compress) | Add-Content -Path $logPath
}

function Get-NewBridgeId {
    return ("BRG-" + (Get-Date -Format "yyyyMMddHHmmss") + "-" + (Get-Random -Minimum 100 -Maximum 999))
}

function Get-OsTicketReference {
    param($ResponseObject)

    if ($null -eq $ResponseObject) {
        return ""
    }

    if ($ResponseObject -is [string]) {
        $text = ([string]$ResponseObject).Trim()
        if ($text -match '^(\d+)$') {
            return $matches[1]
        }

        if ($text -match '(\d+)(?!.*\d)') {
            return $matches[1]
        }

        return $text
    }

    foreach ($name in @("ticket_id", "id", "number", "ticketNumber", "ticket_number", "ticketId", "ext_id")) {
        $prop = $ResponseObject.PSObject.Properties[$name]
        if ($prop -and $null -ne $prop.Value -and [string]$prop.Value -ne "") {
            return ([string]$prop.Value).Trim()
        }
    }

    return ""
}
