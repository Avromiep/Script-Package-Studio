# OverallSubProgress.Tests.ps1 - v3.4.18 "overall bar counts FINISHED work and moves on real sub-steps".
# Plain PowerShell, no Pester, no tenant. It AST-loads the REAL progress engine from MainGUI.ps1
# (Step-Progress, Set-LoopProgress, Step-SubProgress and the real $progressBar1 proxy with every WPF
# call stubbed), drives it with a fake bar, and asserts:
#   - CHANGE 1: a known-total Step-Progress paints items FINISHED (Index-1), so a 3-item run floors at
#     12,40,67 (not 40,67,95) and a 1-item run floors at 12 (not 95).  [FAILS on 944feae]
#   - CHANGE 2: Step-SubProgress moves the bar on real sub-steps inside the current item, never backward,
#     never past 95, never to 100.  [the function does not exist on 944feae]
#   - CHANGE 2b: the moment the bar goes idle (<=0) or finished (>=100) the sub-step memory is cleared in
#     the one proxy setter, so sub-step state never survives a run (the stale-state bug of the v2 design).
#   - Step-SubProgress writes nothing to the host and leaves $Error exactly as it found it.
#   - every instrumented site (3,7,8,9,10,11,13,17,18) calls Step-SubProgress with the right UnitsTotal,
#     and the single-step sites never do.
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
$repo = Split-Path $PSScriptRoot -Parent
$mg = Join-Path $repo 'MainGUI.ps1'

# ---- fake UI + WPF stubs the proxy setter and helpers touch ----
$script:FakeBarValue = 0
$fakeDispatcher = [pscustomobject]@{}
$fakeDispatcher | Add-Member ScriptMethod Invoke { param($a, $p) } -Force
$script:UI = [pscustomobject]@{
	StatusText   = [pscustomobject]@{ Text = '' }
	StatusDetail = [pscustomobject]@{ Text = '' }
}
$mainProgress = [pscustomobject]@{ Dispatcher = $fakeDispatcher }
$mainProgress | Add-Member -MemberType ScriptProperty -Name Value -Value { $script:FakeBarValue } -SecondValue { param($v) $script:FakeBarValue = [double]$v } -Force
$mainProgress | Add-Member ScriptMethod BeginAnimation { param($p, $a) } -Force
$script:UI | Add-Member -NotePropertyName MainProgress -NotePropertyValue $mainProgress -Force
function Stop-ProgressPulse {}
function Start-ProgressPulse {}
function Clear-TargetProgress {}
function Set-ItemStatusText([string]$Text) { $script:UI.StatusText.Text = "$Text" }
function Set-StatusDetail([string]$Text) { $script:UI.StatusDetail.Text = "$Text" }
function Get-ThroughputText([int]$Done, [int]$Total) { '' }
function Reset-Throughput {}
function Update-UiNow([bool]$Throttle = $false) {}
$script:ProgTarget = 0; $script:TpStart = $null; $script:TpCount = 0
$script:SpIndex = 0; $script:SpTotal = 0; $script:SpUnits = 0.0; $script:SpLast = -1

# ---- AST-load the real engine from MainGUI.ps1 (functions + the $progressBar1 proxy statements) ----
$ast = [System.Management.Automation.Language.Parser]::ParseFile($mg, [ref]$null, [ref]$null)
$wantFn = 'Set-LoopProgress', 'Step-Progress', 'Step-SubProgress'
$loaded = @{}
foreach ($fn in $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
	if ($wantFn -contains $fn.Name) { $loaded[$fn.Name] = $true; . ([scriptblock]::Create($fn.Extent.Text)) }
}
foreach ($n in $wantFn) { if (-not $loaded[$n]) { Write-Host "  FAIL  engine fn $n not found in MainGUI.ps1" -ForegroundColor Red; $script:Fail++ } }

