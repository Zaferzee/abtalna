<#
.SYNOPSIS
  CyberLMS unified offline installer for Windows Server 2019/2022 (physical or virtual, no internet needed).
  One command installs or updates everything, in order, and stops at the first problem with a clear message:
    1 pre-flight checks       5 database (roles, schema, grants, verification)    9  IIS site (pool, binding, auth, permissions)
    2 IIS features            6 certificate                                       10 first start outside IIS (+ first admin, starter pack)
    3 .NET Hosting Bundle     7 folders                                           11 start the site + full verification
    4 PostgreSQL              8 configuration file                                12 nightly backup (+ first backup now)
  Every step checks before it acts, so the installer can be run again after fixing a problem.

.EXAMPLE  Fresh installation (interactive: asks for the passwords it needs)
  .\Install-CyberLMS.ps1 -SettingsFile .\install.settings.psd1

.EXAMPLE  Update an installed server with a newer package (backup, schema, files, verification)
  .\Install-CyberLMS.ps1 -SettingsFile C:\ProgramData\CyberLMS\install.settings.psd1 -Update

.NOTES
  Run as Administrator from the unzipped package folder. Prerequisite installers go into .\prereqs (see prereqs\README.txt).
  No password is written to the settings file, the log, the console or any command line. The generated database owner
  password is shown ONCE at the end, for your password vault.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$SettingsFile,
    [switch]$Update,
    [switch]$ReconfigureSettings,     # rewrite appsettings.Production.json even if it exists (a new application password is set)
    [hashtable]$Secrets               # automation only: SecureString values keyed DbAdmin, AppDb, OwnerDb, Pfx, LocalAdmin, Smtp
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$PackageDir = $PSScriptRoot
Import-Module (Join-Path $PackageDir 'CyberLmsSetup.psm1') -Force -DisableNameChecking

$Pool = 'CyberLMS'; $Site = 'CyberLMS'; $DbName = 'cyberlms'
$StateDir = Join-Path $env:ProgramData 'CyberLMS'
if (-not $env:ProgramData) { $StateDir = Join-Path ([IO.Path]::GetTempPath()) 'CyberLMS' }
$log = Start-SetupLog (Join-Path $StateDir 'install')
$results = New-Object System.Collections.Generic.List[object]
$notes = New-Object System.Collections.Generic.List[string]
$generatedOwner = $null

function Step([int]$n, [string]$title, [scriptblock]$body) {
    Write-Log ('[{0,2}/12] {1}' -f $n, $title) STEP
    try { & $body; $results.Add([pscustomobject]@{ Step = $n; Title = $title; Result = 'OK' }) }
    catch {
        $results.Add([pscustomobject]@{ Step = $n; Title = $title; Result = 'FAILED' })
        Write-Log $_.Exception.Message FAIL
        Write-Log "Stopped at step $n. Fix the problem above and run the same command again (completed steps are re-checked, not repeated). Log: $log" FAIL
        exit 1
    }
}
function Fail([string]$m) { throw $m }
function Secret([string]$key, [string]$prompt, [switch]$Confirm, [int]$MinLength = 12, [switch]$DbSafe, [switch]$AllowEmpty) {
    if ($Secrets) {
        # automation: never prompt; an optional secret that is not supplied means "generate / leave empty"
        if ($Secrets.ContainsKey($key)) { return $Secrets[$key] }
        if ($AllowEmpty) { return $null }
        Fail "Secret '$key' was not supplied in -Secrets ($prompt)."
    }
    return (Read-Secret -Prompt $prompt -Confirm:$Confirm -MinLength $MinLength -DbSafe:$DbSafe -AllowEmpty:$AllowEmpty)
}

# ------------------------------------------------------------------ settings
# Read as UTF-8 whatever the editor did (Notepad saves UTF-8 without BOM; Windows PowerShell 5.1 would read that as ANSI)
if (-not (Test-Path $SettingsFile)) { Write-Log "Settings file not found: $SettingsFile (copy install.settings.sample.psd1 and edit it)" FAIL; exit 1 }
$tmpSettings = Join-Path ([IO.Path]::GetTempPath()) ('cyberlms-settings-{0}.psd1' -f [guid]::NewGuid().ToString('N'))
try {
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path $SettingsFile).Path)
    $text = (New-Object System.Text.UTF8Encoding($false, $true)).GetString($bytes).TrimStart([char]0xFEFF)
    [IO.File]::WriteAllText($tmpSettings, $text, (New-Object System.Text.UTF8Encoding($true)))
    $S = Import-PowerShellDataFile -Path $tmpSettings
} catch { Write-Log "Cannot read the settings file: $($_.Exception.Message)" FAIL; exit 1 }
finally { Remove-Item $tmpSettings -Force -ErrorAction SilentlyContinue }

$required = 'Profile','HostName','AuthMode','AppPath','StoragePath','LogPath','BackupPath','ToolsPath','DatabaseMode','DbHost','DbPort','CertificateSource'
foreach ($k in $required) { if (-not $S.ContainsKey($k) -or "$($S[$k])" -eq '') { Write-Log "Setting '$k' is missing in $SettingsFile" FAIL; exit 1 } }
function Opt([string]$k, $default) { if ($S.ContainsKey($k) -and $null -ne $S[$k] -and "$($S[$k])" -ne '') { return $S[$k] } else { return $default } }
$Profile_ = $S.Profile; $HostName = $S.HostName.ToLowerInvariant(); $AuthMode = $S.AuthMode
$AppPath = $S.AppPath; $StoragePath = $S.StoragePath; $LogPath = $S.LogPath; $BackupPath = $S.BackupPath; $ToolsPath = $S.ToolsPath
$DbMode = $S.DatabaseMode; $DbHost = $S.DbHost; $DbPort = [int]$S.DbPort; $DbSsl = Opt 'DbSslMode' 'Prefer'; $DbAdminUser = Opt 'DbAdminUser' 'postgres'
$PgBin = Get-PgBin (Opt 'PgBin' '')
Write-Log ("Package: {0}  Settings: {1}  Mode: {2}" -f $PackageDir, $SettingsFile, $(if ($Update) { 'UPDATE' } else { 'INSTALL' }))
if (Test-Path (Join-Path $PackageDir 'VERSION.txt')) { Get-Content (Join-Path $PackageDir 'VERSION.txt') | ForEach-Object { Write-Log "  $_" } }

