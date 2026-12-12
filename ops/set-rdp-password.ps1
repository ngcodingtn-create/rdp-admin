<#
  Copies the Windows login from .env.local (RDP_USERNAME / RDP_PASSWORD) into the website's Vercel
  production environment as secrets, then redeploys, so the dashboard shows the current password.
  Run it after `gcloud compute reset-windows-password` changes the password:

      .\ops\set-rdp-password.ps1

  Needs: this folder linked to the Vercel project (npx vercel link) and the CLI signed in.
#>
param([string]$VercelTeam = "infolabtn", [switch]$NoDeploy)

$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot
$envPath = Join-Path $repo ".env.local"
if (-not (Test-Path $envPath)) { throw ".env.local not found in $repo" }
$text = [IO.File]::ReadAllText($envPath)

Push-Location $repo
try {
  foreach ($k in "RDP_USERNAME", "RDP_PASSWORD") {
    $m = [regex]::Match($text, "(?m)^$k=(.*?)\r?$")
    if (-not $m.Success -or -not $m.Groups[1].Value) { throw "$k is missing from .env.local" }
    # Feed the value through node so it reaches Vercel without the newline PowerShell pipes add.
    $env:RDP_VAL = $m.Groups[1].Value
    # (Single quotes inside: Windows PowerShell mangles double quotes passed to native programs.)
    node -e "const r=require('child_process').spawnSync('npx',['-y','vercel@latest','env','add',process.argv[1],'production','--force','--sensitive','--scope',process.argv[2]],{input:process.env.RDP_VAL,shell:true,encoding:'utf8'});if(r.status)console.error(r.stderr);process.exit(r.status)" $k $VercelTeam
    if ($LASTEXITCODE -ne 0) { throw "Could not set $k in Vercel" }
    Write-Host "  $k set"
  }
} finally {
  Remove-Item Env:RDP_VAL -ErrorAction SilentlyContinue
  Pop-Location
}

if (-not $NoDeploy) {
  Write-Host "Redeploying (environment changes only apply to new builds)..."
  Push-Location $repo
  try { npx -y vercel@latest deploy --prod --yes --scope $VercelTeam 2>&1 | Select-Object -Last 2 } finally { Pop-Location }
}
