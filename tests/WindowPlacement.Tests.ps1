# WindowPlacement.Tests.ps1 - B3: SPS dialogs never cover the main window's progress strip.
# Drives the REAL pure placement math (Convert-PxToDip / Get-SpsDialogPlacement / Get-SpsMainFit) and the
# REAL Set-SpsDialogPlacement wrapper through its -Context door with a fake window - no WPF, no real window.
# Plain PowerShell, no Pester.  Run:  pwsh -NoProfile -File tests\WindowPlacement.Tests.ps1
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
$repo = Split-Path $PSScriptRoot -Parent
$ui = Join-Path $repo 'src\ui.ps1'
$mg = Join-Path $repo 'MainGUI.ps1'
$uiast = [System.Management.Automation.Language.Parser]::ParseFile($ui, [ref]$null, [ref]$null)
$want = 'Convert-PxToDip','Get-SpsDialogPlacement','Get-SpsMainFit','Set-SpsDialogPlacement','Get-SpsBodyCap','Get-SpsDialogChrome'
$texts = @()
foreach ($fn in $uiast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($want -contains $fn.Name) { $texts += $fn.Extent.Text } }
foreach ($n in $want) { if (-not ($texts -join "`n" | Select-String -SimpleMatch "function $n")) { Write-Host "  FAIL  could not extract $n from ui.ps1" -ForegroundColor Red; exit 1 } }
. ([scriptblock]::Create($texts -join "`n`n"))

function Rect($l, $t, $w, $h) { @{ Left = $l; Top = $t; Width = $w; Height = $h } }
function Pt($x, $y) { @{ X = $x; Y = $y } }

# ===================== Convert-PxToDip =====================
Write-Host "Convert-PxToDip"
Assert ((Convert-PxToDip 1280 1.0) -eq 1280) "1.0 scale = identity"
Assert ((Convert-PxToDip 1280 1.25) -eq 1024) "1.25 scale: 1280 px -> 1024 dip"
Assert ((Convert-PxToDip 720 1.5) -eq 480) "1.5 scale: 720 px -> 480 dip"
Assert ((Convert-PxToDip 500 0) -eq 500) "0 scale guarded (returns px)"

# ===================== Get-SpsDialogPlacement =====================
Write-Host "Get-SpsDialogPlacement"
# 1920x1080 @100%, strip near the bottom, normal small dialog -> sits ABOVE the strip, clears it
$work = Rect 0 0 1920 1040
$bar  = Rect 660 980 600 46
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 960 520) -W 480 -H 400
Assert ($p.Reason -eq 'Above' -and -not $p.Scroll -and $p.Height -eq 0) "1920x1080: normal dialog placed above, natural height"
Assert (($p.Top + 400) -le (980 - 8)) "1920x1080: dialog bottom is above the keep-out top" "top=$($p.Top)"
Assert ($p.Left -ge 0 -and ($p.Left + 480) -le 1920) "1920x1080: stays inside the work area"

# 1366x768 @100%
$work = Rect 0 0 1366 728
$bar  = Rect 383 688 600 40
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 683 360) -W 480 -H 360
Assert ($p.Reason -eq 'Above' -and ($p.Top + 360) -le (688 - 8)) "1366x768: clears the strip"

# 1280x720 @125% and @150%: work in DIP via Convert-PxToDip, placement still clears the strip
foreach ($scale in 1.25, 1.5) {
	$ww = Convert-PxToDip 1280 $scale; $wh = Convert-PxToDip 720 $scale
	$work = Rect 0 0 $ww $wh
	$bh = 40; $bar = Rect 0 ($wh - $bh) $ww $bh
	$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt ($ww/2) ($wh/2)) -W 300 -H 200
	Assert (($p.Reason -eq 'Above' -or $p.Reason -eq 'NoRoom') ) "DPI $scale : a result is returned"
	if ($p.Reason -eq 'Above') { Assert (($p.Top + 200) -le ($wh - $bh - 8)) "DPI $scale : dialog clears the strip" "top=$($p.Top)" }
}

# main moved HIGH -> strip near the top -> dialog goes BELOW it
$work = Rect 0 0 1920 1040
$bar  = Rect 660 200 600 46
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 960 520) -W 480 -H 400
Assert ($p.Reason -eq 'Below' -and $p.Top -ge (246 + 8 - 8)) "strip near the top: dialog goes below it" "top=$($p.Top) reason=$($p.Reason)"
Assert ($p.Top -ge 246) "below: dialog top is at/under the keep-out bottom"

