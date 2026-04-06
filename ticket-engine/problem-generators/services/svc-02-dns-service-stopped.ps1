param(
    [string]$ServiceName = "DNS"
)

$ErrorActionPreference = "Stop"

$service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if (-not $service) {
    throw "Service '$ServiceName' was not found."
}

if ($service.Status -eq "Running") {
    Stop-Service -Name $ServiceName -Force
}

$post = Get-Service -Name $ServiceName
$generated = ($post.Status -eq "Stopped")

[ordered]@{
    ticket_id = "SVC-02"
    title = "DNS service stopped on domain controller"
    service = $ServiceName
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) { "$ServiceName service is stopped." } else { "$ServiceName service could not be stopped." }
} | ConvertTo-Json -Depth 6
