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
    "module-sync.ps1"
    "apps.ps1"
    "appearance.ps1"
    "features.ps1"
    "dashboard.ps1"
    "raven.ps1"
    "local.ps1"
    "my-aliases.ps1"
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

# Scripts downloaded by Install-RavenModules
$scriptRoot = Join-Path $repoRoot "psscripts"
if ($env:PATH -split [IO.Path]::PathSeparator -notcontains $scriptRoot) {
    $env:PATH += [IO.Path]::PathSeparator + $scriptRoot
}

# below are new customizations 11/9/2026
# Import necessary modules
Import-Module PSReadLine
# PSFzf (~0.6 s) auto-loads when one of its commands is used.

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

# Loads PSFzf on first use
Set-PSReadLineKeyHandler -Chord 'Alt+c' -ScriptBlock {
    Invoke-FzfPsReadlineHandlerSetLocation
}

function Search-Files {
    fd --type file --hidden --exclude .git | fzf --prompt "Files> " --preview "bat --style=numbers --color=always --line-range :500 {}"
}

# bat theme
$env:BAT_THEME = "tokyonight_night"

# zoxide is initialized in profile\init.ps1

# cd: "repo" and "github" shortcuts, then normal paths, then zoxide matches
Remove-Item Alias:cd -Force -ErrorAction SilentlyContinue
function global:cd {
    if ($args.Count -eq 1 -and $args[0] -eq "repo") {
        Set-Location "$HOME\Documents\GitHub\Repositories"
    } elseif ($args.Count -eq 1 -and $args[0] -eq "github") {
        Set-Location "$HOME\Documents\GitHub"
    } elseif ($args.Count -gt 0 -and $args[0] -like '-?*') {
        # Named parameters such as -LiteralPath
        Set-Location @args
    } elseif ($args.Count -eq 1 -and $args[0] -match '[*?]') {
        Set-Location $args[0]
    } elseif (Get-Command z -ErrorAction SilentlyContinue) {
        z @args
    } elseif ($args.Count -eq 0) {
        Set-Location ~
    } else {
        Set-Location @args
    }
}

# eza (better ls/dir)
# eza on Windows doesn't expand ~ or wildcards, so do that here.
function global:Invoke-RavenEza {
    $ezaArgs = [System.Collections.Generic.List[string]]::new()
    $hasPath = $false

    foreach ($arg in $args) {
        $text = "$arg"

        if ($text -like '-*') {
            $ezaArgs.Add($text)
            continue
        }

        $hasPath = $true
        $text = $text -replace '^~(?=$|[\\/])', $HOME.Replace('$', '$$')
        $found = if ($text -match '[*?]') { @(Resolve-Path -Path $text -Relative -ErrorAction SilentlyContinue) }

        if ($found) { $found | ForEach-Object { $ezaArgs.Add($_) } }
        else { $ezaArgs.Add($text) }
    }

    # Without a path, eza prints nothing when stdin is not a terminal.
    if (-not $hasPath) { $ezaArgs.Add('.') }

    eza --color=always --long --git --all --icons=always --no-time @ezaArgs
}

# Without eza, ls and dir keep working as usual.
if (Find-RavenCommand eza) {
    Remove-Item Alias:ls -Force -ErrorAction SilentlyContinue
    function global:ls { Invoke-RavenEza @args }

    Remove-Item Alias:dir -Force -ErrorAction SilentlyContinue
    function global:dir { Invoke-RavenEza @args }
}

# Chocolatey: Tab completion and refreshenv.
# The module takes ~0.5 s to import, so it loads on first use.
if ($env:ChocolateyInstall -and (Test-Path "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1")) {
    function global:Import-RavenChocolatey {
        Remove-Item Function:\refreshenv -Force -ErrorAction SilentlyContinue
        Import-Module "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1" -Global
    }

    # Importing the module replaces this completer with Chocolatey's own.
    Register-ArgumentCompleter -Native -CommandName choco -ScriptBlock {
        param($wordToComplete, $commandAst, $cursorPosition)
        if (Get-Module chocolateyProfile) { return }
        Import-RavenChocolatey
        $line = $commandAst.Extent.StartScriptPosition.GetFullScript()
        (TabExpansion2 -inputScript $line -cursorColumn $cursorPosition).CompletionMatches
    }

    function global:refreshenv {
        Import-RavenChocolatey
        Update-SessionEnvironment
    }
}

# broot: br can change the current folder, plain broot can't
if ($env:APPDATA -and (Test-Path "$env:APPDATA\dystroy\broot\config\launcher\powershell\br.ps1")) {
    function global:br {
        . "$env:APPDATA\dystroy\broot\config\launcher\powershell\br.ps1"
        br @args
    }
}

# Only in a terminal someone is using: offer missing apps, then check for module updates
if (Test-RavenInteractive) {
    Invoke-RavenAppCheck
    Start-RavenUpdateCheck
}
