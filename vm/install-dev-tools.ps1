<#
  First-boot installer for a fresh Windows desktop: Node.js LTS, Git, GitHub CLI and Claude Code,
  all from their official download sources. Set as the VM's `sysprep-specialize-script-ps1` metadata,
  so Windows runs it once, as SYSTEM, while the VM is being set up (before anyone signs in).
  Log: C:\setup\install-dev-tools.log (also printed to the serial port as "dev-tools: ...").
#>
$ErrorActionPreference = "Continue"
New-Item -ItemType Directory -Force -Path C:\setup | Out-Null
$log = "C:\setup\install-dev-tools.log"
function Log($m) { $line = "$((Get-Date).ToString('s')) $m"; Add-Content $log $line; Write-Output "dev-tools: $m" }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$tmp = "C:\setup\downloads"; New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$gh = @{ "User-Agent" = "rdp-setup" }

function Install($name, $url, $file, $installArgs) {
  try {
    Log "downloading $name from $url"
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile "$tmp\$file"
    $p = Start-Process -FilePath $(if ($file -like "*.msi") { "msiexec.exe" } else { "$tmp\$file" }) `
      -ArgumentList $(if ($file -like "*.msi") { "/i `"$tmp\$file`" /qn /norestart" } else { $installArgs }) -Wait -PassThru
    Log "$name installed (exit $($p.ExitCode))"
  } catch { Log "$name FAILED: $($_.Exception.Message)" }
}

# Node.js: newest LTS release, 64-bit MSI from nodejs.org.
try {
  $all = Invoke-RestMethod https://nodejs.org/dist/index.json
  $lts = $all | Where-Object { $_.lts } | Select-Object -First 1
  Install "Node.js $($lts.version)" "https://nodejs.org/dist/$($lts.version)/node-$($lts.version)-x64.msi" "node.msi" $null
} catch { Log "Node.js FAILED: $($_.Exception.Message)" }

# Git for Windows: latest release from github.com/git-for-windows.
try {
  $rel = Invoke-RestMethod -Headers $gh https://api.github.com/repos/git-for-windows/git/releases/latest
  $asset = $rel.assets | Where-Object { $_.name -match '^Git-.*-64-bit\.exe$' } | Select-Object -First 1
  Install "Git $($rel.tag_name)" $asset.browser_download_url "git.exe" "/VERYSILENT /NORESTART /NOCANCEL /SP- /SUPPRESSMSGBOXES"
} catch { Log "Git FAILED: $($_.Exception.Message)" }

# GitHub CLI: latest release from github.com/cli/cli.
try {
  $rel = Invoke-RestMethod -Headers $gh https://api.github.com/repos/cli/cli/releases/latest
  $asset = $rel.assets | Where-Object { $_.name -match '_windows_amd64\.msi$' } | Select-Object -First 1
  Install "GitHub CLI $($rel.tag_name)" $asset.browser_download_url "gh.msi" $null
} catch { Log "GitHub CLI FAILED: $($_.Exception.Message)" }

# Claude Code: installed for all users into Node's folder (already on everyone's PATH).
try {
  $env:Path = [Environment]::GetEnvironmentVariable("Path", "Machine")
  $npm = "C:\Program Files\nodejs\npm.cmd"
  & $npm install -g --prefix "C:\Program Files\nodejs" @anthropic-ai/claude-code 2>&1 | Select-Object -Last 2 | ForEach-Object { Log "npm: $_" }
  Log "Claude Code: $(& "C:\Program Files\nodejs\claude.cmd" --version 2>&1)"
} catch { Log "Claude Code FAILED: $($_.Exception.Message)" }

# Desktop setup (vm\setup-windows.ps1): restore.ps1 -Fresh puts it and its helper files in metadata.
# Run in a child process: it stops on its first error, and that must not stop this script.
try {
  $md = "http://metadata.google.internal/computeMetadata/v1/instance/attributes"
  $files = @{ "rdp-setup-windows" = "setup-windows.ps1"; "rdp-autosuspend" = "autosuspend.ps1";
              "rdp-overnight" = "overnight.ps1"; "rdp-prompt-example" = "PROMPT.example.md" }
  foreach ($k in $files.Keys) {
    $body = Invoke-RestMethod -Headers @{ "Metadata-Flavor" = "Google" } "$md/$k"
    Set-Content -Path "C:\setup\$($files[$k])" -Value $body -Encoding UTF8
  }
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\setup\setup-windows.ps1 2>&1 |
    ForEach-Object { Log "setup: $_" }
  Log "desktop setup finished (exit $LASTEXITCODE)"
} catch { Log "desktop setup FAILED: $($_.Exception.Message)" }

# A note on the shared Desktop for whoever signs in first.
@"
Installed at first boot (see C:\setup\install-dev-tools.log):
  Node.js LTS, Git, GitHub CLI (gh), Claude Code

Next:
  1. Open PowerShell and run:  gh auth login
  2. Run:  claude      (sign in with your Claude account)
  3. Paste the restore prompt into Claude.
"@ | Set-Content "C:\Users\Public\Desktop\START HERE.txt"
Log "done"