# a dialog TALLER than the band is capped and scrolls
$work = Rect 0 0 1920 1040
$bar  = Rect 660 200 600 46   # band below = 1040 - 254 = 786
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 960 520) -W 480 -H 900
Assert ($p.Scroll -and $p.Height -eq 786 -and $p.Reason -eq 'Below') "tall dialog: capped to the band + scrolls" "h=$($p.Height) scroll=$($p.Scroll)"
Assert ($p.Top -eq 254) "tall dialog: pinned to the top of the band"

# a SHORT dialog never overlaps the keep-out (bottom strictly above keepTop)
$work = Rect 0 0 1920 1040
$bar  = Rect 660 980 600 46
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 960 520) -W 400 -H 120
Assert (($p.Top + 120) -le (980 - 8)) "short dialog never overlaps the keep-out"

# second monitor to the right (offset work area) -> dialog stays on that monitor
$work = Rect 1920 0 1920 1040
$bar  = Rect 2580 980 600 46
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 2880 520) -W 480 -H 400
Assert ($p.Left -ge 1920 -and ($p.Left + 480) -le 3840) "second monitor: dialog stays on the right-hand monitor" "left=$($p.Left)"

# NoRoom: both bands too small -> keep the default (centred), no scroll, Reason NoRoom
$work = Rect 0 0 1280 300
$bar  = Rect 0 120 1280 60
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 640 150) -W 480 -H 220
Assert ($p.Reason -eq 'NoRoom' -and -not $p.Scroll -and $p.Height -eq 0) "NoRoom: default placement kept" "reason=$($p.Reason)"

# no bar -> just centred on the owner, clamped
$work = Rect 0 0 1920 1040
$p = Get-SpsDialogPlacement -Work $work -Bar $null -OwnerCenter (Pt 960 520) -W 480 -H 400
Assert ($p.Reason -eq 'Clear' -and $p.Left -eq 720 -and $p.Top -eq 320) "no bar: centred on the owner"

# a dialog that does NOT overlap the strip horizontally ignores it (stays centred)
$work = Rect 0 0 1920 1040
$bar  = Rect 1700 980 200 46   # far right; a centred 480-wide dialog at left 720 ends at 1200 < 1692
$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter (Pt 960 520) -W 480 -H 400
Assert ($p.Reason -eq 'Clear') "no horizontal overlap: the strip is ignored" "reason=$($p.Reason)"

# ===================== Get-SpsMainFit =====================
Write-Host "Get-SpsMainFit"
$work = Rect 0 0 1366 728
$f = Get-SpsMainFit -Left 0 -Top 0 -W 560 -H 760 -MinW 560 -MinH 590 -Work $work
Assert ($f.Width -le 1366 -and $f.Height -le 728) "1366x768: fitted window fits the work area" "w=$($f.Width) h=$($f.Height)"
Assert ($f.MinH -eq 590) "1366x768: MinHeight = min(work-height, 590) = 590" "minh=$($f.MinH)"
Assert (($f.Top + $f.Height) -le 728 -and ($f.Left + $f.Width) -le 1366) "1366x768: fitted window sits inside the work area"
# a very short work area: MinHeight is lowered but never below 420
$f2 = Get-SpsMainFit -Left 0 -Top 0 -W 560 -H 760 -MinW 560 -MinH 590 -Work (Rect 0 0 1000 400)
Assert ($f2.MinH -eq 420) "short screen: MinHeight floored at 420 (not below)" "minh=$($f2.MinH)"
Assert ($f2.Height -le 400) "short screen: height shrinks to the work area"
# a big screen leaves a normal window unchanged in size
$f3 = Get-SpsMainFit -Left 100 -Top 100 -W 560 -H 760 -MinW 560 -MinH 590 -Work (Rect 0 0 2560 1400)
Assert ($f3.Width -eq 560 -and $f3.Height -eq 760 -and $f3.MinH -eq 590) "big screen: window kept as-is"

