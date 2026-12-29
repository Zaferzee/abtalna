# Offline installation: one package, one command

This document is for the server team. The Arabic requirements document for all teams is
`docs/offline-install/CyberLMS-Offline-Requirements-AR.docx` (also `.pdf`). Both documents describe the same installer.

The installer works on a Windows Server that has **no internet access**. It uses only the files in the package and in its `prereqs\` folder. Nothing is downloaded while it runs, and the application makes no calls to a cloud service or CDN.

## 1. What to carry to the server

```
cyberlms-<date>-<commit>\            (unzip the package to C:\Deploy\)
  Install-CyberLMS.cmd             <- right-click > Run as administrator
  Install-CyberLMS.ps1, CyberLmsSetup.psm1, 01..03-*.ps1, Backup.ps1, Restore.ps1, Bootstrap-Admin.ps1
  install.settings.sample.psd1     <- copy to install.settings.psd1 and edit (no passwords in it)
  app\  sql\  docs\  app_offline.htm  SHA256SUMS.txt  VERSION.txt
  prereqs\                         <- YOU add these files (downloaded once on a connected machine):
     dotnet-hosting-10.0.x-win.exe          ASP.NET Core 10 Hosting Bundle (Microsoft)
     postgresql-16.x-windows-x64.exe        PostgreSQL 16 (EnterpriseDB build; 17/18 also accepted). Only for DatabaseMode Local, or
                                            when this server has no psql/pg_dump (Remote/Prepared)
  certs\lms.company.local.pfx      <- certificate from your internal CA (CertificateSource = Pfx)
