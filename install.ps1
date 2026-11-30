#Requires -Version 5.1
<#
  Antigravity Fucking Bat - one shot proxy / region-fix deployer
  ---------------------------------------------------------------
  Finds where "Antigravity" (shell, 2.x) and "Antigravity IDE" (VS Code fork)
  live on THIS machine, then:

    * detects the local HTTP proxy port (Clash / FlClash / BaoMao / v2ray ...)
    * writes launcher .bat files that inject HTTP(S)_PROXY
    * creates Desktop + Start Menu shortcuts
    * optionally moves the shell to another drive (-MoveShellTo)
    * optionally installs the Chinese language pack (-LanguagePack)
    * optionally patches the IDE 403 handling (-PatchIDE)

  DO NOT pass --proxy-server=<url> to Antigravity.exe. That build answers
  "bad option: --proxy-server=..." and exits before any window appears.
  The only channel that works is the HTTP(S)_PROXY environment variable,
  because the Go binary resources\bin\language_server.exe reads it and
  that binary is the one actually talking to Google.

  Examples
    powershell -ExecutionPolicy Bypass -File install.ps1
    powershell -ExecutionPolicy Bypass -File install.ps1 -DryRun
    powershell -ExecutionPolicy Bypass -File install.ps1 -ProxyPort 7892
    powershell -ExecutionPolicy Bypass -File install.ps1 -MoveShellTo D:\software\Antigravity
    powershell -ExecutionPolicy Bypass -File install.ps1 -LanguagePack -PatchIDE
#>

[CmdletBinding()]
param(
    [ValidateSet('auto','antigravity','ide','both')]
    [string] $Target = 'both',
    [int]    $ProxyPort = 0,
    [string] $ProxyHost = '127.0.0.1',
    [string] $MoveShellTo = '',
    [string] $LauncherDir = '',
    [switch] $LanguagePack,
    [switch] $PatchIDE,
    [switch] $NoShortcuts,
    [switch] $DryRun
)

$ErrorActionPreference = 'Stop'
$script:Fail = 0
$CRLF = [string]([char]13) + [string]([char]10)

function Step([string]$m) { Write-Host ""; Write-Host ("== " + $m) -ForegroundColor Cyan }
function Ok([string]$m)   { Write-Host ("  [ok]   " + $m) -ForegroundColor Green }
function Warn([string]$m) { Write-Host ("  [warn] " + $m) -ForegroundColor Yellow }
function Bad([string]$m)  { Write-Host ("  [fail] " + $m) -ForegroundColor Red; $script:Fail++ }
function Plan([string]$m)   { if ($DryRun) { Write-Host ("  [dry]  " + $m) -ForegroundColor DarkGray } else { Write-Host ("  [do]   " + $m) } }
function Invoke-Act([scriptblock]$a) { if (-not $DryRun) { & $a } }