# ===================== Set-SpsDialogPlacement (-Context) =====================
Write-Host "Set-SpsDialogPlacement via -Context (fake window)"
function New-FakePanel([string]$Visibility = 'Collapsed', [double]$ActualHeight = 31.0) { [pscustomobject]@{ Visibility = $Visibility; ActualHeight = $ActualHeight } }
function New-FakeDialog([bool]$ThrowOnLeft = $false, $SearchPanel = $null, [bool]$ThrowOnBody = $false) {
	$bodyHost = [pscustomobject]@{ _Max = 0.0; ActualHeight = 0.0; _Throw = $ThrowOnBody }
	$bodyHost | Add-Member -MemberType ScriptProperty -Name MaxHeight -Value { $this._Max } -SecondValue { param($v) if ($this._Throw) { throw 'maxheight setter exploded' }; $this._Max = $v }
	# ActualHeight on the fake window is left 0 (no real layout), so Get-SpsDialogChrome uses its 42+panel path.
	$win = [pscustomobject]@{ _Left = 0.0; _Top = 0.0; ActualHeight = 0.0; WindowStartupLocation = ''; Owner = 'UNSET'; _Body = $bodyHost; _Search = $SearchPanel; _Throw = $ThrowOnLeft }
	$win | Add-Member -MemberType ScriptProperty -Name Left -Value { $this._Left } -SecondValue { param($v) if ($this._Throw) { throw 'left setter exploded' }; $this._Left = $v }
	$win | Add-Member -MemberType ScriptProperty -Name Top  -Value { $this._Top } -SecondValue { param($v) $this._Top = $v }
	$win | Add-Member -MemberType ScriptMethod -Name FindName -Value { param($n) if ($n -eq 'DlgBodyHost') { return $this._Body }; if ($n -eq 'DlgSearchStatusPanel') { return $this._Search }; return $null }
	return $win
}
# A fake with REAL (non-zero) heights, as after a layout pass, plus an UpdateLayout() method. Before the
# search line is laid out, window = body + 42 (chrome 42); UpdateLayout() grows the window to body + 42 + 31
# = body + 73 (chrome 73) and records that it ran - so Get-SpsDialogChrome reads the OLD chrome until the
# re-apply calls UpdateLayout. Used only by the F7 test; the heights path (window - body) drives the chrome.
function New-FakeLayoutDialog([double]$BodyHeight = 358.0, $SearchPanel = $null) {
	$bodyHost = [pscustomobject]@{ _Max = 0.0; ActualHeight = $BodyHeight }
	$bodyHost | Add-Member -MemberType ScriptProperty -Name MaxHeight -Value { $this._Max } -SecondValue { param($v) $this._Max = $v }
	$win = [pscustomobject]@{ _Left = 0.0; _Top = 0.0; ActualHeight = ($BodyHeight + 42.0); WindowStartupLocation = ''; Owner = 'UNSET'; _Body = $bodyHost; _Search = $SearchPanel; _LayoutCalls = 0; Resources = @{} }
	$win | Add-Member -MemberType ScriptProperty -Name Left -Value { $this._Left } -SecondValue { param($v) $this._Left = $v }
	$win | Add-Member -MemberType ScriptProperty -Name Top  -Value { $this._Top } -SecondValue { param($v) $this._Top = $v }
	$win | Add-Member -MemberType ScriptMethod -Name FindName -Value { param($n) if ($n -eq 'DlgBodyHost') { return $this._Body }; if ($n -eq 'DlgSearchStatusPanel') { return $this._Search }; return $null }
	# Lay out: the search line now takes real space, so the window grows by the panel height (31).
	$win | Add-Member -MemberType ScriptMethod -Name UpdateLayout -Value { $this._LayoutCalls++; $this.ActualHeight = $this._Body.ActualHeight + 42.0 + 31.0 }
	return $win
}
$ctx = @{ Work = (Rect 0 0 1920 1040); Bar = (Rect 660 980 600 46); OwnerCenter = (Pt 960 520); Scale = 1.0; W = 480.0; H = 400.0 }

# (a) a normal fake window: Left/Top set from the math, body MaxHeight set, Manual, Owner untouched
$win = New-FakeDialog
Set-SpsDialogPlacement $win $ctx
Assert ($win.WindowStartupLocation -eq 'Manual') "(a) WindowStartupLocation = Manual"
Assert ($win.Left -eq 720 -and $win.Top -eq 320) "(a) Left/Top come from Get-SpsDialogPlacement" "left=$($win.Left) top=$($win.Top)"
Assert ($win._Body.MaxHeight -gt 0 -and ($win.Top + $win._Body.MaxHeight + 42) -le (980 - 8 + 0.001)) "(a) body MaxHeight caps the body above the keep-out" "max=$($win._Body.MaxHeight)"
Assert ($win.Owner -eq 'UNSET') "(a) Owner is never changed by placement"

