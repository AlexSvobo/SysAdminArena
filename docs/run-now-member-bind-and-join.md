# Run Now: MEMBERSRV01 Bind + Domain Join

Run this entire block in elevated PowerShell on MEMBERSRV01.

```powershell
pnputil /scan-devices
Get-NetAdapter -IncludeHidden | Select-Object Name,Status,InterfaceDescription

$if = (Get-NetAdapter -IncludeHidden |
    Where-Object { $_.Status -eq "Up" -and $_.InterfaceDescription -like "*Intel(R) PRO/1000*" } |
    Select-Object -First 1 -ExpandProperty Name)

if (-not $if) {
    Write-Host "No usable Intel adapter found on MEMBERSRV01." -ForegroundColor Red
    Write-Host "Run diagnostics below and share output." -ForegroundColor Yellow
} else {
    netsh interface ipv4 set address name="$if" static 192.168.100.20 255.255.255.0 192.168.100.1 25
    netsh interface ipv4 set dnsservers name="$if" static 192.168.100.10 primary

    Write-Host "=== Connectivity checks ===" -ForegroundColor Cyan
    ping 192.168.100.10
    Resolve-DnsName dc01.corp.lab -Server 192.168.100.10

    Write-Host "=== Domain join ===" -ForegroundColor Cyan
    Add-Computer -DomainName corp.lab -Credential CORP\Administrator -OUPath "OU=Servers,DC=corp,DC=lab" -Restart
}
```

If no adapter was found, run this and share output:

```powershell
Get-NetAdapter -IncludeHidden | Select-Object Name,Status,InterfaceDescription
Get-PnpDevice -Class Net | Format-List *
ipconfig /all
```
