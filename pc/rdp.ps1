<#
  Control the cloud desktop from this PC (until the website is deployed, and as a backup after).

      .\pc\rdp.ps1 open      # start or resume, wait until it's up, then open Remote Desktop
      .\pc\rdp.ps1 close     # suspend: keeps every app open, stops the hourly charge
      .\pc\rdp.ps1 status
      .\pc\rdp.ps1 shutdown  # full shutdown (closes apps). Use only for maintenance.
#>
param([ValidateSet("open", "close", "status", "shutdown")][string]$Command = "status")

$Project = "project-96235d38-8b8d-4128-838"
$Zone = "europe-west1-b"
$Vm = "rdp-desktop"
$User = if ($env:RDP_USER) { $env:RDP_USER } else { "ngcoding" }   # Windows user on the VM, pre-filled in the .rdp file

$gcloud = (Get-Command gcloud -ErrorAction SilentlyContinue).Source
if (-not $gcloud) { $gcloud = "$env:LOCALAPPDATA\Google\Cloud SDK\google-cloud-sdk\bin\gcloud.cmd" }
$common = @("--project=$Project", "--zone=$Zone", "--quiet")

function Get-Vm { & $gcloud compute instances describe $Vm @common --format=json 2>$null | ConvertFrom-Json }
# The port Windows listens on, as reported by the VM at boot (vm/startup.ps1); 3389 if not reported.
function Get-RdpPort {
  $p = & $gcloud compute instances get-guest-attributes $Vm @common --query-path=rdp/port --format="value(value)" 2>$null
  if ($p -match '^\d+$') { [int]$p } else { 3389 }
}
function Wait-Status($want) {
  do { Start-Sleep 5; $s = (Get-Vm).status; Write-Host "  $s" } while ($s -notin $want)
}

$inst = Get-Vm
if (-not $inst) { throw "Could not read the VM. Run: gcloud auth login" }
$status = $inst.status

switch ($Command) {
  "status" {
    $ip = $inst.networkInterfaces[0].accessConfigs[0].natIP
    Write-Host "$Vm is $status$(if ($ip) { " at ${ip}:$(Get-RdpPort)" })"
  }
  "open" {
    if ($status -eq "SUSPENDED") { Write-Host "Resuming..."; & $gcloud compute instances resume $Vm @common | Out-Null }
    elseif ($status -in "TERMINATED", "STOPPED") { Write-Host "Starting..."; & $gcloud compute instances start $Vm @common | Out-Null }
    elseif ($status -ne "RUNNING") { Write-Host "Currently $status, waiting..."; Wait-Status @("RUNNING", "SUSPENDED", "TERMINATED") }
    Wait-Status @("RUNNING")
    $ip = (Get-Vm).networkInterfaces[0].accessConfigs[0].natIP

    # Wait until RDP answers (a few seconds after resume, ~1 min after a cold start).
    # The port is reported by the boot script, so after a cold start ask again until it shows up.
    Write-Host "Waiting for Remote Desktop on $ip..."
    do { $port = Get-RdpPort } until (Test-NetConnection $ip -Port $port -InformationLevel Quiet -WarningAction SilentlyContinue)

    $rdp = Join-Path $env:TEMP "$Vm.rdp"
    @(
      "full address:s:${ip}:$port"
      if ($User) { "username:s:$User" }
      "screen mode id:i:2", "dynamic resolution:i:1", "smart sizing:i:1"
      "connection type:i:6", "networkautodetect:i:0", "bandwidthautodetect:i:1"
      "audiomode:i:0", "redirectclipboard:i:1", "autoreconnection enabled:i:1"
      "allow font smoothing:i:1", "allow desktop composition:i:1"
      "enablecredsspsupport:i:1", "prompt for credentials:i:0"
    ) | Set-Content -Path $rdp -Encoding ASCII
    Start-Process mstsc.exe $rdp
    Write-Host "Opened Remote Desktop to ${ip}:$port"
  }
  "close" {
    if ($status -ne "RUNNING") { Write-Host "$Vm is $status; nothing to suspend."; break }
    Write-Host "Suspending (saving memory to disk, takes a minute or two)..."
    & $gcloud compute instances suspend $Vm @common | Out-Null
    Wait-Status @("SUSPENDED")
    Write-Host "Suspended. Only the disk and saved memory are billed now (~`$1.00/day with the 250 GB disk)."
  }
  "shutdown" {
    if ($status -ne "RUNNING") { Write-Host "$Vm is $status."; break }
    & $gcloud compute instances stop $Vm @common | Out-Null
    Wait-Status @("TERMINATED", "STOPPED")
    Write-Host "Shut down."
  }
}