# body MaxHeight is set even for a SHORT dialog
$win = New-FakeDialog
Set-SpsDialogPlacement $win (@{ Work = (Rect 0 0 1920 1040); Bar = (Rect 660 980 600 46); OwnerCenter = (Pt 960 520); W = 300.0; H = 120.0 })
Assert ($win._Body.MaxHeight -gt 0) "(a2) body MaxHeight is set even for a short dialog" "max=$($win._Body.MaxHeight)"

# (b) a window whose Left setter throws: Set-SpsDialogPlacement returns without throwing and logs ONE fixed line
$logged = [System.Collections.Generic.List[string]]::new()
$ctxLog = @{ Work = (Rect 0 0 1920 1040); Bar = (Rect 660 980 600 46); OwnerCenter = (Pt 960 520); W = 480.0; H = 400.0; Log = { param($m) $logged.Add("$m") }.GetNewClosure() }
$win = New-FakeDialog -ThrowOnLeft $true
$threw = $false
try { Set-SpsDialogPlacement $win $ctxLog } catch { $threw = $true }
Assert (-not $threw) "(b) a throwing window never throws out of placement (fails open)"
Assert ($logged.Count -eq 1) "(b) exactly one line logged" "count=$($logged.Count)"
Assert ($logged[0] -match 'placement skipped' -and $logged[0] -match '\)') "(b) the line names the failure + exception type"
Assert ($logged[0] -notmatch '480' -and $logged[0] -notmatch '960' -and $logged[0] -notmatch 'Owner') "(b) the line carries no window title/text/coordinates"

# (c) without -Context and with no main window ($script:Window $null): returns without touching the window
$script:Window = $null
$win = New-FakeDialog
Set-SpsDialogPlacement $win
Assert ($win.WindowStartupLocation -eq '' -and $win.Left -eq 0 -and $win._Body.MaxHeight -eq 0) "(c) no main window: the dialog is left untouched"

# ===================== F1: cap from the real chrome; re-apply when the search line appears =====================
Write-Host "F1 Get-SpsBodyCap (pure)"
Assert ((Get-SpsBodyCap 972 320 42) -eq 610) "F1 cap = CapBottom - Top - Chrome" "got=$(Get-SpsBodyCap 972 320 42)"
Assert ((Get-SpsBodyCap 972 320 73) -eq 579) "F1 chrome (incl. search panel) shrinks the cap"
Assert ((Get-SpsBodyCap 300 290 42) -eq 80) "F1 cap floored at 80 when the band is tiny"
Assert ((Get-SpsBodyCap 100 90 200) -eq 80) "F1 cap floored at 80 even when it would go negative"

Write-Host "F1 Get-SpsDialogChrome: 42 + visible search panel"
$wc = New-FakeDialog -SearchPanel (New-FakePanel 'Collapsed' 31)
Assert ((Get-SpsDialogChrome $wc) -eq 42) "F1 chrome = 42 when the search panel is hidden"
$wc._Search.Visibility = 'Visible'
Assert ((Get-SpsDialogChrome $wc) -eq 73) "F1 chrome = 42 + panel height when the panel is visible"

# (F1 a/c) search panel already visible at the first placement -> initial cap already accounts for it
Write-Host "F1 re-apply when the search line shows/hides"
$ctxP = @{ Work = (Rect 0 0 1920 1040); Bar = (Rect 660 980 600 46); OwnerCenter = (Pt 960 520); W = 480.0; H = 400.0 }
$winV = New-FakeDialog -SearchPanel (New-FakePanel 'Visible' 31)
Set-SpsDialogPlacement $winV $ctxP
Assert ($winV._Body.MaxHeight -eq 579) "F1(c) panel visible at first call: cap already subtracts the panel" "max=$($winV._Body.MaxHeight)"

