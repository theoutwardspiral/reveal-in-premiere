# Reveal in Premiere: installer
# Right-click > Run with PowerShell (or: powershell -ExecutionPolicy Bypass -File Install.ps1).
# Asks for your Premiere projects folder, adds "Reveal in Premiere..." to the Send To menu
# with the Premiere Pro icon, and builds the index.
# Optional: -ProjectsFolder "<path>" to skip the folder dialog; -NoIndex to skip the first index build.

param([string]$ProjectsFolder, [switch]$NoIndex)

$ErrorActionPreference = 'Stop'
$Here   = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script = Join-Path $Here 'Reveal in Premiere.ps1'
$Config = Join-Path $Here 'projects folder.txt'
$Link   = Join-Path ([Environment]::GetFolderPath('SendTo')) 'Reveal in Premiere....lnk'

# Files downloaded from the internet are blocked by Windows; unblock this package.
Get-ChildItem -LiteralPath $Here -File | Unblock-File -ErrorAction SilentlyContinue

# 1. Projects folder
if (-not $ProjectsFolder) {
    Add-Type -AssemblyName System.Windows.Forms
    $start = if (Test-Path $Config) { (Get-Content $Config -Raw -Encoding UTF8).Trim() } else { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Adobe' }
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Choose the folder that holds your Premiere projects (searched with all its subfolders).'
    if (Test-Path -LiteralPath $start) { $dlg.SelectedPath = $start }
    if ($dlg.ShowDialog() -ne 'OK') { Write-Host 'Cancelled.'; return }
    $ProjectsFolder = $dlg.SelectedPath
}
if (-not (Test-Path -LiteralPath $ProjectsFolder -PathType Container)) { throw "Folder not found: $ProjectsFolder" }
Set-Content -LiteralPath $Config -Value $ProjectsFolder -Encoding UTF8
Write-Host "Projects folder: $ProjectsFolder"

# 2. Send To shortcut, with the icon of the newest Premiere Pro installed
$prem = Get-ChildItem -LiteralPath (Join-Path $env:ProgramFiles 'Adobe') -Directory -Filter 'Adobe Premiere Pro*' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending |
        ForEach-Object { Join-Path $_.FullName 'Adobe Premiere Pro.exe' } |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$sc = (New-Object -ComObject WScript.Shell).CreateShortcut($Link)
$sc.TargetPath       = $ps
$sc.Arguments        = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$Script`""
$sc.WorkingDirectory = $Here
$sc.IconLocation     = if ($prem) { "$prem,0" } else { "$ps,0" }
$sc.WindowStyle      = 1
$sc.Description      = 'List the Premiere projects that use this file'
$sc.Save()
Write-Host "Send To item: $Link"
if (-not $prem) { Write-Host 'Premiere Pro not found in Program Files; using the PowerShell icon.' }

# 3. First index build (later runs only re-read new or changed projects)
if (-not $NoIndex) {
    Write-Host 'Building the index (a minute or so for a few hundred projects)...'
    & $ps -NoProfile -ExecutionPolicy Bypass -File $Script -Rebuild
}
Write-Host 'Done. Right-click a media file > Send to > Reveal in Premiere...'
