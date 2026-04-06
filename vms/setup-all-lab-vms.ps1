[CmdletBinding()]
param(
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$HostOnlyAdapterName = "",
    [switch]$StartVMs,
    [switch]$EnableUnattendedInstall,
    [string]$UnattendedAssetsPath = "",
    [string]$UnattendedUser = "arenaadmin",
    [string]$UnattendedPassword = "",
    [string]$UnattendedLocale = "en_US",
    [string]$UnattendedCountry = "US",
    [string]$UnattendedTimeZone = "UTC",
    [switch]$AsJson
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ConfigPath)) {
    throw "Config file not found: $ConfigPath"
}

. $ConfigPath

$resolvedLabRoot = if ($LabRoot) { [string]$LabRoot } else { Split-Path -Parent $ConfigPath }

if ([string]::IsNullOrWhiteSpace($UnattendedAssetsPath)) {
    $UnattendedAssetsPath = Join-Path $resolvedLabRoot "unattended"
}

$assetScript = Join-Path $resolvedLabRoot "bootstrap\Generate-UnattendedAssets.ps1"

if (-not (Test-Path $VBoxManage)) {
    throw "VBoxManage not found at: $VBoxManage"
}

foreach ($isoPath in @($ISO_WinServer, $ISO_Win11, $ISO_Ubuntu)) {
    if (-not (Test-Path $isoPath)) {
        throw "Required ISO not found: $isoPath"
    }
}

if (-not (Test-Path $VMStoragePath)) {
    New-Item -Path $VMStoragePath -ItemType Directory -Force | Out-Null
}

if ([string]::IsNullOrWhiteSpace($UnattendedPassword)) {
    if ($LocalAdminPass) {
        $UnattendedPassword = [string]$LocalAdminPass
    } else {
        $UnattendedPassword = "Arena@dm1n!"
    }
}

function Get-DefaultHostOnlyAdapter {
    param([Parameter(Mandatory = $true)][string]$VBoxManagePath)

    $lines = & $VBoxManagePath list hostonlyifs
    $names = @()

    foreach ($line in $lines) {
        if ($line -match '^Name:\s+(.+)$') {
            $names += $matches[1].Trim()
        }
    }

    if ($names.Count -eq 0) {
        throw "No VirtualBox host-only adapters were found. Create one first in VirtualBox Network Manager."
    }

    $preferred = $names | Where-Object { $_ -like "*#2" } | Select-Object -First 1
    if ($preferred) {
        return $preferred
    }

    return ($names | Select-Object -First 1)
}

function Test-VmExists {
    param(
        [Parameter(Mandatory = $true)][string]$VBoxManagePath,
        [Parameter(Mandatory = $true)][string]$VmName
    )

    $pattern = '^\s*"' + [regex]::Escape($VmName) + '"'
    $match = & $VBoxManagePath list vms | Select-String -Pattern $pattern -SimpleMatch:$false
    return [bool]$match
}

function Get-VmState {
    param(
        [Parameter(Mandatory = $true)][string]$VBoxManagePath,
        [Parameter(Mandatory = $true)][string]$VmName
    )

    $stateLine = & $VBoxManagePath showvminfo $VmName --machinereadable | Select-String '^VMState='
    if (-not $stateLine) {
        return "unknown"
    }

    $raw = [string]$stateLine.Line
    if ($raw -match '^VMState="(.+)"$') {
        return $matches[1]
    }

    return "unknown"
}

