# Raven apps
# apps.json lists the editors and tools this profile uses. Installed ones get their
# shortcut; for missing ones, a new terminal asks whether to install or remove them.

function global:Get-RavenAppsFile { Join-Path $global:RavenRepoRoot 'profile/apps.json' }
function global:Get-RavenHiddenAppsFile { Join-Path $global:RavenRepoRoot 'userdata/hidden-apps.json' }

function global:Get-RavenHiddenApps {
    $file = Get-RavenHiddenAppsFile
    if (Test-Path -LiteralPath $file) {
        try { @(Get-Content -LiteralPath $file -Raw | ConvertFrom-Json) } catch { @() }
    }
}

function global:Find-RavenCommand {
    # Get-Command takes 300-500 ms for each missing command, so check PATH directly.
    param([string]$Command)

    if (-not $Command) { return }
    $extensions = if ($IsWindows) { '.exe', '.cmd', '.bat' } else { '' }
    foreach ($folder in $env:PATH -split [IO.Path]::PathSeparator) {
        if (-not $folder) { continue }
        foreach ($extension in $extensions) {
            $file = [IO.Path]::Combine($folder.Trim('"'), "$Command$extension")
            if ([IO.File]::Exists($file)) { return $file }
        }
    }
}

function global:Get-RavenApps {
    $hidden = @(Get-RavenHiddenApps)

    foreach ($app in (Get-Content -LiteralPath (Get-RavenAppsFile) -Raw | ConvertFrom-Json)) {
        $target = $null
        foreach ($path in $app.Paths) {
            $full = [Environment]::ExpandEnvironmentVariables($path)
            if ([IO.File]::Exists($full)) { $target = $full; break }
        }
        if (-not $target) { $target = Find-RavenCommand $app.Command }

        [pscustomobject]@{
            Name     = $app.Name
            Shortcut = $app.Shortcut
            WingetId = $app.WingetId
            Editor   = [bool]$app.Editor
            Target   = $target
            Hidden   = $app.Name -in $hidden
        }
    }
}

function global:Register-RavenApps {
    $apps = @(Get-RavenApps)

    # The first installed editor in apps.json is the default one.
    $editor = $apps | Where-Object { $_.Editor -and $_.Target } | Select-Object -First 1 -ExpandProperty Shortcut
    if (-not $editor) { $editor = "nano", "vim" | Where-Object { Find-RavenCommand $_ } | Select-Object -First 1 }
    if ($editor) { $env:EDITOR = $editor }

    foreach ($app in $apps) {
        if (-not $app.Shortcut) { continue }
        if ($app.Target) {
            Remove-Item -Path "Function:\$($app.Shortcut)" -Force -ErrorAction Ignore
            Set-Alias -Name $app.Shortcut -Value $app.Target -Scope Global -Force
        }
        elseif (-not $app.Hidden) {
            $message = "$($app.Name) isn't installed on this computer. Run raven-apps to install or remove it."
            Set-Item -Path "Function:\global:$($app.Shortcut)" -Value { Write-Warning $message }.GetNewClosure()
        }
    }
}

function global:Install-RavenApp {
    param([Parameter(Mandatory)]$App)

    if (-not (Find-RavenCommand winget)) {
        Write-Warning "winget isn't available, so $($App.Name) can't be installed from here."
        return
    }

    Write-Host "Installing $($App.Name)..." -ForegroundColor Cyan
    winget install --id $App.WingetId --exact --source winget --accept-source-agreements --accept-package-agreements | Out-Host

    if ($LASTEXITCODE -ne 0) {
        Write-Warning "winget could not install $($App.Name) (exit code $LASTEXITCODE)."
        return
    }

    # Installers change PATH in the registry only, so add the new folders to this session.
    $known = $env:PATH -split ';'
    $added = 'Machine', 'User' |
        ForEach-Object { [Environment]::GetEnvironmentVariable('PATH', $_) -split ';' } |
        Where-Object { $_ -and $_ -notin $known }
    if ($added) { $env:PATH = (@($env:PATH.TrimEnd(';')) + $added) -join ';' }
}

