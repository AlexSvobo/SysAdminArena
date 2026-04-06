param(
    [string]$ServiceName = "Spooler"
)

$ErrorActionPreference = "Stop"

$service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if (-not $service) {
    throw "Service '$ServiceName' not found on this machine."
}

Set-Service -Name $ServiceName -StartupType Automatic
if ($service.Status -ne "Running") {
    Start-Service -Name $ServiceName
}

$post = Get-Service -Name $ServiceName

[ordered]@{
    baseline = "Service"
    service = $ServiceName
    status = $post.Status.ToString()
    startup = (Get-CimInstance -ClassName Win32_Service -Filter "Name='$ServiceName'").StartMode
    ready = ($post.Status -eq "Running")
} | ConvertTo-Json -Depth 5