# the two top-level proxy statements: $progressBar1 = [pscustomobject]@{}  and  $progressBar1 | Add-Member ... Value ...
$proxyStmts = @($ast.EndBlock.Statements | Where-Object { $_.Extent.Text -match '\$progressBar1' -and ($_.Extent.Text -match 'pscustomobject|Add-Member -MemberType ScriptProperty -Name Value') })
Assert ($proxyStmts.Count -ge 2) "found the real \$progressBar1 proxy statements in MainGUI.ps1" "got=$($proxyStmts.Count)"
foreach ($st in $proxyStmts) { . ([scriptblock]::Create($st.Extent.Text)) }
Assert ($null -ne $progressBar1) "the real \$progressBar1 proxy is live in the harness"

# =====================================================================================================
# CHANGE 2b (first, so the clear is proven before the behaviour tests rely on it)
# =====================================================================================================
Write-Host "CHANGE 2b: the proxy setter clears the sub-step memory when the bar goes idle or finished"
$script:SpIndex = 5; $script:SpTotal = 9; $script:SpUnits = 4.0; $script:SpLast = 77
$progressBar1.Value = 100
Assert ($script:SpTotal -eq 0 -and $script:SpIndex -eq 0 -and $script:SpUnits -eq 0.0 -and $script:SpLast -eq -1) "bar = 100 clears SpIndex/SpTotal/SpUnits/SpLast"
$script:SpIndex = 5; $script:SpTotal = 9; $script:SpUnits = 4.0; $script:SpLast = 77
$progressBar1.Value = 0
Assert ($script:SpTotal -eq 0 -and $script:SpIndex -eq 0 -and $script:SpUnits -eq 0.0 -and $script:SpLast -eq -1) "bar = 0 clears the sub-step memory too"
$script:SpTotal = 9; $script:SpLast = 50
$progressBar1.Value = 60
Assert ($script:SpTotal -eq 9) "a mid-run value (12..95) does NOT clear the memory"

# =====================================================================================================
# CHANGE 1: Step-Progress paints FINISHED work (Index-1)   [FAILS on 944feae: it painted Index]
# =====================================================================================================
Write-Host "CHANGE 1: a known-total Step-Progress floors the bar at items FINISHED (Index-1)"
$progressBar1.Value = 0   # idle / reset
# 3-item run: floors are the FINISHED-work values 12, 40, 67 (on 944feae they were 40, 67, 95).
Step-Progress 'a' 1 3; $f1 = [int]$progressBar1.Value
Step-Progress 'b' 2 3; $f2 = [int]$progressBar1.Value
Step-Progress 'c' 3 3; $f3 = [int]$progressBar1.Value
Assert ($f1 -eq 12 -and $f2 -eq 40 -and $f3 -eq 67) "3-item floors = 12,40,67 (finished work), not 40,67,95" "got=$f1,$f2,$f3"
$progressBar1.Value = 0
Step-Progress 'only' 1 1; $only = [int]$progressBar1.Value
Assert ($only -eq 12) "1-item floor = 12 (not a near-done 95 before the item even runs)" "got=$only"

# =====================================================================================================
# CHANGE 2: Step-SubProgress moves the bar inside the current item on real sub-steps
# =====================================================================================================
Write-Host "CHANGE 2: Step-SubProgress climbs within the item, never backward, never past 95/100"
$progressBar1.Value = 0
Step-Progress 'item' 2 3            # finished floor = 40 for item #2 of 3
$floor = [int]$progressBar1.Value
Assert ($floor -eq 40) "item #2 of 3 floors at 40 before any sub-step" "got=$floor"
$seen = @()
foreach ($k in 1..6) { Step-SubProgress $k 6; $seen += [int]$progressBar1.Value }
Assert (($seen[0] -gt 40) -and ($seen | Sort-Object | Select-Object -First 1) -ge 40) "the first sub-step lifts the bar above the item floor" "got=$($seen -join ',')"
$mono = $true; for ($j = 1; $j -lt $seen.Count; $j++) { if ($seen[$j] -lt $seen[$j-1]) { $mono = $false } }
Assert $mono "sub-steps never move the bar backward" "got=$($seen -join ',')"
Assert (($seen | Measure-Object -Maximum).Maximum -le 67) "sub-steps stay below the NEXT item's floor (67)" "got=$($seen -join ',')"
Assert (($seen | Measure-Object -Maximum).Maximum -lt 95 -and ($seen -notcontains 100)) "sub-steps never hit 95 cap edge here and never 100" "got=$($seen -join ',')"
# a sub-step total of 0 (single-step item) is a no-op
$b = [int]$progressBar1.Value; Step-SubProgress 1 0; Assert ([int]$progressBar1.Value -eq $b) "UnitsTotal 0 is a no-op (single-step item)"
# a lower fraction than already shown is a no-op (never backward)
$b = [int]$progressBar1.Value; Step-SubProgress 1 6; Assert ([int]$progressBar1.Value -eq $b) "a fraction below the one already shown is dropped"

