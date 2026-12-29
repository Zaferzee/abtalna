<#
CyberLMS offline installer - helper module (used by Install-CyberLMS.ps1 and 01-Install-Prerequisites.ps1).
Compatible with Windows PowerShell 5.1 (the default on Windows Server 2019/2022) and PowerShell 7.
Rules followed here:
  * no secret is ever written to the log, the console (except the one-time display done by the caller) or a command line;
  * every operating-system probe or change is a small function, so each step can be re-run safely (check first, then act);
  * ASCII only in this file (Windows PowerShell 5.1 reads BOM-less scripts in the ANSI code page).
#>
Set-StrictMode -Version 2.0

$script:LogFile = $null
$script:IisFeatures = 'Web-Server','Web-WebServer','Web-Common-Http','Web-Static-Content','Web-Default-Doc','Web-Http-Errors','Web-Health','Web-Http-Logging',
                      'Web-Security','Web-Filtering','Web-Windows-Auth','Web-Performance','Web-Stat-Compression','Web-Mgmt-Tools','Web-Mgmt-Console'
# Features that must NOT be present (attack surface): directory browsing, WebDAV, FTP, CGI/ISAPI, classic ASP, ASP.NET 4.x, Basic/Digest auth, SSI
$script:IisUnwanted = 'Web-Dir-Browsing','Web-DAV-Publishing','Web-Ftp-Server','Web-CGI','Web-ISAPI-Ext','Web-ISAPI-Filter','Web-ASP','Web-Asp-Net45','Web-Basic-Auth','Web-Digest-Auth','Web-Includes'

