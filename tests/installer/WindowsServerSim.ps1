<#
Virtual Windows Server for testing deploy\Install-CyberLMS.ps1 on Linux (PowerShell 7, run as root).
Dot-source this file, then run the installer unchanged. What is REAL and what is SIMULATED:

  REAL       PostgreSQL 16 (roles, database, schema, grants, verification, backup role, pg_dump/pg_restore), the published
             application (first start, first administrator, starter pack, IIS-like hosting with HTTPS on 443 + HTTP on 80
             under an unprivileged account), 03-Verify-Deployment.ps1 HTTP checks, Backup.ps1, package integrity, settings
             parsing, secret handling and logs.
  SIMULATED  Windows features, the Hosting Bundle / PostgreSQL installers (recorded; PostgreSQL "installation" sets the
             superuser password on the local cluster), Authenticode signatures, the certificate store (PFX loaded with
             .NET), IIS configuration (kept in memory; started sites run on Kestrel), NTFS ACLs (recorded and mapped to
             POSIX owner/mode so the unprivileged "application pool" account really is limited), robocopy, Task Scheduler,
             registry. Windows Authentication / Active Directory cannot be exercised here.
#>
$ErrorActionPreference = 'Stop'
$global:Sim = @{
    Root = $env:SIM_ROOT; PoolUser = 'apppool'; PgBase = (Join-Path $env:SIM_ROOT 'pg'); Os = @{ PartOfDomain = $false; Domain = 'WORKGROUP' }
    HostingInstalled = $false; PgInstalled = $false; Installers = @(); Features = @(); Certs = @{}; Acl = @{}; Tasks = @{}; BackConnection = @()
    Iis = @{ Pools = @{}; Sites = @{}; Config = @{} }; Proc = $null; Unsigned = @()
}

