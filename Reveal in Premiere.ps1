# Reveal in Premiere
# Send To entry: right-click media file(s) in Explorer > Send to > Reveal in Premiere...
# Lists the Premiere projects in your projects folder that link the file, with the bin(s) it sits in.
# Project files are only read, never changed. The index (index.tsv) refreshes itself on each run:
# new or changed projects are re-read, removed ones dropped. Auto-saves and Atom checkpoints are skipped.
# Run with -Rebuild (no files) to refresh the index without searching.
# The projects folder is set by Install.ps1 (saved in "projects folder.txt").

param([switch]$Rebuild, [Parameter(ValueFromRemainingArguments = $true)][string[]]$Files)

$ErrorActionPreference = 'Stop'
$Here      = Split-Path -Parent $MyInvocation.MyCommand.Path
$Config    = Join-Path $Here 'projects folder.txt'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$Root      = if (Test-Path $Config) { (Get-Content $Config -Raw -Encoding UTF8).Trim() } else { '' }
if (-not $Root -or -not (Test-Path -LiteralPath $Root -PathType Container)) {
    [System.Windows.Forms.MessageBox]::Show("The projects folder isn't set or can't be found:`r`n$Root`r`n`r`nRun Install.ps1 again to choose it.", 'Reveal in Premiere') | Out-Null
    return
}
$IndexFile = Join-Path $Here 'index.tsv'
$LastFile  = Join-Path $Here 'last scope.txt'
$Src       = Join-Path $Here 'PremIndex.cs'
$Dll       = Join-Path $Here 'PremIndex.dll'

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# Compiled once; recompiled when PremIndex.cs changes.
if (-not (Test-Path $Dll) -or (Get-Item $Src).LastWriteTimeUtc -gt (Get-Item $Dll).LastWriteTimeUtc) {
    if (Test-Path $Dll) { Remove-Item $Dll -Force }
    Add-Type -Path $Src -ReferencedAssemblies System.Xml -OutputAssembly $Dll -OutputType Library
}
Add-Type -Path $Dll

$Files = @($Files | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) })
if (-not $Rebuild -and $Files.Count -eq 0) {
    [System.Windows.Forms.MessageBox]::Show('Send one or more media files to this (right-click > Send to).', 'Reveal in Premiere') | Out-Null
    return
}

# ---- Refresh the index ----
$ix = [PremIndex]::Load($IndexFile, $Root)
$stale = $ix.Diff()
$failed = @()
if ($stale.Count -gt 0 -and $Rebuild) {
    $i = 0
    foreach ($rel in $stale) {
        $i++
        if ($i % 25 -eq 0) { Write-Host "$i of $($stale.Count)" }
        try { $ix.Rescan($rel) } catch { $failed += $rel }
        if ($i % 50 -eq 0) { $ix.Save($IndexFile) }
    }
}
elseif ($stale.Count -gt 0) {
    $pf = New-Object Windows.Forms.Form -Property @{ Text = 'Reveal in Premiere'; Width = 520; Height = 120; StartPosition = 'CenterScreen'; FormBorderStyle = 'FixedDialog'; MaximizeBox = $false; MinimizeBox = $false; TopMost = $true }
    $pl = New-Object Windows.Forms.Label -Property @{ Left = 12; Top = 12; Width = 480; Height = 20 }
    $pb = New-Object Windows.Forms.ProgressBar -Property @{ Left = 12; Top = 38; Width = 480; Height = 20; Maximum = $stale.Count }
    $pf.Controls.AddRange(@($pl, $pb)); $pf.Show()
    $i = 0
    foreach ($rel in $stale) {
        $i++
        $pl.Text = "Updating index ($i of $($stale.Count)): " + [IO.Path]::GetFileName($rel)
        $pb.Value = $i
        [Windows.Forms.Application]::DoEvents()
        try { $ix.Rescan($rel) } catch { $failed += $rel }
        if ($i % 50 -eq 0) { $ix.Save($IndexFile) }
    }
    $pf.Close()
}
if ($stale.Count -gt 0 -or $ix.Removed -gt 0) { $ix.Save($IndexFile) }

