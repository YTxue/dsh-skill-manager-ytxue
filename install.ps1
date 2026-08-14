# dsh-skill-manager - offline installer for any DSH user (Windows PowerShell 5.1+)
# Usage:
#   powershell -ExecutionPolicy Bypass -File install.ps1
#   powershell -ExecutionPolicy Bypass -File install.ps1 -PluginDir C:\path\to\dsh-skill-manager -ProfileName web
# Options:
#   -PluginDir   path to this plugin package (default: the directory containing this script)
#   -ProfileName dsh profile to install into (default: web)
#   -DshHome     harness home (default: $env:DSH_HOME, fallback ~/.dsh)
# What it does:
#   1. copies the plugin package into <profile>/node_modules/dsh-skill-manager (without .git)
#   2. appends the loader entry to <profile>/cordis.patch.yml (keeps existing content, no duplicates)
#   3. prints verification steps (restart DSH, open Settings -> Skill Manager)
param(
  [string]$PluginDir = "",
  [string]$ProfileName = "web",
  [string]$DshHome = ""
)

$ErrorActionPreference = "Stop"

function Fail([string]$msg) { Write-Host "[ERROR] $msg" -ForegroundColor Red; exit 1 }

if (-not $DshHome) { $DshHome = if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $HOME ".dsh" } }
if (-not (Test-Path -LiteralPath $DshHome)) { Fail "DSH home not found: $DshHome (set -DshHome or start DSH once)" }

if (-not $PluginDir) { $PluginDir = $PSScriptRoot }
$pkg = Join-Path $PluginDir "package.json"
if (-not (Test-Path -LiteralPath $pkg)) { Fail "plugin package.json not found at $PluginDir" }
$name = (Get-Content -LiteralPath $pkg -Raw | ConvertFrom-Json).name
if (-not $name) { Fail "cannot read plugin name from $pkg" }

$profileDir = Join-Path $DshHome (Join-Path "profiles" $ProfileName)
if (-not (Test-Path -LiteralPath $profileDir)) { Fail "profile not found: $profileDir (only 'web' and 'headless' are bootable templates)" }

# 1) copy package into the profile dependency tree
$dest = Join-Path $profileDir (Join-Path "node_modules" $name)
New-Item -ItemType Directory -Path (Split-Path $dest -Parent) -Force | Out-Null
if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force }
robocopy $PluginDir $dest /E /XD .git /NFL /NDL /NJH /NJS | Out-Null
if ($LASTEXITCODE -ge 8) { Fail "robocopy failed (exit $LASTEXITCODE)" }
Write-Host "[OK] copied plugin to $dest"

# 2) mount the loader entry in the user patch layer (append, dedupe)
$patchFile = Join-Path $profileDir "cordis.patch.yml"
$entryYaml = @"
- insert:
    - id: $name
      name: '$name'
"@
$needsAppend = $true
if (Test-Path -LiteralPath $patchFile) {
  $raw = Get-Content -LiteralPath $patchFile -Raw
  if ($raw -match [regex]::Escape("id: $name")) { $needsAppend = $false }
}
if ($needsAppend) {
  if (Test-Path -LiteralPath $patchFile) {
    # existing file: ensure the previous content is a valid top-level list (append after it)
    $existing = (Get-Content -LiteralPath $patchFile -Raw).TrimEnd()
    if ($existing -eq "[]" -or $existing -eq "") { Set-Content -LiteralPath $patchFile -Value $entryYaml -Encoding UTF8 }
    else { Add-Content -LiteralPath $patchFile -Value "`r`n$entryYaml" -Encoding UTF8 }
  } else {
    Set-Content -LiteralPath $patchFile -Value $entryYaml -Encoding UTF8
  }
  Write-Host "[OK] mounted '$name' into $patchFile"
} else {
  Write-Host "[SKIP] '$name' already mounted in $patchFile"
}

Write-Host ""
Write-Host "[DONE] dsh-skill-manager installed. Next steps:"
Write-Host "  1. Verify the config tree:"
Write-Host "     dsh --profile $ProfileName --dump-config   (should contain '- id: $name / name: $name')"
Write-Host "  2. Restart DSH completely (Ctrl+C, then start it again) so the plugin and its web UI load."
Write-Host "  3. Open Settings -> Skill Manager: list, one-click check, folder-picker import, enable/disable."
Write-Host "  Logs: $DshHome\skill-manager.log | check state: $DshHome\skill-manager.checked.json"