# =====================================================================================================
# Two-part split: first part fills the first half, the later loop fills the second half
# =====================================================================================================
Write-Host "Two-part: first part (<=half) then later loop climbs toward the cap"
$progressBar1.Value = 0
Step-Progress 'conv' 1 1            # 1-item, floor 12, 83 points of room to the 95 cap
Step-SubProgress 1 2; $half = [int]$progressBar1.Value     # first part done = half
foreach ($k in 1..4) { Step-SubProgress (1 + $k / 4) 2 }   # later loop, 4 copies
$end = [int]$progressBar1.Value
Assert ($half -gt 12 -and $half -lt $end) "the first-part half-mark sits between the floor and the later-loop end" "half=$half end=$end"
Assert ($end -le 95) "the later loop never passes the 95 cap" "end=$end"

# =====================================================================================================
# Stale-state: a bulk run that ended (bar -> 100) leaves NO live sub-step state for the next single run
# =====================================================================================================
Write-Host "stale-state: after a run ends, Step-SubProgress is inert until the next Step-Progress"
$progressBar1.Value = 0
Step-Progress 'x' 1 2
Step-SubProgress 1 4                       # mid-item
$progressBar1.Value = 100                  # the run's end helper sets 100 -> clears the memory
$before = [int]$progressBar1.Value
$progressBar1.Value = 0                     # idle
Step-SubProgress 1 4                        # a leftover call with no active Step-Progress
Assert ([int]$progressBar1.Value -eq 0) "Step-SubProgress after a finished run does nothing (no stale climb)" "got=$([int]$progressBar1.Value)"
# the single-run path shares the helpers but never calls Step-Progress with a total, so SpTotal stays 0
$progressBar1.Value = 50
Step-SubProgress 2 4
Assert ([int]$progressBar1.Value -eq 50) "with SpTotal 0 (single run) the helper is inert" "got=$([int]$progressBar1.Value)"

# =====================================================================================================
# Step-SubProgress is silent and leaves $Error untouched, even on a forced glitch
# =====================================================================================================
Write-Host "Step-SubProgress writes nothing and leaves \$Error as found"
$progressBar1.Value = 0; Step-Progress 'y' 1 3
$errBefore = $Error.Count
$host_out = Step-SubProgress 3 6 6>&1 5>&1 4>&1 3>&1 2>&1
Assert ([string]::IsNullOrEmpty("$host_out")) "Step-SubProgress emits nothing on any stream" "got=[$host_out]"
# force a glitch: a bar object whose setter throws must be swallowed and $Error restored
$script:SpTotal = 3; $script:SpIndex = 1; $script:SpUnits = 0; $script:SpLast = [double]$progressBar1.Value
$saveUI = $script:UI.MainProgress
$boom = [pscustomobject]@{ Dispatcher = $fakeDispatcher }
$boom | Add-Member ScriptProperty Value { $script:FakeBarValue } { param($v) throw 'bar boom' } -Force
$boom | Add-Member ScriptMethod BeginAnimation { param($p, $a) } -Force
$script:UI.MainProgress = $boom
$errBefore2 = $Error.Count
Step-SubProgress 2 3
Assert ($Error.Count -le $errBefore2) "a throwing bar setter is swallowed and \$Error is left as found" "before=$errBefore2 after=$($Error.Count)"
$script:UI.MainProgress = $saveUI