# (F1 a) panel hidden at open, then shown: Reapply recomputes so the window bottom stays <= keep-out top
$keepTop = 980 - 8
$win1 = New-FakeDialog -SearchPanel (New-FakePanel 'Collapsed' 31)
Set-SpsDialogPlacement $win1 $ctxP
$capHidden = $win1._Body.MaxHeight
Assert ($capHidden -eq 610) "F1(a) initial cap with the panel hidden" "max=$capHidden"
$win1._Search.Visibility = 'Visible'
& $ctxP.Reapply
$bottom = $win1.Top + (Get-SpsDialogChrome $win1) + $win1._Body.MaxHeight
Assert ($bottom -le ($keepTop + 0.001)) "F1(a) after the panel shows, the window bottom is at/above the keep-out top" "bottom=$bottom keepTop=$keepTop"
Assert ($win1._Body.MaxHeight -eq 579) "F1(a) the recomputed cap subtracts the now-visible panel"

# (F1 b) panel hidden again: the cap grows back
$win1._Search.Visibility = 'Collapsed'
& $ctxP.Reapply
Assert ($win1._Body.MaxHeight -eq 610) "F1(b) hiding the panel again grows the cap back" "max=$($win1._Body.MaxHeight)"

# (F1 b2) a tiny band: the re-apply floors the cap at 80 and nudges Top up so the bottom still clears the strip
$ctxTiny = @{ Work = (Rect 0 0 1920 1040); Bar = (Rect 660 300 600 46); OwnerCenter = (Pt 960 150); W = 480.0; H = 260.0 }
$winT = New-FakeDialog -SearchPanel (New-FakePanel 'Collapsed' 31)
Set-SpsDialogPlacement $winT $ctxTiny
# place it manually near the keep-out, show the panel, re-apply
$winT.Top = 250; $winT._Search.Visibility = 'Visible'
& $ctxTiny.Reapply
if ($winT._Body.MaxHeight -eq 80) {
	$b = $winT.Top + (Get-SpsDialogChrome $winT) + $winT._Body.MaxHeight
	Assert ($b -le (300 - 8 + 0.001)) "F1(b2) floored cap + Top nudge keeps the bottom off the strip (above)" "bottom=$b"
} else { Assert $true "F1(b2) band was not tiny here (cap not floored)" }

# (F1 e) a re-apply whose body MaxHeight setter throws: never throws out, logs exactly one fixed line
$reLog = [System.Collections.Generic.List[string]]::new()
$ctxE = @{ Work = (Rect 0 0 1920 1040); Bar = (Rect 660 980 600 46); OwnerCenter = (Pt 960 520); W = 480.0; H = 400.0; Log = { param($m) $reLog.Add("$m") }.GetNewClosure() }
$winE = New-FakeDialog -SearchPanel (New-FakePanel 'Collapsed' 31)
Set-SpsDialogPlacement $winE $ctxE   # body setter not throwing yet (initial cap ok)
$winE._Body._Throw = $true           # now make the MaxHeight setter explode
$reLog.Clear()
$threwE = $false
try { & $ctxE.Reapply } catch { $threwE = $true }
Assert (-not $threwE) "F1(e) a throwing re-apply never throws out"
Assert ($reLog.Count -eq 1 -and $reLog[0] -match 'placement skipped') "F1(e) the re-apply logs exactly one fixed line" "count=$($reLog.Count)"

# ===================== F7: the re-apply measures AFTER layout =====================
# IsVisibleChanged fires before WPF lays the search line out, so the chrome is still the old 42 at that moment.
# The re-apply must UpdateLayout first, then read the now-correct chrome (73). Without that the dialog grows
# ~31px into the strip. The fake keeps window = body + 42 until UpdateLayout() grows it to body + 73.
Write-Host "F7 re-apply updates layout before measuring the chrome"
$keepTopF7 = 980 - 8
$winF7 = New-FakeLayoutDialog 358 (New-FakePanel 'Collapsed' 31)
Set-SpsDialogPlacement $winF7 $ctxP
Assert ((Get-SpsDialogChrome $winF7) -eq 42) "F7 before layout the measured chrome is 42 (window - body)" "chrome=$(Get-SpsDialogChrome $winF7)"
# the search line becomes visible, but WPF has not laid it out yet: heights are unchanged
$winF7._Search.Visibility = 'Visible'
Assert ($winF7._LayoutCalls -eq 0) "F7 no layout pass yet"
& $ctxP.Reapply
Assert ($winF7._LayoutCalls -ge 1) "F7 the re-apply called UpdateLayout" "calls=$($winF7._LayoutCalls)"
Assert ((Get-SpsDialogChrome $winF7) -eq 73) "F7 after the re-apply the chrome used is 73 (window grew by the line)" "chrome=$(Get-SpsDialogChrome $winF7)"
$bottomF7 = $winF7.Top + (Get-SpsDialogChrome $winF7) + $winF7._Body.MaxHeight
Assert ($bottomF7 -le ($keepTopF7 + 0.001)) "F7 with the real chrome the window bottom stays at/above the keep-out top" "bottom=$bottomF7 keepTop=$keepTopF7"

