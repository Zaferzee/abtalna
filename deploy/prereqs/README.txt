CyberLMS offline installer - prerequisite installers
====================================================
Download these on a computer WITH internet access and copy them into THIS folder (prereqs\) before running
Install-CyberLMS.cmd on the isolated server. The installer checks the Authenticode signature of each file
(Microsoft / EnterpriseDB) and refuses a file that is not validly signed.

1. ASP.NET Core 10 Hosting Bundle (always needed on the web server)
   File name pattern : dotnet-hosting-10.0.*-win.exe
   Source            : https://dotnet.microsoft.com/download/dotnet/10.0  ->  "ASP.NET Core Runtime 10.0.x" -> Windows -> "Hosting Bundle"
   Contains          : .NET runtime, ASP.NET Core runtime and the IIS ASP.NET Core Module V2 (it is a full offline installer)
   Use the latest 10.0.x patch release.

2. PostgreSQL 16 (or newer) for Windows x64 - EDB installer
   File name pattern : postgresql-16.*-windows-x64.exe   (17/18 also accepted)
   Source            : https://www.enterprisedb.com/downloads/postgres-postgresql-downloads  (linked from https://www.postgresql.org/download/windows/)
   Needed when       : DatabaseMode = Local (database server on this machine), or to install the client tools (psql, pg_dump,
                       pg_restore) on the web server when the database is on another server. Not needed if PostgreSQL 16+
                       (or its client tools) is already installed on this server.

Optional, not in this folder:
   - Windows Server installation media (ISO) of the SAME version, if IIS features fail to install for lack of
     payload: set IisFeatureSource = 'D:\sources\sxs' in install.settings.psd1.
   - The TLS certificate (.pfx) for the site name, issued by your internal CA: put it anywhere (e.g. C:\Deploy\certs)
     and set PfxPath in install.settings.psd1. Its password is asked at run time.

Record the SHA-256 of each downloaded file (Get-FileHash <file>) in your change ticket.
