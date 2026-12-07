# Reveal in Premiere: uninstaller
# Removes the Send To item and the files the tool built (index, settings, compiled reader).
# Leaves the package files themselves, so you can delete the folder afterwards.

$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Link = Join-Path ([Environment]::GetFolderPath('SendTo')) 'Reveal in Premiere....lnk'
foreach ($f in @($Link) + (@('index.tsv', 'index.tsv.tmp', 'PremIndex.dll', 'last scope.txt', 'projects folder.txt') | ForEach-Object { Join-Path $Here $_ })) {
    if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force; Write-Host "Removed $f" }
}
Write-Host 'Uninstalled.'
