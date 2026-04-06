[CmdletBinding()]
param(
    [string]$ConfigPath = "C:\SysAdminArena\config.ps1",
    [string]$HostOnlyAdapterName = "",
    [switch]$StartVMs
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $ConfigPath)) {
    throw "Config file not found: $ConfigPath"
}

. $ConfigPath

if (-not (Test-Path $VBoxManage)) {
    throw "VBoxManage not found at: $VBoxManage"
}

if (-not (Test-Path $ISO_Win11)) {
    throw "Windows 11 ISO not found: $ISO_Win11"
}

if (-not (Test-Path $ISO_Ubuntu)) {
    throw "Ubuntu ISO not found: $ISO_Ubuntu"
}

if (-not (Test-Path $VMStoragePath)) {
    New-Item -Path $VMStoragePath -ItemType Directory -Force | Out-Null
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
            $stateLine = & $VBoxManagePath showvminfo $VmName --machinereadable | Select-String '^VMState='
            if ($stateLine -notmatch 'running') {
                & $VBoxManagePath startvm $VmName --type gui | Out-Null
                $startedExisting = $true
            }
        }

        return [pscustomobject]@{
            name = $VmName
            created = $false
            started = $startedExisting
            status = "exists"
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
    }
}

if ([string]::IsNullOrWhiteSpace($HostOnlyAdapterName)) {
    $HostOnlyAdapterName = Get-DefaultHostOnlyAdapter -VBoxManagePath $VBoxManage
}

Write-Host "Using host-only adapter: $HostOnlyAdapterName" -ForegroundColor Green

$results = @()
$results += New-LabVm -VBoxManagePath $VBoxManage -VmStorage $VMStoragePath -VmName "CLIENT01" -OsType "Windows11_64" -Cpu 2 -MemoryMB 6144 -DiskMB 81920 -IsoPath $ISO_Win11 -HostOnlyName $HostOnlyAdapterName -StartVm:$StartVMs
$results += New-LabVm -VBoxManagePath $VBoxManage -VmStorage $VMStoragePath -VmName "SERVICES01" -OsType "Ubuntu_64" -Cpu 2 -MemoryMB 4096 -DiskMB 61440 -IsoPath $ISO_Ubuntu -HostOnlyName $HostOnlyAdapterName -StartVm:$StartVMs

$result = [pscustomobject]@{
    hostOnlyAdapter = $HostOnlyAdapterName
    vmStoragePath = $VMStoragePath
    vms = $results
    nextSteps = @(
        "Install Windows 11 in CLIENT01 from attached ISO.",
        "Install Ubuntu Server in SERVICES01 from attached ISO.",
        "Inside CLIENT01 run setup-client01-ops-seat.ps1 to join domain and prep RSAT/remoting.",
        "Inside SERVICES01 configure static IP 192.168.100.60/24 and install osTicket."
    )
}

$result | ConvertTo-Json -Depth 10