```

- Check `SHA256SUMS.txt` against the hash published with the release.
- Write down the SHA-256 of each file in `prereqs\`.
- The installer checks the package hashes itself. It also refuses a prerequisite installer whose Authenticode signature is not valid or does not come from Microsoft or EnterpriseDB.

## 2. Server requirements (checked automatically in step 1)

| Item | Requirement |
|---|---|
| OS | Windows Server 2019 or newer (2022/2025 recommended). Physical or VM. |
| Size | Recommended: 4 vCPU, 8 GB RAM (16 GB if PostgreSQL runs on the same server), 40 GB free on the data drive. The installer warns below 2 CPUs / 4 GB RAM / 20 GB free and stops below 5 GB free. |
| Account | Local administrator. For AuthMode Windows/Both the server must be joined to the domain. |
| DNS | An A record for `HostName` pointing to this server (if it does not resolve, the installer only warns). |
| Ports | 443 and 80 must be free; only http.sys/IIS may use them. PostgreSQL uses 5432 on localhost only. |
| Certificate | Must include `HostName` in its SAN, have its private key, and be valid. Self-signed is allowed only in the Evaluation profile. |
| IIS payload | Either built into the image, or `IisFeatureSource` points at the ISO's `\sources\sxs`. |
| Reboot | Restart the server first if Windows reports a pending restart (the installer warns; an installer step may fail otherwise). |

## 3. Run

1. Copy `install.settings.sample.psd1` to `install.settings.psd1` and fill it in. Each key is explained in the file. **Do not put passwords in it.**
2. Right-click `Install-CyberLMS.cmd` and choose **Run as administrator**. If `install.settings.psd1` is missing, the .cmd creates it from the sample and opens Notepad.
3. Answer the hidden password prompts:
   - **PostgreSQL administrator**:
     - Local: chosen now; it becomes the `postgres` password.
     - Remote: the password of the DBA account.
   - `cyberlms_owner`: press Enter to have one generated. It is shown **once** at the end; hand it to the DBA.
   - **PFX password**.
   - **First local admin** (Local/Both): this password must be changed at first sign-in.
   - **SMTP password**: asked only if `SmtpUsername` is set.
   - The application's own database password is always generated. It is written only to the protected configuration file.

The 12 steps (fresh install):

| # | Step | What it does |
|---|---|---|
| 1 | Pre-flight | Checks everything in section 2 plus the settings themselves. If anything is wrong it **changes nothing** and lists every problem. |
| 2 | IIS features | Installs the IIS role with Windows Authentication, static content, logging, request filtering and compression. Removes WebDAV and directory browsing. |
| 3 | Hosting Bundle | Runs `/install /quiet /norestart`, restarts IIS, then checks the ASP.NET Core 10 runtime and AspNetCoreModuleV2. |
| 4 | PostgreSQL | **Local**: silent install (the password goes through a temporary ACL'd option file); listens on `localhost` only; scram-sha-256. **Remote/Prepared**: installs the client tools only if they are missing. |
| 5 | Database | Creates the roles `cyberlms_owner` (owns the schema) and `cyberlms_app` (runtime: data only, cannot change the schema, AuditLogs is append-only), plus the database. Applies the schema as the owner and sets grants, then runs the same checks as `sql/04-verify.sql`. Creates the read-only `cyberlms_backup` role. **Prepared**: only connects as `cyberlms_app` and checks the migration count. |
| 6 | Certificate | Imports the PFX into LocalMachine\My (private key not exportable), or uses the thumbprint. Checks the SAN, the private key and the expiry date. |
| 7 | Folders | Creates the data, log, backup and tools folders. Backups and tools get SYSTEM/Administrators-only ACLs. Scripts and SQL are copied to `ToolsPath` for later use. |
| 8 | Configuration | Writes `appsettings.Production.json`. The ACL (SYSTEM, Administrators, read for the pool) is set **before** any secret is written. `AutoMigrate=false`. |
| 9 | IIS site | Creates the pool (No Managed Code, 64-bit, AlwaysRunning, ApplicationPoolIdentity) and the site with HTTPS 443 and HTTP 80 (the app redirects 80 to HTTPS). Sets up authentication for the mode. Windows/Both: also sets `BackConnectionHostNames` so that sign-in works when testing on the server itself. |
| 10 | First start | Starts the app once outside IIS with the production configuration and checks `/health`. Creates the first administrator (`--bootstrap-admin` and/or the local admin), then installs the starter pack. Doing this **before** the site starts avoids the settings-cache problem in STARTER_CONTENT_PACK.md. |
| 11 | Start + verify | Starts the pool and site, then runs `03-Verify-Deployment.ps1`: health, HTTPS, redirect, headers, config not downloadable, folder ACLs, authentication per mode, certificate valid for 30+ days. |
| 12 | Backup | Creates the task **CyberLMS Nightly Backup** (SYSTEM, `BackupTime`; uses the `cyberlms_backup` role through SYSTEM's pgpass.conf) and takes a first backup now. |

- A summary, notes and the one-time owner password are shown at the end.
- The log is in `C:\ProgramData\CyberLMS\install\install-<time>.log`. It never contains passwords; the owner password is shown on screen only and never logged.

**Stopped half way?** Fix the problem it names and run the same command again. The installer checks each step again but does not redo finished work:

- existing roles and database are kept;
- the existing configuration is kept unless `-ReconfigureSettings` is given, which rotates the app password;
- the starter pack is installed only once.

## 4. Update to a newer package

```
Install-CyberLMS.cmd -Update
```

1. Takes a backup first, using the scheduled-task configuration.
2. Replaces the application files. The configuration, `Storage` and keys are kept, and the maintenance page is shown meanwhile.
3. Applies new migrations as the owner (Prepared: asks the DBA to run `sql\02` and `sql\03` first).
4. Copies the new tools, starts the site and runs the verification.

Rollback is described in `DEPLOYMENT.md` and `BACKUP_RESTORE.md`.

## 5. Choosing the modes

| | Choose when |
|---|---|
| `AuthMode = Windows` (recommended) | The server is in the domain. The first admin is `FirstAdmin`; every other domain user starts as an employee, never as an admin. Kerberos needs `setspn -S HTTP/<HostName> <server>` (the installer prints it). The intranet zone or GPO must allow automatic sign-in. |
| `AuthMode = Local` | No AD (an isolated network). Accounts are created in the app. |
| `AuthMode = Both` | Transition period. |
| `DatabaseMode = Local` | One server, small organisations. |
| `DatabaseMode = Remote` | A central PostgreSQL server and a DBA who can type a **superuser-equivalent** password during installation (PostgreSQL 16 needs this to `SET ROLE cyberlms_owner` and create the database for it). |
| `DatabaseMode = Prepared` | The DBA does not hand out such an account. The DBA runs `sql\01..04` (see `POSTGRESQL.md`), then gives you only the `cyberlms_app` password. |

## 6. Automation (no prompts)

```powershell
$s = @{ DbAdmin = (Read-Host -AsSecureString); LocalAdmin = ...; Pfx = ...; Smtp = ...; OwnerDb = ...; AppDb = ... }   # SecureString values
.\Install-CyberLMS.ps1 -SettingsFile .\install.settings.psd1 -Secrets $s
```

- When `-Secrets` is given, the installer never prompts.
- A required secret that is missing stops the run.
- An optional one (`OwnerDb`) is generated.

## 7. How it was tested (2026-12-29) and what was not

The package was installed by `tests/installer/Invoke-VirtualServerInstall.ps1` on a **virtual Windows Server**:

- PowerShell 7 on Linux, with real PostgreSQL 16, the real .NET 10 application, real TLS (internal-CA certificate), real file permissions for an unprivileged pool account, and a Chromium browser.
- `tests/installer/WindowsServerSim.ps1` replaces the Windows-only parts: IIS cmdlets, the certificate store, the registry, icacls, robocopy, Task Scheduler and Authenticode.

**49/49 checks passed (three consecutive runs):**

- **E:** Windows sign-in on a workgroup server is refused, and nothing changes.
- **D:** a bad host name, storage inside the app folder, self-signed in Production and an unsigned installer are all reported in one pass, and nothing changes.
- **A:** full install:
  - roles not privileged; backup role read-only;
  - health is healthy over HTTPS;
  - the config file is readable by the pool only; the pool cannot write the app folder or read backups;
  - 27/27 verification checks;
  - first backup and the scheduled-task command both produce a restorable dump; two backups in the same second never share a folder;
  - no password appears in any log, console output, backup, tool copy or settings copy.
- **B:** a re-run changes nothing.
- **F:** a wrong DBA password gives a clean stop and the site keeps running.
- **C:** an update takes a backup first and keeps the configuration.
- **G:** a Prepared database works, and a wrong app password is refused.

On the site the installer created, the browser acceptance tests passed:

- first sign-in with the forced password change;
- interactive phishing 31/31, acceptable use 22/22, account and identity 22/22;
- 17 pages, 0 errors, 0 external requests.

`tests/installer/Test-Ps51Compat.ps1` checks every script for Windows PowerShell 5.1 problems; 0 were found.

**Not tested here; test on a real VM before go-live:**

- real IIS and ANCM hosting;
- Windows Authentication, Kerberos and the SPN against a real domain;
- the EnterpriseDB installer's own option names;
- real Authenticode signatures of the downloaded installers;
- Group Policy that enforces the `AllSigned` execution policy (then the scripts must be signed by your code-signing certificate);
- Windows PowerShell 5.1 running the scripts (only static checks were done).

The intended order is: an Evaluation run on a test VM, then the independent review, then Production.

Bugs that this test found and fixed in scripts that already existed:

- `Backup.ps1 -Db` could never run: the name collides with the `-Debug` alias. It is now `-Database`.
- The Arabic maintenance page in `02-Deploy-Site.ps1` and `Restore.ps1` would appear garbled under Windows PowerShell 5.1. It is now a UTF-8 file.
- `03-Verify-Deployment.ps1` counted failures wrongly under strict mode, and its results table did not appear in logs or captured output.
- `Backup.ps1`: two backups started in the same second (for example the update's backup right after another one) wrote into the same folder and overwrote each other. It now adds `_2`, `_3`, ...
- The installer now waits for `/health` after starting the site, before it verifies (the first start after an update can take a few seconds).
