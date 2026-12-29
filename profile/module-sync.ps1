# Raven module sync
# PSGallery modules live in <repo>\psmodules and scripts in <repo>\psscripts.
# Git ignores them: modules.json and scripts.json list what to download.
# Modules without PSGetModuleInfo.xml (your own) are never changed here.

function global:Get-RavenDataRoot {
    # Personal data for this computer. Ignored by Git.
    $root = Join-Path $global:RavenRepoRoot 'userdata'
    if (-not (Test-Path -LiteralPath $root)) {
        New-Item -ItemType Directory -Path $root -Force | Out-Null
    }
    return $root
}

function global:ConvertTo-RavenVersion {
    param([string]$Text)

    # 1.0 and 1.0.0 are the same release, but [version] treats them as different.
    $parts = @(($Text -split '[-+]')[0] -split '\.') + '0', '0', '0', '0'
    try { [version](($parts | Select-Object -First 4) -join '.') } catch { [version]'0.0.0.0' }
}

function global:Get-RavenGalleryModule {
    # Newest downloaded version of each PSGallery module in the repo.
    param([string[]]$Name)

    $root = Join-Path $global:RavenRepoRoot 'psmodules'
    Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { -not $Name -or $_.Name -in $Name } |
        ForEach-Object {
            $moduleName = $_.Name
            Get-ChildItem -LiteralPath $_.FullName -Directory |
                Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'PSGetModuleInfo.xml') } |
                Sort-Object { ConvertTo-RavenVersion $_.Name } -Descending |
                Select-Object -First 1 |
                ForEach-Object { [pscustomobject]@{ Name = $moduleName; Version = $_.Name; Path = $_.FullName } }
        }
}

function global:Save-RavenGalleryItem {
    # Downloads modules or scripts into the repo, a few at a time.
    param(
        [Parameter(Mandatory)][string[]]$Name,
        [Parameter(Mandatory)][string]$Path
    )

    New-Item -ItemType Directory -Path $Path -Force | Out-Null

    $results = $Name | ForEach-Object -ThrottleLimit 4 -Parallel {
        $ProgressPreference = 'SilentlyContinue'
        $problem = $null
        try {
            Save-PSResource -Name $_ -Repository PSGallery -Path $using:Path -TrustRepository -IncludeXml -ErrorAction Stop
        }
        catch { $problem = $_.Exception.Message }
        [pscustomobject]@{ Name = $_; Error = $problem }
    }

    foreach ($result in $results) {
        if ($result.Error) {
            # Two downloads can collide on a shared dependency, so try once more alone.
            try {
                Save-PSResource -Name $result.Name -Repository PSGallery -Path $Path -TrustRepository -IncludeXml -ErrorAction Stop
                $result.Error = $null
            }
            catch { $result.Error = $_.Exception.Message }
        }

        if ($result.Error) { Write-Warning "Could not download $($result.Name): $($result.Error)" }
        else { Write-Host "  Downloaded $($result.Name)" -ForegroundColor Green }
        $result
    }
}

function global:Install-RavenModules {
    <#
    .SYNOPSIS
        Downloads the listed modules and scripts that this computer doesn't have yet.
    #>
    param([string[]]$Name)

    $root = Join-Path $global:RavenRepoRoot 'psmodules'
    $listFile = Join-Path $global:RavenRepoRoot 'profile/modules.json'

    $wanted = if ($Name) { $Name }
    else { (Get-Content -LiteralPath $listFile -Raw | ConvertFrom-Json) | Where-Object InstallIfMissing | ForEach-Object Name }

    $missing = @(foreach ($module in $wanted) {
        $folder = Join-Path $root $module
        $files = Get-ChildItem -LiteralPath $folder -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($files -or (Test-Path -LiteralPath (Join-Path $PSHOME "Modules/$module"))) { continue }

        # A folder without any files would block the download.
        if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
        $module
    })

    $failed = @()
    if ($missing) {
        Write-Host "Downloading $($missing.Count) module(s) from PSGallery..." -ForegroundColor Cyan
        $failed += @(Save-RavenGalleryItem -Name $missing -Path $root | Where-Object Error)
    }

    if (-not $Name) {
        $scriptRoot = Join-Path $global:RavenRepoRoot 'psscripts'
        $scriptFile = Join-Path $global:RavenRepoRoot 'profile/scripts.json'
        $scripts = @(Get-Content -LiteralPath $scriptFile -Raw | ConvertFrom-Json |
            Where-Object { -not (Test-Path -LiteralPath (Join-Path $scriptRoot "$_.ps1")) })

        if ($scripts) {
            Write-Host "Downloading $($scripts.Count) script(s) from PSGallery..." -ForegroundColor Cyan
            $failed += @(Save-RavenGalleryItem -Name $scripts -Path $scriptRoot | Where-Object Error)
        }
    }

    if ($failed) { Write-Warning "$($failed.Count) download(s) failed. Run Install-RavenModules to try again." }
    elseif (-not $Name) { Write-Host "All listed modules and scripts are installed." -ForegroundColor Green }
}

