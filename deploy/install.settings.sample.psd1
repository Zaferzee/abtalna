# CyberLMS offline installer - settings (copy to install.settings.psd1 and edit). NO passwords here:
# the installer asks for every secret at run time (hidden input) or generates it.
@{
    # Production : real server (certificate from your internal CA, Windows/AD sign-in recommended)
    # Evaluation : test VM only (allows a self-signed certificate); never for real users
    Profile          = 'Production'

    # Site name users type (DNS record must point to this server); must be in the certificate
    HostName         = 'lms.company.local'

    # Windows = Active Directory sign-in only (recommended) | Local = application accounts only (no AD) | Both
    AuthMode         = 'Windows'
    AllowedDomains   = @('CORP')              # NetBIOS domain name(s) allowed to sign in (Windows/Both)
    FirstAdmin       = 'CORP\first.admin'     # first administrator (Windows/Both). Every other domain user starts as an employee.
    LocalAdminUser   = 'admin'                # first local administrator (Local/Both); password asked at run time, must be changed at first sign-in

    # Certificate: Pfx = import a .pfx issued by your internal CA | Thumbprint = already in LocalMachine\My | SelfSigned = Evaluation only
    CertificateSource = 'Pfx'
    PfxPath           = 'C:\Deploy\certs\lms.company.local.pfx'
    CertThumbprint    = ''

    # Folders (data folders must be OUTSIDE AppPath so updates never touch them)
    AppPath          = 'C:\inetpub\cyberlms'
    StoragePath      = 'D:\AppData\CyberLMS\Uploads'
    LogPath          = 'D:\AppData\CyberLMS\Logs'
    BackupPath       = 'E:\Backups\CyberLMS'
    ToolsPath        = 'C:\ProgramData\CyberLMS\Tools'   # scripts kept on the server for backup/restore/updates

    # Database:
    #   Local    = install PostgreSQL on this server from prereqs\ (listens on localhost only)
    #   Remote   = existing PostgreSQL server; the installer creates roles/database/schema with a DBA account you type in
    #   Prepared = the DBA already ran sql\01..04; the installer only asks for the cyberlms_app password and checks it
    DatabaseMode     = 'Local'
    DbHost           = 'localhost'
    DbPort           = 5432
    DbSslMode        = 'Disable'              # Disable for Local; Require (or VerifyFull) for Remote
    DbAdminUser      = 'postgres'             # Local/Remote: PostgreSQL administrator used only during installation
    PgInstallDir     = 'C:\Program Files\PostgreSQL\16'
    PgDataDir        = 'D:\PostgreSQL\16\data'
    PgBin            = ''                     # leave empty to detect (Remote/Prepared need the client tools on this server)

    # Optional content and e-mail
    StarterPack      = $true                  # 12 awareness lessons with assessments + 4 policy templates (drafts)
    SmtpEnabled      = $false
    SmtpHost         = ''
    SmtpPort         = 25
    SmtpSecurity     = 'Auto'                 # Auto | None | StartTls | Ssl
    SmtpSender       = ''                     # e.g. lms@company.local (must be allowed to relay from this server)
    SmtpSenderName   = 'Cybersecurity Awareness Platform'
    SmtpUsername     = ''                     # empty = relay without authentication; otherwise the password is asked at run time

    # Nightly backup (Task Scheduler, runs as SYSTEM with a read-only database role)
    ScheduleBackup   = $true
    BackupTime       = '02:00'
    BackupKeepDays   = 30

    DisplayTimeZone  = 'Arab Standard Time'
    IisFeatureSource = ''                     # e.g. 'D:\sources\sxs' if the server image has no IIS payload
}
