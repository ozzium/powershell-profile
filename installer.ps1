# Raven Installer
# Points $PROFILE at this folder and downloads the modules listed in profile\modules.json.
# Everything else stays inside this folder. Safe to run again at any time.
param([switch]$SkipModules)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 7) {
    Write-Host 'This profile needs PowerShell 7. Install it, then run this script from pwsh:' -ForegroundColor Yellow
    Write-Host '  winget install --id Microsoft.PowerShell --source winget'
    exit 1
}

$repoRoot = $PSScriptRoot
$loader = Join-Path $repoRoot 'bootstrap/loader.ps1'
if (-not (Test-Path -LiteralPath $loader)) { throw "Missing loader: $loader" }

$global:RavenRepoRoot = $repoRoot
. (Join-Path $repoRoot 'profile/module-sync.ps1')

if ($IsWindows) {
    # Files from a GitHub ZIP are marked as downloaded, and PowerShell would refuse to run them.
    Get-ChildItem -LiteralPath $repoRoot -Recurse -File -Include *.ps1, *.psm1, *.psd1, *.ps1xml, *.dll | Unblock-File

    if ((Get-ExecutionPolicy) -in 'Restricted', 'AllSigned', 'Undefined') {
        Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force
        Write-Host 'Allowed local scripts to run for your user (RemoteSigned).' -ForegroundColor Green
    }
}

# $PROFILE has to stay in PowerShell's own folder, so it only points here.
$content = "# Raven Profile Bootstrap`r`n. `"$loader`"`r`n"
$current = if (Test-Path -LiteralPath $PROFILE) { Get-Content -LiteralPath $PROFILE -Raw }

if ("$current".Trim() -replace '\r', '' -eq ($content.Trim() -replace '\r', '')) {
    Write-Host "Profile already points here: $PROFILE" -ForegroundColor Green
}
else {
    if ("$current".Trim()) {
        $backupFolder = Join-Path (Get-RavenDataRoot) 'profile-backups'
        New-Item -ItemType Directory -Force -Path $backupFolder | Out-Null
        $backup = Join-Path $backupFolder ('Microsoft.PowerShell_profile-{0:yyyyMMdd-HHmmss}.ps1' -f (Get-Date))
        Copy-Item -LiteralPath $PROFILE -Destination $backup
        Write-Warning "Your old profile had other content. It was saved to: $backup"
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $PROFILE) | Out-Null
    Set-Content -LiteralPath $PROFILE -Value $content -Encoding UTF8 -NoNewline
    Write-Host "Profile now points here: $PROFILE" -ForegroundColor Green
}

# Notes used to be saved in Documents. Copy them in; the originals stay where they are.
foreach ($name in 'raven-memory.json', 'raven-tasks.json') {
    $old = Join-Path ([Environment]::GetFolderPath('MyDocuments')) $name
    $new = Join-Path (Get-RavenDataRoot) $name
    if ((Test-Path -LiteralPath $old) -and -not (Test-Path -LiteralPath $new)) { Copy-Item -LiteralPath $old -Destination $new }
}

if (-not $SkipModules) { Install-RavenModules }

Write-Host ''
Write-Host 'Done. Open a new terminal: it will ask about any missing editors and tools.' -ForegroundColor Green
