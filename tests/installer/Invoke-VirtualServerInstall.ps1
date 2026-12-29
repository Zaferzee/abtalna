<#
.SYNOPSIS  Runs deploy\Install-CyberLMS.ps1 from the BUILT PACKAGE on a virtual Windows Server (see WindowsServerSim.ps1) and checks the result.
           Linux, PowerShell 7, root, PostgreSQL 16 cluster "16 main" installed, .NET 10. DESTRUCTIVE for this machine's test state:
           drops the database "cyberlms" and the roles cyberlms_owner / cyberlms_app / cyberlms_backup on the local cluster.
.EXAMPLE   pwsh tests/installer/Invoke-VirtualServerInstall.ps1 -PackageZip artifacts/cyberlms-....zip -SimRoot /srv/winsim2 -SecretsOut /root/sim-secrets.json
Scenarios (in order): E Windows sign-in on a workgroup server -> refused; D bad settings + unsigned prerequisite -> refused, nothing changed;
A full installation (Production profile, local database, PFX certificate, local sign-in, starter pack, SMTP, nightly backup);
B the same command again (idempotent); F wrong database administrator password -> clean stop, site keeps running; C update.
#>
param([Parameter(Mandatory)][string]$PackageZip, [string]$SimRoot = '/srv/winsim2', [string]$SecretsOut = '', [string]$HostName = 'lms.company.local')
$ErrorActionPreference = 'Stop'
$checks = New-Object System.Collections.Generic.List[object]
function Check([string]$what, [bool]$ok, [string]$detail = '') { $checks.Add([pscustomobject]@{ Check = $what; Result = $(if ($ok) { 'PASS' } else { 'FAIL' }); Detail = $detail }); Write-Host ("{0} {1} {2}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $what, $detail) -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' }) }
function Sh([string]$cmd) { $o = & bash -c "cd / && $cmd" 2>&1; return (@($o) -join "`n") }
function NewPw { 'Sim' + ([Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(18)) -replace '[+/=]', 'x') + '#9' }
function Sec([string]$p) { ConvertTo-SecureString $p -AsPlainText -Force }

# ------------------------------------------------------------------ machine preparation
if ((& id -u) -ne '0') { throw 'Run as root.' }
& pg_ctlcluster 16 main start 2>$null
Sh "sysctl -qw net.ipv4.ip_unprivileged_port_start=0" | Out-Null       # lets the unprivileged pool account bind 80/443, like http.sys does for IIS
& pkill -f 'CyberLms.Web.dll' 2>$null; Start-Sleep 1
"DROP DATABASE IF EXISTS cyberlms WITH (FORCE); DROP ROLE IF EXISTS cyberlms_app; DROP ROLE IF EXISTS cyberlms_owner; DROP ROLE IF EXISTS cyberlms_backup; ALTER SYSTEM RESET listen_addresses;" | & runuser -u postgres -- psql -q -X -d postgres 2>&1 | Out-Null
& pg_ctlcluster 16 main restart
if (Test-Path $SimRoot) { Remove-Item $SimRoot -Recurse -Force }
foreach ($d in 'Deploy', 'D/AppData', 'E/Backups', 'ProgramData', 'Windows', 'certs', 'pg/bin', 'inetpub') { New-Item -ItemType Directory -Force -Path (Join-Path $SimRoot $d) | Out-Null }
foreach ($t in @{ psql = '/usr/lib/postgresql/16/bin/psql'; pg_dump = '/usr/lib/postgresql/16/bin/pg_dump'; pg_restore = '/usr/lib/postgresql/16/bin/pg_restore' }.GetEnumerator()) { & ln -sf $t.Value (Join-Path $SimRoot "pg/bin/$($t.Key).exe") }
$env:SIM_ROOT = $SimRoot; $env:ProgramData = Join-Path $SimRoot 'ProgramData'; $env:SystemRoot = Join-Path $SimRoot 'Windows'; $env:COMPUTERNAME = 'LMS-SRV01'
$env:NO_PROXY = "$HostName,localhost,127.0.0.1"; $env:no_proxy = $env:NO_PROXY
if (-not (Sh "grep -c ' $HostName' /etc/hosts")) { Add-Content /etc/hosts "127.0.0.1 $HostName" }

# certificates: internal CA + site certificate (1 year) as a password-protected PFX, CA trusted by this "server"
$cd = Join-Path $SimRoot 'certs'; $pfxPw = NewPw
Sh "cd $cd && openssl req -x509 -newkey rsa:3072 -nodes -keyout ca.key -out ca.crt -days 400 -subj '/CN=Company Internal Root CA (SIM)' && openssl req -newkey rsa:2048 -nodes -keyout lms.key -out lms.csr -subj '/CN=$HostName' && printf 'subjectAltName=DNS:$HostName\nextendedKeyUsage=serverAuth\n' > ext.cnf && openssl x509 -req -in lms.csr -CA ca.crt -CAkey ca.key -CAcreateserial -out lms.crt -days 365 -extfile ext.cnf" | Out-Null
$env:PFXPW = $pfxPw; Sh "cd $cd && openssl pkcs12 -export -inkey lms.key -in lms.crt -certfile ca.crt -out lms.pfx -passout env:PFXPW" | Out-Null; Remove-Item Env:\PFXPW
Copy-Item "$cd/ca.crt" /usr/local/share/ca-certificates/cyberlms-sim-ca.crt -Force; Sh 'update-ca-certificates >/dev/null 2>&1' | Out-Null
Sh "certutil -d sql:`$HOME/.pki/nssdb -D -n 'CyberLMS SIM CA' 2>/dev/null; certutil -d sql:`$HOME/.pki/nssdb -A -t 'C,,' -n 'CyberLMS SIM CA' -i $cd/ca.crt" | Out-Null

# package -> C:\Deploy\<package>, prerequisite installers dropped into prereqs\ by the "infrastructure team"
Sh "cd $SimRoot/Deploy && unzip -q '$PackageZip'" | Out-Null
$pkg = (Get-ChildItem (Join-Path $SimRoot 'Deploy') -Directory | Select-Object -First 1).FullName
Set-Content (Join-Path $pkg 'prereqs/dotnet-hosting-10.0.1-win.exe') 'simulated installer' ; Set-Content (Join-Path $pkg 'prereqs/postgresql-16.6-1-windows-x64.exe') 'simulated installer'
Write-Host "Package: $pkg"

. (Join-Path $PSScriptRoot 'WindowsServerSim.ps1')
$installer = Join-Path $pkg 'Install-CyberLMS.ps1'
function Settings([hashtable]$over) {
    $s = [ordered]@{ Profile = 'Production'; HostName = $HostName; AuthMode = 'Local'; AllowedDomains = @('CORP'); FirstAdmin = 'CORP\first.admin'; LocalAdminUser = 'admin'
        CertificateSource = 'Pfx'; PfxPath = "$cd/lms.pfx"; CertThumbprint = ''
        AppPath = "$SimRoot/inetpub/cyberlms"; StoragePath = "$SimRoot/D/AppData/CyberLMS/Uploads"; LogPath = "$SimRoot/D/AppData/CyberLMS/Logs"; BackupPath = "$SimRoot/E/Backups/CyberLMS"; ToolsPath = "$SimRoot/ProgramData/CyberLMS/Tools"
        DatabaseMode = 'Local'; DbHost = 'localhost'; DbPort = 5432; DbSslMode = 'Disable'; DbAdminUser = 'postgres'; PgInstallDir = "$SimRoot/pg"; PgDataDir = "$SimRoot/D/PostgreSQL/16/data"; PgBin = ''
        StarterPack = $true; SmtpEnabled = $true; SmtpHost = 'mail.company.local'; SmtpPort = 25; SmtpSecurity = 'Auto'; SmtpSender = 'lms@company.local'; SmtpSenderName = 'منصة التوعية بالأمن السيبراني'; SmtpUsername = 'svc-lms-mail'
        ScheduleBackup = $true; BackupTime = '02:00'; BackupKeepDays = 30; DisplayTimeZone = 'Arab Standard Time'; IisFeatureSource = '' }
    foreach ($k in $over.Keys) { $s[$k] = $over[$k] }
    $lines = @('@{'); foreach ($k in $s.Keys) { $v = $s[$k]; if ($v -is [array]) { $lit = '@(' + (($v | ForEach-Object { "'$_'" }) -join ', ') + ')' } elseif ($v -is [bool]) { $lit = '$' + "$v".ToLower() } elseif ($v -is [int]) { $lit = "$v" } else { $lit = "'" + ($v -replace "'", "''") + "'" }; $lines += "    $k = $lit" }; $lines += '}'
    $f = Join-Path $SimRoot ('settings-{0}.psd1' -f [guid]::NewGuid().ToString('N').Substring(0, 6))
    [IO.File]::WriteAllText($f, ($lines -join "`n"), (New-Object Text.UTF8Encoding($false)))   # BOM-less UTF-8 with Arabic, like Notepad saves it
    return $f
}
$pw = @{ DbAdmin = NewPw; LocalAdmin = 'Admin#' + (NewPw); Smtp = NewPw; Pfx = $pfxPw }
function Secrets([hashtable]$over) { $h = @{}; foreach ($k in $pw.Keys) { $h[$k] = Sec $pw[$k] }; if ($over) { foreach ($k in $over.Keys) { $h[$k] = Sec $over[$k] } }; return $h }
function Run([string]$name, [string]$settings, [hashtable]$secrets, [switch]$Update) {
    $out = Join-Path $SimRoot "console-$name.txt"
    Write-Host "`n=================== scenario $name ===================" -ForegroundColor Cyan
    $a = @{ SettingsFile = $settings; Secrets = $secrets }; if ($Update) { $a.Update = $true }
    & $installer @a *>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $out | Out-Host
    return @{ Code = $LASTEXITCODE; Text = (Get-Content $out -Raw) }
}
function Health { try { (Invoke-WebRequest "https://$HostName/health" -UseBasicParsing -TimeoutSec 10).Content } catch { "error: $($_.Exception.Message)" } }
function DbRoles { (Sh "runuser -u postgres -- psql -X -Atc `"select string_agg(rolname, ',' order by rolname) from pg_roles where rolname in ('cyberlms_owner','cyberlms_app','cyberlms_backup')`"").Trim() }

# ------------------------------------------------------------------ E: Windows sign-in on a server that is not in a domain
$global:Sim.Os.PartOfDomain = $false
$r = Run 'E-windows-auth-workgroup' (Settings @{ AuthMode = 'Windows' }) (Secrets)
Check 'E: Windows sign-in on a workgroup server is refused' ($r.Code -eq 1 -and $r.Text -match 'needs a domain-joined server')
Check 'E: nothing changed (no IIS pool, no database roles)' ($global:Sim.Iis.Pools.Count -eq 0 -and -not (DbRoles))

# ------------------------------------------------------------------ D: bad settings and an unsigned prerequisite
$global:Sim.Unsigned = @('dotnet-hosting-10.0.1-win.exe')
$r = Run 'D-bad-settings' (Settings @{ HostName = 'lms_company'; StoragePath = "$SimRoot/inetpub/cyberlms/uploads"; CertificateSource = 'SelfSigned' }) (Secrets)
Check 'D: refused with exit code 1' ($r.Code -eq 1)
Check 'D: reports the invalid host name' ($r.Text -match "HostName 'lms_company' is not a valid DNS name")
Check 'D: reports storage inside the application folder' ($r.Text -match 'must be OUTSIDE the application folder')
Check 'D: refuses a self-signed certificate in Production' ($r.Text -match 'self-signed certificate is allowed only with Profile = Evaluation')
Check 'D: refuses the unsigned Hosting Bundle installer' ($r.Text -match 'not a valid Microsoft signature')
Check 'D: nothing changed' ($global:Sim.Iis.Pools.Count -eq 0 -and $global:Sim.Installers.Count -eq 0 -and -not (DbRoles) -and $r.Text -match 'nothing has been changed')
$global:Sim.Unsigned = @()

# ------------------------------------------------------------------ A: full installation
$settingsA = Settings @{}
$r = Run 'A-install' $settingsA (Secrets)
Check 'A: installer exit code 0' ($r.Code -eq 0) "exit $($r.Code)"
Check 'A: all 12 steps completed' ($r.Text -match '\[12/12\] Nightly backup' -and $r.Text -match 'INSTALLATION COMPLETE' -and $r.Text -notmatch '\[FAIL\]')
Check 'A: Hosting Bundle installed silently' (($global:Sim.Installers -join ';') -match 'dotnet-hosting-10.0.1-win.exe /install /quiet /norestart')
Check 'A: PostgreSQL installed silently (password via option file)' (($global:Sim.Installers -join ';') -match 'postgresql-16.6-1-windows-x64.exe --optionfile')
Check 'A: PostgreSQL listens on localhost only' ((Sh "runuser -u postgres -- psql -X -Atc 'show listen_addresses'").Trim() -eq 'localhost')
Check 'A: database roles' ((DbRoles) -eq 'cyberlms_app,cyberlms_backup,cyberlms_owner')
Check 'A: no role is superuser' ((Sh "runuser -u postgres -- psql -X -Atc `"select count(*) from pg_roles where rolname in ('cyberlms_owner','cyberlms_app','cyberlms_backup') and (rolsuper or rolcreatedb or rolcreaterole)`"").Trim() -eq '0')
Check 'A: backup role is read-only (pg_read_all_data, no write)' ((Sh "runuser -u postgres -- psql -X -Atc `"select pg_has_role('cyberlms_backup','pg_read_all_data','member') and not pg_has_role('cyberlms_backup','pg_write_all_data','member')`"").Trim() -eq 't')
Check 'A: /health over HTTPS (internal CA) = healthy' ((Health) -match '"healthy"')
$cfgPath = "$SimRoot/inetpub/cyberlms/appsettings.Production.json"; $cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json
Check 'A: configuration uses cyberlms_app, AutoMigrate false, Local sign-in' ($cfg.ConnectionStrings.Default -match 'Username=cyberlms_app;' -and $cfg.Database.AutoMigrate -eq $false -and $cfg.Authentication.Mode -eq 'Local')
Check 'A: Arabic SMTP sender name preserved (BOM-less UTF-8 settings file)' ($cfg.Smtp.SenderName -eq 'منصة التوعية بالأمن السيبراني')
Check 'A: configuration file root:apppool 640' ((Sh "stat -c '%U:%G %a' $cfgPath").Trim() -eq 'root:apppool 640')
$owners = @((Sh "ps -C dotnet -o user=,args= | grep CyberLms.Web.dll | awk '{print `$1}' | sort -u") -split "`n" | Where-Object { $_ })
Check 'A: the site process runs as the pool account' (($owners -join ',') -eq 'apppool') ($owners -join ',')
Check 'A: pool account cannot write the application folder' ((Sh "runuser -u apppool -- touch $SimRoot/inetpub/cyberlms/x 2>&1; echo rc=`$?") -match 'rc=1')
Check 'A: pool account cannot read backups' ((Sh "runuser -u apppool -- ls $SimRoot/E/Backups/CyberLMS 2>&1; echo rc=`$?") -match 'rc=2')
Check 'A: IIS auth for Local mode (anonymous on, Windows off)' ($global:Sim.Iis.Config['CyberLMS|system.webServer/security/authentication/anonymousAuthentication|enabled'] -eq $true -and $global:Sim.Iis.Config['CyberLMS|system.webServer/security/authentication/windowsAuthentication|enabled'] -eq $false)
Check 'A: pool No Managed Code, 64-bit, AlwaysRunning' ($global:Sim.Iis.Pools['CyberLMS'].Props['managedRuntimeVersion'] -eq '' -and $global:Sim.Iis.Pools['CyberLMS'].Props['enable32BitAppOnWin64'] -eq $false -and $global:Sim.Iis.Pools['CyberLMS'].Props['startMode'] -eq 'AlwaysRunning')
Check 'A: 03-Verify-Deployment all PASS' ($r.Text -match '\d+ checks, 0 FAILED')
$bk = @(Get-ChildItem "$SimRoot/E/Backups/CyberLMS" -Directory)
Check 'A: first backup taken (dump readable, checksums)' ($bk.Count -eq 1 -and (Test-Path "$($bk[0].FullName)/cyberlms.dump") -and (Test-Path "$($bk[0].FullName)/SHA256SUMS.txt") -and (Sh "/usr/lib/postgresql/16/bin/pg_restore --list $($bk[0].FullName)/cyberlms.dump | grep -c 'TABLE DATA'") -gt 10)
$task = $global:Sim.Tasks['CyberLMS Nightly Backup']
Check 'A: nightly backup task registered as SYSTEM at 02:00' ($task -and $task.User -eq 'NT AUTHORITY\SYSTEM' -and $task.At -eq '02:00')
# run the task exactly as Task Scheduler would (new process, recorded arguments)
Start-Sleep -Seconds 1
$taskCmd = ". '$PSScriptRoot/WindowsServerSim.ps1'; & '$($task.Script)' $($task.Args)"
$tr = & pwsh -NoProfile -Command $taskCmd 2>&1 | Out-String
Check 'A: scheduled task command runs and backs up' ($tr -match 'BACKUP OK' -and @(Get-ChildItem "$SimRoot/E/Backups/CyberLMS" -Directory).Count -eq 2) ($tr.Trim().Split("`n")[-1])
# two backups in the same second must never share (overwrite) a folder: occupy the stamps of the next seconds, then back up
$occupied = @(0..8 | ForEach-Object { (Get-Date).AddSeconds($_).ToString('yyyyMMdd_HHmmss') } | Where-Object { -not (Test-Path "$SimRoot/E/Backups/CyberLMS/$_") }); foreach ($o in $occupied) { New-Item -ItemType Directory -Path "$SimRoot/E/Backups/CyberLMS/$o" -Force | Out-Null }
$tr2 = & pwsh -NoProfile -Command $taskCmd 2>&1 | Out-String
$newDir = if ($tr2 -match 'BACKUP OK: (\S+)') { Split-Path $Matches[1] -Leaf } else { '' }
Check 'A: a backup never reuses an existing folder (same-second collision)' ($newDir -match '^\d{8}_\d{6}_\d+$' -and -not (@($occupied | Where-Object { @(Get-ChildItem "$SimRoot/E/Backups/CyberLMS/$_").Count -gt 0 }).Count)) $newDir
foreach ($o in $occupied) { Remove-Item "$SimRoot/E/Backups/CyberLMS/$o" -Recurse -Force -ErrorAction SilentlyContinue }
$ownerPw = ''; if ($r.Text -match 'cyberlms_owner password : (\S+)') { $ownerPw = $Matches[1] }
Check 'A: owner password displayed once on the console' ($ownerPw.Length -ge 16)
$appPw = ''; if ($cfg.ConnectionStrings.Default -match 'Password=([^;]+);') { $appPw = $Matches[1] }
$bkPw = ((Get-Content "$SimRoot/Windows/System32/config/systemprofile/AppData/Roaming/postgresql/pgpass.conf" | Select-Object -Last 1) -split ':')[-1]
# secrets must appear nowhere except: config file (app), pgpass (backup), console one-time display (owner)
$scan = @("$SimRoot/ProgramData", "$SimRoot/D/AppData/CyberLMS/Logs", "$SimRoot/E/Backups", "$SimRoot/iis-w3wp.log", "$SimRoot/iis-w3wp.log.err") + @(Get-ChildItem $SimRoot -Filter 'console-*.txt' | ForEach-Object FullName)
$leaks = @()
foreach ($s in @{ DbAdmin = $pw.DbAdmin; LocalAdmin = $pw.LocalAdmin; Smtp = $pw.Smtp; Pfx = $pw.Pfx; App = $appPw; Backup = $bkPw; Owner = $ownerPw }.GetEnumerator()) {
    if ("$($s.Value)".Length -lt 8) { $leaks += "$($s.Key): secret not captured, cannot scan"; continue }
    foreach ($p in $scan) {
        if (-not (Test-Path $p)) { continue }
        $hits = Sh "grep -rlF -- '$($s.Value)' '$p' 2>/dev/null"
        foreach ($h in ($hits -split "`n" | Where-Object { $_ })) {
            $allowed = ($s.Key -eq 'Owner' -and $h -like '*console-A-install.txt') -or ($h -like '*appsettings.Production.json' -and $s.Key -in 'App', 'Smtp') -or ($h -like '*pgpass.conf' -and $s.Key -eq 'Backup')
            if (-not $allowed) { $leaks += "$($s.Key) in $h" }
        }
    }
}
Check 'A: no password in logs, console output, backups, tools or settings copies' ($leaks.Count -eq 0) ($leaks -join '; ')
Check 'A: SMTP password stored only in the protected configuration' ($cfg.Smtp.Password -eq $pw.Smtp)
Check 'A: install log present' (@(Get-ChildItem "$SimRoot/ProgramData/CyberLMS/install" -Filter 'install-*.log').Count -ge 1)

# ------------------------------------------------------------------ B: same command again
$r = Run 'B-rerun' $settingsA (Secrets)
Check 'B: re-run exit code 0' ($r.Code -eq 0) "exit $($r.Code)"
Check 'B: existing configuration kept' ($r.Text -match 'Kept the existing' -and (Get-Content $cfgPath -Raw | ConvertFrom-Json).ConnectionStrings.Default -eq $cfg.ConnectionStrings.Default)
Check 'B: starter pack not installed twice' ($r.Text -match 'already installed; nothing was changed')
Check 'B: no new owner password displayed' ($r.Text -notmatch 'ONE-TIME DISPLAY')
Check 'B: still healthy' ((Health) -match '"healthy"')

# ------------------------------------------------------------------ F: wrong database administrator password
$r = Run 'F-wrong-db-password' $settingsA (Secrets @{ DbAdmin = 'Wrong#Password123456' })
Check 'F: stops with exit code 1' ($r.Code -eq 1)
Check 'F: clear message (authentication failed), password not echoed' ($r.Text -match 'password authentication failed' -and $r.Text -notmatch 'Wrong#Password123456')
Check 'F: site keeps running' ((Health) -match '"healthy"')

# ------------------------------------------------------------------ C: update with a newer package
$before = @(Get-ChildItem "$SimRoot/E/Backups/CyberLMS" -Directory).Count
$r = Run 'C-update' $settingsA (Secrets) -Update
Check 'C: update exit code 0' ($r.Code -eq 0) "exit $($r.Code)"
Check 'C: backup taken before the update' (@(Get-ChildItem "$SimRoot/E/Backups/CyberLMS" -Directory).Count -eq $before + 1 -and $r.Text -match 'Backup taken')
Check 'C: configuration kept, verification passed, healthy' ($r.Text -match 'UPDATE COMPLETE' -and $r.Text -match '\d+ checks, 0 FAILED' -and (Health) -match '"healthy"' -and (Get-Content $cfgPath -Raw | ConvertFrom-Json).ConnectionStrings.Default -eq $cfg.ConnectionStrings.Default)

# ------------------------------------------------------------------ G: database prepared by the DBA (new web server, existing database)
Stop-SimHost; $global:Sim.Iis = @{ Pools = @{}; Sites = @{}; Config = @{} }; $global:Sim.Tasks = @{}
Remove-Item "$SimRoot/inetpub/cyberlms" -Recurse -Force
$settingsG = Settings @{ DatabaseMode = 'Prepared'; PgBin = "$SimRoot/pg/bin"; StarterPack = $false; ScheduleBackup = $false }
$r = Run 'G-prepared-db' $settingsG (Secrets @{ AppDb = $appPw })
Check 'G: Prepared database: exit code 0' ($r.Code -eq 0) "exit $($r.Code)"
Check 'G: checks the prepared database as cyberlms_app, no DDL' ($r.Text -match 'Prepared database reachable as cyberlms_app and current' -and $r.Text -notmatch 'Schema applied')
Check 'G: verification passed and healthy' ($r.Text -match '\d+ checks, 0 FAILED' -and (Health) -match '"healthy"')
Check 'G: wrong cyberlms_app password is refused' ((Run 'G2-prepared-wrong' $settingsG (Secrets @{ AppDb = 'Wrong#Password123456' })).Text -match 'Cannot connect as cyberlms_app')

if ($SecretsOut) { @{ LocalAdminUser = 'admin'; LocalAdminPassword = $pw.LocalAdmin } | ConvertTo-Json | Set-Content $SecretsOut; & chmod 600 $SecretsOut }
Write-Host ''
$checks | Format-Table -AutoSize | Out-String -Width 220 | Write-Host
$fail = @($checks | Where-Object Result -eq 'FAIL').Count
Write-Host ("{0} checks, {1} failed" -f $checks.Count, $fail) -ForegroundColor $(if ($fail) { 'Red' } else { 'Green' })
exit $fail