function global:Remove-RavenApp {
    param([Parameter(Mandatory)][string]$Name)

    $apps = @(Get-Content -LiteralPath (Get-RavenAppsFile) -Raw | ConvertFrom-Json)
    $removed = $apps | Where-Object Name -eq $Name
    ConvertTo-Json -InputObject @($apps | Where-Object Name -ne $Name) -Depth 4 |
        Set-Content -LiteralPath (Get-RavenAppsFile) -Encoding UTF8
    if ($removed.Shortcut) { Remove-Item -Path "Function:\$($removed.Shortcut)" -Force -ErrorAction Ignore }
    Write-Host "Removed $Name from the profile." -ForegroundColor Yellow
}

function global:Hide-RavenApp {
    param([Parameter(Mandatory)][string]$Name)

    $null = Get-RavenDataRoot
    ConvertTo-Json -InputObject @(@(Get-RavenHiddenApps) + $Name | Sort-Object -Unique) |
        Set-Content -LiteralPath (Get-RavenHiddenAppsFile) -Encoding UTF8
    Write-Host "Won't ask about $Name on this computer again." -ForegroundColor DarkGray
}

function global:Invoke-RavenAppCheck {
    <#
    .SYNOPSIS
        Lists missing apps and asks what to do with them. Shortcut: raven-apps
    .PARAMETER All
        Also ask about apps you chose to stop asking about.
    #>
    param([switch]$All)

    # Installing uses winget, which only exists on Windows.
    if (-not $IsWindows) { return }

    $missing = @(Get-RavenApps | Where-Object { -not $_.Target -and ($All -or -not $_.Hidden) })
    if (-not $missing) {
        if ($MyInvocation.InvocationName -eq 'raven-apps') {
            Write-Host "Nothing to do: no missing apps to ask about." -ForegroundColor Green
        }
        return
    }

    Write-Host ""
    Write-Host "Your profile uses $($missing.Count) app(s) that aren't on this computer:" -ForegroundColor Cyan
    foreach ($app in $missing) {
        $shortcut = if ($app.Shortcut) { " ($($app.Shortcut))" }
        $note = if ($app.WingetId) { 'can be installed' } else { 'no automatic install' }
        Write-Host "  $($app.Name)$shortcut - $note"
    }
    Write-Host ""
    $answer = Read-Host "[C]hoose for each, [I]nstall all possible, [N]ever ask on this computer, or Enter for later"

    switch -Regex ($answer) {
        '^i' {
            foreach ($app in $missing | Where-Object WingetId) { Install-RavenApp $app }
        }
        '^n' {
            foreach ($app in $missing) { Hide-RavenApp $app.Name }
        }
        '^c' {
            foreach ($app in $missing) {
                $install = if ($app.WingetId) { '[I]nstall, ' }
                $choice = Read-Host "$($app.Name): $install[R]emove from profile, [N]ever ask on this computer, or Enter for later"
                if ($choice -match '^i' -and $app.WingetId) { Install-RavenApp $app }
                elseif ($choice -match '^r') { Remove-RavenApp $app.Name }
                elseif ($choice -match '^n') { Hide-RavenApp $app.Name }
            }
        }
    }

    Register-RavenApps
}
Set-Alias -Name raven-apps -Value Invoke-RavenAppCheck -Scope Global

function global:Test-RavenInteractive {
    # True only for a terminal someone is typing in, so scripts never wait for an answer.
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or $env:CLAUDECODE -or $env:CI) { return $false }

    $arguments = [Environment]::GetCommandLineArgs() | Select-Object -Skip 1
    if ($arguments -match '^[-/]noni') { return $false }
    if ($arguments -match '^[-/]noe') { return $true }

    $takesValue = '^[-/](wd|wo|ex|ep|config|settings|cus|w$|wi|v$|o$|of|ou|i$|if|in)'
    for ($i = 0; $i -lt @($arguments).Count; $i++) {
        $argument = @($arguments)[$i]
        if ($argument -match $takesValue) { $i++; continue }
        # A command, a file, or a bare script path
        if ($argument -match '^[-/](c$|co$|com|cwa|commandw|f$|fi|e$|ec$|en)' -or $argument -notmatch '^[-/]') { return $false }
    }
    return $true
}

Register-RavenApps