$dbAdminPw = $null
function DbAdmin { if (-not $script:dbAdminPw) { $script:dbAdminPw = Secret 'DbAdmin' "PostgreSQL administrator password ($DbAdminUser@$DbHost)" -MinLength 8 }; return $script:dbAdminPw }
function AdminSql([string[]]$commands, [string]$db = 'postgres', [switch]$Tuples) {
    $r = Invoke-Psql -PgBin $PgBin -DbHost $DbHost -Port $DbPort -User $DbAdminUser -Password (DbAdmin) -Database $db -SslMode $DbSsl -Commands $commands -TuplesOnly:$Tuples
    if ($r.ExitCode -ne 0) { Fail ("psql failed: " + ($r.Output -join ' | ')) }
    return $r.Output
}
function AdminSqlFileAsOwner([string]$file) {
    # runs the script as cyberlms_owner (SET ROLE) so that every object stays owned by the owner role, without needing its password
    $r = Invoke-Psql -PgBin $PgBin -DbHost $DbHost -Port $DbPort -User $DbAdminUser -Password (DbAdmin) -Database $DbName -SslMode $DbSsl -Commands @('SET ROLE cyberlms_owner') -File $file
    if ($r.ExitCode -ne 0) { Fail ("psql failed on $(Split-Path $file -Leaf): " + (($r.Output | Select-Object -Last 5) -join ' | ')) }
}

