# Raven v3 - Bootstrap Loader

function global:Get-RavenRepoRoot {
    if ($PSScriptRoot) {
        return (Split-Path -Parent $PSScriptRoot)
    }

    return "$HOME\Documents\GitHub\powershell-profile"
}

$repoRoot = Get-RavenRepoRoot
$profileRoot = Join-Path $repoRoot "profile"

# Raven root globals/env vars expected by profile modules
$global:RavenRepoRoot = $repoRoot
$global:RavenProfileRoot = $profileRoot

$env:RAVEN_REPO_ROOT = $repoRoot

# Legacy Raven modules expect this to be the repo root, not the /profile folder.
$env:RAVEN_PROFILE_ROOT = $repoRoot

if (-not (Test-Path $profileRoot)) {
    Write-Warning "Raven profile folder not found: $profileRoot"
    return
}

# Core startup files only.
# Heavier menu/tool files are lazy-loaded by profile-menu.
$coreFiles = @(
    "config.ps1"
    "appearance.ps1"
    "features.ps1"
    "dashboard.ps1"
    "raven.ps1"
    "local.ps1"
    "init.ps1"
)

foreach ($file in $coreFiles) {
    $path = Join-Path $profileRoot $file

    if (-not (Test-Path $path)) {
        Write-Warning "Raven file not found: $file"
        continue
    }

    try {
        . $path
    }
    catch {
        Write-Warning "Failed to load $file`: $($_.Exception.Message)"
    }
}

# Avoid starting in System32 when elevated on Windows.
try {
    if ($IsWindows -and (Get-Location).Path -like "C:\Windows\System32*") {
        Set-Location $HOME
    }
}
catch {}

$global:RavenFullMenuLoaded = $false

function global:Load-RavenFullMenu {
    if ($global:RavenFullMenuLoaded) {
        return
    }

    $repoRoot = $global:RavenRepoRoot

    if (-not $repoRoot) {
        $repoRoot = $env:RAVEN_REPO_ROOT
    }

    if (-not $repoRoot) {
        $repoRoot = $env:RAVEN_PROFILE_ROOT
    }

    if (-not $repoRoot) {
        Write-Warning "Raven Full Menu: repo root not found."
        return
    }

    $profileRoot = Join-Path $repoRoot "profile"

    if (-not (Test-Path $profileRoot)) {
        Write-Warning "Raven Full Menu: profile folder not found: $profileRoot"
        return
    }

    $menuFiles = @(
        "editors.ps1"
        "git-tools.ps1"
        "module-manager.ps1"
        "menu.ps1"
    )

    foreach ($file in $menuFiles) {
        $path = Join-Path $profileRoot $file

        if (-not (Test-Path $path)) {
            Write-Warning "Raven lazy-load file not found: $file"
            continue
        }

        try {
            . $path
        }
        catch {
            Write-Warning "Failed to lazy-load $file`: $($_.Exception.Message)"
        }
    }

    $global:RavenFullMenuLoaded = $true
}

function global:profile-menu {
    # Remove this lightweight wrapper so menu.ps1 can define the real profile-menu.
    Remove-Item Function:\profile-menu -Force -ErrorAction SilentlyContinue

    $global:RavenFullMenuLoaded = $false
    Load-RavenFullMenu

    $realMenu = Get-Command profile-menu -CommandType Function -ErrorAction SilentlyContinue

    if ($realMenu) {
        & $realMenu
        return
    }

    Write-Warning "Raven menu files loaded, but the real profile-menu function was not found."
}

Write-Host "✔ Raven Core Loaded" -ForegroundColor Green

Import-Module PowerShellProfileBackupper

# below are new customizations 11/9/2026
# Import necessary modules
Import-Module PSReadLine
Import-Module PSFzf

# fzf key bindings
Set-PSReadLineKeyHandler -Chord 'Ctrl+t' -ScriptBlock {
    Search-Files
}

Set-PSReadLineKeyHandler -Chord 'Ctrl+r' -ScriptBlock {
    $selectedCommand = Get-History | Sort-Object -Property Id -Descending | ForEach-Object { "$($_.Id)  $($_.CommandLine)" } |
                        fzf --height=40% --reverse --prompt "History> " |
                        ForEach-Object { ($_ -split '\s{2,}', 2)[1] }

    if ($selectedCommand) {
        [Microsoft.PowerShell.PSConsoleReadLine]::Insert($selectedCommand)
    }
}

function Search-Files {
    fd --type file --hidden --exclude .git | fzf --prompt "Files> " --preview "bat --style=numbers --color=always --line-range :500 {}"
}

# bat theme
$env:BAT_THEME = "tokyonight_night"

# zoxide integration
Invoke-Expression (& { (zoxide init powershell | Out-String) })

#Remove-Item Alias:cd
function cd {
    param (
        [string]$path
    )
    if ($path -eq "repo") {
        Set-Location "$HOME\Documents\GitHub\Repositories"
    } elseif ($path -eq "github") {
        Set-Location "$HOME\Documents\GitHub\Repositories\github"
    } else {
        z $path
    }
}

# eza (better ls/dir)
#Remove-Item Alias:ls
function ls {
    eza --color=always --long --git --all --icons=always --no-time
}

#Remove-Item Alias:dir
function dir {
    eza --color=always --long --git --all --icons=always --no-time
}