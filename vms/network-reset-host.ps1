param(
    [string]$HostOnlyAdapterName = "VirtualBox Host-Only Ethernet Adapter #2"
)

$ErrorActionPreference = "Stop"
$VBoxManage = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$vms = @("DC01", "MEMBERSRV01")

Write-Host "Stopping VMs if running..." -ForegroundColor Cyan
foreach ($vm in $vms) {
    $state = & $VBoxManage showvminfo $vm --machinereadable | Select-String '^VMState=' | ForEach-Object { $_.ToString() }
    if ($state -match 'running') {
        & $VBoxManage controlvm $vm poweroff | Out-Null
        Start-Sleep -Seconds 2
    }
}

Write-Host "Applying clean NIC mapping (NIC1 host-only, NIC2 none)..." -ForegroundColor Cyan
foreach ($vm in $vms) {
    & $VBoxManage modifyvm $vm --nic1 hostonly | Out-Null
    & $VBoxManage modifyvm $vm --host-only-adapter1 "$HostOnlyAdapterName" | Out-Null
    & $VBoxManage modifyvm $vm --cable-connected1 on | Out-Null

    & $VBoxManage modifyvm $vm --nic2 none | Out-Null
    & $VBoxManage modifyvm $vm --nic3 none | Out-Null
    & $VBoxManage modifyvm $vm --nic4 none | Out-Null

    Write-Host "Configured $vm" -ForegroundColor Green
}

Write-Host "Starting VMs..." -ForegroundColor Cyan
foreach ($vm in $vms) {
    & $VBoxManage startvm $vm --type gui | Out-Null
}

Write-Host "Done. After both VMs boot, run these inside each VM:" -ForegroundColor Green
Write-Host "DC01: powershell -ep bypass -file C:\SysAdminArena\vms\dc01\fix-dc-network-services.ps1"
Write-Host "MEMBERSRV01: powershell -ep bypass -file C:\SysAdminArena\vms\membersrv01\fix-network-and-join-domain.ps1"
Write-Host "Then join: powershell -ep bypass -file C:\SysAdminArena\vms\membersrv01\fix-network-and-join-domain.ps1 -JoinDomain"