function global:Get-RavenModuleUpdate {
    param([string[]]$Name)

    $installed = @(Get-RavenGalleryModule -Name $Name)
    if (-not $installed) { return }

    $latest = @{}
    Find-PSResource -Name $installed.Name -Repository PSGallery -Type Module -ErrorAction SilentlyContinue |
        ForEach-Object { $latest[$_.Name] = "$($_.Version)" }

    foreach ($module in $installed) {
        $new = $latest[$module.Name]
        if ($new -and (ConvertTo-RavenVersion $new) -gt (ConvertTo-RavenVersion $module.Version)) {
            [pscustomobject]@{ Name = $module.Name; Installed = $module.Version; Available = $new }
        }
    }
}

function global:Update-RavenModules {
    <#
    .SYNOPSIS
        Updates PSGallery modules in the repo. Without -Name, updates all of them.
    #>
    param([string[]]$Name)

    Write-Host "Checking PSGallery for updates..." -ForegroundColor Cyan
    $updates = @(Get-RavenModuleUpdate -Name $Name)

    if (-not $updates) {
        Write-Host "Your modules are up to date." -ForegroundColor Green
    }
    else {
        $updates | Format-Table -AutoSize | Out-Host
        $root = Join-Path $global:RavenRepoRoot 'psmodules'
        $done = @(Save-RavenGalleryItem -Name $updates.Name -Path $root | Where-Object { -not $_.Error })

        foreach ($item in $done) { Remove-RavenOldVersion -Name $item.Name }
        Write-Host "Open a new terminal to use the updated modules." -ForegroundColor Green
    }

    if (-not $Name) { Save-RavenUpdateState -Updates @(Get-RavenModuleUpdate) }
}

function global:Remove-RavenOldVersion {
    param([Parameter(Mandatory)][string]$Name)

    $current = Get-RavenGalleryModule -Name $Name
    Get-ChildItem -LiteralPath (Split-Path $current.Path) -Directory |
        Where-Object {
            $_.Name -ne $current.Version -and
            (Test-Path -LiteralPath (Join-Path $_.FullName 'PSGetModuleInfo.xml'))
        } |
        ForEach-Object {
            $old = $_
            try {
                # Renaming fails if the module is in use, which avoids a half-deleted folder.
                $temp = "$($old.FullName).removing"
                Rename-Item -LiteralPath $old.FullName -NewName (Split-Path $temp -Leaf) -ErrorAction Stop
                Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction Stop
            }
            catch { Write-Host "  Kept $Name $($old.Name) because it is in use." -ForegroundColor DarkGray }
        }
}

function global:Get-RavenUpdateState {
    $file = Join-Path $global:RavenRepoRoot 'userdata/module-updates.json'
    $state = $null
    if (Test-Path -LiteralPath $file) {
        try { $state = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json } catch {}
    }
    [pscustomobject]@{
        Checked    = if ($state.Checked) { [datetime]$state.Checked } else { [datetime]::MinValue }
        AutoUpdate = [bool]$state.AutoUpdate
        Updates    = @($state.Updates | Where-Object { $_ })
    }
}

function global:Save-RavenUpdateState {
    param([object[]]$Updates, [Nullable[bool]]$AutoUpdate)

    $state = Get-RavenUpdateState
    $state.Updates = @($Updates | Where-Object { $_ })
    $state.Checked = Get-Date
    if ($null -ne $AutoUpdate) { $state.AutoUpdate = [bool]$AutoUpdate }
    $state | ConvertTo-Json -Depth 4 |
        Set-Content -LiteralPath (Join-Path (Get-RavenDataRoot) 'module-updates.json') -Encoding UTF8
}

function global:Set-RavenAutoUpdate {
    <#
    .SYNOPSIS
        On: weekly updates install by themselves. Off (default): you only get a reminder.
    #>
    param([Parameter(Mandatory)][ValidateSet('On', 'Off')][string]$Mode)

    Save-RavenUpdateState -Updates (Get-RavenUpdateState).Updates -AutoUpdate ($Mode -eq 'On')
    Write-Host "Automatic module updates: $Mode" -ForegroundColor Green
}

function global:Start-RavenUpdateCheck {
    # Runs at launch. The weekly check happens in a hidden process, so it never slows startup.
    $state = Get-RavenUpdateState

    if ($state.Updates.Count -and -not $state.AutoUpdate) {
        Write-Host "$($state.Updates.Count) module update(s) available. Run Update-RavenModules to install." -ForegroundColor Yellow
    }

    $days = if ($global:PSProfileConfig.UpdateInterval) { $global:PSProfileConfig.UpdateInterval } else { 7 }
    if (((Get-Date) - $state.Checked).TotalDays -lt $days) { return }

    $quote = { "'" + $args[0].Replace("'", "''") + "'" }
    $action = if ($state.AutoUpdate) { 'Update-RavenModules' } else { 'Save-RavenUpdateState -Updates @(Get-RavenModuleUpdate)' }
    $code = '$global:RavenRepoRoot = {0}; . {1}; {2}' -f (& $quote $global:RavenRepoRoot),
        (& $quote (Join-Path $global:RavenRepoRoot 'profile/module-sync.ps1')), $action
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
    $start = @{ FilePath = (Get-Process -Id $PID).Path; ArgumentList = '-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded }
    if ($IsWindows) { $start.WindowStyle = 'Hidden' }
    Start-Process @start
}
