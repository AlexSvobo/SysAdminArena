param(
    [int]$IntervalSeconds = 60,
    [switch]$Once,
    [switch]$NoRemoting,
    [switch]$NoOsTicketAutomationSync,
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$LogPath = "C:\SysAdminArena\ticket-engine\bridge\logs\bridge-worker.log"
)

$ErrorActionPreference = "Continue"

if ($IntervalSeconds -lt 5) {
    throw "IntervalSeconds must be 5 or greater."
}

$pollScript = Join-Path $PSScriptRoot "Invoke-BridgeVerifierPoll.ps1"
if (-not (Test-Path $pollScript)) {
    throw "Poll script not found: $pollScript"
}

$syncScript = Join-Path $PSScriptRoot "Invoke-BridgeOsTicketSync.ps1"

$logDir = Split-Path -Parent $LogPath
if ($logDir -and -not (Test-Path $logDir)) {
    New-Item -Path $logDir -ItemType Directory -Force | Out-Null
}

$lockPath = Join-Path $logDir "bridge-worker.lock"

function Test-WorkerProcessAlive {
    param([int]$ProcessId)

    if ($ProcessId -le 0) {
        return $false
    }

    try {
        Get-Process -Id $ProcessId -ErrorAction Stop | Out-Null
        return $true
    } catch {
        return $false
    }
}

function Remove-WorkerLock {
    param(
        [string]$Path,
        [int]$ExpectedPid
    )

    if (-not (Test-Path $Path)) {
        return
    }

    try {
        $raw = Get-Content -Path $Path -Raw -ErrorAction SilentlyContinue
        $obj = $null
        if (-not [string]::IsNullOrWhiteSpace($raw)) {
            $obj = $raw | ConvertFrom-Json -ErrorAction SilentlyContinue
        }

        if ($null -eq $obj -or [int]$obj.pid -eq $ExpectedPid) {
            Remove-Item -Path $Path -Force -ErrorAction SilentlyContinue
        }
    } catch {
        Remove-Item -Path $Path -Force -ErrorAction SilentlyContinue
    }
}

if (Test-Path $lockPath) {
    $existing = $null
    try {
        $existingRaw = Get-Content -Path $lockPath -Raw -ErrorAction SilentlyContinue
        if (-not [string]::IsNullOrWhiteSpace($existingRaw)) {
            $existing = $existingRaw | ConvertFrom-Json -ErrorAction SilentlyContinue
        }
    } catch {
        $existing = $null
    }

    if ($existing -and (Test-WorkerProcessAlive -ProcessId ([int]$existing.pid))) {
        throw "Bridge worker is already running on $($existing.host) (pid $($existing.pid), started $($existing.started)). Stop it before starting another instance."
    }

    Remove-WorkerLock -Path $lockPath -ExpectedPid $PID
}

$lockEntry = [ordered]@{
    pid = $PID
    host = $env:COMPUTERNAME
    started = (Get-Date).ToString("s")
}

($lockEntry | ConvertTo-Json -Depth 5) | Set-Content -Path $lockPath

function Get-WorkerJson {
    param([string]$Text)

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return $null
    }

    $start = $Text.IndexOf('{')
    $end = $Text.LastIndexOf('}')

    if ($start -lt 0 -or $end -lt $start) {
        return $null
    }

    $json = $Text.Substring($start, $end - $start + 1)
    try {
        return ($json | ConvertFrom-Json)
    } catch {
        return $null
    }
}

Write-Host "Bridge worker started. Interval: $IntervalSeconds seconds" -ForegroundColor Green
Write-Host "Press Ctrl+C to stop." -ForegroundColor Yellow

try {
    while ($true) {
        $ts = Get-Date -Format "s"

        try {
            $raw = (& $pollScript -ConfigPath $ConfigPath -NoRemoting:$NoRemoting 2>&1 | Out-String)
            $obj = Get-WorkerJson -Text $raw

            if ($null -ne $obj) {
                $errorCount = @($obj.errors).Count
                $refillSuccess = if ($obj.refillQueue.success -eq $true) { "True" } else { "False" }
                $line = "[$ts] checked=$($obj.checked) open=$($obj.openRemaining) pending=$($obj.pendingClose) refillTriggered=$($obj.refillQueue.triggered) refillSuccess=$refillSuccess created=$($obj.refillQueue.createdCount) errors=$errorCount"

                if ($errorCount -gt 0) {
                    $firstError = [string](@($obj.errors | Select-Object -First 1) -join "")
                    if (-not [string]::IsNullOrWhiteSpace($firstError)) {
                        $firstError = ($firstError -replace "\s+", " ").Trim()
                        if ($firstError.Length -gt 180) {
                            $firstError = $firstError.Substring(0, 180) + "..."
                        }
                        $line += " firstError=$firstError"
                    }
                }

                Write-Host $line
                Add-Content -Path $LogPath -Value $line
            } else {
                $line = "[$ts] poll ran but output was not parseable"
                Write-Host $line -ForegroundColor Yellow
                Add-Content -Path $LogPath -Value $line
                if (-not [string]::IsNullOrWhiteSpace($raw)) {
                    Add-Content -Path $LogPath -Value $raw.Trim()
                }
            }
        } catch {
            $line = "[$ts] poll error: $($_.Exception.Message)"
            Write-Host $line -ForegroundColor Red
            Add-Content -Path $LogPath -Value $line
        }

        if (-not $NoOsTicketAutomationSync -and (Test-Path $syncScript)) {
            try {
                $syncRaw = (& $syncScript -ConfigPath $ConfigPath -NoRemoting:$NoRemoting 2>&1 | Out-String)
                $syncObj = Get-WorkerJson -Text $syncRaw

                if ($null -ne $syncObj) {
                    $syncTriggered = [bool]$syncObj.triggered
                    $syncProcessed = [int]$syncObj.eventsProcessed
                    $syncErrors = @($syncObj.errors).Count

                    if ($syncTriggered -and ($syncProcessed -gt 0 -or $syncErrors -gt 0)) {
                        $syncLine = "[$ts] sync events=$syncProcessed closed=$([int]$syncObj.ticketsClosed) reopened=$([int]$syncObj.reopened) hints=$([int]$syncObj.hintsPosted) errors=$syncErrors"

                        if ($syncErrors -gt 0) {
                            $syncFirstError = [string](@($syncObj.errors | Select-Object -First 1) -join "")
                            if (-not [string]::IsNullOrWhiteSpace($syncFirstError)) {
                                $syncFirstError = ($syncFirstError -replace "\s+", " ").Trim()
                                if ($syncFirstError.Length -gt 180) {
                                    $syncFirstError = $syncFirstError.Substring(0, 180) + "..."
                                }
                                $syncLine += " firstError=$syncFirstError"
                            }
                        }

                        Write-Host $syncLine
                        Add-Content -Path $LogPath -Value $syncLine
                    }
                } else {
                    $line = "[$ts] sync ran but output was not parseable"
                    Write-Host $line -ForegroundColor Yellow
                    Add-Content -Path $LogPath -Value $line
                    if (-not [string]::IsNullOrWhiteSpace($syncRaw)) {
                        Add-Content -Path $LogPath -Value $syncRaw.Trim()
                    }
                }
            } catch {
                $line = "[$ts] sync error: $($_.Exception.Message)"
                Write-Host $line -ForegroundColor Red
                Add-Content -Path $LogPath -Value $line
            }
        }

        if ($Once) {
            break
        }

        Start-Sleep -Seconds $IntervalSeconds
    }
} finally {
    Remove-WorkerLock -Path $lockPath -ExpectedPid $PID
}