# =====================================================================================================
# Per-site static checks: every instrumented site calls Step-SubProgress with the right UnitsTotal,
# and the single-step sites never do.
# =====================================================================================================
Write-Host "per-site: Step-SubProgress presence + UnitsTotal (AST over the source)"
$srcDir = Join-Path $repo 'src'
function Get-FnAst($file, $name) {
	$a = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$null)
	@($a.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true))[0]
}
function SubTotals($fnAst) {
	# every Step-SubProgress call's 2nd argument, as source text (the UnitsTotal)
	if (-not $fnAst) { return @() }
	$calls = $fnAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Step-SubProgress' }, $true)
	@($calls | ForEach-Object { $els = $_.CommandElements; if ($els.Count -ge 3) { "$($els[2].Extent.Text)" } })
}
function SubUnitsAscending($fnAst) {
	# test f ORDER check: literal-number Units args (1st arg) must be non-decreasing in SOURCE order,
	# proving each Step-SubProgress is laid out after the step it counts. Non-literal args (fractions
	# like "4 + 4 * $ci / $cN", or "$SubBase + 1") are the per-copy calls inside loops and are skipped.
	if (-not $fnAst) { return $false }
	$calls = $fnAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Step-SubProgress' }, $true) |
		Sort-Object { $_.Extent.StartOffset }
	$nums = @($calls | ForEach-Object { $e = $_.CommandElements[1]; if ($e -is [System.Management.Automation.Language.ConstantExpressionAst]) { [double]$e.Value } })
	$ok = $true; for ($j = 1; $j -lt $nums.Count; $j++) { if ($nums[$j] -lt $nums[$j - 1]) { $ok = $false } }
	$ok
}
$s1 = Join-Path $srcDir 'scripts1.ps1'; $s2 = Join-Path $srcDir 'scripts2.ps1'; $s3 = Join-Path $srcDir 'scripts3.ps1'

# site 3: Invoke-GuestInvite, UnitsTotal 3. The bulk guest-invite loop (OnBulkContactsButtonClick in
# scripts1.ps1) calls a known-total Step-Progress before each Invoke-GuestInvite, so inside a bulk item
# its 3 sub-steps DO move the overall bar. Static checks (presence + UnitsTotal 3 + ascending ORDER) are
# kept, and the handler is also DRIVEN LIVE below inside a known-total 1-item bulk run.
$t3 = SubTotals (Get-FnAst $s1 'Invoke-GuestInvite')
Assert ($t3.Count -ge 3 -and (@($t3 | Where-Object { $_ -ne '3' }).Count -eq 0)) "site 3 (guest invite): >=3 calls, all UnitsTotal 3" "got=$($t3 -join '|')"
Assert (SubUnitsAscending (Get-FnAst $s1 'Invoke-GuestInvite')) "site 3 (guest invite): Step-SubProgress Units are in ascending source order (ORDER check)"