function Get-UninstallEntries {
    $roots = @(
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    foreach ($r in $roots) {
        Get-ChildItem $r -ErrorAction SilentlyContinue | ForEach-Object {
            $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
            if ($p -and $p.DisplayName) {
                [pscustomobject]@{
                    Key             = $_.PSChildName
                    Hive            = $r
                    DisplayName     = $p.DisplayName
                    InstallLocation = $p.InstallLocation
                    DisplayIcon     = $p.DisplayIcon
                    UninstallString = $p.UninstallString
                }
            }
        }
    }
}

function Resolve-ExePath([string]$candidate, [string]$exeName) {
    if (-not $candidate) { return $null }
    $c = $candidate.Trim().Trim('"')
    if ($c -match ',\d+$') { $c = $c -replace ',\d+$', '' }
    if (Test-Path -LiteralPath $c -PathType Leaf) {
        if ((Split-Path -Leaf $c) -ieq $exeName) { return (Resolve-Path -LiteralPath $c).Path }
        return $null
    }
    if (Test-Path -LiteralPath $c -PathType Container) {
        $j = Join-Path $c $exeName
        if (Test-Path -LiteralPath $j -PathType Leaf) { return (Resolve-Path -LiteralPath $j).Path }
    }
    return $null
}

function Find-AntigravityShell {
    $exe = 'Antigravity.exe'
    $list = New-Object System.Collections.ArrayList
    foreach ($e in (Get-UninstallEntries)) {
        if ($e.DisplayName -match 'Antigravity' -and $e.DisplayName -notmatch 'IDE') {
            [void]$list.Add((Resolve-ExePath $e.DisplayIcon     $exe))
            [void]$list.Add((Resolve-ExePath $e.InstallLocation $exe))
        }
    }
    [void]$list.Add((Resolve-ExePath (Join-Path $env:LOCALAPPDATA 'Programs\antigravity') $exe))
    [void]$list.Add((Resolve-ExePath 'D:\software\Antigravity' $exe))
    [void]$list.Add((Resolve-ExePath 'C:\Program Files\Antigravity' $exe))
    foreach ($p in $list) { if ($p) { return $p } }
    return $null
}

function Find-AntigravityIde {
    $exe = 'Antigravity IDE.exe'
    $list = New-Object System.Collections.ArrayList
    foreach ($e in (Get-UninstallEntries)) {
        if ($e.DisplayName -match 'Antigravity\s*IDE') {
            [void]$list.Add((Resolve-ExePath $e.DisplayIcon     $exe))
            [void]$list.Add((Resolve-ExePath $e.InstallLocation $exe))
        }
    }
    [void]$list.Add((Resolve-ExePath (Join-Path $env:LOCALAPPDATA 'Programs\Antigravity IDE') $exe))
    [void]$list.Add((Resolve-ExePath 'D:\software\Antigravity IDE' $exe))
    foreach ($p in $list) { if ($p) { return $p } }
    return $null
}

function Test-TcpPort([string]$h, [int]$p, [int]$timeoutMs = 700) {
    try {
        $c = New-Object System.Net.Sockets.TcpClient
        $ar = $c.BeginConnect($h, $p, $null, $null)
        if ($ar.AsyncWaitHandle.WaitOne($timeoutMs)) { $c.EndConnect($ar); $c.Close(); return $true }
        $c.Close(); return $false
    } catch { return $false }
}

function Get-SystemProxyPort {
    try {
        $is = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop
        if ($is.ProxyEnable -eq 1 -and $is.ProxyServer) {
            $s = [string]$is.ProxyServer
            if ($s -match '=([^;]+)') { $s = $Matches[1] }
            $parts = $s.Split(':')
            if ($parts.Length -ge 2) {
                $p = 0
                if ([int]::TryParse($parts[$parts.Length - 1], [ref]$p)) { return $p }
            }
        }
    } catch { }
    return 0
}

function Resolve-ProxyPort {
    if ($ProxyPort -gt 0) {
        if (Test-TcpPort $ProxyHost $ProxyPort) { return $ProxyPort }
        Warn ("explicit port " + $ProxyPort + " is not listening - continuing anyway")
        return $ProxyPort
    }
    $sys = Get-SystemProxyPort
    if ($sys -gt 0 -and (Test-TcpPort $ProxyHost $sys)) {
        Ok ("system proxy port: " + $sys)
        return $sys
    }
    foreach ($p in @(7892,7890,7891,7897,7898,7899,10809,10808,1080,2080,8080)) {
        if (Test-TcpPort $ProxyHost $p) { Ok ("found local proxy port: " + $p); return $p }
    }
    return 0
}

function New-LauncherBat([string]$exePath, [string]$proxyUrl, [string]$outFile, [string]$title) {
    $lines = @(
        '@echo off',
        'setlocal',
        ('set "HTTP_PROXY=' + $proxyUrl + '"'),
        ('set "HTTPS_PROXY=' + $proxyUrl + '"'),
        ('set "http_proxy=' + $proxyUrl + '"'),
        ('set "https_proxy=' + $proxyUrl + '"'),
        ('set "ALL_PROXY=' + $proxyUrl + '"'),
        'set "NO_PROXY=localhost,127.0.0.1,::1,*.local,192.168.*,10.*,172.16.*"',
        'set "no_proxy=%NO_PROXY%"',
        ('if not exist "' + $exePath + '" ( echo [x] exe not found & pause & exit /b 1 )'),
        ('start "" "' + $exePath + '"'),
        'endlocal'
    )
    $text = ($lines -join $CRLF) + $CRLF
    Plan ("write launcher " + $outFile)
    Invoke-Act { [System.IO.File]::WriteAllText($outFile, $text, [System.Text.Encoding]::ASCII) }
    Ok ("launcher: " + $outFile)
}

function New-AppShortcut([string]$lnkPath, [string]$batPath, [string]$iconExe, [string]$desc) {
    Plan ("shortcut " + $lnkPath)
    Invoke-Act {
        $ws = New-Object -ComObject WScript.Shell
        $s = $ws.CreateShortcut($lnkPath)
        $s.TargetPath       = $batPath
        $s.WorkingDirectory = (Split-Path -Parent $batPath)
        $s.IconLocation     = $iconExe + ',0'
        $s.Description      = $desc
        $s.WindowStyle      = 7
        $s.Save()
    }
    Ok ("shortcut: " + $lnkPath)
}

function Move-AppTo([string]$exePath, [string]$destDir) {
    $srcDir = Split-Path -Parent $exePath
    Step ("move " + $srcDir + " -> " + $destDir)
    if ((Resolve-Path $srcDir).Path -ieq (Resolve-Path $destDir -ErrorAction SilentlyContinue).Path) { Ok "already there"; return $exePath }
    if (Test-Path $destDir) { Warn ("destination exists: " + $destDir); return $exePath }
    $exeName = Split-Path -Leaf $exePath
    Plan ("robocopy " + $srcDir + " " + $destDir)
    if (-not $DryRun) {
        $null = robocopy $srcDir $destDir /E /COPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS
        if ($LASTEXITCODE -ge 8) { Bad "robocopy failed, source kept"; return $exePath }
    }
    $newExe = Join-Path $destDir $exeName
    if (-not $DryRun) {
        $h1 = (Get-FileHash $exePath -Algorithm SHA256).Hash
        $h2 = (Get-FileHash $newExe -Algorithm SHA256).Hash
        if ($h1 -ne $h2) { Bad "checksum mismatch, source kept"; return $exePath }
        Ok "checksum ok"
        Remove-Item $srcDir -Recurse -Force
        Ok "source removed"
        try { New-Item -ItemType Junction -Path $srcDir -Target $destDir -ErrorAction Stop | Out-Null; Ok "junction created for old path" } catch { Warn "junction not created (optional)" }
        foreach ($e in (Get-UninstallEntries)) {
            if ($e.DisplayName -match 'Antigravity' -and $e.DisplayName -notmatch 'IDE') {
                foreach ($n in @('InstallLocation','DisplayIcon','UninstallString','QuietUninstallString')) {
                    $regPath = $e.Hive + "\" + $e.Key
                    $v = (Get-ItemProperty $regPath -ErrorAction SilentlyContinue).$n
                    if ($v -and $v -like ($srcDir + "*")) {
                        Set-ItemProperty $regPath -Name $n -Value ($v -replace [regex]::Escape($srcDir), $destDir)
                    }
                }
            }
        }
        Ok "registry paths updated"
    }
    return $newExe
}

function Install-LanguagePack([string]$ideExe) {
    Step "Chinese language pack"
    $appDir = Join-Path (Split-Path -Parent $ideExe) 'resources\app'
    $product = Join-Path $appDir 'product.json'
    if (-not (Test-Path $product)) { Warn "product.json not found, skip"; return }
    $ver = (Get-Content $product -Raw | ConvertFrom-Json).version
    Ok ("IDE version: " + $ver)
    $vsix = Join-Path $env:TEMP ("langpack-" + $ver + ".vsix")
    if ($DryRun) { Plan ("download language pack for " + $ver); return }
    try {
        $api = "https://open-vsx.org/api/MS-CEINTL/vscode-language-pack-zh-hans"
        $meta = Invoke-RestMethod -Uri $api -TimeoutSec 25
        $vers = $meta.allVersions.PSObject.Properties.Name | Where-Object { $_ -match '^\d+\.\d+\.\d+$' }
        $want = $vers | Where-Object { [version]$_ -le [version]($ver + ".0") } | Sort-Object { [version]$_ } -Descending | Select-Object -First 1
        if (-not $want) { $want = $vers | Sort-Object { [version]$_ } | Select-Object -First 1 }
        Ok ("pick language pack " + $want)
        $url = "https://open-vsx.org/api/MS-CEINTL/vscode-language-pack-zh-hans/" + $want + "/file/MS-CEINTL.vscode-language-pack-zh-hans-" + $want + ".vsix"
        Invoke-WebRequest -Uri $url -OutFile $vsix -TimeoutSec 120 -UseBasicParsing
        & $ideExe --install-extension $vsix --force | Out-Null
        Ok "language pack installed - restart the IDE"
        Warn "if the UI stays English: Ctrl+Shift+P -> Configure Display Language -> zh-cn"
    } catch { Warn ("language pack failed: " + $_.Exception.Message) }
}

function Patch-Ide403([string]$ideExe) {
    Step "IDE 403 patch"
    $main = Join-Path (Split-Path -Parent $ideExe) 'resources\app\out\main.js'
    if (-not (Test-Path $main)) { Warn "out/main.js not found, skip"; return }
    $edits = @(
        @{ o = 'const s=!!r||!i,o=await this._cloudCodeMainService.getUserAccountSettings(t)'; n = 'const s=!0,o=await this._cloudCodeMainService.getUserAccountSettings(t)' },
        @{ o = 'return t.errorCode&&XVa.includes(t.errorCode)?'; n = 'return t.errorCode&&(XVa.includes(t.errorCode)||t.errorCode===403)?' }
    )
    $txt = [System.IO.File]::ReadAllText($main)
    $applied = 0
    foreach ($e in $edits) {
        $cnt = ([regex]::Matches($txt, [regex]::Escape($e.o))).Count
        if ($cnt -eq 1) { $txt = $txt.Replace($e.o, $e.n); $applied++ }
        elseif ($cnt -eq 0) { Warn ("anchor not found (already patched?): " + $e.o.Substring(0,40)) }
        else { Warn ("anchor ambiguous: " + $e.o.Substring(0,40)) }
    }
    if ($applied -gt 0) {
        $bak = $main + ".bak-" + (Get-Date -Format "yyyyMMddHHmmss")
        Plan ("backup + write " + $main)
        Invoke-Act { Copy-Item $main $bak -Force; [System.IO.File]::WriteAllText($main, $txt, [System.Text.Encoding]::UTF8) }
        Ok ("patched " + $applied + " anchor(s); backup: " + $bak)
    } else { Warn "nothing patched" }
}

Write-Host "Antigravity Fucking Bat - deployer"
Write-Host ("mode: " + $(if ($DryRun) { "DRY RUN" } else { "APPLY" }))

Step "1. locate Antigravity shell (2.x)"
$shellExe = Find-AntigravityShell
if ($shellExe) { Ok $shellExe } else { Warn "Antigravity shell not found (fine if you only use the IDE)" }

Step "2. locate Antigravity IDE"
$ideExe = Find-AntigravityIde
if ($ideExe) { Ok $ideExe } else { Warn "Antigravity IDE not found" }

if (-not $shellExe -and -not $ideExe) { Bad "nothing found - install Antigravity first"; exit 1 }

Step "3. detect proxy port"
$port = Resolve-ProxyPort
if ($port -eq 0) { Bad "no local proxy port found - start your proxy client first"; exit 1 }
$proxyUrl = 'http://' + $ProxyHost + ':' + $port
Ok ("proxy = " + $proxyUrl)

if ($MoveShellTo -and $shellExe) {
    Step "4. move shell"
    $shellExe = Move-AppTo $shellExe $MoveShellTo
    Ok ("shell now: " + $shellExe)
}

$ldir = if ($LauncherDir) { $LauncherDir } else { Join-Path $env:LOCALAPPDATA "AntigravityLauncher" }
Step ("5. launchers in " + $ldir)
Invoke-Act { New-Item -ItemType Directory -Force -Path $ldir | Out-Null }

$shellBat = Join-Path $ldir "launch-antigravity.bat"
$ideBat   = Join-Path $ldir "launch-antigravity-ide.bat"

if ($shellExe -and ($Target -in @('auto','antigravity','both'))) {
    New-LauncherBat $shellExe $proxyUrl $shellBat "Antigravity shell"
    if (-not $NoShortcuts) {
        New-AppShortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Antigravity (Proxy).lnk') $shellBat $shellExe 'Antigravity via local proxy'
        New-AppShortcut (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Antigravity (Proxy).lnk') $shellBat $shellExe 'Antigravity via local proxy'
    }
}
if ($ideExe -and ($Target -in @('auto','ide','both'))) {
    New-LauncherBat $ideExe $proxyUrl $ideBat "Antigravity IDE"
    if (-not $NoShortcuts) {
        New-AppShortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Antigravity IDE (Proxy).lnk') $ideBat $ideExe 'Antigravity IDE via local proxy'
        New-AppShortcut (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Antigravity IDE (Proxy).lnk') $ideBat $ideExe 'Antigravity IDE via local proxy'
    }
}

if ($LanguagePack -and $ideExe) { Install-LanguagePack $ideExe }
if ($PatchIDE -and $ideExe) { PatchIDE403 $ideExe }

Step "done"
Write-Host ''
Write-Host "Next steps"
Write-Host "  1) keep the proxy client running on a US / JP / SG node (HK is blocked by Google)"
Write-Host "  2) start the app from the new shortcut, not from the original .exe"
Write-Host "  3) close every Antigravity process before restarting, or env vars are not inherited"
Write-Host "  4) verify %APPDATA%\Antigravity\logs\language_server.log"
Write-Host "     it must NOT contain Detected location: CN  or  i/o timeout"
if ($script:Fail -gt 0) { Write-Host ("finished with " + $script:Fail + " problem(s)"); exit 1 }
Write-Host "all good."
