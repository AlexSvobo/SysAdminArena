param(
    [string]$ServiceName = "DNS"
)

$ErrorActionPreference = "Stop"

$service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if (-not $service) {
    throw "Service '$ServiceName' was not found on this machine."
}

Set-Service -Name $ServiceName -StartupType Automatic
if ($service.Status -ne "Running") {
    Start-Service -Name $ServiceName
}

# Quick resolver sanity check once service is running.
$resolveOk = $false
try {
    $resolved = Resolve-DnsName -Name "dc01.corp.lab" -Server 127.0.0.1 -Type A -ErrorAction Stop
    $ips = @($resolved | Where-Object { $_.Type -eq "A" } | Select-Object -ExpandProperty IPAddress)
    $resolveOk = $ips -contains "192.168.100.10"
} catch {
    $resolveOk = $false
}

$post = Get-Service -Name $ServiceName
$cim = Get-CimInstance -ClassName Win32_Service -Filter "Name='$ServiceName'"

[ordered]@{
    baseline = "Service"
    ticket = "SVC-02"
    service = $ServiceName
    status = $post.Status.ToString()
    startup = $cim.StartMode
    resolver_ok = $resolveOk
    ready = ($post.Status -eq "Running" -and $cim.StartMode -eq "Auto" -and $resolveOk)
} | ConvertTo-Json -Depth 6
