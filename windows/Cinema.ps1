param([switch]$Stop,[switch]$Terminal,[switch]$NoBrowser)
$ErrorActionPreference='Stop'
$vm='cinema-check-01a2804e'
$vb=Join-Path $env:ProgramFiles 'Oracle\VirtualBox\VBoxManage.exe'
$info=& $vb showvminfo $vm --machinereadable
$cfg=($info | Where-Object { $_ -like 'CfgFile=*' }) -replace '^CfgFile="|"$',''
if (!$cfg) { throw 'Prepared VM not found. See docs/windows.md for WSL installation.' }
$dir=Split-Path (Split-Path $cfg)
Set-Location -LiteralPath $dir
if (!(Test-Path cinema-key)) { throw 'Missing local VM key. See docs/windows.md.' }
$opt=@('-p','22617','-i','cinema-key','-o','UserKnownHostsFile=known_hosts','-o','StrictHostKeyChecking=yes','-o','BatchMode=yes','-o','ConnectTimeout=5')
$hostName='debian@127.0.0.1'
if ($Stop) {
    if ($info -contains 'VMState="running"') {
        ssh @opt $hostName 'cd project && sudo make down && sudo poweroff'
    }
    exit
}
if ($info -notcontains 'VMState="running"') {
    & $vb startvm $vm --type headless
    if ($LASTEXITCODE) {throw 'Could not start VirtualBox'}
}
Write-Host 'Waiting for Debian and Docker...'
for ($i=0;$i -lt 55;$i++){
    ssh @opt $hostName 'sudo docker info >/dev/null 2>&1'
    if ($LASTEXITCODE -eq 0) {break}
    Start-Sleep 3
}
if ($LASTEXITCODE){throw 'SSH or Docker is unavailable'}
$count=ssh @opt $hostName 'cd project && sudo docker compose ps --status running -q | wc -l'
if ([int]$count -lt 29) {
    ssh @opt $hostName 'cd project && sudo make start && sudo make fw-apply'
    if ($LASTEXITCODE) {throw 'Startup failed. See the messages above.'}
}
$pin=ssh @opt $hostName 'openssl x509 -in project/tls/server.crt -pubkey -noout | openssl pkey -pubin -outform DER | openssl dgst -sha256 -binary | openssl base64'
if ($pin -notmatch '^[A-Za-z0-9+/]{43}=$'){throw 'Cannot check server certificate'}
$ports=@(8443,3000,9090,9093,5601,7000,15672)
$forward=@('-N','-o','ExitOnForwardFailure=yes','-o','ServerAliveInterval=20')
foreach($p in $ports){$forward+=@('-L',"127.0.0.1:$($p):127.0.0.1:$p")}
function Test-CinemaGateway {
    $tcp=[Net.Sockets.TcpClient]::new()
    try {
        $tcp.Connect('127.0.0.1',8443)
        $ssl=[Net.Security.SslStream]::new($tcp.GetStream(),$false,({param($a,$cert,$chain,$errors) [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($cert.GetRawCertData())).Replace('-','') -eq $fingerprint}.GetNewClosure()))
        $ssl.AuthenticateAsClient('localhost')
        return $true
    } catch {return $false} finally {$tcp.Dispose()}
}
$fingerprint=(ssh @opt $hostName 'openssl x509 -in project/tls/server.crt -noout -fingerprint -sha256').Split('=')[-1].Replace(':','')
if (!(Test-CinemaGateway)) {
    $proc=Start-Process -FilePath 'ssh.exe' -ArgumentList ($opt+$forward+@($hostName)) -WorkingDirectory $dir -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 2
    if ($proc.HasExited -or !(Test-CinemaGateway)) {throw 'Port forwarding failed. Close any old Cinema terminal and check ports 8443, 3000, 9090, 9093, 5601, 7000 and 15672.'}
}
Write-Host 'Ready: https://127.0.0.1:8443/  Login: admin@cinema.local'
if (!$NoBrowser) {
    $browser=@("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","$([Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))\Microsoft\Edge\Application\msedge.exe") | Where-Object {Test-Path $_} | Select-Object -First 1
    if (!$browser) {throw 'Open https://127.0.0.1:8443/ manually'}
    $profile=Join-Path $dir ('preview-'+$fingerprint.Substring(0,12))
    Start-Process -FilePath $browser -ArgumentList @("--user-data-dir=""$profile""",'--no-first-run','--no-default-browser-check',"--ignore-certificate-errors-spki-list=$pin",'https://127.0.0.1:8443/')
}
if ($Terminal) {
    Write-Host 'For the local password run: sudo grep ^ADMIN_PASSWORD= .env'
    ssh @opt -t $hostName 'cd project && exec bash -i'
}