# ---- site 3 DRIVEN LIVE: Invoke-GuestInvite inside a known-total 1-item bulk run, three cases ----
# Add a recording setter to the fake UI bar (the real $progressBar1 proxy delegates its writes here), so
# we can capture the whole bar sequence. $script:Rec is null elsewhere, so earlier tests don't record.
$script:Rec = $null
$mainProgress | Add-Member -MemberType ScriptProperty -Name Value -Value { $script:FakeBarValue } -SecondValue { param($v) $script:FakeBarValue = [double]$v; if ($null -ne $script:Rec) { $script:Rec.Add([int]$v) } } -Force
. ([scriptblock]::Create((Get-FnAst $s1 'Invoke-GuestInvite').Extent.Text))
$script:GuestByMail = $null; $script:GuestByOther = $null; $script:GuestInvited = $false
function Get-MgUser { [CmdletBinding()] param($Filter) if ("$Filter" -like 'mail eq*') { $script:GuestByMail } elseif ("$Filter" -like 'otherMails*') { $script:GuestByOther } }
function New-MgInvitation { param($InvitedUserEmailAddress, $InviteRedirectUrl, $SendInvitationMessage, $ErrorAction, $InvitedUserDisplayName) $script:GuestInvited = $true; [pscustomobject]@{ Id = 'inv' } }
function Drive-Guest([scriptblock]$Setup) {
	$progressBar1.Value = 0
	$script:GuestByMail = $null; $script:GuestByOther = $null; $script:GuestInvited = $false
	& $Setup
	$script:Rec = [System.Collections.Generic.List[int]]::new()
	Step-Progress 'Inviting guest@partner.com...' 1 1   # a known-total 1-item bulk item -> floor 12
	Invoke-GuestInvite 'guest@partner.com' ''
	$progressBar1.Value = 100                             # the bulk end helper (Complete-Progress / Show-AccountResults)
	$seq = @($script:Rec); $script:Rec = $null
	$seq
}
$gMail  = Drive-Guest { $script:GuestByMail = [pscustomobject]@{ Id = 'u1' } }                 # found by mail - no invite
Assert (("$($gMail -join ',')" -eq '12,40,67,93,100') -and -not $script:GuestInvited) "site 3 live (found by mail): bar 12,40,67,93,100 and NO invite sent" "got=$($gMail -join ',') invited=$script:GuestInvited"
$gOther = Drive-Guest { $script:GuestByOther = [pscustomobject]@{ Id = 'u2' } }                # found by otherMails - no invite
Assert (("$($gOther -join ',')" -eq '12,40,67,93,100') -and -not $script:GuestInvited) "site 3 live (found by otherMails): bar 12,40,67,93,100 and NO invite sent" "got=$($gOther -join ',') invited=$script:GuestInvited"
$gNew   = Drive-Guest { }                                                                      # not found - invite sent
Assert (("$($gNew -join ',')" -eq '12,40,67,93,100') -and $script:GuestInvited) "site 3 live (not found): bar 12,40,67,93,100 and the invite WAS sent" "got=$($gNew -join ',') invited=$script:GuestInvited"
# site 7: Convert-ConvOne emits step 1 (UnitsTotal 8); each Convert-* emits steps 2-4 + copies, all UnitsTotal 8
$tConvOne = SubTotals (Get-FnAst $s2 'Convert-ConvOne')
Assert ($tConvOne.Count -eq 1 -and $tConvOne[0] -eq '8') "site 7 (Convert-ConvOne): exactly one first-part step, UnitsTotal 8" "got=$($tConvOne -join '|')"
foreach ($fn in 'Convert-M365ToDistList', 'Convert-SharedToDistList', 'Convert-DistListToM365', 'Convert-DistListToShared') {
	$t = SubTotals (Get-FnAst $s2 $fn)
	Assert ($t.Count -ge 4 -and (@($t | Where-Object { $_ -ne '8' }).Count -eq 0)) "site 7 ($fn): P=4 two-part, all UnitsTotal 8" "got=$($t -join '|')"
}
# site 8: CreateADAccounts, UnitsTotal 16
$t8 = SubTotals (Get-FnAst $s2 'CreateADAccounts')
Assert ($t8.Count -ge 8 -and (@($t8 | Where-Object { $_ -ne '16' }).Count -eq 0)) "site 8 (create AD): all UnitsTotal 16" "got=$($t8 -join '|')"
# site 9: CreateAccounts, UnitsTotal 22
$t9 = SubTotals (Get-FnAst $s2 'CreateAccounts')
Assert ($t9.Count -ge 10 -and (@($t9 | Where-Object { $_ -ne '22' }).Count -eq 0)) "site 9 (create AD & email): all UnitsTotal 22" "got=$($t9 -join '|')"
# site 10: the create-email handler lives inside a parent; find any fn with UnitsTotal 3 calls after Assert-MgUserNotExists
$allS2 = [System.Management.Automation.Language.Parser]::ParseFile($s2, [ref]$null, [ref]$null)
$site10 = @($allS2.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -eq 'Step-SubProgress' -and $n.CommandElements.Count -ge 3 -and "$($n.CommandElements[2].Extent.Text)" -eq '3' }, $true))
# site 3 is in scripts1, so every UnitsTotal-3 call in scripts2 belongs to the create-email handler (site 10)
Assert ($site10.Count -ge 3) "site 10 (create email): >=3 Step-SubProgress calls with UnitsTotal 3 in scripts2" "got=$($site10.Count)"
# site 11: Clear-UserAuthMethods (UnitsTotal 2, gated by -SubProgress) + the handler's closing 2 2
$t11 = SubTotals (Get-FnAst $s2 'Clear-UserAuthMethods')
Assert ($t11.Count -ge 1 -and (@($t11 | Where-Object { $_ -ne '2' }).Count -eq 0)) "site 11 (reset MFA): Clear-UserAuthMethods sub-steps UnitsTotal 2" "got=$($t11 -join '|')"
# site 13: Disable-OneEmail (6 internal steps, UnitsTotal is the row's $spTotal variable)
$t13 = SubTotals (Get-FnAst $s2 'Disable-OneEmail')
Assert ($t13.Count -eq 6 -and (@($t13 | Where-Object { $_ -ne '$SubTotal' }).Count -eq 0)) "site 13 (disable email): 6 internal sub-steps, UnitsTotal \$SubTotal" "got=$($t13 -join '|')"
# site 17: Remove-CloudGroups, UnitsTotal 4
$t17 = SubTotals (Get-FnAst $s3 'Remove-CloudGroups')
Assert ($t17.Count -ge 3 -and (@($t17 | Where-Object { $_ -ne '4' }).Count -eq 0)) "site 17 (remove from groups): all UnitsTotal 4" "got=$($t17 -join '|')"
# site 18: Set-ACLPermissions, UnitsTotal 2
$t18 = SubTotals (Get-FnAst $s3 'Set-ACLPermissions')
Assert ($t18.Count -ge 2 -and (@($t18 | Where-Object { $_ -ne '2' }).Count -eq 0)) "site 18 (set permissions): all UnitsTotal 2" "got=$($t18 -join '|')"

