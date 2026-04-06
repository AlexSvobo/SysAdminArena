param(
    [string]$ServiceName = "Spooler"
)

$ErrorActionPreference = "Stop"

$service = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
if (-not $service) {
    throw "Service '$ServiceName' not found on this machine."
}

if ($service.Status -eq "Running") {
    Stop-Service -Name $ServiceName -Force
}

$post = Get-Service -Name $ServiceName
$generated = $post.Status -eq "Stopped"

[ordered]@{
    ticket_id = "SVC-01"
    title = "Critical service stopped on member server"
    service = $ServiceName
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) { "$ServiceName is stopped." } else { "$ServiceName could not be stopped." }
} | ConvertTo-Json -Depth 5
