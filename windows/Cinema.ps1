param([switch]$Stop, [switch]$Terminal)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$distro = if ($env:CINEMA_DISTRO) { $env:CINEMA_DISTRO } else { 'Ubuntu-24.04' }
if ($distro -notmatch '^[A-Za-z0-9._-]+$') { throw 'Invalid CINEMA_DISTRO' }
if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    throw 'Install Windows Subsystem for Linux (WSL2) and Ubuntu 24.04. See docs/windows.md.'
}
$available = @(wsl.exe --list --quiet | ForEach-Object { ($_ -replace "\x00","").Trim() })
if ($available -notcontains $distro) {
    Write-Host "WSL distribution $distro is missing. Run in Administrator PowerShell:"
    Write-Host "wsl --install -d $distro"
    if ($Stop -or (Read-Host 'Start WSL installation now? [y/N]') -ne 'y') { exit 1 }
    & wsl.exe --install -d $distro
    Write-Host 'Complete Linux setup, reboot if prompted and run Cinema.cmd again.'
    exit 1
}
$argsWSL = @('--distribution',$distro,'--cd',$root,'--exec','bash','windows/run.sh')
if ($Stop) {
    & wsl.exe @argsWSL stop
    exit $LASTEXITCODE
}
& wsl.exe @argsWSL up
if ($LASTEXITCODE) { throw 'Startup failed. See the output above and docs/windows.md.' }
Write-Host 'Ready. https://localhost:8443'
Start-Process 'https://localhost:8443'
if ($Terminal) {
    & wsl.exe @argsWSL shell
    exit $LASTEXITCODE
}