if ($Rebuild) {
    "Index: $($ix.Projects.Count) projects; re-read $($stale.Count - $failed.Count), dropped $($ix.Removed), unreadable $($failed.Count)"
    $failed | ForEach-Object { "  unreadable: $_" }
    return
}

# ---- Scope picker ----
# Entries: All projects, then every folder holding projects and every project, newest first.
$newest = @{}
foreach ($p in $ix.Projects.Values) {
    $key = $p.Rel
    if (-not $newest.ContainsKey($key) -or $newest[$key] -lt $p.Ticks) { $newest[$key] = $p.Ticks }
    $d = [IO.Path]::GetDirectoryName($p.Rel)
    while ($d) {
        $k = $d + '\'
        if (-not $newest.ContainsKey($k) -or $newest[$k] -lt $p.Ticks) { $newest[$k] = $p.Ticks }
        $d = [IO.Path]::GetDirectoryName($d)
    }
}
$AllLabel = '(All projects)'
$entries = @($AllLabel) + @($newest.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { $_.Key })
$last = if (Test-Path $LastFile) { (Get-Content $LastFile -Raw).Trim() } else { $AllLabel }
if ($entries -notcontains $last) { $last = $AllLabel }

$names = ($Files | ForEach-Object { [IO.Path]::GetFileName($_) }) -join ', '
$f = New-Object Windows.Forms.Form -Property @{ Text = 'Reveal in Premiere'; Width = 760; Height = 560; StartPosition = 'CenterScreen'; KeyPreview = $true; TopMost = $true }
$lb1 = New-Object Windows.Forms.Label -Property @{ Left = 12; Top = 10; Width = 720; Height = 34; Text = "Find: $names`r`nSearch in (type to filter, Enter to search, Esc to cancel):"; Anchor = 'Top,Left,Right' }
$tb = New-Object Windows.Forms.TextBox -Property @{ Left = 12; Top = 48; Width = 720; Anchor = 'Top,Left,Right' }
$lst = New-Object Windows.Forms.ListBox -Property @{ Left = 12; Top = 76; Width = 720; Height = 390; Anchor = 'Top,Bottom,Left,Right'; IntegralHeight = $false; Font = New-Object Drawing.Font('Segoe UI', 9.5) }
$ok = New-Object Windows.Forms.Button -Property @{ Text = 'Search'; Left = 560; Top = 476; Width = 82; Anchor = 'Bottom,Right'; DialogResult = 'OK' }
$cancel = New-Object Windows.Forms.Button -Property @{ Text = 'Cancel'; Left = 650; Top = 476; Width = 82; Anchor = 'Bottom,Right'; DialogResult = 'Cancel' }
$f.AcceptButton = $ok; $f.CancelButton = $cancel
$f.Controls.AddRange(@($lb1, $tb, $lst, $ok, $cancel))

$fill = {
    $words = @($tb.Text.Trim() -split '\s+' | Where-Object { $_ })
    $keep = $lst.SelectedItem
    $lst.BeginUpdate(); $lst.Items.Clear()
    foreach ($e in $entries) {
        $match = $true
        foreach ($w in $words) { if ($e.IndexOf($w, [StringComparison]::OrdinalIgnoreCase) -lt 0) { $match = $false; break } }
        if ($match) { [void]$lst.Items.Add($e) }
    }
    $lst.EndUpdate()
    if ($keep -and $lst.Items.Contains($keep)) { $lst.SelectedItem = $keep } elseif ($lst.Items.Count) { $lst.SelectedIndex = 0 }
}
& $fill
$lst.SelectedItem = $last
$tb.Add_TextChanged($fill)
$tb.Add_KeyDown({
    if ($_.KeyCode -eq 'Down' -and $lst.SelectedIndex -lt $lst.Items.Count - 1) { $lst.SelectedIndex++; $_.Handled = $true }
    if ($_.KeyCode -eq 'Up' -and $lst.SelectedIndex -gt 0) { $lst.SelectedIndex--; $_.Handled = $true }
})
$lst.Add_DoubleClick({ if ($lst.SelectedItem) { $f.DialogResult = 'OK'; $f.Close() } })
$f.Add_Shown({ $tb.Focus() })
if ($f.ShowDialog() -ne 'OK' -or -not $lst.SelectedItem) { return }
$choice = [string]$lst.SelectedItem
Set-Content -Path $LastFile -Value $choice -Encoding UTF8
$scope = if ($choice -eq $AllLabel) { '' } else { $choice }

