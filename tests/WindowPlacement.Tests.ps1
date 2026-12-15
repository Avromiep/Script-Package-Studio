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
$uiast = [System.Management.Automation.Language.Parser]::ParseFile($ui, [ref]$null, [ref]$null)
$want = 'Convert-PxToDip','Get-SpsDialogPlacement','Get-SpsMainFit','Set-SpsDialogPlacement'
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
function New-FakeDialog([bool]$ThrowOnLeft = $false, $SearchPanel = $null) {
	$bodyHost = [pscustomobject]@{ MaxHeight = 0.0 }
	$win = [pscustomobject]@{ _Left = 0.0; _Top = 0.0; WindowStartupLocation = ''; Owner = 'UNSET'; _Body = $bodyHost; _Search = $SearchPanel; _Throw = $ThrowOnLeft }
	$win | Add-Member -MemberType ScriptProperty -Name Left -Value { $this._Left } -SecondValue { param($v) if ($this._Throw) { throw 'left setter exploded' }; $this._Left = $v }
	$win | Add-Member -MemberType ScriptProperty -Name Top  -Value { $this._Top } -SecondValue { param($v) $this._Top = $v }
	$win | Add-Member -MemberType ScriptMethod -Name FindName -Value { param($n) if ($n -eq 'DlgBodyHost') { return $this._Body }; if ($n -eq 'DlgSearchStatusPanel') { return $this._Search }; return $null }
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

# ===================== creation-form allowlist =====================
# Every top-level <Window ...> in the app must be built by New-StyledDialog (ui.ps1) OR be on this
# allowlist with a reason. A new window-creation form fails this until it is added here.
Write-Host "window-creation allowlist"
$allow = @{
	'MainGUI.ps1' = 'the main application window itself - it OWNS the progress strip (it does not cover it), and is fitted to the screen by Get-SpsMainFit instead of Set-SpsDialogPlacement'
}
$files = @(Get-ChildItem (Join-Path $repo 'src') -Filter *.ps1) + @(Get-Item (Join-Path $repo 'MainGUI.ps1'))
$bad = @()
foreach ($f in $files) {
	$txt = Get-Content $f.FullName -Raw
	if ($txt -notmatch '(?m)^\s*<Window\b') { continue }
	# ui.ps1's <Window is New-StyledDialog's own template (the factory that places every dialog).
	if ($f.Name -eq 'ui.ps1') { continue }
	if ($allow.ContainsKey($f.Name)) { continue }
	$bad += $f.Name
}
Assert ($bad.Count -eq 0) "every <Window> is New-StyledDialog's or on the allowlist" ("unlisted=" + ($bad -join ', '))
Assert ($allow.ContainsKey('MainGUI.ps1')) "the main window is on the allowlist with a reason"

Write-Host ""
if ($script:Fail) { Write-Host "WINDOW PLACEMENT TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "WINDOW PLACEMENT TESTS: all passed" -ForegroundColor Green
exit 0