function New-LabVm {
    param(
        [Parameter(Mandatory = $true)][string]$VBoxManagePath,
        [Parameter(Mandatory = $true)][string]$VmStorage,
        [Parameter(Mandatory = $true)][string]$VmName,
        [Parameter(Mandatory = $true)][string]$OsType,
        [Parameter(Mandatory = $true)][int]$Cpu,
        [Parameter(Mandatory = $true)][int]$MemoryMB,
        [Parameter(Mandatory = $true)][int]$DiskMB,
        [Parameter(Mandatory = $true)][string]$IsoPath,
        [Parameter(Mandatory = $true)][string]$HostOnlyName,
        [switch]$StartVm
    )

    if (Test-VmExists -VBoxManagePath $VBoxManagePath -VmName $VmName) {
        Write-Host "$VmName already exists. Skipping creation." -ForegroundColor Yellow

        $startedExisting = $false
        if ($StartVm) {
            $state = Get-VmState -VBoxManagePath $VBoxManagePath -VmName $VmName
            if ($state -ne "running") {
                & $VBoxManagePath startvm $VmName --type gui | Out-Null
                $startedExisting = $true
            }
        }

        return [pscustomobject]@{
            name = $VmName
            created = $false
            started = $startedExisting
            status = "exists"
            osType = $OsType
            iso = $IsoPath
        }
    }

    Write-Host "Creating $VmName..." -ForegroundColor Cyan

    & $VBoxManagePath createvm --name $VmName --ostype $OsType --basefolder $VmStorage --register | Out-Null
    & $VBoxManagePath modifyvm $VmName --cpus $Cpu --memory $MemoryMB --vram 64 --ioapic on --firmware efi --graphicscontroller vmsvga | Out-Null
    & $VBoxManagePath modifyvm $VmName --boot1 dvd --boot2 disk --boot3 none --boot4 none | Out-Null

    $vmFolder = Join-Path $VmStorage $VmName
    if (-not (Test-Path $vmFolder)) {
        New-Item -Path $vmFolder -ItemType Directory -Force | Out-Null
    }

    $diskPath = Join-Path $vmFolder ($VmName + ".vdi")
    & $VBoxManagePath createmedium disk --filename $diskPath --size $DiskMB --format VDI | Out-Null

    & $VBoxManagePath storagectl $VmName --name "SATA" --add sata --controller IntelAhci | Out-Null
    & $VBoxManagePath storageattach $VmName --storagectl "SATA" --port 0 --device 0 --type hdd --medium $diskPath | Out-Null
    & $VBoxManagePath storageattach $VmName --storagectl "SATA" --port 1 --device 0 --type dvddrive --medium $IsoPath | Out-Null

    & $VBoxManagePath modifyvm $VmName --nic1 hostonly --host-only-adapter1 $HostOnlyName --nictype1 82540EM --cable-connected1 on | Out-Null
    & $VBoxManagePath modifyvm $VmName --nic2 nat --nictype2 82540EM --cable-connected2 on | Out-Null
    & $VBoxManagePath modifyvm $VmName --nic3 none --nic4 none | Out-Null

    if ($StartVm) {
        & $VBoxManagePath startvm $VmName --type gui | Out-Null
    }

    return [pscustomobject]@{
        name = $VmName
        created = $true
        started = [bool]$StartVm
        status = "ok"
        osType = $OsType
        iso = $IsoPath
    }
}

function Invoke-UnattendedInstall {
    param(
        [Parameter(Mandatory = $true)][string]$VBoxManagePath,
        [Parameter(Mandatory = $true)][string]$VmName,
        [Parameter(Mandatory = $true)][string]$IsoPath,
        [Parameter(Mandatory = $true)][string]$User,
        [Parameter(Mandatory = $true)][string]$Password,
        [Parameter(Mandatory = $true)][string]$Locale,
        [Parameter(Mandatory = $true)][string]$Country,
        [Parameter(Mandatory = $true)][string]$TimeZone
    )

    $result = [ordered]@{
        attempted = $true
        success = $false
        error = ""
    }

    try {
        $state = Get-VmState -VBoxManagePath $VBoxManagePath -VmName $VmName
        if ($state -eq "running") {
            & $VBoxManagePath controlvm $VmName poweroff | Out-Null
            Start-Sleep -Seconds 2
        }

        $hostname = "$($VmName.ToLowerInvariant()).corp.lab"

        & $VBoxManagePath unattended install $VmName `
            --iso=$IsoPath `
            --user=$User `
            --password=$Password `
            --full-user-name="SysAdmin Arena" `
            --hostname=$hostname `
            --locale=$Locale `
            --country=$Country `
            --time-zone=$TimeZone `
            --install-additions `
            --start-vm=gui | Out-Null

        $result.success = $true
    } catch {
        $result.success = $false
        $result.error = $_.Exception.Message
    }

    return [pscustomobject]$result
}

