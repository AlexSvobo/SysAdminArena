# Run Now: DC NIC Bind Check

Run these in DC01 elevated PowerShell after login.

```powershell
pnputil /scan-devices
Get-NetAdapter -IncludeHidden | Select Name,Status,InterfaceDescription

$if = (Get-NetAdapter -IncludeHidden |
    Where-Object { $_.Status -eq "Up" -and $_.InterfaceDescription -like "*Intel(R) PRO/1000*" } |
    Select-Object -First 1 -ExpandProperty Name)

if (-not $if) {
    Write-Host "Still no usable Intel adapter. Run diagnostics block below and send output." -ForegroundColor Red
} else {
    netsh interface ipv4 set address name="$if" static 192.168.100.10 255.255.255.0 192.168.100.1 25
    netsh interface ipv4 set dnsservers name="$if" static 127.0.0.1 primary
    Restart-Service DNS
    Restart-Service Netlogon
    Restart-Service DHCPServer
    ipconfig /all
}
```

If no adapter found, run this and share output:

```powershell
Get-NetAdapter -IncludeHidden | Select Name,Status,InterfaceDescription
Get-PnpDevice -Class Net | Format-List *
ipconfig /all
```
