$ErrorActionPreference = "Stop"
$VBoxManage = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$vm = "DC01"
$hostOnly = "VirtualBox Host-Only Ethernet Adapter #2"

Write-Host "Powering off $vm if running..." -ForegroundColor Cyan
try { & $VBoxManage controlvm $vm poweroff | Out-Null } catch {}
Start-Sleep -Seconds 2

Write-Host "Rebuilding NICs for $vm..." -ForegroundColor Cyan
# Force adapter rebuild by clearing NIC1 then re-adding NIC1+NIC2 host-only.
& $VBoxManage modifyvm $vm --nic1 none | Out-Null
& $VBoxManage modifyvm $vm --nic2 none | Out-Null
& $VBoxManage modifyvm $vm --nic3 none | Out-Null
& $VBoxManage modifyvm $vm --nic4 none | Out-Null

& $VBoxManage modifyvm $vm --nic1 hostonly | Out-Null
& $VBoxManage modifyvm $vm --host-only-adapter1 "$hostOnly" | Out-Null
& $VBoxManage modifyvm $vm --nictype1 82540EM | Out-Null
& $VBoxManage modifyvm $vm --macaddress1 auto | Out-Null
& $VBoxManage modifyvm $vm --cable-connected1 on | Out-Null

# Add a second host-only NIC as fallback so Windows sees at least one fresh adapter.
& $VBoxManage modifyvm $vm --nic2 hostonly | Out-Null
& $VBoxManage modifyvm $vm --host-only-adapter2 "$hostOnly" | Out-Null
& $VBoxManage modifyvm $vm --nictype2 82540EM | Out-Null
& $VBoxManage modifyvm $vm --macaddress2 auto | Out-Null
& $VBoxManage modifyvm $vm --cable-connected2 on | Out-Null

Write-Host "Starting $vm..." -ForegroundColor Cyan
& $VBoxManage startvm $vm --type gui | Out-Null

Write-Host "Done. In DC01 run:" -ForegroundColor Green
Write-Host "powershell -ep bypass -file C:\SysAdminArena\vms\dc01\fix-dc-network-services.ps1"
Write-Host "If still no adapter, run: pnputil /scan-devices ; Restart-Computer"