# single-step sites must NOT sub-step: Add/Remove numbered aliases, rename, etc. - spot-check that the
# alias builders carry no Step-SubProgress call.
Write-Host "single-step sites carry no Step-SubProgress"
foreach ($pair in @(@{ F = $s1; N = 'Add-OneAlias' }, @{ F = $s1; N = 'Add-EmailAlias' }, @{ F = $s3; N = 'Remove-EmailAlias' })) {
	$fnAst = Get-FnAst $pair.F $pair.N
	Assert ($null -ne $fnAst) "single-step check: found $($pair.N)"
	$found = (SubTotals $fnAst).Count
	Assert ($found -eq 0) "single-step site $($pair.N) has no Step-SubProgress" "got=$found"
}

# guard: the old per-target counters are gone from src/
Write-Host "guard: \$tPeople / \$tPairsDone are gone from src/"
$srcText = (Get-ChildItem $srcDir -Filter *.ps1 | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n"
Assert (-not ($srcText -match '\$tPeople\b') -and -not ($srcText -match '\$tPairsDone\b')) "no \$tPeople / \$tPairsDone remain in src/"

Write-Host ""
if ($script:Fail -eq 0) { Write-Host "OverallSubProgress: ALL PASSED" -ForegroundColor Green } else { Write-Host "OverallSubProgress: $script:Fail FAILED" -ForegroundColor Red }
exit ([int]($script:Fail -gt 0))