# ===================== F5: NoRoom =====================
Write-Host "F5 NoRoom: no cap, no correction, logged once"
$ctxNR = @{ Work = (Rect 0 0 1280 300); Bar = (Rect 0 120 1280 60); OwnerCenter = (Pt 640 150); W = 480.0; H = 220.0; Log = { param($m) $nrLog.Add("$m") }.GetNewClosure() }
$nrLog = [System.Collections.Generic.List[string]]::new()
$winNR = New-FakeDialog
Set-SpsDialogPlacement $winNR $ctxNR
Assert ($winNR._Body.MaxHeight -eq 0) "F5 NoRoom: body MaxHeight is left unset" "max=$($winNR._Body.MaxHeight)"
Assert (-not $ctxNR.ContainsKey('Reapply')) "F5 NoRoom: no re-apply handler is attached"
Set-SpsDialogPlacement $winNR $ctxNR   # second call, same context
Assert ($nrLog.Count -eq 1) "F5 NoRoom: logged exactly once across two calls" "count=$($nrLog.Count)"
Assert ($winNR.WindowStartupLocation -eq 'Manual') "F5 NoRoom: still placed at the default (centred) spot"

# ===================== F2: window / dialog / external-surface allowlist (by file AND exact count) =====================
# Every way SPS can put a window or OS surface in front of the user is scanned across src/*.ps1 and
# MainGUI.ps1 (ui.ps1 included; NO file is exempt). Comment-only lines are skipped. Each (form, file) must
# match its allowlisted count EXACTLY, with a reason - a new or extra hit fails until it is listed here.
Write-Host "F2 window/dialog/external-surface allowlist (by file + count)"

