param(
    [string]$ShareName = "HR"
)

$ErrorActionPreference = "Stop"

$share = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
if ($share) {
    Remove-SmbShare -Name $ShareName -Force
}

$post = Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue
$generated = -not [bool]$post

[ordered]@{
    ticket_id = "FS-03"
    title = "Shared folder is missing"
    share = $ShareName
    generated = $generated
    generated_at = (Get-Date).ToString("s")
    details = if ($generated) { "Share '$ShareName' is missing." } else { "Could not remove share '$ShareName'." }
} | ConvertTo-Json -Depth 6
