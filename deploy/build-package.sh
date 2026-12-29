#!/usr/bin/env bash
# Builds the production package (framework-dependent, for IIS + ASP.NET Core Hosting Bundle).
# Usage: deploy/build-package.sh [output-dir]      (needs the .NET 10 SDK; runs on Linux/macOS/Windows Git-Bash)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/artifacts}"
STAMP="$(date -u +%Y%m%d-%H%M)"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
PKG="cyberlms-$STAMP-$COMMIT"
rm -rf "$OUT/$PKG" "$OUT/$PKG.zip"; mkdir -p "$OUT/$PKG/app"

dotnet publish "$ROOT/src/CyberLms.Web" -c Release -o "$OUT/$PKG/app" --nologo -p:DebugType=none -p:DebugSymbols=false

# Never ship secrets or machine-specific settings
rm -f "$OUT/$PKG/app/appsettings.Production.json" "$OUT/$PKG/app/appsettings.Development.json" "$OUT/$PKG/app/appsettings.Local.json"
rm -rf "$OUT/$PKG/app/logs" "$OUT/$PKG/app/storage-dev"

cp -r "$ROOT/deploy/sql" "$OUT/$PKG/sql"
# installer and operations scripts (the unified installer: Install-CyberLMS.cmd -> Install-CyberLMS.ps1 + CyberLmsSetup.psm1)
cp "$ROOT/deploy/"*.ps1 "$ROOT/deploy/"*.psm1 "$ROOT/deploy/install.settings.sample.psd1" "$ROOT/deploy/app_offline.htm" "$OUT/$PKG/"
# batch files need CRLF line endings whatever the checkout did
sed 's/\r$//; s/$/\r/' "$ROOT/deploy/Install-CyberLMS.cmd" > "$OUT/$PKG/Install-CyberLMS.cmd"
mkdir -p "$OUT/$PKG/prereqs"; sed 's/\r$//; s/$/\r/' "$ROOT/deploy/prereqs/README.txt" > "$OUT/$PKG/prereqs/README.txt"
mkdir -p "$OUT/$PKG/docs"
for d in OFFLINE_INSTALL.md DEPLOYMENT.md POSTGRESQL.md ACTIVE_DIRECTORY.md BACKUP_RESTORE.md HANDOVER.md PRODUCTION_ACCEPTANCE.md STARTER_CONTENT_PACK.md; do
  [ -f "$ROOT/docs/$d" ] && cp "$ROOT/docs/$d" "$OUT/$PKG/docs/"
done
[ -f "$ROOT/docs/offline-install/CyberLMS-Offline-Requirements-AR.docx" ] && cp "$ROOT/docs/offline-install/"CyberLMS-Offline-Requirements-AR.* "$OUT/$PKG/docs/" || true
APPCOMMIT="$(git -C "$ROOT" log -1 --format=%h -- src 2>/dev/null || echo unknown)"
printf 'CyberLMS package %s\ncommit %s\napplication source (last change under src/) %s\nbuilt (UTC) %s\n' "$PKG" "$COMMIT" "$APPCOMMIT" "$STAMP" > "$OUT/$PKG/VERSION.txt"
( cd "$OUT/$PKG" && find . -type f ! -name SHA256SUMS.txt -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS.txt )
( cd "$OUT" && zip -qr "$PKG.zip" "$PKG" )
echo "Package: $OUT/$PKG.zip"
echo "Files in app/: $(find "$OUT/$PKG/app" -type f | wc -l)"