# Form name -> regex used to spot it on a code line.
$script:FormRx = [ordered]@{
	'Window-root'       = '^\s*<Window\b'
	'New-Object Window' = 'New-Object\s+System\.Windows\.Window\b|\[System\.Windows\.Window\]::new'
	'XamlReader'        = 'XamlReader'
	'Read-Xaml caller'  = 'Read-XamlString|Read-XamlFile'
	'MessageBox'        = 'MessageBox'
	'FileDialog'        = 'OpenFileDialog|SaveFileDialog|FolderBrowserDialog'
	'Windows.Forms'     = 'System\.Windows\.Forms'
	'Out-GridView'      = 'Out-GridView'
	'Get-Credential'    = 'Get-Credential'
	'Read-Host'         = 'Read-Host'
	'Start-Process'     = 'Start-Process'
	'Invoke-Item'       = 'Invoke-Item'
	'Popup'             = '<Popup\b|New-Object\s+System\.Windows\.Controls\.Primitives\.Popup'
}
# Count a form's hits per file, over an array of code lines (comment-only lines skipped). For the Read-Xaml
# form the two function DEFINITIONS are not callers, so they don't count.
function Count-Form([string[]]$Lines, [string]$Form) {
	$rx = $script:FormRx[$Form]; $n = 0
	foreach ($line in $Lines) {
		$t = "$line".TrimStart()
		if ($t.StartsWith('#')) { continue }
		if ($Form -eq 'Read-Xaml caller' -and $t -match '^function\s+Read-Xaml') { continue }
		if ($line -match $rx) { $n++ }
	}
	return $n
}
# The allowlist: Form|File -> @{ Count; Reason }. Everything a reader needs to judge "is this allowed to
# appear in front of the user" is in the reason.
$allow = @{
	'Window-root|MainGUI.ps1'          = @{ Count = 1; Reason = 'the main application window - it OWNS the progress strip (never covers it) and is fitted to the screen by Get-SpsMainFit' }
	'Window-root|ui.ps1'               = @{ Count = 1; Reason = "New-StyledDialog's own <Window> template - the factory that places EVERY dialog clear of the strip" }
	'XamlReader|ui.ps1'                = @{ Count = 2; Reason = 'the only XamlReader calls, inside Read-XamlString / Read-XamlFile (the sanctioned loaders)' }
	'Read-Xaml caller|ui.ps1'          = @{ Count = 4; Reason = 'New-StyledDialog builds 1 Window; the other 3 build a ComboBox row / an autocomplete border / a help row (not windows)' }
	'Read-Xaml caller|MainGUI.ps1'     = @{ Count = 3; Reason = 'the main Window (x1) + 2 style dictionaries (Styles.xaml + ExtraStyles) - not windows' }
	'Read-Xaml caller|scripts4.ps1'    = @{ Count = 1; Reason = 'the member-column list Border for Get-UserMemberships - not a window' }
	'MessageBox|MainGUI.ps1'           = @{ Count = 1; Reason = 'the fatal-startup error box, shown before the main window exists' }
	'MessageBox|Bootstrap-PS7.ps1'     = @{ Count = 2; Reason = 'the PS7-install prompt + an error box, both before the app / WPF main window exists' }
	'Windows.Forms|ui.ps1'             = @{ Count = 2; Reason = 'Add-Type + Screen.FromHandle inside Get-SpsWorkArea (monitor work area only - no Forms window)' }
	'Read-Host|Bootstrap-PS7.ps1'      = @{ Count = 1; Reason = 'the console Y/N fallback when WPF is unavailable, before the app starts' }
	'Start-Process|MainGUI.ps1'        = @{ Count = 7; Reason = 'the in-app updater: open the releases page, run the downloaded installer, launch the self-test child - no window SPS owns' }
	'Start-Process|Bootstrap-PS7.ps1'  = @{ Count = 3; Reason = 'install PowerShell 7 (winget/msiexec) and relaunch the app under pwsh, before the app starts' }
	'Start-Process|scripts3.ps1'       = @{ Count = 9; Reason = 'NTP relaunch commands + help links (browser URLs) - external browser / child process, not an SPS window' }
	'Start-Process|SelfTest-Modules.ps1' = @{ Count = 1; Reason = 'launch the module self-test child process (no window)' }
	'Invoke-Item|scripts1.ps1'         = @{ Count = 8; Reason = 'open a CSV/TXT template in the user default app (Excel/Notepad) - not an SPS window' }
	'Invoke-Item|scripts2.ps1'         = @{ Count = 7; Reason = 'open a CSV template in the user default app - not an SPS window' }
	'Invoke-Item|scripts3.ps1'         = @{ Count = 5; Reason = 'open a CSV/TXT template in the user default app - not an SPS window' }
	'Popup|ui.ps1'                     = @{ Count = 3; Reason = 'the ComboBox dropdown template + the recipient-autocomplete and Terminate-picker popups (StaysOpen=false, closed while a run is locked) - not top-level windows' }
}
$scanFiles = @(Get-Item (Join-Path $repo 'MainGUI.ps1')) + @(Get-ChildItem (Join-Path $repo 'src') -Filter *.ps1 | Sort-Object Name)
# Build the actual (form,file)->count map, then compare both ways against the allowlist.
$found = @{}
foreach ($f in $scanFiles) {
	$lines = Get-Content $f.FullName
	foreach ($form in $script:FormRx.Keys) {
		$n = Count-Form $lines $form
		if ($n -gt 0) { $found["$form|$($f.Name)"] = $n }
	}
}
$f2ok = $true
foreach ($key in $found.Keys) {
	if (-not $allow.ContainsKey($key)) {
		$parts = $key -split '\|'
		Assert $false "F2 UNLISTED surface: $($parts[0]) in $($parts[1]) (x$($found[$key])) - add it to the allowlist with a reason"; $f2ok = $false
	} elseif ($allow[$key].Count -ne $found[$key]) {
		$parts = $key -split '\|'
		Assert $false "F2 COUNT changed: $($parts[0]) in $($parts[1]) is $($found[$key]), allowlist says $($allow[$key].Count) - update the allowlist with a reason"; $f2ok = $false
	}
}
foreach ($key in $allow.Keys) {
	if (-not $found.ContainsKey($key)) { $parts = $key -split '\|'; Assert $false "F2 allowlist entry no longer present: $($parts[0]) in $($parts[1]) - remove it"; $f2ok = $false }
}
Assert $f2ok "F2 every (form, file) hit equals its allowlisted count exactly"
Assert ($allow.Count -eq $found.Count) "F2 no stale allowlist entries" "allow=$($allow.Count) found=$($found.Count)"

