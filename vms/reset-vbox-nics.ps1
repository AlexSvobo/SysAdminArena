$ErrorActionPreference = "Stop"
$VBoxManage = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$vms = @("DC01", "MEMBERSRV01")
$hostOnlyName = "VirtualBox Host-Only Ethernet Adapter #2"

Write-Host "Stopping VMs..." -ForegroundColor Cyan
foreach ($vm in $vms) {
    try { & $VBoxManage controlvm $vm poweroff | Out-Null } catch {}
}
Start-Sleep -Seconds 2

Write-Host "Resetting NIC mappings and MAC addresses..." -ForegroundColor Cyan
foreach ($vm in $vms) {
    & $VBoxManage modifyvm $vm --nic1 hostonly | Out-Null
    & $VBoxManage modifyvm $vm --host-only-adapter1 "$hostOnlyName" | Out-Null
    & $VBoxManage modifyvm $vm --nictype1 82540EM | Out-Null
    & $VBoxManage modifyvm $vm --macaddress1 auto | Out-Null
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

Write-Host "Done." -ForegroundColor Green
Write-Host "Inside DC01 run: powershell -ep bypass -file C:\SysAdminArena\vms\dc01\fix-dc-network-services.ps1"
Write-Host "Inside MEMBERSRV01 run: powershell -ep bypass -file C:\SysAdminArena\vms\membersrv01\fix-network-and-join-domain.ps1"
Write-Host "Then join MEMBERSRV01: powershell -ep bypass -file C:\SysAdminArena\vms\membersrv01\fix-network-and-join-domain.ps1 -JoinDomain"
