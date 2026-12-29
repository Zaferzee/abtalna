<#
.SYNOPSIS  Static checks that the deployment scripts parse and run on Windows PowerShell 5.1 (the default shell of Windows Server),
           even when the checks themselves run on PowerShell 7 (e.g. on the build machine). Exit code = number of problems.
  * parse errors
  * PowerShell 7-only syntax: ternary ?:, ?? / ??=, && / || pipeline chains, ?. / ?[] null-conditional access
  * PowerShell 7-only parameters: ConvertFrom-Json -AsHashtable, Join-Path -AdditionalChildPath, Invoke-WebRequest/RestMethod -SkipCertificateCheck,
    Get-Content -AsByteStream, Set/Add/Out-* -Encoding utf8NoBOM/utf8BOM, Start-Process -Environment, ForEach-Object -Parallel, Test-Json
  * Invoke-WebRequest without -UseBasicParsing (5.1 then needs the Internet Explorer engine, absent on Server Core)
  * non-ASCII characters in a file without a UTF-8 BOM (5.1 reads such files in the ANSI code page)
#>
param([Parameter(Mandatory)][string[]]$Path)
$problems = 0
function Report($file, $line, $msg) { $script:problems++; Write-Host ("{0}:{1}: {2}" -f $file, $line, $msg) -ForegroundColor Red }
$files = foreach ($p in $Path) { Get-ChildItem -Path $p -Include *.ps1, *.psm1, *.psd1 -Recurse -File }
foreach ($f in $files) {
    $bytes = [IO.File]::ReadAllBytes($f.FullName)
    $bom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
    if (-not $bom -and ($bytes | Where-Object { $_ -gt 0x7F } | Select-Object -First 1)) { Report $f.Name 0 'non-ASCII characters without a UTF-8 BOM (Windows PowerShell 5.1 would misread them)' }
    $tokens = $null; $errs = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errs)
    foreach ($e in $errs) { Report $f.Name $e.Extent.StartLineNumber ("parse error: " + $e.Message) }
    foreach ($t in $tokens) {
        if ($t.Kind -in 'QuestionQuestion', 'QuestionQuestionEquals', 'AndAnd', 'OrOr', 'QuestionDot', 'QuestionLBracket') { Report $f.Name $t.Extent.StartLineNumber "PowerShell 7-only operator '$($t.Text)'" }
    }
    $nodes = $ast.FindAll({ $true }, $true)
    foreach ($n in $nodes) {
        $tn = $n.GetType().Name
        if ($tn -eq 'TernaryExpressionAst') { Report $f.Name $n.Extent.StartLineNumber 'PowerShell 7-only ternary operator' }
        if ($tn -eq 'PipelineChainAst') { Report $f.Name $n.Extent.StartLineNumber 'PowerShell 7-only pipeline chain (&& / ||)' }
        if ($tn -ne 'CommandAst') { continue }
        $name = $n.GetCommandName(); if (-not $name) { continue }
        $params = @($n.CommandElements | Where-Object { $_ -is [Management.Automation.Language.CommandParameterAst] } | ForEach-Object { $_.ParameterName.ToLowerInvariant() })
        $text = $n.Extent.Text
        $bad = @{ 'ConvertFrom-Json' = @('ashashtable', 'depth', 'noenumerate'); 'Join-Path' = @('additionalchildpath'); 'Invoke-WebRequest' = @('skipcertificatecheck', 'skiphttperrorcheck', 'statuscodevariable');
                  'Invoke-RestMethod' = @('skipcertificatecheck', 'skiphttperrorcheck', 'statuscodevariable'); 'Get-Content' = @('asbytestream'); 'Start-Process' = @('environment');
                  'ForEach-Object' = @('parallel', 'throttlelimit'); 'Get-Error' = @(); 'Test-Json' = @() }
        if ($bad.ContainsKey($name)) {
            if ($bad[$name].Count -eq 0) { Report $f.Name $n.Extent.StartLineNumber "$name does not exist in Windows PowerShell 5.1" }
            foreach ($p in $params) { if ($bad[$name] -contains $p) { Report $f.Name $n.Extent.StartLineNumber "$name -$p does not exist in Windows PowerShell 5.1" } }
        }
        if ($name -in 'Set-Content', 'Add-Content', 'Out-File', 'Export-Csv' -and $text -match '-Encoding\s+[''"]?(utf8NoBOM|utf8BOM|ansi)') { Report $f.Name $n.Extent.StartLineNumber "$name -Encoding $($Matches[1]) does not exist in Windows PowerShell 5.1" }
        if ($name -in 'Invoke-WebRequest', 'iwr' -and $params -notcontains 'usebasicparsing') { Report $f.Name $n.Extent.StartLineNumber 'Invoke-WebRequest without -UseBasicParsing (fails on 5.1 without the IE engine)' }
    }
}
Write-Host ("{0} file(s) checked, {1} problem(s)" -f @($files).Count, $problems) -ForegroundColor $(if ($problems) { 'Red' } else { 'Green' })
exit $problems