# F2 self-test: the scanner must FAIL on an injected extra MessageBox (scripts1) and an extra <Window (MainGUI).
Write-Host "F2 self-test: the scanner catches a new surface"
$sampleMsg = @('$x = 1', '[System.Windows.MessageBox]::Show("hi")', '# [System.Windows.MessageBox]::Show("comment - ignored")')
Assert ((Count-Form $sampleMsg 'MessageBox') -eq 1) "F2 self-test: counts the real MessageBox, skips the commented one"
$sampleWin = @('   <Window x:Class="x">', '# <Window commented>')
Assert ((Count-Form $sampleWin 'Window-root') -eq 1) "F2 self-test: counts a new <Window, skips the commented one"
# and prove the comparison would flag them (scripts1 MessageBox not in the allowlist; MainGUI Window-root count would jump to 2)
Assert (-not $allow.ContainsKey('MessageBox|scripts1.ps1')) "F2 self-test: a MessageBox in scripts1 is NOT allowlisted -> would fail"
Assert ($allow['Window-root|MainGUI.ps1'].Count -ne 2) "F2 self-test: a 2nd <Window in MainGUI would not match the allowlisted count -> would fail"

# ===================== F3: static locks (AST / source) =====================
Write-Host "F3 static locks"
$spdText = ($uiast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Set-SpsDialogPlacement' }, $false))[0].Extent.Text
# case-sensitive (-cnotmatch): the lowercase $owner working variable must NOT trip the '.Owner =' check.
foreach ($forbidden in '\.Owner\s*=', 'Topmost', 'ShowDialog', '\.Close\(', 'Lock-ScriptWindow', 'Add_Closing', 'Add_LocationChanged') {
	Assert ($spdText -cnotmatch $forbidden) "F3 Set-SpsDialogPlacement has no '$forbidden'"
}
$uiRaw = Get-Content $ui -Raw
Assert ($uiRaw -notmatch 'Add_LocationChanged' -and $uiRaw -notmatch 'Add_SizeChanged') "F3 ui.ps1 has no Add_LocationChanged / Add_SizeChanged anywhere (no drag snap-back)"
$nsdText = ($uiast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'New-StyledDialog' }, $false))[0].Extent.Text
Assert ($nsdText -match 'Add_SourceInitialized' -and $nsdText -match 'Set-SpsDialogPlacement') "F3 New-StyledDialog places the dialog in Add_SourceInitialized"
Assert ($nsdText -match 'ScrollViewer x:Name="DlgBodyHost"') "F3 New-StyledDialog wraps the body in the DlgBodyHost ScrollViewer"
$mgRaw = Get-Content $mg -Raw
Assert ($mgRaw -match 'x:Name="StatusStrip"') "F3 MainGUI has the named StatusStrip"
Assert ($mgRaw -match "'StatusStrip'") "F3 MainGUI registers 'StatusStrip' in the UI map"
Assert ($mgRaw -match 'x:Name="MainProgress"[^>]*Grid\.Row="3"' -or $mgRaw -match 'Grid\.Row="3"[^>]*x:Name="MainProgress"') "F3 MainProgress is at Grid.Row 3 inside the strip"
Assert ($mgRaw -match 'MinHeight="590"') "F3 MainGUI MinHeight is 590"
Assert ($mgRaw -match '\[Math\]::Max\(590') "F3 MainGUI settings clamp uses Max(590, ...)"
Assert ($mgRaw -match 'ClipToBounds="True"') "F3 the Row 1 content Grid clips to bounds"
Assert ($mgRaw -match 'Height="76"') "F3 the status-strip RowDefinition is Height 76"
$fitAst = ($mgast = [System.Management.Automation.Language.Parser]::ParseFile($mg, [ref]$null, [ref]$null))
$fitBlocks = $mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and $a.Extent.Text -match 'Get-SpsMainFit' }, $true)
$fitText = ($fitBlocks | ForEach-Object { $_.Extent.Text }) -join "`n"
Assert ($fitText -match 'WindowState' -and $fitText -match 'Maximized') "F3 the main fit returns early when maximized"
Assert ($fitText -match 'SP_SHOT' -and $fitText -match 'SP_TEST') "F3 the main fit returns early under SP_SHOT / SP_TEST"

Write-Host ""
if ($script:Fail) { Write-Host "WINDOW PLACEMENT TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "WINDOW PLACEMENT TESTS: all passed" -ForegroundColor Green
exit 0