# ---------------------------------------------------------------- overrides injected into CyberLmsSetup.psm1 when it is imported
$global:SimModuleOverrides = {
    function script:Test-Administrator { $true }
    function script:Get-OsInfo { @{ Caption = 'Microsoft Windows Server 2022 Standard (simulated)'; Build = 20348; IsServer = $true; Is64Bit = $true
                                    PartOfDomain = $global:Sim.Os.PartOfDomain; Domain = $global:Sim.Os.Domain; ComputerName = 'LMS-SRV01'; MemoryGB = 16; LogicalProcessors = 4 } }
    function script:Test-PendingReboot { $false }
    function script:Get-PortListeners([int]$Port) { @() }
    function script:Get-LocalAddresses { @('127.0.0.1', '::1') }
    function script:Get-FileSigner([string]$Path) {
        $n = Split-Path $Path -Leaf
        if ($global:Sim.Unsigned -contains $n) { return @{ Valid = $false; Subject = ''; Status = 'NotSigned' } }
        if ($n -like 'dotnet-hosting-*') { return @{ Valid = $true; Subject = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'; Status = 'Valid' } }
        if ($n -like 'postgresql-*') { return @{ Valid = $true; Subject = 'CN=EnterpriseDB Corporation, O=EnterpriseDB Corporation, L=Bedford, S=Massachusetts, C=US'; Status = 'Valid' } }
        return @{ Valid = $false; Subject = ''; Status = 'UnknownError' }
    }
    function script:Install-IisFeatures([string]$Source) { $global:Sim.Features += $script:IisFeatures; @{ RestartNeeded = $false; Removed = @() } }
    function script:Get-DotnetPath { '/usr/bin/dotnet' }
    function script:Test-AspNetCoreRuntime([int]$Major = 10) { $global:Sim.HostingInstalled }
    function script:Test-AspNetCoreModule { $global:Sim.HostingInstalled }
    function script:Invoke-Installer([string]$Path, [string[]]$Arguments) {
        $global:Sim.Installers += ('{0} {1}' -f (Split-Path $Path -Leaf), ($Arguments -join ' '))
        if ((Split-Path $Path -Leaf) -like 'dotnet-hosting-*') { $global:Sim.HostingInstalled = $true }
        return 0
    }
    function script:Restart-Iis { }
    function script:Get-PostgresInstallations {
        if (-not $global:Sim.PgInstalled) { return @() }
        @([pscustomobject]@{ Version = '16.6'; Base = $global:Sim.PgBase; Data = '/var/lib/postgresql/16/main'; ServiceName = 'postgresql-x64-16' })
    }
    function script:Install-PostgresServer([string]$Installer, [securestring]$SuperPassword, [string]$InstallDir, [string]$DataDir, [int]$Port, [string]$WorkDir) {
        $global:Sim.Installers += ('{0} --optionfile <temporary file, deleted>' -f (Split-Path $Installer -Leaf))
        # "fresh" server: superuser password from the installer, EDB default listen_addresses = '*'
        $pw = ConvertTo-PlainText $SuperPassword
        "ALTER ROLE postgres PASSWORD '$pw';`nALTER SYSTEM SET listen_addresses = '*';" | & runuser -u postgres -- psql -q -X -d postgres | Out-Null
        & pg_ctlcluster 16 main restart
        $global:Sim.PgInstalled = $true
        return 0
    }
    function script:Install-PostgresClientTools([string]$Installer, [string]$InstallDir) { $global:Sim.Installers += (Split-Path $Installer -Leaf) + ' (client tools)'; $global:Sim.PgInstalled = $true; 0 }
    function script:Restart-PostgresService([string]$ServiceName) { & pg_ctlcluster 16 main restart }
    function script:Import-SiteCertificate([string]$PfxPath, [securestring]$PfxPassword) {
        $pw = ConvertTo-PlainText $PfxPassword
        $c = New-Object Security.Cryptography.X509Certificates.X509Certificate2($PfxPath, $pw, 'Exportable')
        $global:Sim.Certs[$c.Thumbprint] = @{ Cert = $c; Pfx = $PfxPath; Password = $pw }
        return $c.Thumbprint
    }
    function script:Add-BackConnectionHostName([string]$HostName) { if ($global:Sim.BackConnection -contains $HostName) { return $false }; $global:Sim.BackConnection += $HostName; $true }
    function script:Register-BackupTask([string]$TaskName, [string]$Script, [string[]]$ScriptArgs, [string]$At) {
        $global:Sim.Tasks[$TaskName] = @{ Script = $Script; Args = ($ScriptArgs -join ' '); At = $At; User = 'NT AUTHORITY\SYSTEM' }
    }
}

# ---------------------------------------------------------------- global command stubs (Windows-only commands used by the scripts)
function global:Import-Module {
    param([string]$Name, [switch]$Force, [switch]$DisableNameChecking, [string]$ErrorAction)
    if ($Name -eq 'WebAdministration') { return }
    $m = Microsoft.PowerShell.Core\Import-Module -Name $Name -Force:$Force -DisableNameChecking:$DisableNameChecking -PassThru -Global
    if ($m.Name -eq 'CyberLmsSetup') {
        & $m $global:SimModuleOverrides                                     # calls made inside the module
        $g = $global:SimModuleOverrides.ToString() -replace 'function script:', 'function global:' -replace '\$script:IisFeatures', '@(''Web-Server'')'
        & ([scriptblock]::Create($g))                                       # calls made by the installer script (imported copies)
    }
}
function global:Get-Item {
    param([string]$Path, [string]$ErrorAction, [string]$LiteralPath)
    if ($Path -like 'Cert:\LocalMachine\My\*') {
        $t = $Path.Split('\')[-1].ToUpperInvariant()
        if (-not $global:Sim.Certs.ContainsKey($t)) { if ($ErrorAction -eq 'SilentlyContinue') { return $null }; throw "Cannot find path '$Path' because it does not exist." }
        $c = $global:Sim.Certs[$t].Cert
        $san = $c.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' } | Select-Object -First 1
        $names = @(); if ($san) { $names = @([regex]::Matches($san.Format($false), 'DNS(?: Name)?[:=]([^,\s]+)') | ForEach-Object { $_.Groups[1].Value }) }
        $o = $c | Select-Object Thumbprint, NotAfter, HasPrivateKey, Subject
        $o | Add-Member -NotePropertyName DnsNameList -NotePropertyValue $names
        return $o
    }
    if ($LiteralPath) { return Microsoft.PowerShell.Management\Get-Item -LiteralPath $LiteralPath }
    if ($ErrorAction) { return Microsoft.PowerShell.Management\Get-Item -Path $Path -ErrorAction $ErrorAction }
    Microsoft.PowerShell.Management\Get-Item -Path $Path
}
function global:Test-Path {
    param([string]$Path, [string]$LiteralPath, [string]$PathType)
    if ($Path -like 'IIS:\AppPools\*') { return $global:Sim.Iis.Pools.ContainsKey($Path.Split('\')[-1]) }
    if ($Path -like 'IIS:\Sites\*') { return $global:Sim.Iis.Sites.ContainsKey($Path.Split('\')[-1]) }
    if ($Path -like 'HKLM:\*') { return $false }
    $p = @{}; if ($LiteralPath) { $p.LiteralPath = $LiteralPath } else { $p.Path = $Path }; if ($PathType) { $p.PathType = $PathType }
    Microsoft.PowerShell.Management\Test-Path @p
}
function global:Set-ItemProperty {
    param([string]$Path, [string]$Name, $Value)
    if ($Path -like 'IIS:\*') {
        $kind, $n = $Path.Substring(5).Split('\'); $bag = $(if ($kind -eq 'AppPools') { $global:Sim.Iis.Pools[$n] } else { $global:Sim.Iis.Sites[$n] })
        $bag.Props[$Name] = $Value; return
    }
    Microsoft.PowerShell.Management\Set-ItemProperty -Path $Path -Name $Name -Value $Value
}
function global:Get-ItemProperty {
    param([string]$Path, [string]$Name, [string]$ErrorAction)
    if ($Path -like 'IIS:\AppPools\*') {
        $p = $global:Sim.Iis.Pools[$Path.Split('\')[-1]].Props
        return [pscustomobject]@{ managedRuntimeVersion = $p['managedRuntimeVersion']; enable32BitAppOnWin64 = $p['enable32BitAppOnWin64']
                                  processModel = [pscustomobject]@{ identityType = $p['processModel.identityType']; loadUserProfile = $p['processModel.loadUserProfile'] } }
    }
    if ($Path -like 'HKLM:\*') { return $null }
    $a = @{ Path = $Path }; if ($Name) { $a.Name = $Name }; if ($ErrorAction) { $a.ErrorAction = $ErrorAction }
    Microsoft.PowerShell.Management\Get-ItemProperty @a
}
function global:New-WebAppPool([string]$Name) {
    $global:Sim.Iis.Pools[$Name] = @{ Props = @{ managedRuntimeVersion = 'v4.0'; enable32BitAppOnWin64 = $false; 'processModel.identityType' = 'ApplicationPoolIdentity' }; State = 'Started' }
    if (-not (& id -u $global:Sim.PoolUser 2>$null)) { & useradd -r -M -s /usr/sbin/nologin $global:Sim.PoolUser }
}
function global:New-Website([string]$Name, [string]$PhysicalPath, [string]$ApplicationPool, [string]$HostHeader, [int]$Port, [switch]$Ssl, [int]$SslFlags) {
    $global:Sim.Iis.Sites[$Name] = @{ Props = @{ physicalPath = $PhysicalPath; applicationPool = $ApplicationPool }; State = 'Started'; Bindings = New-Object System.Collections.ArrayList }
    New-WebBinding -Name $Name -Protocol 'https' -Port $Port -HostHeader $HostHeader -SslFlags $SslFlags
}
function global:Get-Website([string]$Name, [string]$ErrorAction) { if ($global:Sim.Iis.Sites.ContainsKey($Name)) { [pscustomobject]@{ Name = $Name } } }
function global:New-WebBinding([string]$Name, [string]$Protocol, [int]$Port, [string]$HostHeader, [int]$SslFlags) {
    $b = [pscustomobject]@{ protocol = $Protocol; bindingInformation = "*:${Port}:$HostHeader"; sslFlags = $SslFlags; certificateHash = $null }
    $b | Add-Member -MemberType ScriptMethod -Name AddSslCertificate -Value { param($thumb, $store) $this.certificateHash = $thumb.ToUpperInvariant() }
    [void]$global:Sim.Iis.Sites[$Name].Bindings.Add($b)
}
function global:Get-WebBinding([string]$Name, [string]$Protocol, [string]$ErrorAction) {
    if (-not $global:Sim.Iis.Sites.ContainsKey($Name)) { return }
    $global:Sim.Iis.Sites[$Name].Bindings | Where-Object { -not $Protocol -or $_.protocol -eq $Protocol }
}
function global:Set-WebConfigurationProperty([string]$PSPath, [string]$Location, [string]$Filter, [string]$Name, $Value) { $global:Sim.Iis.Config["$Location|$Filter|$Name"] = $Value }
function global:Get-WebConfigurationProperty([string]$PSPath, [string]$Location, [string]$Filter, [string]$Name) { [pscustomobject]@{ Value = $global:Sim.Iis.Config["$Location|$Filter|$Name"] } }
function global:Clear-WebConfiguration([string]$PSPath, [string]$Location, [string]$Filter) { $global:Sim.Iis.Config["$Location|$Filter"] = @() }
function global:Add-WebConfiguration([string]$PSPath, [string]$Location, [string]$Filter, $Value) { $global:Sim.Iis.Config["$Location|$Filter"] = @($global:Sim.Iis.Config["$Location|$Filter"]) + $Value.value }
function global:Get-WebGlobalModule { if ($global:Sim.HostingInstalled) { [pscustomobject]@{ Name = 'AspNetCoreModuleV2' } } }
function global:Get-WebAppPoolState([string]$Name) { [pscustomobject]@{ Value = $global:Sim.Iis.Pools[$Name].State } }
function global:Get-WebsiteState([string]$Name) { [pscustomobject]@{ Value = $global:Sim.Iis.Sites[$Name].State } }
function global:Stop-WebAppPool([string]$Name) { if ($global:Sim.Iis.Pools[$Name].State -eq 'Stopped') { throw 'already stopped' }; $global:Sim.Iis.Pools[$Name].State = 'Stopped'; Stop-SimHost }
function global:Stop-Website([string]$Name) { if ($global:Sim.Iis.Sites[$Name].State -eq 'Stopped') { throw 'already stopped' }; $global:Sim.Iis.Sites[$Name].State = 'Stopped'; Stop-SimHost }
function global:Start-WebAppPool([string]$Name) { if ($global:Sim.Iis.Pools[$Name].State -eq 'Started') { throw "The object '$Name' is already started (IIS behaviour)" }; $global:Sim.Iis.Pools[$Name].State = 'Started'; Start-SimHostIfReady }
function global:Start-Website([string]$Name) { if ($global:Sim.Iis.Sites[$Name].State -eq 'Started') { throw "The object '$Name' is already started (IIS behaviour)" }; $global:Sim.Iis.Sites[$Name].State = 'Started'; Start-SimHostIfReady }
function global:Restart-WebAppPool([string]$Name) { if ($global:Sim.Iis.Pools[$Name].State -ne 'Started') { throw 'cannot restart a stopped pool' }; Stop-SimHost; Start-SimHostIfReady }

# "IIS" hosting: a started site + started pool = the application on Kestrel, as the unprivileged pool account, on 443 (cert from the binding) and 80
function global:Stop-SimHost { if ($global:Sim.Proc -and -not $global:Sim.Proc.HasExited) { & pkill -u $global:Sim.PoolUser -f 'CyberLms.Web.dll'; Start-Sleep -Seconds 1 }; $global:Sim.Proc = $null }
function global:Start-SimHostIfReady {
    foreach ($sn in $global:Sim.Iis.Sites.Keys) {
        $site = $global:Sim.Iis.Sites[$sn]; $pool = $global:Sim.Iis.Pools[$site.Props.applicationPool]
        if ($site.State -ne 'Started' -or $pool.State -ne 'Started' -or $global:Sim.Proc) { continue }
        if (Test-Path (Join-Path $site.Props.physicalPath 'app_offline.htm')) { continue }
        Apply-SimAcls
        $b = $site.Bindings | Where-Object { $_.protocol -eq 'https' } | Select-Object -First 1
        $cert = $global:Sim.Certs[$b.certificateHash]
        $pfx = Join-Path $global:Sim.Root 'iis-sslcert.pfx'; Copy-Item $cert.Pfx $pfx -Force; & chgrp $global:Sim.PoolUser $pfx; & chmod 640 $pfx
        $out = Join-Path $global:Sim.Root 'iis-w3wp.log'
        $envs = "ASPNETCORE_ENVIRONMENT=Production Kestrel__Endpoints__Https__Url=https://0.0.0.0:443 Kestrel__Endpoints__Https__Certificate__Path=$pfx Kestrel__Endpoints__Https__Certificate__Password=$($cert.Password) Kestrel__Endpoints__Http__Url=http://0.0.0.0:80 HOME=/tmp DOTNET_CLI_HOME=/tmp"
        $global:Sim.Proc = Start-Process -FilePath 'runuser' -ArgumentList (@('-u', $global:Sim.PoolUser, '--', 'env') + $envs.Split(' ') + @('dotnet', 'CyberLms.Web.dll')) -WorkingDirectory $site.Props.physicalPath -PassThru -RedirectStandardOutput $out -RedirectStandardError "$out.err"
        for ($i = 0; $i -lt 60; $i++) { Start-Sleep -Milliseconds 500; try { $null = Invoke-WebRequest -Uri 'http://127.0.0.1:80/health' -UseBasicParsing -TimeoutSec 2 -MaximumRedirection 0 -SkipHttpErrorCheck; break } catch { } }
    }
}

# NTFS ACLs: recorded per path, mapped to POSIX so the pool account gets exactly what icacls granted
function global:icacls {
    $path = $args[0]; $grants = @(); $i = 1
    while ($i -lt $args.Count) {
        $a = "$($args[$i])"
        if ($a -in '/grant', '/grant:r') { $grants += "$($args[$i + 1])"; $i += 2; continue }
        if ($a -eq '/inheritance:r') { $global:Sim.Acl[$path] = @(); $i++; continue }
        $i++
    }
    if ($grants.Count -eq 0 -and $args.Count -eq 1) {
        # query: print like icacls
        $lines = @(); foreach ($g in @($global:Sim.Acl[$path])) { $who, $r = $g -split ':', 2; $r = $r -replace '\)(?=[A-Z]+$)', ')(' ; if ($r -notmatch '\)$') { $r = $r + ')' }; if ($r -notmatch '^\(') { $r = '(' + $r }; $lines += "$path $who`:$r" }
        $global:LASTEXITCODE = 0; return $lines
    }
    if (-not $global:Sim.Acl.ContainsKey($path)) { $global:Sim.Acl[$path] = @() }
    foreach ($g in $grants) { $who = ($g -split ':', 2)[0]; $global:Sim.Acl[$path] = @($global:Sim.Acl[$path] | Where-Object { ($_ -split ':', 2)[0] -ne $who }) + $g }
    # files: apply at once (SYSTEM/Administrators only -> 600 root; + pool read -> 640 root:pool)
    if ((Microsoft.PowerShell.Management\Test-Path -LiteralPath $path -PathType Leaf)) {
        if (@($global:Sim.Acl[$path] | Where-Object { $_ -like 'IIS AppPool\*' }).Count) { & chown "root:$($global:Sim.PoolUser)" $path 2>$null; & chmod 640 $path } else { & chown root:root $path; & chmod 600 $path }
    }
    $global:LASTEXITCODE = 0
}
function global:Apply-SimAcls {
    $u = $global:Sim.PoolUser
    foreach ($path in @($global:Sim.Acl.Keys)) {
        if (-not (Microsoft.PowerShell.Management\Test-Path -LiteralPath $path)) { continue }
        $g = @($global:Sim.Acl[$path] | Where-Object { $_ -like 'IIS AppPool\*' })
        $isDir = (Microsoft.PowerShell.Management\Get-Item -LiteralPath $path).PSIsContainer
        & chown -R root:root $path
        if ($g | Where-Object { $_ -match '\bM\b|\(M\)|:M$|\)M$' }) { & chown -R "${u}:root" $path; & chmod -R u+rwX,go-rwx $path }
        elseif ($g | Where-Object { $_ -match 'RX' }) { & chmod -R u=rwX,go=rX $path }
        elseif ($g | Where-Object { $_ -match ':R$' }) { & chgrp $u $path; & chmod 640 $path }
        elseif (-not $isDir) { & chmod 600 $path }      # SYSTEM/Administrators only
        else { & chmod -R go-rwx $path }
    }
    # files inside the application folder that carry their own ACL keep it (secrets file) - re-apply them last
    foreach ($path in @($global:Sim.Acl.Keys | Where-Object { -not (Microsoft.PowerShell.Management\Get-Item -LiteralPath $_ -ErrorAction SilentlyContinue).PSIsContainer })) {
        $g = @($global:Sim.Acl[$path] | Where-Object { $_ -like 'IIS AppPool\*' })
        if ($g | Where-Object { $_ -match ':R$' }) { & chown root:$u $path; & chmod 640 $path } elseif (-not $g) { & chown root:root $path; & chmod 600 $path }
    }
}

# robocopy: /E, /MIR, /XF <names...>, /XD <names...>; exit code 1 = files copied (0-7 = success, like the real tool)
function global:robocopy {
    $src = $args[0]; $dst = $args[1]; $xf = @(); $xd = @(); $mir = $false; $mode = ''
    foreach ($a in $args[2..($args.Count - 1)]) {
        $a = "$a"
        if ($a -eq '/XF') { $mode = 'xf'; continue }; if ($a -eq '/XD') { $mode = 'xd'; continue }
        if ($a.StartsWith('/')) { $mode = ''; if ($a -eq '/MIR') { $mir = $true }; continue }
        if ($mode -eq 'xf') { $xf += $a } elseif ($mode -eq 'xd') { $xd += $a }
    }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    $srcFull = (Resolve-Path $src).Path
    foreach ($f in Get-ChildItem -LiteralPath $srcFull -Recurse -File) {
        $rel = $f.FullName.Substring($srcFull.Length).TrimStart('/')
        if ($xf -contains $f.Name) { continue }
        if (@($rel.Split('/') | Select-Object -SkipLast 1 | Where-Object { $xd -contains $_ }).Count) { continue }
        $t = Join-Path $dst $rel; New-Item -ItemType Directory -Force -Path (Split-Path $t -Parent) | Out-Null; Copy-Item -LiteralPath $f.FullName -Destination $t -Force
    }
    if ($mir) { foreach ($f in Get-ChildItem -LiteralPath $dst -Recurse -File) { $rel = $f.FullName.Substring((Resolve-Path $dst).Path.Length).TrimStart('/'); if (-not (Test-Path (Join-Path $srcFull $rel))) { Remove-Item -LiteralPath $f.FullName -Force } } }
    $global:LASTEXITCODE = 1
}
function global:iisreset { $global:LASTEXITCODE = 0 }