# ------------------------------------------------------------------ logging
function Start-SetupLog([string]$Folder) {
    New-Item -ItemType Directory -Force -Path $Folder | Out-Null
    $script:LogFile = Join-Path $Folder ('install-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Set-Content -Path $script:LogFile -Value ("CyberLMS installer log, started {0}" -f (Get-Date -Format s)) -Encoding UTF8
    return $script:LogFile
}
function Write-Log([string]$Message, [ValidateSet('INFO','OK','WARN','FAIL','STEP')][string]$Level = 'INFO') {
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
    if ($script:LogFile) { Add-Content -Path $script:LogFile -Value $line -Encoding UTF8 }
    $color = @{ INFO = 'Gray'; OK = 'Green'; WARN = 'Yellow'; FAIL = 'Red'; STEP = 'Cyan' }[$Level]
    Write-Host $line -ForegroundColor $color
}

# ------------------------------------------------------------------ secrets
function ConvertTo-PlainText([securestring]$Secure) {
    if ($null -eq $Secure) { return '' }
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
function ConvertTo-SecureText([string]$Plain) {
    $s = New-Object System.Security.SecureString
    foreach ($c in $Plain.ToCharArray()) { $s.AppendChar($c) }
    $s.MakeReadOnly(); return $s
}
# Database passwords are passed to psql inside a quoted psql variable and to Npgsql inside a connection string:
# allow a wide but safe character set (no quotes, backslash, semicolon or spaces) and a minimum length.
function Test-SecretFormat([string]$Plain, [int]$MinLength = 16) {
    return ($Plain.Length -ge $MinLength -and $Plain -match '^[A-Za-z0-9!@#%^*_+.,:?~-]+$')
}
function New-StrongSecret([int]$Length = 28) {
    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#%*_+.-'.ToCharArray()   # no : (pgpass) and no = ; ' \ (connection strings, psql)
    $bytes = New-Object byte[] ($Length)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    $out = New-Object System.Text.StringBuilder
    foreach ($b in $bytes) { [void]$out.Append($chars[$b % $chars.Length]) }
    $s = $out.ToString()
    # guarantee every class is present (upper, lower, digit, symbol)
    return 'Aa1!' + $s.Substring(4)
}
function Read-Secret([string]$Prompt, [switch]$Confirm, [int]$MinLength = 12, [switch]$AllowEmpty, [switch]$DbSafe) {
    while ($true) {
        $a = Read-Host -AsSecureString -Prompt $Prompt
        $pa = ConvertTo-PlainText $a
        if ($AllowEmpty -and $pa.Length -eq 0) { return $null }
        if ($pa.Length -lt $MinLength) { Write-Host "  At least $MinLength characters." -ForegroundColor Yellow; continue }
        if ($DbSafe -and -not (Test-SecretFormat $pa $MinLength)) { Write-Host '  Use letters, digits and ! @ # % ^ * _ + . , : ? ~ - only (no spaces, quotes, =, backslash or semicolon).' -ForegroundColor Yellow; continue }
        if ($Confirm) {
            $b = Read-Host -AsSecureString -Prompt '  Repeat'
            if ((ConvertTo-PlainText $b) -ne $pa) { Write-Host '  The two entries differ.' -ForegroundColor Yellow; continue }
        }
        return $a
    }
}

# Sets (or removes, when $Value is null/empty) a variable of THIS process only. PowerShell turns $null into "" when calling
# [Environment]::SetEnvironmentVariable, which leaves an empty variable behind on .NET Core; Remove-Item really deletes it.
function Set-ProcessEnv([string]$Name, [string]$Value) {
    if ([string]::IsNullOrEmpty($Value)) { Remove-Item -Path ("Env:\" + $Name) -ErrorAction SilentlyContinue }
    else { Set-Item -Path ("Env:\" + $Name) -Value $Value }
}

# ------------------------------------------------------------------ files and integrity
function Write-Utf8NoBom([string]$Path, [string]$Text) {
    [IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}
function Test-PackageIntegrity([string]$PackageDir) {
    $sums = Join-Path $PackageDir 'SHA256SUMS.txt'
    if (-not (Test-Path $sums)) { return @('SHA256SUMS.txt is missing') }
    $bad = New-Object System.Collections.Generic.List[string]
    foreach ($line in Get-Content -Path $sums) {
        if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?(.+)$') { continue }
        $hash = $Matches[1]; $rel = $Matches[2] -replace '^\./', ''
        $p = Join-Path $PackageDir ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
        if (-not (Test-Path -LiteralPath $p)) { $bad.Add("missing: $rel"); continue }
        if ((Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $hash.ToUpperInvariant()) { $bad.Add("changed: $rel") }
    }
    return $bad.ToArray()
}
# Authenticode signer of a downloaded installer (Windows only). Returns @{ Valid = bool; Subject = string }.
function Get-FileSigner([string]$Path) {
    $s = Get-AuthenticodeSignature -FilePath $Path
    $subject = ''
    if ($s.SignerCertificate) { $subject = $s.SignerCertificate.Subject }
    return @{ Valid = ($s.Status -eq 'Valid'); Subject = $subject; Status = "$($s.Status)" }
}
function Find-Prerequisite([string]$Folder, [string[]]$Patterns) {
    if (-not (Test-Path $Folder)) { return $null }
    foreach ($p in $Patterns) {
        # -like (PowerShell wildcards) and not -Filter: the Windows file-system filter does not understand [6-9] ranges
        $f = Get-ChildItem -Path $Folder -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like $p } | Sort-Object Name -Descending | Select-Object -First 1
        if ($f) { return $f.FullName }
    }
    return $null
}

# ------------------------------------------------------------------ operating system probes (one function each, so they can be checked and re-run)
function Test-Administrator {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-OsInfo {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    return @{ Caption = $os.Caption; Build = [int]$os.BuildNumber; IsServer = ($os.ProductType -ne 1); Is64Bit = [Environment]::Is64BitOperatingSystem
              PartOfDomain = [bool]$cs.PartOfDomain; Domain = $cs.Domain; ComputerName = $env:COMPUTERNAME; MemoryGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
              LogicalProcessors = [int]$cs.NumberOfLogicalProcessors }
}
function Get-DriveFreeGB([string]$Path) {
    $root = [IO.Path]::GetPathRoot($Path)
    try { return [math]::Round((New-Object IO.DriveInfo($root)).AvailableFreeSpace / 1GB, 1) } catch { return -1 }
}
function Test-PendingReboot {
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
                   'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { if (Test-Path $k) { return $true } }
    return $false
}
# Processes listening on a TCP port (PID 4 = System = http.sys, i.e. IIS; that one is expected)
function Get-PortListeners([int]$Port) {
    return @(Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue | ForEach-Object { $_.OwningProcess } | Sort-Object -Unique)
}
function Resolve-HostAddresses([string]$HostName) {
    try { return @([Net.Dns]::GetHostAddresses($HostName) | ForEach-Object { $_.IPAddressToString }) } catch { return @() }
}
function Get-LocalAddresses {
    return @(Get-NetIPAddress -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress }) + @('127.0.0.1', '::1')
}

# ------------------------------------------------------------------ IIS and the .NET Hosting Bundle
function Install-IisFeatures([string]$Source) {
    $p = @{ Name = $script:IisFeatures }
    if ($Source) { $p.Source = $Source }
    $r = Install-WindowsFeature @p
    if (-not $r.Success) { throw "Install-WindowsFeature failed (exit code $($r.ExitCode)). If the server has no feature payload, pass the Windows Server media: IisFeatureSource = 'D:\sources\sxs'." }
    $removed = @()
    foreach ($f in $script:IisUnwanted) {
        $wf = Get-WindowsFeature -Name $f
        if ($wf -and $wf.Installed) { Uninstall-WindowsFeature -Name $f | Out-Null; $removed += $f }
    }
    return @{ RestartNeeded = ("$($r.RestartNeeded)" -eq 'Yes'); Removed = $removed }
}
function Get-DotnetPath {
    if ($env:ProgramFiles) { $p = Join-Path $env:ProgramFiles 'dotnet\dotnet.exe'; if (Test-Path $p) { return $p } }
    $c = Get-Command dotnet -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    return $null
}
function Test-AspNetCoreRuntime([int]$Major = 10) {
    $dotnet = Get-DotnetPath
    if (-not $dotnet) { return $false }
    $list = & $dotnet --list-runtimes 2>$null
    return [bool]($list | Select-String ("Microsoft.AspNetCore.App {0}\." -f $Major))
}
function Test-AspNetCoreModule {
    Import-Module WebAdministration -ErrorAction Stop
    return [bool](Get-WebGlobalModule | Where-Object { $_.Name -eq 'AspNetCoreModuleV2' })
}
# Runs a signed vendor installer silently and returns its exit code (0 = ok, 3010 = ok + reboot, 1638 = newer version already present)
function Invoke-Installer([string]$Path, [string[]]$Arguments) {
    $p = Start-Process -FilePath $Path -ArgumentList $Arguments -Wait -PassThru -WindowStyle Hidden
    return $p.ExitCode
}
function Restart-Iis { & iisreset /restart | Out-Null }
# Start-WebAppPool / Start-Website throw when the object is already started: start only what is stopped.
function Start-SiteAndPool([string]$Site, [string]$Pool) {
    Import-Module WebAdministration -ErrorAction Stop
    if ((Get-WebAppPoolState -Name $Pool).Value -ne 'Started') { Start-WebAppPool -Name $Pool }
    if ((Get-WebsiteState -Name $Site).Value -ne 'Started') { Start-Website -Name $Site }
}

# ------------------------------------------------------------------ PostgreSQL
# Existing PostgreSQL installations (EDB installer registry keys). Returns objects with Version, Base, Data, ServiceName.
function Get-PostgresInstallations {
    $out = @()
    foreach ($k in Get-ChildItem 'HKLM:\SOFTWARE\PostgreSQL\Installations' -ErrorAction SilentlyContinue) {
        $v = Get-ItemProperty $k.PSPath
        $svc = "$($v.PSObject.Properties['Service ID'].Value)"; if (-not $svc) { $svc = $k.PSChildName }
        $out += [pscustomobject]@{ Version = "$($v.PSObject.Properties['Version'].Value)"; Base = "$($v.PSObject.Properties['Base Directory'].Value)"; Data = "$($v.PSObject.Properties['Data Directory'].Value)"; ServiceName = $svc }
    }
    return $out
}
function Get-PgBin([string]$Configured) {
    if ($Configured) { return $Configured }
    $inst = Get-PostgresInstallations | Where-Object { $_.Version -match '^(1[6-9]|[2-9]\d)' } | Sort-Object Version -Descending | Select-Object -First 1
    if ($inst) { return (Join-Path $inst.Base 'bin') }
    if ($env:ProgramFiles) { foreach ($v in 18, 17, 16) { $p = Join-Path $env:ProgramFiles "PostgreSQL\$v\bin"; if (Test-Path (Join-Path $p 'psql.exe')) { return $p } } }
    return $null
}
function Get-PgTool([string]$PgBin, [string]$Name) { return (Join-Path $PgBin ($Name + '.exe')) }

# Silent install of the PostgreSQL server (EDB installer). The superuser password goes through an option file that only
# Administrators/SYSTEM can read and that is deleted immediately afterwards (never on the command line).
function Install-PostgresServer([string]$Installer, [securestring]$SuperPassword, [string]$InstallDir, [string]$DataDir, [int]$Port, [string]$WorkDir) {
    New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
    $opt = Join-Path $WorkDir ('pg-options-{0}.txt' -f [guid]::NewGuid().ToString('N'))
    try {
        Set-Content -Path $opt -Value '' -Encoding ASCII
        Set-SecretFileAcl $opt
        $lines = @('mode=unattended', 'unattendedmodeui=none', "prefix=$InstallDir", "datadir=$DataDir", "serverport=$Port",
                   'enable-components=server,commandlinetools', 'disable-components=pgAdmin,stackbuilder',
                   ('superpassword=' + (ConvertTo-PlainText $SuperPassword)))
        Set-Content -Path $opt -Value $lines -Encoding ASCII
        return (Invoke-Installer $Installer @('--optionfile', "`"$opt`""))
    } finally { if (Test-Path $opt) { Remove-Item $opt -Force } }
}
function Install-PostgresClientTools([string]$Installer, [string]$InstallDir) {
    return (Invoke-Installer $Installer @('--mode', 'unattended', '--unattendedmodeui', 'none', '--prefix', "`"$InstallDir`"",
                                         '--enable-components', 'commandlinetools', '--disable-components', 'server,pgAdmin,stackbuilder'))
}
function Restart-PostgresService([string]$ServiceName) {
    Restart-Service -Name $ServiceName -Force
    (Get-Service -Name $ServiceName).WaitForStatus('Running', [TimeSpan]::FromSeconds(60))
}

# Runs psql with the password in the PGPASSWORD environment variable of this process only (removed afterwards).
# -Sql is sent on standard input (used for statements that carry secrets); -File runs a script file.
# Returns @{ ExitCode; Output }. The output never contains the password.
function Invoke-Psql {
    param([string]$PgBin, [string]$DbHost, [int]$Port, [string]$User, [securestring]$Password, [string]$Database,
          [string]$SslMode = 'prefer', [string[]]$Commands = @(), [string]$File, [string]$Sql, [switch]$TuplesOnly)
    $psql = Get-PgTool $PgBin 'psql'
    $a = @('-X', '-q', '-v', 'ON_ERROR_STOP=1', '-h', $DbHost, '-p', "$Port", '-U', $User, '-d', $Database)
    if ($TuplesOnly) { $a += @('-A', '-t') }
    foreach ($c in $Commands) { $a += @('-c', $c) }
    if ($File) { $a += @('-f', $File) }
    $names = 'PGPASSWORD', 'PGSSLMODE', 'PGAPPNAME', 'PGOPTIONS'
    $saved = @{}; foreach ($n in $names) { $saved[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
    # psql prints NOTICE lines on stderr; Windows PowerShell 5.1 would turn them into terminating errors under 'Stop'
    $ErrorActionPreference = 'Continue'
    try {
        Set-ProcessEnv 'PGPASSWORD' (ConvertTo-PlainText $Password)
        Set-ProcessEnv 'PGSSLMODE' $SslMode.ToLowerInvariant()
        Set-ProcessEnv 'PGAPPNAME' 'cyberlms-installer'
        Set-ProcessEnv 'PGOPTIONS' '-c client_min_messages=warning'
        if ($Sql) { $out = $Sql | & $psql @a 2>&1 } else { $out = & $psql @a 2>&1 }
        $code = $LASTEXITCODE
    } finally {
        foreach ($n in $names) { Set-ProcessEnv $n $saved[$n] }
    }
    return @{ ExitCode = $code; Output = (@($out) | ForEach-Object { "$_" }) }
}
# Migration ids contained in 02-migrate.sql (used to verify that the database is exactly current).
function Get-ExpectedMigrations([string]$MigrateSql) {
    $ids = Select-String -Path $MigrateSql -Pattern '"MigrationId" = ''([^'']+)''' -AllMatches | ForEach-Object { $_.Matches } | ForEach-Object { $_.Groups[1].Value }
    return @($ids | Sort-Object -Unique)
}

# ------------------------------------------------------------------ certificates
function Import-SiteCertificate([string]$PfxPath, [securestring]$PfxPassword) {
    $c = Import-PfxCertificate -FilePath $PfxPath -CertStoreLocation Cert:\LocalMachine\My -Password $PfxPassword
    return ($c | Where-Object { $_.HasPrivateKey } | Select-Object -First 1).Thumbprint
}
function New-EvaluationCertificate([string]$HostName) {
    $c = New-SelfSignedCertificate -DnsName $HostName -CertStoreLocation Cert:\LocalMachine\My -NotAfter (Get-Date).AddYears(1) -KeyExportPolicy NonExportable -FriendlyName "CyberLMS evaluation ($HostName)"
    # trust it on this server only, so the verification requests below succeed; client PCs must import it themselves
    $store = New-Object Security.Cryptography.X509Certificates.X509Store('Root', 'LocalMachine')
    $store.Open('ReadWrite'); try { $store.Add((New-Object Security.Cryptography.X509Certificates.X509Certificate2($c.RawData))) } finally { $store.Close() }
    return $c.Thumbprint
}
# Returns a list of problems (empty = usable) for the certificate in LocalMachine\My
function Test-SiteCertificate([string]$Thumbprint, [string]$HostName) {
    $p = New-Object System.Collections.Generic.List[string]
    $c = Get-Item -Path ("Cert:\LocalMachine\My\{0}" -f $Thumbprint) -ErrorAction SilentlyContinue
    if (-not $c) { $p.Add("certificate $Thumbprint not found in LocalMachine\My"); return $p.ToArray() }
    if (-not $c.HasPrivateKey) { $p.Add('the certificate has no private key') }
    if ($c.NotAfter -lt (Get-Date)) { $p.Add("the certificate expired on $($c.NotAfter)") }
    $names = @($c.DnsNameList | ForEach-Object { "$_" })
    $ok = $false
    foreach ($n in $names) { if ($n -eq $HostName -or ($n.StartsWith('*.') -and $HostName.EndsWith($n.Substring(1)) -and ($HostName.Split('.').Count -eq $n.Split('.').Count))) { $ok = $true } }
    if (-not $ok) { $p.Add("the certificate names ($($names -join ', ')) do not include $HostName") }
    return $p.ToArray()
}
function Get-CertificateExpiry([string]$Thumbprint) {
    $c = Get-Item -Path ("Cert:\LocalMachine\My\{0}" -f $Thumbprint) -ErrorAction SilentlyContinue
    if ($c) { return $c.NotAfter } else { return $null }
}

# ------------------------------------------------------------------ file system permissions
# Secrets: SYSTEM and Administrators only (no inheritance).
function Set-SecretFileAcl([string]$Path) {
    & icacls $Path /inheritance:r /grant:r 'SYSTEM:F' /grant:r 'BUILTIN\Administrators:F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed on $Path" }
}
function Set-AdminOnlyFolderAcl([string]$Path) {
    & icacls $Path /inheritance:r /grant:r 'SYSTEM:(OI)(CI)F' /grant:r 'BUILTIN\Administrators:(OI)(CI)F' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "icacls failed on $Path" }
}

# ------------------------------------------------------------------ Windows Authentication helpers
# Lets this server authenticate (NTLM) to its own site name, so the verification run on the server succeeds.
# This is the narrow form documented by Microsoft (a list of host names), NOT DisableLoopbackCheck.
function Add-BackConnectionHostName([string]$HostName) {
    $k = 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa\MSV1_0'
    $cur = @((Get-ItemProperty -Path $k -Name BackConnectionHostNames -ErrorAction SilentlyContinue).BackConnectionHostNames)
    if ($cur -contains $HostName) { return $false }
    $new = @($cur | Where-Object { $_ }) + $HostName
    if ((Get-ItemProperty -Path $k -Name BackConnectionHostNames -ErrorAction SilentlyContinue)) { Set-ItemProperty -Path $k -Name BackConnectionHostNames -Value ([string[]]$new) }
    else { New-ItemProperty -Path $k -Name BackConnectionHostNames -PropertyType MultiString -Value ([string[]]$new) | Out-Null }
    return $true
}

# ------------------------------------------------------------------ scheduled backup
function Register-BackupTask([string]$TaskName, [string]$Script, [string[]]$ScriptArgs, [string]$At) {
    $arg = '-NoProfile -ExecutionPolicy Bypass -File "{0}" {1}' -f $Script, ($ScriptArgs -join ' ')
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg
    $trigger = New-ScheduledTaskTrigger -Daily -At $At
    $principal = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Hours 4) -StartWhenAvailable
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
}
# PostgreSQL password file of the account that runs the backup (SYSTEM); readable by SYSTEM and Administrators only.
function Set-SystemPgPass([string]$Line) {
    $dir = Join-Path $env:SystemRoot 'System32\config\systemprofile\AppData\Roaming\postgresql'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $f = Join-Path $dir 'pgpass.conf'
    if (-not (Test-Path $f)) { Set-Content -Path $f -Value '' -Encoding ASCII }
    Set-SecretFileAcl $f
    $keep = @(Get-Content -Path $f | Where-Object { $_ -and ($_ -notlike ($Line.Substring(0, $Line.LastIndexOf(':')) + ':*')) })
    Set-Content -Path $f -Value ($keep + $Line) -Encoding ASCII
    return $f
}

# ------------------------------------------------------------------ application one-shot runs (outside IIS)
# Starts the application once on a loopback port with the production configuration, waits for /health and stops it.
# Used to prove configuration + database before IIS serves anything, and to let the application create the first
# local administrator (Seed:* values exist only in this process, never in a file).
# Waits until https://<host>/health answers 200 (first start after a pool start or an update can take a few seconds).
function Wait-SiteHealthy([string]$HostName, [int]$TimeoutSec = 120) {
    $deadline = (Get-Date).AddSeconds($TimeoutSec); $last = ''
    while ((Get-Date) -lt $deadline) {
        try {
            $r = Invoke-WebRequest -Uri "https://$HostName/health" -UseDefaultCredentials -UseBasicParsing -TimeoutSec 15
            if ($r.StatusCode -eq 200) { return $true }
            $last = "HTTP $($r.StatusCode)"
        } catch { $last = $_.Exception.Message }
        Start-Sleep -Seconds 2
    }
    Write-Log "The site did not answer /health within $TimeoutSec s (last: $last); the verification below shows details." WARN
    return $false
}

function Invoke-AppHealthRun([string]$AppPath, [hashtable]$ExtraEnv, [int]$Port, [string]$OutFolder, [int]$TimeoutSec = 120) {
    $dotnet = Get-DotnetPath
    if (-not $dotnet) { throw 'dotnet.exe not found (is the .NET Hosting Bundle installed?)' }
    $envs = @{ ASPNETCORE_ENVIRONMENT = 'Production'; ASPNETCORE_URLS = "http://127.0.0.1:$Port"; AllowedHosts = '*'; Security__RedirectToHttps = 'false' }
    if ($ExtraEnv) { foreach ($k in $ExtraEnv.Keys) { $envs[$k] = $ExtraEnv[$k] } }
    $saved = @{}
    foreach ($k in $envs.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process'); Set-ProcessEnv $k ([string]$envs[$k]) }
    $stdout = Join-Path $OutFolder 'first-start.out.log'; $stderr = Join-Path $OutFolder 'first-start.err.log'
    $proc = $null; $status = 'not-started'
    try {
        $proc = Start-Process -FilePath $dotnet -ArgumentList 'CyberLms.Web.dll' -WorkingDirectory $AppPath -PassThru -NoNewWindow -RedirectStandardOutput $stdout -RedirectStandardError $stderr
        $deadline = (Get-Date).AddSeconds($TimeoutSec)
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 2
            if ($proc.HasExited) { $status = "exited ($($proc.ExitCode))"; break }
            try {
                $r = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/health" -UseBasicParsing -TimeoutSec 5
                $status = ($r.Content | ConvertFrom-Json).status; break
            } catch {
                $rp = $_.Exception.PSObject.Properties['Response']
                if ($rp -and $rp.Value) { try { $status = 'http ' + [int]$rp.Value.StatusCode } catch { $status = 'no-answer' } }
            }
        }
    } finally {
        if ($proc -and -not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 1 }
        foreach ($k in $saved.Keys) { Set-ProcessEnv $k $saved[$k] }
    }
    return $status
}
# Runs a one-shot application command (e.g. --install-starter-pack, --bootstrap-admin "DOMAIN\user"); returns @{ ExitCode; Output }
function Invoke-AppCommand([string]$AppPath, [string[]]$Arguments, [hashtable]$ExtraEnv) {
    $dotnet = Get-DotnetPath
    $envs = @{ ASPNETCORE_ENVIRONMENT = 'Production' }
    if ($ExtraEnv) { foreach ($k in $ExtraEnv.Keys) { $envs[$k] = $ExtraEnv[$k] } }
    $saved = @{}
    foreach ($k in $envs.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k, 'Process'); Set-ProcessEnv $k ([string]$envs[$k]) }
    Push-Location $AppPath
    $ErrorActionPreference = 'Continue'   # the application logs to stderr; see Invoke-Psql
    try { $out = & $dotnet 'CyberLms.Web.dll' @Arguments 2>&1; $code = $LASTEXITCODE }
    finally { Pop-Location; foreach ($k in $saved.Keys) { Set-ProcessEnv $k $saved[$k] } }
    return @{ ExitCode = $code; Output = (@($out) | ForEach-Object { "$_" }) }
}
function Get-FreeTcpPort {
    $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0)
    $l.Start(); try { return ([Net.IPEndPoint]$l.LocalEndpoint).Port } finally { $l.Stop() }
}

Export-ModuleMember -Function * -Variable IisFeatures, IisUnwanted