if ([string]::IsNullOrWhiteSpace($HostOnlyAdapterName)) {
    $HostOnlyAdapterName = Get-DefaultHostOnlyAdapter -VBoxManagePath $VBoxManage
}

Write-Host "Using host-only adapter: $HostOnlyAdapterName" -ForegroundColor Green

$vmDefinitions = @(
    [pscustomobject]@{ name = "DC01"; osType = "Windows2022_64"; cpu = 2; memory = 8192; disk = 102400; iso = $ISO_WinServer },
    [pscustomobject]@{ name = "MEMBERSRV01"; osType = "Windows2022_64"; cpu = 2; memory = 6144; disk = 81920; iso = $ISO_WinServer },
    [pscustomobject]@{ name = "CLIENT01"; osType = "Windows11_64"; cpu = 2; memory = 6144; disk = 81920; iso = $ISO_Win11 },
    [pscustomobject]@{ name = "SERVICES01"; osType = "Ubuntu_64"; cpu = 2; memory = 4096; disk = 61440; iso = $ISO_Ubuntu }
)

$vmResults = @()
$assetResult = $null

if ($EnableUnattendedInstall) {
    if (Test-Path $assetScript) {
        $assetRaw = & $assetScript -ConfigPath $ConfigPath -OutputPath $UnattendedAssetsPath -AsJson
        if ($assetRaw -is [string]) {
            try {
                $assetResult = $assetRaw | ConvertFrom-Json
            } catch {
                $assetResult = [pscustomobject]@{
                    outputPath = $UnattendedAssetsPath
                    note = "Unattended assets script output could not be parsed as JSON."
                }
            }
        } else {
            $assetResult = $assetRaw
        }
    } else {
        $assetResult = [pscustomobject]@{
            outputPath = $UnattendedAssetsPath
            note = "Asset generator script not found: $assetScript"
        }
    }
}

foreach ($vm in $vmDefinitions) {
    $vmResult = New-LabVm `
        -VBoxManagePath $VBoxManage `
        -VmStorage $VMStoragePath `
        -VmName $vm.name `
        -OsType $vm.osType `
        -Cpu $vm.cpu `
        -MemoryMB $vm.memory `
        -DiskMB $vm.disk `
        -IsoPath $vm.iso `
        -HostOnlyName $HostOnlyAdapterName `
        -StartVm:$StartVMs

    $vmResults += $vmResult
}

$unattendedResults = @()
if ($EnableUnattendedInstall) {
    foreach ($vm in $vmDefinitions) {
        $installResult = Invoke-UnattendedInstall `
            -VBoxManagePath $VBoxManage `
            -VmName $vm.name `
            -IsoPath $vm.iso `
            -User $UnattendedUser `
            -Password $UnattendedPassword `
            -Locale $UnattendedLocale `
            -Country $UnattendedCountry `
            -TimeZone $UnattendedTimeZone

        $unattendedResults += [pscustomobject]@{
            name = $vm.name
            result = $installResult
        }
    }
}

$result = [pscustomobject]@{
    hostOnlyAdapter = $HostOnlyAdapterName
    vmStoragePath = $VMStoragePath
    vms = $vmResults
    unattendedAssets = $assetResult
    unattendedInstall = [pscustomobject]@{
        enabled = [bool]$EnableUnattendedInstall
        user = if ($EnableUnattendedInstall) { $UnattendedUser } else { "" }
        results = $unattendedResults
    }
    nextSteps = @(
        "If unattended install fails for a VM, complete OS install manually from attached ISO.",
        "Generated unattended assets are under $UnattendedAssetsPath when enabled.",
        "After OS install, configure DC01 and MEMBERSRV01 domain roles/bindings and join flow.",
        "Run bootstrap Finalize-TicketReady.ps1 on CLIENT01 to seed AD, reset baselines, and validate ticket readiness."
    )
}

if ($AsJson) {
    $result | ConvertTo-Json -Depth 12
} else {
    $result
}