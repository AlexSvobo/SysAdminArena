[CmdletBinding()]
param(
    [string[]]$ComputerName = @("DC01", "MEMBERSRV01"),
    [PSCredential]$Credential,
    [string]$AllowPrincipal = "CORP\IT-Admins"
)

$ErrorActionPreference = "Stop"

$aliasMap = @{
    "DC" = "DC01"
    "DC01" = "DC01"
    "MEMBERSRV" = "MEMBERSRV01"
    "MEMBERSRV01" = "MEMBERSRV01"
}

$normalizedTargets = @()
foreach ($entry in @($ComputerName)) {
    foreach ($part in (([string]$entry) -split ',')) {
        $candidate = $part.Trim()
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            continue
        }

        $upper = $candidate.ToUpperInvariant()
        if ($aliasMap.ContainsKey($upper)) {
            $candidate = $aliasMap[$upper]
        }

        $normalizedTargets += $candidate
    }
}

$ComputerName = @($normalizedTargets | Select-Object -Unique)
if ($ComputerName.Count -eq 0) {
    throw "No valid ComputerName targets were provided."
}

function Get-InvokeCandidates {
    param([Parameter(Mandatory)][string]$Name)

    $candidates = @($Name)
    switch ($Name.ToUpperInvariant()) {
        "DC01" { $candidates += "DC" }
        "DC" { $candidates += "DC01" }
        "MEMBERSRV01" { $candidates += "MEMBERSRV" }
        "MEMBERSRV" { $candidates += "MEMBERSRV01" }
    }

    foreach ($candidate in @($candidates)) {
        if ($candidate -notmatch "\\.") {
            $candidates += "$candidate.corp.lab"
        }
    }

    @($candidates | Select-Object -Unique)
}

$scriptBlock = {
    param([string]$PrincipalToAllow)

    $rdpRegPath = "HKLM:\System\CurrentControlSet\Control\Terminal Server"
    $rdpTcpPath = "HKLM:\System\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp"

    Set-ItemProperty -Path $rdpRegPath -Name "fDenyTSConnections" -Value 0 -ErrorAction Stop
    Set-ItemProperty -Path $rdpTcpPath -Name "UserAuthentication" -Value 1 -ErrorAction SilentlyContinue

    Enable-NetFirewallRule -DisplayGroup "Remote Desktop" -ErrorAction SilentlyContinue | Out-Null

    Set-Service -Name "TermService" -StartupType Automatic -ErrorAction SilentlyContinue
    Start-Service -Name "TermService" -ErrorAction SilentlyContinue

    $groupUpdate = ""
    if (-not [string]::IsNullOrWhiteSpace($PrincipalToAllow)) {
        $addedToGroup = $false
        $groupErrors = @()

        if (Get-Command -Name Add-LocalGroupMember -ErrorAction SilentlyContinue) {
            try {
                Add-LocalGroupMember -Group "Remote Desktop Users" -Member $PrincipalToAllow -ErrorAction Stop
                $groupUpdate = "Added '$PrincipalToAllow' to Remote Desktop Users."
                $addedToGroup = $true
            } catch {
                $groupErrors += $_.Exception.Message
            }
        }

        if (-not $addedToGroup) {
            $cmdOut = & net localgroup "Remote Desktop Users" $PrincipalToAllow /add 2>&1
            if ($LASTEXITCODE -eq 0) {
                $groupUpdate = "Added '$PrincipalToAllow' to Remote Desktop Users."
                $addedToGroup = $true
            } else {
                $groupErrors += ($cmdOut | Out-String).Trim()
            }
        }

        if (-not $addedToGroup) {
            $errorText = ($groupErrors -join " | ")
            if ($errorText -match "already a member|1378") {
                $groupUpdate = "'$PrincipalToAllow' is already in Remote Desktop Users."
            } else {
                $groupUpdate = $errorText
            }
        }
    }

    $rdpEnabled = ((Get-ItemProperty -Path $rdpRegPath -Name "fDenyTSConnections").fDenyTSConnections -eq 0)
    $firewallEnabledCount = @(
        Get-NetFirewallRule -DisplayGroup "Remote Desktop" -ErrorAction SilentlyContinue |
            Where-Object { $_.Enabled -eq "True" }
    ).Count

    $termService = Get-Service -Name "TermService" -ErrorAction SilentlyContinue

    [pscustomobject]@{
        computer = $env:COMPUTERNAME
        rdpEnabled = [bool]$rdpEnabled
        termServiceStatus = if ($termService) { $termService.Status.ToString() } else { "Unknown" }
        firewallRulesEnabled = $firewallEnabledCount
        allowedPrincipal = $PrincipalToAllow
        groupUpdate = $groupUpdate
    }
}

$results = @()

foreach ($target in $ComputerName) {
    $attemptedTargets = @()
    $lastError = ""
    $success = $null

    foreach ($candidate in (Get-InvokeCandidates -Name $target)) {
        $attemptedTargets += $candidate

        try {
            $invokeParams = @{
                ComputerName = $candidate
                ScriptBlock = $scriptBlock
                ArgumentList = @($AllowPrincipal)
                ErrorAction = "Stop"
            }

            if ($Credential) {
                $invokeParams.Credential = $Credential
            }

            $res = Invoke-Command @invokeParams | Select-Object -First 1
            $success = [pscustomobject]@{
                requestedTarget = $target
                resolvedTarget = $candidate
                computer = $res.computer
                rdpEnabled = $res.rdpEnabled
                termServiceStatus = $res.termServiceStatus
                firewallRulesEnabled = $res.firewallRulesEnabled
                allowedPrincipal = $res.allowedPrincipal
                groupUpdate = $res.groupUpdate
            }
            break
        } catch {
            $lastError = $_.Exception.Message
        }
    }

    if ($success) {
        $results += $success
    } else {
        $results += [pscustomobject]@{
            requestedTarget = $target
            attemptedTargets = $attemptedTargets
            computer = $target
            rdpEnabled = $false
            termServiceStatus = "Unknown"
            firewallRulesEnabled = 0
            allowedPrincipal = $AllowPrincipal
            groupUpdate = ""
            error = $lastError
        }
    }
}

[pscustomobject]@{
    targets = $ComputerName
    count = $results.Count
    results = $results
} | ConvertTo-Json -Depth 8