# ================================================================== 1. pre-flight
Step 1 'Pre-flight checks' {
    $errors = New-Object System.Collections.Generic.List[string]; $warn = New-Object System.Collections.Generic.List[string]
    if (-not (Test-Administrator)) { $errors.Add('Run this script in an elevated PowerShell (Run as Administrator).') }
    if ($PSVersionTable.PSVersion.Major -lt 5) { $errors.Add("PowerShell 5.1 or newer is required (found $($PSVersionTable.PSVersion)).") }
    $os = Get-OsInfo
    Write-Log ("Server: {0} {1} (build {2}), {3} logical CPUs, {4} GB RAM, domain: {5}" -f $os.ComputerName, $os.Caption, $os.Build, $os.LogicalProcessors, $os.MemoryGB, $(if ($os.PartOfDomain) { $os.Domain } else { 'none (workgroup)' }))
    if (-not $os.IsServer) { $errors.Add('Windows Server is required (this is a client edition of Windows).') }
    if ($os.Build -lt 17763) { $errors.Add("Windows Server 2019 (build 17763) or newer is required (found build $($os.Build)).") }
    if (-not $os.Is64Bit) { $errors.Add('A 64-bit operating system is required.') }
    if ($os.MemoryGB -lt 4) { $warn.Add("Only $($os.MemoryGB) GB RAM; 8 GB or more is recommended.") }
    if ($os.LogicalProcessors -lt 2) { $warn.Add('Only one CPU; 4 vCPU are recommended.') }

    if ($Profile_ -notin 'Production','Evaluation') { $errors.Add("Profile must be Production or Evaluation (found '$Profile_').") }
    if ($AuthMode -notin 'Windows','Local','Both') { $errors.Add("AuthMode must be Windows, Local or Both (found '$AuthMode').") }
    if ($DbMode -notin 'Local','Remote','Prepared') { $errors.Add("DatabaseMode must be Local, Remote or Prepared (found '$DbMode').") }
    if ($HostName -notmatch '^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9-]{2,63}$') { $errors.Add("HostName '$HostName' is not a valid DNS name (use the full name, e.g. lms.company.local).") }
    if ($AuthMode -ne 'Local') {
        if (-not $os.PartOfDomain) { $errors.Add("AuthMode $AuthMode needs a domain-joined server. Join the domain, or use AuthMode = 'Local'.") }
        $doms = @(Opt 'AllowedDomains' @())
        if ($doms.Count -eq 0) { $errors.Add('AllowedDomains is empty.') }
        if ((Opt 'FirstAdmin' '') -notmatch '^[A-Za-z0-9._-]+\\[A-Za-z0-9._$-]+$') { $errors.Add("FirstAdmin must look like DOMAIN\user (found '$(Opt 'FirstAdmin' '')').") }
        elseif ($doms -notcontains ((Opt 'FirstAdmin' '').Split('\')[0])) { $errors.Add('The domain of FirstAdmin is not in AllowedDomains.') }
    }
    if ($AuthMode -ne 'Windows' -and (Opt 'LocalAdminUser' '') -notmatch '^[A-Za-z0-9._-]{3,64}$') { $errors.Add('LocalAdminUser must be 3-64 letters, digits, dot, dash or underscore.') }
    if ($Profile_ -eq 'Production' -and $S.CertificateSource -eq 'SelfSigned') { $errors.Add('A self-signed certificate is allowed only with Profile = Evaluation. Use a certificate from your internal CA.') }
    if ($S.CertificateSource -notin 'Pfx','Thumbprint','SelfSigned') { $errors.Add('CertificateSource must be Pfx, Thumbprint or SelfSigned.') }
    if ($S.CertificateSource -eq 'Pfx' -and -not (Test-Path (Opt 'PfxPath' '?'))) { $errors.Add("PfxPath not found: $(Opt 'PfxPath' '')") }
    if ($S.CertificateSource -eq 'Thumbprint' -and (Opt 'CertThumbprint' '') -notmatch '^[0-9A-Fa-f]{40}$') { $errors.Add('CertThumbprint must be 40 hexadecimal characters.') }

    foreach ($p in $AppPath, $StoragePath, $LogPath, $BackupPath, $ToolsPath) { if (-not [IO.Path]::IsPathRooted($p)) { $errors.Add("Path must be absolute: $p") } }
    foreach ($p in $StoragePath, $LogPath, $BackupPath) { if ($p.TrimEnd('\','/').StartsWith($AppPath.TrimEnd('\','/'), [StringComparison]::OrdinalIgnoreCase)) { $errors.Add("$p must be OUTSIDE the application folder $AppPath.") } }
    foreach ($p in $AppPath, $StoragePath, $LogPath, $BackupPath) {
        $free = Get-DriveFreeGB $p
        if ($free -lt 0) { $errors.Add("Drive of $p does not exist.") } elseif ($free -lt 5) { $errors.Add("Less than 5 GB free on the drive of $p ($free GB).") } elseif ($free -lt 20) { $warn.Add("Only $free GB free on the drive of $p.") }
    }
    if ($BackupPath.Substring(0, [Math]::Min(2, $BackupPath.Length)) -eq $StoragePath.Substring(0, [Math]::Min(2, $StoragePath.Length))) { $warn.Add('Backups are on the same drive as the data; copy them off the server as well.') }

    $bad = @(Test-PackageIntegrity $PackageDir)
    if ($bad.Count -gt 0) { $errors.Add('Package integrity check FAILED (re-copy the package): ' + (($bad | Select-Object -First 5) -join '; ')) } else { Write-Log 'Package integrity (SHA256SUMS.txt): OK' OK }
    foreach ($f in 'app\CyberLms.Web.dll','app\web.config','sql\01-create-roles-and-database.sql','sql\02-migrate.sql','sql\03-grants.sql','02-Deploy-Site.ps1','03-Verify-Deployment.ps1','Backup.ps1') {
        if (-not (Test-Path (Join-Path $PackageDir $f))) { $errors.Add("Package file missing: $f") }
    }

    # prerequisite installers (only those this server still needs)
    $prereq = Join-Path $PackageDir 'prereqs'
    if (-not (Test-AspNetCoreRuntime 10)) {
        $hb = Find-Prerequisite $prereq @('dotnet-hosting-10.*-win.exe')
        if (-not $hb) { $errors.Add('prereqs\dotnet-hosting-10.0.x-win.exe is missing (ASP.NET Core 10 Hosting Bundle, from dotnet.microsoft.com).') }
        else { $sig = Get-FileSigner $hb; if (-not $sig.Valid -or $sig.Subject -notmatch 'O=Microsoft Corporation') { $errors.Add("$(Split-Path $hb -Leaf): signature is not a valid Microsoft signature ($($sig.Status)).") } else { Write-Log "Hosting Bundle installer found and signed by Microsoft: $(Split-Path $hb -Leaf)" OK } }
    } else { Write-Log 'ASP.NET Core 10 runtime already installed.' OK }
    if (-not $PgBin) {
        $pg = Find-Prerequisite $prereq @('postgresql-1[6-9]*-windows-x64.exe', 'postgresql-*-windows-x64.exe')
        if (-not $pg) { $errors.Add('PostgreSQL is not installed and prereqs\postgresql-16.x-windows-x64.exe is missing (needed for the server, or for the client tools psql/pg_dump).') }
        else { $sig = Get-FileSigner $pg; if (-not $sig.Valid -or $sig.Subject -notmatch 'EnterpriseDB') { $errors.Add("$(Split-Path $pg -Leaf): signature is not a valid EnterpriseDB signature ($($sig.Status)).") } else { Write-Log "PostgreSQL installer found and signed by EnterpriseDB: $(Split-Path $pg -Leaf)" OK } }
    }

    # name resolution and ports
    $addrs = @(Resolve-HostAddresses $HostName)
    if ($addrs.Count -eq 0) { $warn.Add("DNS: $HostName does not resolve yet. Ask the network team for the record (users need it); the verification step needs it too.") }
    else { $local = Get-LocalAddresses; if (-not ($addrs | Where-Object { $local -contains $_ })) { $warn.Add("DNS: $HostName resolves to $($addrs -join ', '), which is not this server.") } }
    foreach ($port in 80, 443) { $own = Get-PortListeners $port | Where-Object { $_ -ne 4 }; if ($own) { $errors.Add("Port $port is used by another program (process id $($own -join ', ')), not IIS.") } }
    if (Test-PendingReboot) { $warn.Add('Windows reports a pending restart. Restart the server first if an installation step fails.') }

    foreach ($w in $warn) { Write-Log $w WARN }
    if ($errors.Count -gt 0) { foreach ($e in $errors) { Write-Log $e FAIL }; Fail "$($errors.Count) pre-flight problem(s) - nothing has been changed on this server." }
    Write-Log 'Pre-flight checks passed.' OK
}

if ($Update) {
    # ============================================================== UPDATE PATH
    Step 2 'Backup before update' {
        $task = Join-Path $ToolsPath 'Backup.ps1'
        $pgpass = Join-Path $env:SystemRoot 'System32\config\systemprofile\AppData\Roaming\postgresql\pgpass.conf'
        if ((Test-Path $task) -and (Test-Path $pgpass)) {
            & $task -Dest $BackupPath -DbHost $DbHost -DbPort $DbPort -Database $DbName -PgUser 'cyberlms_backup' -PgPassFile $pgpass -PgBin $PgBin -StoragePath $StoragePath -AppPath $AppPath -KeepDays ([int](Opt 'BackupKeepDays' 30))
            Write-Log 'Backup taken.' OK
        } else { Fail 'No configured backup found (Backup.ps1 + backup password file). Take a backup manually with Backup.ps1 first, then re-run.' }
    }
    Step 3 'Application files (site offline during the copy)' {
        & (Join-Path $PackageDir '02-Deploy-Site.ps1') -PackageDir $PackageDir -HostName $HostName -CertThumbprint (Get-WebBinding -Name $Site -Protocol https | Select-Object -First 1).certificateHash `
            -StoragePath $StoragePath -LogPath $LogPath -AppPath $AppPath -SiteName $Site -PoolName $Pool -AuthMode $AuthMode -Update -SkipStart
        Write-Log 'Files replaced; configuration, storage and logs kept.' OK
    }
    Step 4 'Database schema' {
        if ($DbMode -eq 'Prepared') { Write-Log 'DatabaseMode = Prepared: the DBA applies sql\02-migrate.sql and sql\03-grants.sql as cyberlms_owner now. Press Enter when done.' WARN; [void](Read-Host) }
        else { AdminSqlFileAsOwner (Join-Path $PackageDir 'sql\02-migrate.sql'); AdminSqlFileAsOwner (Join-Path $PackageDir 'sql\03-grants.sql') }
        Write-Log 'Schema current.' OK
    }
    Step 5 'Copy tools' { New-Item -ItemType Directory -Force -Path $ToolsPath | Out-Null; Copy-Item (Join-Path $PackageDir '*.ps1'), (Join-Path $PackageDir '*.psm1'), (Join-Path $PackageDir 'app_offline.htm') $ToolsPath -Force; Copy-Item (Join-Path $PackageDir 'sql') $ToolsPath -Recurse -Force }
    Step 6 'Start and verify' {
        Start-SiteAndPool -Site $Site -Pool $Pool; [void](Wait-SiteHealthy $HostName)
        & (Join-Path $PackageDir '03-Verify-Deployment.ps1') -HostName $HostName -StoragePath $StoragePath -LogPath $LogPath -SiteName $Site -PoolName $Pool -AppPath $AppPath -AuthMode $AuthMode
        if ($LASTEXITCODE -ne 0) { Fail "$LASTEXITCODE verification check(s) failed (see the table above)." }
    }
    Write-Log "UPDATE COMPLETE. Log: $log" OK
    exit 0
}

# ================================================================== 2. IIS
Step 2 'IIS features' {
    $r = Install-IisFeatures (Opt 'IisFeatureSource' '')
    if ($r.Removed.Count) { Write-Log ("Removed unnecessary IIS features: " + ($r.Removed -join ', ')) WARN }
    if ($r.RestartNeeded) { $notes.Add('Windows asked for a restart after installing IIS features.') }
    Write-Log 'IIS with Windows Authentication, static content, logging, request filtering and compression is installed.' OK
}

# ================================================================== 3. .NET Hosting Bundle
Step 3 '.NET 10 Hosting Bundle (ASP.NET Core Runtime + IIS module)' {
    if (-not (Test-AspNetCoreRuntime 10)) {
        $hb = Find-Prerequisite (Join-Path $PackageDir 'prereqs') @('dotnet-hosting-10.*-win.exe')
        Write-Log "Installing $(Split-Path $hb -Leaf) silently..."
        $code = Invoke-Installer $hb @('/install', '/quiet', '/norestart')
        if ($code -eq 3010) { $notes.Add('The Hosting Bundle asked for a restart; restart the server at the end.') }
        elseif ($code -notin 0, 1638) { Fail "Hosting Bundle installer returned exit code $code." }
        Restart-Iis
    }
    if (-not (Test-AspNetCoreRuntime 10)) { Fail 'Microsoft.AspNetCore.App 10.x is still not listed by dotnet --list-runtimes.' }
    if (-not (Test-AspNetCoreModule)) { Fail 'AspNetCoreModuleV2 is not registered in IIS. Re-run the Hosting Bundle installer AFTER IIS is installed (Repair).' }
    Write-Log 'ASP.NET Core 10 runtime and AspNetCoreModuleV2 present.' OK
}

# ================================================================== 4. PostgreSQL
Step 4 "PostgreSQL ($DbMode)" {
    $prereq = Join-Path $PackageDir 'prereqs'
    if ($DbMode -eq 'Local') {
        if (-not $script:PgBin) {
            $pg = Find-Prerequisite $prereq @('postgresql-1[6-9]*-windows-x64.exe', 'postgresql-*-windows-x64.exe')
            $sp = Secret 'DbAdmin' 'Choose the PostgreSQL administrator (postgres) password (keep it in your vault)' -Confirm -MinLength 16 -DbSafe
            $script:dbAdminPw = $sp
            New-Item -ItemType Directory -Force -Path (Split-Path $S.PgDataDir -Parent) | Out-Null
            Write-Log "Installing PostgreSQL silently into $($S.PgInstallDir), data in $($S.PgDataDir), port $DbPort ..."
            $code = Install-PostgresServer -Installer $pg -SuperPassword $sp -InstallDir $S.PgInstallDir -DataDir $S.PgDataDir -Port $DbPort -WorkDir (Join-Path $StateDir 'install')
            if ($code -ne 0) { Fail "PostgreSQL installer returned exit code $code. Its log is in $env:TEMP (install-postgresql.log / bitrock_installer*.log)." }
            $script:PgBin = Get-PgBin ''
            if (-not $script:PgBin) { Fail 'PostgreSQL was installed but its bin folder was not found.' }
        } else { Write-Log "PostgreSQL already installed ($script:PgBin)." OK }
        $ver = (AdminSql @('SHOW server_version_num') -Tuples | Select-Object -First 1)
        if ([int]$ver -lt 160000) { Fail "PostgreSQL 16 or newer is required (server reports $ver)." }
        # a local database server listens on this machine only
        $listen = (AdminSql @('SHOW listen_addresses') -Tuples | Select-Object -First 1).Trim()
        if ($listen -ne 'localhost') {
            AdminSql @("ALTER SYSTEM SET listen_addresses = 'localhost'") | Out-Null
            $svc = (Get-PostgresInstallations | Sort-Object Version -Descending | Select-Object -First 1).ServiceName
            if ($svc) { Restart-PostgresService $svc; Write-Log "PostgreSQL now listens on localhost only (service $svc restarted)." OK }
            else { $notes.Add("Set listen_addresses = 'localhost' took effect only after the PostgreSQL service restarts.") }
        }
        $enc = (AdminSql @('SHOW password_encryption') -Tuples | Select-Object -First 1).Trim()
        if ($enc -ne 'scram-sha-256') { Fail "PostgreSQL password_encryption is '$enc'; scram-sha-256 is required." }
    } else {
        if (-not $script:PgBin) {
            $pg = Find-Prerequisite $prereq @('postgresql-1[6-9]*-windows-x64.exe', 'postgresql-*-windows-x64.exe')
            Write-Log 'Installing the PostgreSQL client tools (psql, pg_dump, pg_restore) only...'
            $code = Install-PostgresClientTools -Installer $pg -InstallDir $S.PgInstallDir
            if ($code -ne 0) { Fail "PostgreSQL client tools installer returned exit code $code." }
            $script:PgBin = Get-PgBin ''
        }
        if (-not (Test-Path (Get-PgTool $script:PgBin 'psql'))) { Fail "psql not found in $script:PgBin" }
        Write-Log "PostgreSQL client tools: $script:PgBin" OK
    }
}

# ================================================================== 5. database
$appPw = $null
$appSettings = Join-Path $AppPath 'appsettings.Production.json'
$writeSettings = $ReconfigureSettings -or -not (Test-Path $appSettings)
Step 5 'Database: roles, database, schema, grants, verification' {
    $migrate = Join-Path $PackageDir 'sql\02-migrate.sql'; $grants = Join-Path $PackageDir 'sql\03-grants.sql'
    $expected = @(Get-ExpectedMigrations $migrate)
    if ($DbMode -eq 'Prepared') {
        $script:appPw = Secret 'AppDb' 'Password of the cyberlms_app role (from the DBA)' -MinLength 12 -DbSafe
        $r = Invoke-Psql -PgBin $PgBin -DbHost $DbHost -Port $DbPort -User 'cyberlms_app' -Password $script:appPw -Database $DbName -SslMode $DbSsl -Commands @('SELECT count(*) FROM "__EFMigrationsHistory"') -TuplesOnly
        if ($r.ExitCode -ne 0) { Fail ('Cannot connect as cyberlms_app: ' + ($r.Output -join ' | ')) }
        if ([int]($r.Output | Select-Object -First 1) -ne $expected.Count) { Fail "The database has $($r.Output | Select-Object -First 1) migrations; this package expects $($expected.Count). Ask the DBA to run sql\02-migrate.sql and sql\03-grants.sql." }
        Write-Log 'Prepared database reachable as cyberlms_app and current.' OK
        return
    }
    $exists = @(AdminSql @("SELECT rolname FROM pg_roles WHERE rolname IN ('cyberlms_owner','cyberlms_app') ORDER BY 1") -Tuples | Where-Object { $_ })
    if ($exists.Count -eq 0) {
        $owner = Secret 'OwnerDb' 'Password for the cyberlms_owner role (Enter = generate one)' -MinLength 16 -DbSafe -AllowEmpty
        if (-not $owner) { $owner = ConvertTo-SecureText (New-StrongSecret); $script:generatedOwner = $owner }
        $app = ConvertTo-SecureText (New-StrongSecret)
        # 01 runs with its two passwords as psql variables sent on standard input (never on a command line)
        $sql = "\set owner_pw '" + (ConvertTo-PlainText $owner) + "'`n\set app_pw '" + (ConvertTo-PlainText $app) + "'`n" + [IO.File]::ReadAllText((Join-Path $PackageDir 'sql\01-create-roles-and-database.sql'))
        $r = Invoke-Psql -PgBin $PgBin -DbHost $DbHost -Port $DbPort -User $DbAdminUser -Password (DbAdmin) -Database 'postgres' -SslMode $DbSsl -Sql $sql
        $sql = $null
        if ($r.ExitCode -ne 0) { Fail ('Creating roles and database failed: ' + ($r.Output -join ' | ')) }
        $script:appPw = $app; $script:writeSettings = $true
        Write-Log 'Roles cyberlms_owner, cyberlms_app and database cyberlms created (UTF8).' OK
    } elseif ($exists.Count -eq 2) {
        Write-Log 'Roles already exist (re-run).' OK
        $hasDb = @(AdminSql @("SELECT 1 FROM pg_database WHERE datname = 'cyberlms'") -Tuples | Where-Object { $_ })
        if ($hasDb.Count -eq 0) {
            # an earlier run stopped between CREATE ROLE and CREATE DATABASE: finish 01 for the database part
            AdminSql @("CREATE DATABASE cyberlms OWNER cyberlms_owner ENCODING 'UTF8' TEMPLATE template0", 'REVOKE ALL ON DATABASE cyberlms FROM PUBLIC', 'GRANT CONNECT ON DATABASE cyberlms TO cyberlms_app') | Out-Null
            Write-Log 'Database cyberlms created (it was missing).' OK
        }
        if ($script:writeSettings) {
            # a new configuration file needs the application password: set a new one (the old one is not stored anywhere)
            $app = ConvertTo-SecureText (New-StrongSecret)
            $r = Invoke-Psql -PgBin $PgBin -DbHost $DbHost -Port $DbPort -User $DbAdminUser -Password (DbAdmin) -Database 'postgres' -SslMode $DbSsl -Sql ("\set app_pw '" + (ConvertTo-PlainText $app) + "'`nALTER ROLE cyberlms_app PASSWORD :'app_pw';`n")
            if ($r.ExitCode -ne 0) { Fail ('Setting the cyberlms_app password failed: ' + ($r.Output -join ' | ')) }
            $script:appPw = $app
            Write-Log 'A new cyberlms_app password was set for the new configuration file.' OK
        }
    } else { Fail "Only one of the two roles exists ($($exists -join ', ')). Ask the DBA to check the database server." }

    AdminSqlFileAsOwner $migrate
    AdminSqlFileAsOwner $grants
    Write-Log "Schema applied as cyberlms_owner ($($expected.Count) migrations) and grants set." OK

    # verification (the same facts as sql\04-verify.sql, checked automatically)
    $roles = AdminSql @("SELECT rolname || ':' || CASE WHEN rolsuper OR rolcreatedb OR rolcreaterole THEN 'privileged' ELSE 'plain' END FROM pg_roles WHERE rolname IN ('cyberlms_owner','cyberlms_app') ORDER BY 1") -Tuples
    if ((@($roles | Where-Object { $_ }) -join ',') -ne 'cyberlms_app:plain,cyberlms_owner:plain') { Fail "Role check failed: $($roles -join ', ') (expected no superuser/createdb/createrole)." }
    $own = (AdminSql @("SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname = 'cyberlms'") -Tuples | Select-Object -First 1)
    if ($own -ne 'cyberlms_owner') { Fail "Database owner is '$own', expected cyberlms_owner." }
    $have = @(AdminSql @('SELECT "MigrationId" FROM "__EFMigrationsHistory" ORDER BY 1') -db $DbName -Tuples | Where-Object { $_ })
    if (($have -join ',') -ne ($expected -join ',')) { Fail "Migrations in the database ($($have.Count)) differ from the package ($($expected.Count))." }
    $audit = @(AdminSql @("SELECT privilege_type FROM information_schema.role_table_grants WHERE grantee = 'cyberlms_app' AND table_name = 'AuditLogs' ORDER BY 1") -db $DbName -Tuples | Where-Object { $_ })
    if (($audit -join ',') -ne 'INSERT,SELECT') { Fail "cyberlms_app privileges on AuditLogs are '$($audit -join ',')', expected INSERT,SELECT (append-only)." }
    $foreign = @(AdminSql @("SELECT tablename FROM pg_tables WHERE schemaname = 'public' AND tableowner <> 'cyberlms_owner'") -db $DbName -Tuples | Where-Object { $_ })
    if ($foreign.Count) { Fail "Tables not owned by cyberlms_owner: $($foreign -join ', ')" }
    Write-Log 'Database verification: roles not privileged, owner correct, migrations current, audit log append-only, ownership clean.' OK

    if (Opt 'ScheduleBackup' $true) {
        # read-only role for the nightly backup (PostgreSQL 14+ predefined role pg_read_all_data)
        $bk = ConvertTo-SecureText (New-StrongSecret)
        $sqlb = "\set bk_pw '" + (ConvertTo-PlainText $bk) + "'`n" +
                "SELECT NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cyberlms_backup') AS create_it \gset`n" +
                "\if :create_it`n CREATE ROLE cyberlms_backup LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE;`n\endif`n" +
                "ALTER ROLE cyberlms_backup PASSWORD :'bk_pw';`nGRANT pg_read_all_data TO cyberlms_backup;`nGRANT CONNECT ON DATABASE cyberlms TO cyberlms_backup;`n"
        $r = Invoke-Psql -PgBin $PgBin -DbHost $DbHost -Port $DbPort -User $DbAdminUser -Password (DbAdmin) -Database 'postgres' -SslMode $DbSsl -Sql $sqlb
        $sqlb = $null
        if ($r.ExitCode -ne 0) { Fail ('Creating the backup role failed: ' + ($r.Output -join ' | ')) }
        $script:backupPw = $bk
        Write-Log 'Read-only backup role cyberlms_backup ready (pg_read_all_data).' OK
    }
}

# ================================================================== 6. certificate
$thumb = $null
Step 6 'TLS certificate' {
    switch ($S.CertificateSource) {
        'Pfx' {
            $pw = Secret 'Pfx' "Password of $(Split-Path $S.PfxPath -Leaf)" -MinLength 1
            $script:thumb = Import-SiteCertificate -PfxPath $S.PfxPath -PfxPassword $pw
            Write-Log "Imported into LocalMachine\My (private key not exportable): $script:thumb" OK
        }
        'Thumbprint' { $script:thumb = $S.CertThumbprint.ToUpperInvariant() }
        'SelfSigned' {
            $existing = Get-ChildItem Cert:\LocalMachine\My | Where-Object { $_.FriendlyName -eq "CyberLMS evaluation ($HostName)" -and $_.NotAfter -gt (Get-Date).AddDays(30) } | Select-Object -First 1
            if ($existing) { $script:thumb = $existing.Thumbprint } else { $script:thumb = New-EvaluationCertificate $HostName }
            $notes.Add('EVALUATION certificate (self-signed): browsers on other PCs will warn until they trust it. Never use it for real users.')
        }
    }
    $problems = @(Test-SiteCertificate $script:thumb $HostName)
    if ($problems.Count) { Fail ('Certificate not usable: ' + ($problems -join '; ')) }
    $exp = Get-CertificateExpiry $script:thumb
    if ($exp -lt (Get-Date).AddDays(30)) { Write-Log "The certificate expires on $exp (less than 30 days)." WARN }
    Write-Log "Certificate OK for $HostName, valid until $exp." OK
}

# ================================================================== 7. folders
Step 7 'Folders' {
    foreach ($d in $AppPath, $StoragePath, $LogPath, $BackupPath, $ToolsPath) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    Set-AdminOnlyFolderAcl $BackupPath
    Set-AdminOnlyFolderAcl $ToolsPath
    Copy-Item (Join-Path $PackageDir '*.ps1'), (Join-Path $PackageDir '*.psm1'), (Join-Path $PackageDir 'app_offline.htm') $ToolsPath -Force
    Copy-Item (Join-Path $PackageDir 'sql') $ToolsPath -Recurse -Force
    Copy-Item $SettingsFile (Join-Path $StateDir 'install.settings.psd1') -Force   # no secrets inside; used by -Update later
    Write-Log "Application $AppPath; uploads $StoragePath; logs $LogPath; backups $BackupPath (administrators only); tools $ToolsPath." OK
}

# ================================================================== 8. configuration file
Step 8 'Configuration file (appsettings.Production.json)' {
    if (-not $script:writeSettings) { Write-Log "Kept the existing $appSettings (use -ReconfigureSettings to rewrite it)." OK; return }
    if (-not $script:appPw) { Fail 'No application database password is available to write the configuration (re-run with -ReconfigureSettings).' }
    $cs = "Host=$DbHost;Port=$DbPort;Database=$DbName;Username=cyberlms_app;Password=$(ConvertTo-PlainText $script:appPw);SSL Mode=$DbSsl;Maximum Pool Size=50"
    $cfg = [ordered]@{
        AllowedHosts      = $HostName
        ConnectionStrings = [ordered]@{ Default = $cs }
        Database          = [ordered]@{ AutoMigrate = $false }
        Authentication    = [ordered]@{ Mode = $AuthMode; Windows = [ordered]@{ AutoProvision = $true; AllowedDomains = @(Opt 'AllowedDomains' @()); LookupDirectory = $true; LdapPath = '' } }
        Storage           = [ordered]@{ RootPath = $StoragePath; MaxImageMB = 10; MaxDocumentMB = 50; MaxVideoMB = 500 }
        Logging           = [ordered]@{ File = [ordered]@{ Enabled = $true; Path = $LogPath; RetentionDays = 30 } }
        App               = [ordered]@{ DisplayTimeZone = (Opt 'DisplayTimeZone' 'Arab Standard Time'); BaseUrl = "https://$HostName" }
    }
    if (Opt 'SmtpEnabled' $false) {
        $smtpPw = ''
        if ((Opt 'SmtpUsername' '') -ne '') { $smtpPw = ConvertTo-PlainText (Secret 'Smtp' "SMTP password for $($S.SmtpUsername)" -MinLength 1) }
        $cfg.Smtp = [ordered]@{ Host = $S.SmtpHost; Port = [int](Opt 'SmtpPort' 25); Sender = $S.SmtpSender; SenderName = (Opt 'SmtpSenderName' ''); Username = (Opt 'SmtpUsername' ''); Password = $smtpPw; Security = (Opt 'SmtpSecurity' 'Auto') }
    }
    if (-not (Test-Path $AppPath)) { New-Item -ItemType Directory -Force -Path $AppPath | Out-Null }
    if (-not (Test-Path $appSettings)) { Set-Content -Path $appSettings -Value '{}' -Encoding ASCII }
    Set-SecretFileAcl $appSettings          # administrators only BEFORE the secret is written; the site script adds read for the pool
    Write-Utf8NoBom $appSettings ($cfg | ConvertTo-Json -Depth 6)
    $cs = $null; $cfg = $null
    Write-Log "Written $appSettings (readable by Administrators, SYSTEM and, after the next step, the application pool only)." OK
}

# ================================================================== 9. IIS site
Step 9 'IIS site, application pool, HTTPS binding, authentication, permissions' {
    & (Join-Path $PackageDir '02-Deploy-Site.ps1') -PackageDir $PackageDir -HostName $HostName -CertThumbprint $script:thumb -StoragePath $StoragePath -LogPath $LogPath `
        -AppPath $AppPath -SiteName $Site -PoolName $Pool -AuthMode $AuthMode -SkipStart
    if ($AuthMode -ne 'Local') {
        if (Add-BackConnectionHostName $HostName) { Write-Log "Added $HostName to BackConnectionHostNames (lets this server sign in to its own site for the verification step)." OK }
        $notes.Add("Kerberos: if $HostName is an A record (not a CNAME to this server), the AD team must register: setspn -S HTTP/$HostName $env:COMPUTERNAME")
        $notes.Add("GPO: add https://$HostName to the Local intranet zone so domain PCs sign in silently.")
    }
    Write-Log "Site $Site (https://$HostName, $AuthMode sign-in) configured; left stopped for initialization." OK
}

# ================================================================== 10. first start outside IIS
Step 10 'First start check, first administrator, starter content' {
    $keys = Join-Path $StateDir ('install\keys-' + [guid]::NewGuid().ToString('N'))   # throw-away data-protection keys for this one run
    $envs = @{ Security__DataProtectionKeysPath = $keys }
    $needLocalAdmin = $AuthMode -ne 'Windows'
    if ($needLocalAdmin) {
        $envs.Seed__AdminUsername = $S.LocalAdminUser
        $envs.Seed__AdminPassword = ConvertTo-PlainText (Secret 'LocalAdmin' "Initial password for the local administrator '$($S.LocalAdminUser)' (changed at first sign-in; 12+ chars, upper, lower, digit, symbol)" -Confirm -MinLength 12)
    }
    try {
        $status = Invoke-AppHealthRun -AppPath $AppPath -ExtraEnv $envs -Port (Get-FreeTcpPort) -OutFolder (Join-Path $StateDir 'install')
        if ($status -ne 'healthy') { Fail "The application did not start healthy (status: $status). See $(Join-Path $StateDir 'install\first-start.out.log') and the application log in $LogPath." }
        Write-Log 'Application started outside IIS with the production configuration: /health = healthy (database reachable, schema current).' OK
        $envs.Remove('Seed__AdminPassword'); $envs.Remove('Seed__AdminUsername')
        if ($needLocalAdmin) { Write-Log "Local administrator '$($S.LocalAdminUser)' exists (created now if it was missing; password change required at first sign-in)." OK }
        if ($AuthMode -ne 'Local') {
            $r = Invoke-AppCommand -AppPath $AppPath -Arguments @('--bootstrap-admin', $S.FirstAdmin) -ExtraEnv $envs
            if ($r.ExitCode -ne 0) { Fail ('Bootstrap of the first administrator failed: ' + (($r.Output | Select-Object -Last 3) -join ' | ')) }
            Write-Log ($r.Output | Select-Object -Last 1) OK
        }
        if (Opt 'StarterPack' $false) {
            $r = Invoke-AppCommand -AppPath $AppPath -Arguments @('--install-starter-pack') -ExtraEnv $envs
            if ($r.ExitCode -ne 0) { Fail ('Starter content pack: ' + (($r.Output | Select-Object -Last 3) -join ' | ')) }
            Write-Log ($r.Output | Select-Object -Last 1) OK
            $notes.Add('Starter content: the 4 policy templates are DRAFTS; review and approve them before publishing.')
        }
    } finally {
        $envs = $null
        if (Test-Path $keys) { Remove-Item $keys -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# ================================================================== 11. start + verify
Step 11 'Start the site and verify the deployment' {
    Start-SiteAndPool -Site $Site -Pool $Pool; [void](Wait-SiteHealthy $HostName)
    Start-Sleep -Seconds 2
    & (Join-Path $PackageDir '03-Verify-Deployment.ps1') -HostName $HostName -StoragePath $StoragePath -LogPath $LogPath -SiteName $Site -PoolName $Pool -AppPath $AppPath -AuthMode $AuthMode
    if ($LASTEXITCODE -ne 0) { Fail "$LASTEXITCODE verification check(s) failed (see the table above)." }
}

# ================================================================== 12. backup
Step 12 'Nightly backup' {
    if (-not (Opt 'ScheduleBackup' $true)) { Write-Log 'ScheduleBackup = $false: no backup task created. Schedule Backup.ps1 yourself.' WARN; return }
    if ($DbMode -eq 'Prepared') { $notes.Add('DatabaseMode = Prepared: ask the DBA for a read-only backup role and schedule Backup.ps1 (see BACKUP_RESTORE.md).'); return }
    $pgpass = Set-SystemPgPass ("{0}:{1}:{2}:cyberlms_backup:{3}" -f $DbHost, $DbPort, $DbName, (ConvertTo-PlainText $script:backupPw))
    $args_ = @('-Dest', "`"$BackupPath`"", '-DbHost', $DbHost, '-DbPort', "$DbPort", '-Database', $DbName, '-PgUser', 'cyberlms_backup', '-PgPassFile', "`"$pgpass`"",
               '-PgBin', "`"$PgBin`"", '-StoragePath', "`"$StoragePath`"", '-AppPath', "`"$AppPath`"", '-KeepDays', "$(Opt 'BackupKeepDays' 30)")
    Register-BackupTask -TaskName 'CyberLMS Nightly Backup' -Script (Join-Path $ToolsPath 'Backup.ps1') -ScriptArgs $args_ -At (Opt 'BackupTime' '02:00')
    Write-Log "Scheduled task 'CyberLMS Nightly Backup' at $(Opt 'BackupTime' '02:00') (SYSTEM, read-only database role)." OK
    # first backup now, with the same account files the task uses
    & (Join-Path $ToolsPath 'Backup.ps1') -Dest $BackupPath -DbHost $DbHost -DbPort $DbPort -Database $DbName -PgUser 'cyberlms_backup' -PgPassFile $pgpass -PgBin $PgBin -StoragePath $StoragePath -AppPath $AppPath -KeepDays ([int](Opt 'BackupKeepDays' 30))
    Write-Log 'First backup taken. Copy backups off the server regularly and test a restore (BACKUP_RESTORE.md).' OK
}

# ------------------------------------------------------------------ summary
Write-Host ''
$results | Format-Table -AutoSize | Out-String | ForEach-Object { Write-Host $_ }
Write-Log "INSTALLATION COMPLETE: https://$HostName  (sign-in: $AuthMode)" OK
foreach ($n in $notes) { Write-Log $n WARN }
if ($generatedOwner) {
    Write-Host ''
    Write-Host '================ ONE-TIME DISPLAY - store in your password vault now ================' -ForegroundColor Yellow
    Write-Host ("  PostgreSQL role cyberlms_owner password : {0}" -f (ConvertTo-PlainText $generatedOwner)) -ForegroundColor Yellow
    Write-Host '  (needed by the DBA for restores and manual schema work; it is not stored anywhere on this server)' -ForegroundColor Yellow
    Write-Host '=====================================================================================' -ForegroundColor Yellow
    Write-Log 'The cyberlms_owner password was displayed once on the console (not logged).'
}
Write-Log "Next: smoke test from a domain PC (HANDOVER.md section 8). Log: $log"
exit 0