# ---- Results ----
$rows = $ix.Find([string[]]$Files, $scope)
$searched = $ix.CountInScope($scope)
$projects = @($rows | ForEach-Object { $_[1] } | Select-Object -Unique)
$where = if ($scope) { $scope.TrimEnd('\') } else { 'all projects' }
$summary = if ($rows.Count) { "Found in $($projects.Count) of $searched projects searched ($where)." }
           else { "Not found in $searched projects searched ($where)." }
if ($failed.Count) { $summary += "  $($failed.Count) project(s) couldn't be read and were skipped." }

$r = New-Object Windows.Forms.Form -Property @{ Text = "Reveal in Premiere: $names"; Width = 1100; Height = 480; StartPosition = 'CenterScreen'; TopMost = $true }
$rl = New-Object Windows.Forms.Label -Property @{ Left = 12; Top = 10; Width = 1060; Height = 20; Text = $summary; Anchor = 'Top,Left,Right' }
$lv = New-Object Windows.Forms.ListView -Property @{ Left = 12; Top = 34; Width = 1060; Height = 360; View = 'Details'; FullRowSelect = $true; Anchor = 'Top,Bottom,Left,Right'; HideSelection = $false }
foreach ($c in @(@('Project', 380), @('Bin', 260), @('Match', 170), @('Linked path', 600))) { [void]$lv.Columns.Add($c[0], $c[1]) }
if ($Files.Count -gt 1) { [void]$lv.Columns.Insert(0, 'File', 200) }
foreach ($row in $rows) {
    $cells = @($row[1], $row[2], $row[3], $row[4])
    if ($Files.Count -gt 1) { $cells = @($row[0]) + $cells }
    $it = New-Object Windows.Forms.ListViewItem($cells[0])
    for ($k = 1; $k -lt $cells.Count; $k++) { [void]$it.SubItems.Add($cells[$k]) }
    $it.Tag = $row[1]
    [void]$lv.Items.Add($it)
}
$open = New-Object Windows.Forms.Button -Property @{ Text = 'Open project'; Left = 790; Top = 402; Width = 100; Anchor = 'Bottom,Right'; Enabled = $false }
$show = New-Object Windows.Forms.Button -Property @{ Text = 'Show in Explorer'; Left = 896; Top = 402; Width = 110; Anchor = 'Bottom,Right'; Enabled = $false }
$close = New-Object Windows.Forms.Button -Property @{ Text = 'Close'; Left = 1012; Top = 402; Width = 60; Anchor = 'Bottom,Right'; DialogResult = 'Cancel' }
$r.CancelButton = $close
$lv.Add_SelectedIndexChanged({ $on = $lv.SelectedItems.Count -gt 0; $open.Enabled = $on; $show.Enabled = $on })
$open.Add_Click({ Start-Process -FilePath (Join-Path $Root $lv.SelectedItems[0].Tag) })
$show.Add_Click({ Start-Process explorer.exe -ArgumentList ('/select,"' + (Join-Path $Root $lv.SelectedItems[0].Tag) + '"') })
$r.Controls.AddRange(@($rl, $lv, $open, $show, $close))
[void]$r.ShowDialog()
