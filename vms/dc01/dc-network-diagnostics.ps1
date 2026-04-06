Write-Host "=== NetAdapter (IncludeHidden) ===" -ForegroundColor Cyan
Get-NetAdapter -IncludeHidden | Select-Object Name,Status,InterfaceDescription,MacAddress | Format-Table -AutoSize

Write-Host "=== PnP Net Devices ===" -ForegroundColor Cyan
Get-PnpDevice -Class Net | Select-Object Status,Class,FriendlyName,InstanceId | Format-Table -AutoSize

Write-Host "=== IPv4 Interfaces ===" -ForegroundColor Cyan
netsh interface ipv4 show interfaces

Write-Host "=== IPv4 Addresses ===" -ForegroundColor Cyan
Get-NetIPAddress -AddressFamily IPv4 | Select-Object InterfaceAlias,IPAddress,AddressState | Format-Table -AutoSize
