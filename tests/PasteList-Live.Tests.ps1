# PasteList-Live.Tests.ps1 - drives the REAL Paste List "Add All" handler (the Add_Click block from
# New-PasteMembersDialog), not a copy, with Exchange/Graph mocked. Plain PowerShell, no Pester, no
# module install, no tenant, no real dialog. Run:  pwsh -NoProfile -File tests\PasteList-Live.Tests.ps1
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}

$repo = Split-Path $PSScriptRoot -Parent
$mg = Join-Path $repo 'MainGUI.ps1'
$s1 = Join-Path $repo 'src\scripts1.ps1'

# ---- fake UI the helpers write to ----
$script:UI = [pscustomobject]@{
	StatusText     = [pscustomobject]@{ Text = '' }
	StatusDetail   = [pscustomobject]@{ Text = '' }
	TargetPanel    = [pscustomobject]@{ Visibility = 'Hidden' }
	TargetLabel    = [pscustomobject]@{ Text = '' }
	TargetDetail   = [pscustomobject]@{ Text = '' }
	TargetProgress = [pscustomobject]@{ Value = 0; Visibility = 'Hidden' }
}
$progressBar1 = [pscustomobject]@{ Value = 0 }
$script:UiClock = [System.Diagnostics.Stopwatch]::StartNew()
$script:LastPumpTick = -1000000
$script:ProgTarget = 0; $script:TpStart = $null; $script:TpCount = 0
$script:LastRecipientRaw = ''

# ---- load the real helpers (MainGUI) + real paste helpers (scripts1) by AST; never run the app ----
# Dot-source at THIS (script) scope so the functions are visible to the whole test, not trapped in a helper.
$mgast = [System.Management.Automation.Language.Parser]::ParseFile($mg, [ref]$null, [ref]$null)
$s1ast = [System.Management.Automation.Language.Parser]::ParseFile($s1, [ref]$null, [ref]$null)
$wantMg = 'Update-UiNow','Set-ItemStatusText','Set-ItemStatus','Set-StatusDetail','Set-LoopProgress','Step-Progress','Complete-Progress','Format-DoneText','Get-ThroughputText','Format-TpDuration','Reset-Throughput','Get-StepsPerPerson','Get-TargetProgress','Set-ItemProgress','Complete-ItemProgress','Set-ItemSkipped','Reset-RunProgress','Clear-TargetProgress'
$wantS1 = 'Get-RecipientCategory','Get-LastRecipientRaw','Get-RecipientTypeName','Get-EmailsFromText','Get-AcceptedDomainList','Test-IsExternalAddress','Test-HarmlessMemberError','Show-PasteMembersDialog','Get-PeoplePrefill','Test-UntouchedPrefill'
$texts = @()
foreach ($fn in $mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($wantMg -contains $fn.Name) { $texts += $fn.Extent.Text } }
foreach ($fn in $s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($wantS1 -contains $fn.Name) { $texts += $fn.Extent.Text } }
. ([scriptblock]::Create($texts -join "`n`n"))

# ---- extract the REAL PasteAddBtn Add_Click script block from New-PasteMembersDialog ----
$blockAst = $s1ast.Find({ param($a) $a -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and $a.Extent.Text -match 'Get-EmailsFromText \$previewBox\.Text' }, $true)
if (-not $blockAst) { Write-Host "  FAIL  could not find the real PasteAddBtn block" -ForegroundColor Red; exit 1 }
$script:PasteRealBlock = $blockAst.ScriptBlock.GetScriptBlock()

# ---- module isolation: any Exchange/Graph name that isn't mocked must FAIL, not autoload ----
Import-Module Microsoft.PowerShell.Utility -ErrorAction Stop
Import-Module Microsoft.PowerShell.Management -ErrorAction Stop
$PSModuleAutoLoadingPreference = 'None'

# ---- recording + mocks ----
$script:Log = [System.Collections.Generic.List[string]]::new()
$script:MockTypes = @{}
$script:ConfirmAnswer = $false
$script:LockDepth = 0; $script:NestedLock = $false
$script:people = ''; $script:targets = ''; $script:isRemove = $false; $script:kind = ''
$script:SignedIn = $true; $script:TenantBusy = $false   # the Add All tenant gate reads these (functions)

function Get-Recipient { param([string]$Identity, $ErrorAction)
	$script:Log.Add("getrecipient $Identity")
	$m = $script:MockTypes["$Identity"]
	if (-not $m -or $m -eq 'UNKNOWN') { throw "recipient not found: $Identity" }
	[pscustomobject]@{ RecipientTypeDetails = $m.Details; RecipientType = $m.Type }
}
function Get-AcceptedDomain { param($ErrorAction) $script:Log.Add('getaccepteddomain'); [pscustomobject]@{ DomainName = 'contoso.com' } }
$script:FailCmd = ''; $script:FailMsg = ''   # make ONE named cmdlet throw a chosen real error
function script:LogCmd([string]$Name, [string]$Id, [string]$Member) {
	$script:Log.Add("start $Name $Id $Member")
	if ($script:FailCmd -and $Name -eq $script:FailCmd) { throw $script:FailMsg }
	if ("$Id" -match '^bad') { throw "mock failure on $Id" }
}
function Add-MailboxPermission    { param($Identity,$User,$AccessRights,$InheritanceType,$AutoMapping,$ErrorAction) LogCmd 'Add-MailboxPermission' $Identity $User }
function Remove-MailboxPermission { param($Identity,$User,$AccessRights,$InheritanceType,$Confirm,$ErrorAction) LogCmd 'Remove-MailboxPermission' $Identity $User }
function Add-RecipientPermission    { param($Identity,$Trustee,$AccessRights,$Confirm,$ErrorAction) LogCmd 'Add-RecipientPermission' $Identity $Trustee }
function Remove-RecipientPermission { param($Identity,$Trustee,$AccessRights,$Confirm,$ErrorAction) LogCmd 'Remove-RecipientPermission' $Identity $Trustee }
function Add-DistributionGroupMember    { param($Identity,$Member,$ErrorAction) LogCmd 'Add-DistributionGroupMember' $Identity $Member }
function Remove-DistributionGroupMember { param($Identity,$Member,$Confirm,$ErrorAction) LogCmd 'Remove-DistributionGroupMember' $Identity $Member }
function Add-UnifiedGroupLinks    { param($Identity,$LinkType,$Links,$ErrorAction) LogCmd 'Add-UnifiedGroupLinks' $Identity $Links }
function Remove-UnifiedGroupLinks { param($Identity,$LinkType,$Links,$Confirm,$ErrorAction) LogCmd 'Remove-UnifiedGroupLinks' $Identity $Links }

# every mocked Exchange/Graph name must resolve to a FUNCTION (not a real cmdlet that loaded)
foreach ($n in 'Get-Recipient','Get-AcceptedDomain','Add-MailboxPermission','Remove-MailboxPermission','Add-RecipientPermission','Remove-RecipientPermission','Add-DistributionGroupMember','Remove-DistributionGroupMember','Add-UnifiedGroupLinks','Remove-UnifiedGroupLinks') {
	$c = Get-Command $n -ErrorAction SilentlyContinue
	if (-not $c -or $c.CommandType -ne 'Function') { Write-Host "  FAIL  mock $n is not a Function (got $($c.CommandType))" -ForegroundColor Red; exit 1 }
}

# UI/dialog mocks
function Update-UiNow([bool]$Throttle = $false) {
	$script:Log.Add("pump $($script:UI.StatusText.Text)|$($script:UI.StatusDetail.Text)|$([int]$progressBar1.Value)")
	# B2: whenever the per-target panel is visible, record its label + bar value right after the pump.
	if ("$($script:UI.TargetPanel.Visibility)" -eq 'Visible') { $script:Log.Add("tp $($script:UI.TargetLabel.Text)|$([int]$script:UI.TargetProgress.Value)") }
}
function Show-Notice([string]$Title, [string]$Message, [string]$Kind = 'Info') { $script:LastPopupBody = "$Message"; $script:Log.Add("popup $Title") }
function Confirm-YesNo([string]$Title, [string]$Message, [string]$Icon = '') { $script:Log.Add("confirm $Title"); return $script:ConfirmAnswer }
function Lock-ScriptWindow($Window) { if ($script:LockDepth -gt 0) { $script:NestedLock = $true }; $script:LockDepth++; $script:Log.Add('lock') }
function Unlock-ScriptWindow { if ($script:LockDepth -gt 0) { $script:LockDepth-- }; $script:Log.Add('unlock') }
# Reset-Throughput is logged so we can assert WHERE the add clock restarts (after the checks + popups).
function Reset-Throughput { $script:TpStart = $null; $script:TpCount = 0; $script:Log.Add('reset') }
# The Add All tenant gate: both are functions in the app so they read the real script scope from the closure.
function Test-SignedIn { return $script:SignedIn }
function Test-TenantBusy { return $script:TenantBusy }

# fake New-PasteMembersDialog whose ShowDialog() runs the REAL Add_Click block
function New-PasteMembersDialog {
	param([string]$TargetPrefill = '', [string]$Action = 'add', [string]$TargetKind = '')
	$result = @{ Counts = $null; Lines = $null; AnyFailed = $false; TargetCount = 0; Action = $Action }
	$win = [pscustomobject]@{ Tag = $result }
	$win | Add-Member -MemberType ScriptMethod -Name Close -Value { $script:Log.Add('close') }
	$win | Add-Member -MemberType ScriptMethod -Name ShowDialog -Value {
		$previewBox = [pscustomobject]@{ Text = $script:people }
		$targetsPreview = [pscustomobject]@{ Text = $script:targets }
		$isRemove = $script:isRemove
		$TargetKind = $script:kind
		$verbLow = if ($isRemove) { 'remove' } else { 'add' }
		$result = $this.Tag
		$win = $this
		. $script:PasteRealBlock
	}
	return $win
}

function Run-Paste([string]$People, [string]$Targets, [string]$Action, [string]$Kind, [hashtable]$Types, [bool]$Confirm = $false, [bool]$SignedIn = $true, [bool]$TenantBusy = $false) {
	$script:people = $People; $script:targets = $Targets; $script:isRemove = ($Action -eq 'remove'); $script:kind = $Kind
	$script:MockTypes = $Types; $script:ConfirmAnswer = $Confirm
	$script:SignedIn = $SignedIn; $script:TenantBusy = $TenantBusy
	$script:Log = [System.Collections.Generic.List[string]]::new()
	$progressBar1.Value = 0; $script:UI.StatusText.Text = ''; $script:UI.StatusDetail.Text = ''
	$script:UI.TargetPanel.Visibility = 'Hidden'; $script:UI.TargetProgress.Value = 0; $script:UI.TargetLabel.Text = ''; $script:UI.TargetDetail.Text = ''
	Reset-Throughput; $script:LockDepth = 0; $script:NestedLock = $false
	# capture the handler's own "timing:" and "Failed:" Write-Host lines (function-scoped, so the test's
	# own PASS/FAIL printing is untouched once this returns).
	function Write-Host { param([Parameter(ValueFromRemainingArguments = $true)]$a) $line = ($a -join ' '); if ($line -like 'timing:*' -or $line -like 'Failed:*' -or $line -like 'External addresses:*' -or $line -like '*: external,*') { $script:Log.Add($line) } }
	try { Show-PasteMembersDialog -Action $Action -TargetKind $Kind } catch { $script:Log.Add("threw $($_.Exception.Message)") }
	return $script:Log
}
function IdxFirst($log, [string]$needle) { for ($k = 0; $k -lt $log.Count; $k++) { if ($log[$k] -like "*$needle*") { return $k } }; return -1 }
function Bars($log) { @($log | Where-Object { $_ -like 'pump *' } | ForEach-Object { [int]($_ -split '\|')[-1] }) }
# B2: the per-person (second) bar values, in order (the number after the last | on each 'tp ' line).
function Tps($log)  { @($log | Where-Object { $_ -like 'tp *' } | ForEach-Object { [int](($_ -split '\|')[-1]) }) }
function TpLabels($log) { @($log | Where-Object { $_ -like 'tp *' } | ForEach-Object { ($_ -replace '^tp ', '') -replace '\|[0-9]+$', '' }) }
function SeqEq($a, $b) { if (@($a).Count -ne @($b).Count) { return $false }; for ($i = 0; $i -lt @($a).Count; $i++) { if ($a[$i] -ne $b[$i]) { return $false } }; return $true }
# Collapse consecutive duplicate values (the per-person bar legitimately HOLDS at 100 after the last
# person until the popup - last-pair pump, after-loop pump and Complete-Progress pump all repaint 100).
function Collapse($seq) { $out = @(); foreach ($v in @($seq)) { if ($out.Count -eq 0 -or $out[-1] -ne $v) { $out += $v } }; return $out }
# The overall-bar value recorded by the pump immediately BEFORE the first log line matching $needle.
function BarBefore($log, [string]$needle) { $ix = IdxFirst $log $needle; if ($ix -lt 0) { return -1 }; for ($k = $ix - 1; $k -ge 0; $k--) { if ($log[$k] -like 'pump *') { return [int]($log[$k] -split '\|')[-1] } }; return -1 }
# For each mocked cmdlet 'start' line, the most recent per-person bar (tp) value seen before it.
function TpAtStarts($log) { $res = @(); $last = $null; foreach ($line in $log) { if ($line -like 'tp *') { $last = [int](($line -split '\|')[-1]) } elseif ($line -like 'start *') { $res += $last } }; return $res }

$start = Get-Location
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('sps-paste-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path (Join-Path $tmp 'Templates') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $tmp 'Logs') -Force | Out-Null
Set-Location $tmp
try {
	$person = 'user@contoso.com'

	# ========== T1: 1 person x 5 shared mailboxes, one fails ==========
	Write-Host "T1 add to 5 shared mailboxes (one fails)"
	$types = @{ 'user@contoso.com' = @{ Details='UserMailbox'; Type='UserMailbox' } }
	$t1targets = 'a@contoso.com','b@contoso.com','bad@contoso.com','d@contoso.com','e@contoso.com'
	foreach ($t in $t1targets) { $types[$t] = @{ Details='SharedMailbox'; Type='UserMailbox' } }
	$log = Run-Paste $person ($t1targets -join "`n") 'add' 'Mailbox' $types
	$firstStart = IdxFirst $log 'start '
	$lastCheck = -1; for ($k = 0; $k -lt $log.Count; $k++) { if ($log[$k] -like 'pump Checking mailbox *') { $lastCheck = $k } }
	Assert ($lastCheck -ge 0 -and $firstStart -ge 0 -and $lastCheck -lt $firstStart) "all 'Checking mailbox N of 5' pumps come before any add starts"
	$ordOk = $true
	for ($n = 1; $n -le 5; $n++) {
		$t = $t1targets[$n - 1]
		$p = IdxFirst $log "pump Adding $person to the shared mailbox $t ($n of 5)|$n of 5|"
		$s = IdxFirst $log "start Add-MailboxPermission $t "
		if (-not ($p -ge 0 -and $s -ge 0 -and $p -lt $s)) { $ordOk = $false }
	}
	Assert $ordOk "each 'Adding ... shared mailbox <t> (N of 5)' is pumped before that pair's start"
	$bars = Bars $log; $mono = $true; for ($k = 1; $k -lt $bars.Count; $k++) { if ($bars[$k] -lt $bars[$k-1]) { $mono = $false } }
	Assert $mono "the bar never goes down" ("bars=" + ($bars -join ','))
	$doneIx = IdxFirst $log 'pump Done: 4 added, 1 failed|'
	$popIx = IdxFirst $log 'popup Add complete'
	$doneBar = if ($doneIx -ge 0) { [int](($log[$doneIx] -split '\|')[-1]) } else { -1 }
	Assert ($doneIx -ge 0 -and $popIx -ge 0 -and $doneIx -lt $popIx -and $doneBar -eq 100) "'Done: 4 added, 1 failed' at bar 100 before 'popup Add complete'" "doneIx=$doneIx popIx=$popIx bar=$doneBar"
	$locks = @($log | Where-Object { $_ -eq 'lock' }).Count
	$unlockIx = $log.IndexOf('unlock'); $closeIx = $log.IndexOf('close')
	Assert ($locks -eq 1 -and -not $script:NestedLock) "exactly one lock, no nested lock" "locks=$locks nested=$($script:NestedLock)"
	Assert ($unlockIx -ge 0 -and $closeIx -ge 0 -and $unlockIx -lt $closeIx) "unlock comes before close"

	# ========== T2: remove from a distribution list and a Microsoft 365 group ==========
	Write-Host "T2 remove from a distribution list + a Microsoft 365 group (type words)"
	$types = @{ $person = @{ Details='UserMailbox'; Type='UserMailbox' };
		'dl@contoso.com' = @{ Details='MailUniversalDistributionGroup'; Type='MailUniversalDistributionGroup' };
		'team@contoso.com' = @{ Details='GroupMailbox'; Type='MailUniversalDistributionGroup' } }
	$log = Run-Paste $person "dl@contoso.com`nteam@contoso.com" 'remove' 'DistributionList' $types
	$dlP = IdxFirst $log "pump Removing $person from the distribution list dl@contoso.com (1 of 2)|"
	$dlS = IdxFirst $log 'start Remove-DistributionGroupMember dl@contoso.com '
	Assert ($dlP -ge 0 -and $dlS -ge 0 -and $dlP -lt $dlS) "distribution-list remove: correct type word + pump before start"
	$tmP = IdxFirst $log "pump Removing $person from the Teams / Microsoft 365 group team@contoso.com (2 of 2)|"
	$tmS = IdxFirst $log 'start Remove-UnifiedGroupLinks team@contoso.com '
	Assert ($tmP -ge 0 -and $tmS -ge 0 -and $tmP -lt $tmS) "M365-group remove: correct type word + pump before start"
	Assert ((IdxFirst $log 'pump Done: 2 removed, 0 failed|') -lt (IdxFirst $log 'popup Remove complete')) "remove Done text before popup"

	# ========== unknown target: keeps its skip line, counts in targetsSkipped ==========
	Write-Host "unknown target -> skipped, truthful Done"
	$types = @{ $person = @{ Details='UserMailbox'; Type='UserMailbox' }; 'nope@contoso.com' = 'UNKNOWN' }
	$log = Run-Paste $person 'nope@contoso.com' 'add' 'Mailbox' $types
	Assert ((IdxFirst $log 'start Add-') -lt 0) "unknown target: no add cmdlet ran"
	Assert ((IdxFirst $log 'pump Done: 0 failed, 1 target(s) skipped|') -ge 0) "all-unknown Done text = 'Done: 0 failed, 1 target(s) skipped'"

	# ========== swap 'go back' (Yes) -> unlock, no close, no add, no popup ==========
	Write-Host "swap guard 'go back' (Yes)"
	$types = @{ 'grouplike@contoso.com' = @{ Details='MailUniversalDistributionGroup'; Type='MailUniversalDistributionGroup' };
		'x@contoso.com' = @{ Details='SharedMailbox'; Type='UserMailbox' } }
	$log = Run-Paste 'grouplike@contoso.com' 'x@contoso.com' 'add' 'Mailbox' $types $true
	Assert ((IdxFirst $log 'confirm These look swapped') -ge 0) "swap confirm fired"
	Assert (($log.IndexOf('lock') -ge 0) -and ($log.IndexOf('unlock') -ge 0)) "locked then unlocked"
	Assert ((IdxFirst $log 'close') -lt 0 -and (IdxFirst $log 'start Add-') -lt 0 -and (IdxFirst $log 'popup ') -lt 0) "go back: no close, no add, no popup"

	# ========== a throw mid-run still unlocks without close ==========
	Write-Host "throw mid-run -> unlock, no close"
	$savedTypeName = ${function:Get-RecipientTypeName}
	function Get-RecipientTypeName([string]$Raw) { throw 'boom in checking' }
	$types = @{ $person = @{ Details='UserMailbox'; Type='UserMailbox' }; 'z@contoso.com' = @{ Details='SharedMailbox'; Type='UserMailbox' } }
	$log = Run-Paste $person 'z@contoso.com' 'add' 'Mailbox' $types
	${function:Get-RecipientTypeName} = $savedTypeName
	Assert ((IdxFirst $log 'threw ') -ge 0) "the run threw"
	Assert (($log.IndexOf('lock') -ge 0) -and ($log.IndexOf('unlock') -ge 0) -and (IdxFirst $log 'close') -lt 0) "throw: locked, unlocked, never closed"

	# ========== (a) 4 people x 22 shared mailboxes: counts + the add clock restarts after the checks ==========
	Write-Host "(a) 4 people x 22 shared mailboxes: 26 lookups, 1 accepted-domain, 88+88 grants, reset after checks+popup"
	$ppl = @('p1@contoso.com','p2@contoso.com','p3@contoso.com','p4@contoso.com')
	$tg = @(1..22 | ForEach-Object { "m$_@contoso.com" })
	$types = @{}
	$types['p1@contoso.com'] = @{ Details='UserMailbox'; Type='UserMailbox' }
	$types['p2@contoso.com'] = @{ Details='UserMailbox'; Type='UserMailbox' }
	# p3 is really a distribution list, so the swap guard ASKS (answered No = continue). This keeps the
	# "reset-after-popup" check non-vacuous while the 88-grant counts still hold (p3 is still added).
	$types['p3@contoso.com'] = @{ Details='MailUniversalDistributionGroup'; Type='MailUniversalDistributionGroup' }
	$types['p4@contoso.com'] = @{ Details='UserMailbox'; Type='UserMailbox' }
	foreach ($t in $tg) { $types[$t] = @{ Details='SharedMailbox'; Type='UserMailbox' } }
	$log = Run-Paste ($ppl -join "`n") ($tg -join "`n") 'add' 'Mailbox' $types $false
	$grec = @($log | Where-Object { $_ -like 'getrecipient *' }).Count
	$gacc = @($log | Where-Object { $_ -eq 'getaccepteddomain' }).Count
	$addMbx = @($log | Where-Object { $_ -like 'start Add-MailboxPermission *' }).Count
	$addSa  = @($log | Where-Object { $_ -like 'start Add-RecipientPermission *' }).Count
	Assert ($grec -eq 26) "(a) Get-Recipient called exactly 26 times (4 people + 22 targets)" "got=$grec"
	Assert ($gacc -eq 1) "(a) Get-AcceptedDomain called exactly once" "got=$gacc"
	Assert ($addMbx -eq 88 -and $addSa -eq 88) "(a) Add-MailboxPermission and Add-RecipientPermission each 88 (one per pair)" "mbx=$addMbx sa=$addSa"
	Assert ((IdxFirst $log 'confirm These look swapped') -ge 0) "(a) the swap confirm fired (p3 is a list)"
	$lastRec = -1; for ($k=0;$k -lt $log.Count;$k++){ if ($log[$k] -like 'getrecipient *'){ $lastRec=$k } }
	$lastConf = -1; for ($k=0;$k -lt $log.Count;$k++){ if ($log[$k] -like 'confirm *'){ $lastConf=$k } }
	$lastReset = -1; for ($k=0;$k -lt $log.Count;$k++){ if ($log[$k] -eq 'reset'){ $lastReset=$k } }
	$firstAdd = IdxFirst $log 'start Add-MailboxPermission '
	Assert ($lastReset -gt $lastRec -and $lastReset -gt $lastConf -and $firstAdd -ge 0 -and $lastReset -lt $firstAdd) "(a) a Reset-Throughput comes after the last lookup + confirm and before the first add" "reset=$lastReset rec=$lastRec conf=$lastConf add=$firstAdd"
	$preAdd = if ($firstAdd -ge 0) { @($log[0..([Math]::Max(0,$firstAdd-1))]) } else { @($log) }
	$badDetail = @($preAdd | Where-Object { $_ -like 'pump *' } | Where-Object { (($_ -split '\|')[1]) -match 'each|left' }).Count
	Assert ($badDetail -eq 0) "(a) no '~each' / '~left' readout appears before the first pair" "bad=$badDetail"

	# ========== (b) Paste remove: Send As removal fails after Full Access removed -> failed, says so ==========
	Write-Host "(b) Paste remove: a real Send As-removal error after Full Access removed => failed (never removed)"
	$types = @{ 'x@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'm@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$script:FailCmd = 'Remove-RecipientPermission'; $script:FailMsg = 'the service is on fire'
	$log = Run-Paste 'x@contoso.com' 'm@contoso.com' 'remove' 'Mailbox' $types
	$script:FailCmd = ''; $script:FailMsg = ''
	Assert ((IdxFirst $log 'start Remove-MailboxPermission m@contoso.com ') -ge 0 -and (IdxFirst $log 'start Remove-RecipientPermission m@contoso.com ') -ge 0) "(b) both remove steps were attempted"
	Assert ((IdxFirst $log 'pump Done: 1 failed|') -ge 0) "(b) the pair is counted failed, never removed"
	Assert ((IdxFirst $log "Failed: *Full Access was removed, but Send As failed.*") -ge 0) "(b) the failed line keeps the step words (Full Access was removed, Send As failed)"
	Assert (($log | Where-Object { $_ -like '*on fire*' }).Count -eq 0 -and ($log | Where-Object { ($_ -like 'timing:*' -or $_ -like 'Failed:*') -and $_ -match '@' }).Count -eq 0) "(b) the exception text and any address stay out of the transcript"

	# ========== (c) Paste add: 'couldn't be found' on Send As is a FAILURE, not 'already there' ==========
	Write-Host "(c) Paste add: Add-RecipientPermission 'couldn't be found' => failed, not noop"
	$types = @{ 'x@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'm@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$script:FailCmd = 'Add-RecipientPermission'; $script:FailMsg = "the recipient couldn't be found"
	$log = Run-Paste 'x@contoso.com' 'm@contoso.com' 'add' 'Mailbox' $types
	$script:FailCmd = ''; $script:FailMsg = ''
	Assert ((IdxFirst $log 'pump Done: 1 failed|') -ge 0) "(c) 'couldn't be found' on an add is a failure (not 'already there')"
	Assert ((IdxFirst $log "Failed: *Full Access was granted, but Send As failed.*") -ge 0 -and ($log | Where-Object { $_ -like "Failed:*" -and $_ -like "*couldn't be found*" }).Count -eq 0) "(c) the failed line keeps the step words but not the exception text"

	# ========== (i) Add All tenant gate: refuse before any lock / lookup / grant ==========
	Write-Host "(i) Add All tenant gate: a tenant switch or signed-out state refuses before anything runs"
	$types = @{ 'x@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'm@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$log = Run-Paste 'x@contoso.com' 'm@contoso.com' 'add' 'Mailbox' $types $false $true $true   # TenantBusy = $true
	Assert ((IdxFirst $log 'getrecipient ') -lt 0) "(i) tenant switching: no lookup ran"
	Assert ((IdxFirst $log 'start ') -lt 0) "(i) tenant switching: no grant cmdlet ran"
	Assert ((IdxFirst $log 'lock') -lt 0) "(i) tenant switching: the window was never locked"
	Assert ((IdxFirst $log 'popup ') -ge 0 -and (IdxFirst $log 'close') -lt 0) "(i) tenant switching: a notice shown, the list unchanged (not closed)"
	$log = Run-Paste 'x@contoso.com' 'm@contoso.com' 'add' 'Mailbox' $types $false $false $false   # signed out, not switching
	Assert ((IdxFirst $log 'getrecipient ') -lt 0 -and (IdxFirst $log 'start ') -lt 0 -and (IdxFirst $log 'lock') -lt 0 -and (IdxFirst $log 'popup ') -ge 0) "(i) signed out: same refusal (no lookup, no grant, no lock, a notice)"

	# ================= B2: per-PERSON progress bar (0..100% per person) + overall done/total =================
	# The second bar now fills per PERSON on the current target (mailbox = 2 steps -> 0,50,100; list/group =
	# 1 step -> 0,100), hitting 100% for each person before the next resets it to 0. The bar legitimately
	# HOLDS at 100 after the last person (last-pair pump + after-loop pump + Complete-Progress pump), so the
	# per-person shape is checked with Collapse (consecutive-duplicate removal); TpAtStarts checks the exact
	# value at every cmdlet start. These sequence asserts fail on c070c2e (which fills the bar per TARGET).
	$p3 = "a@contoso.com`nb@contoso.com`nc@contoso.com"   # 3 people
	$mbx = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'b@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'c@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'shared@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$dl  = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'b@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'c@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	$grp = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'b@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'c@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'grp@contoso.com'=@{Details='GroupMailbox';Type='MailUniversalDistributionGroup'} }
	Write-Host "B2 per person: shared mailbox 3 people add/remove -> 0,50,100 x3"
	foreach ($act in 'add','remove') {
		$log = Run-Paste $p3 'shared@contoso.com' $act 'Mailbox' $mbx
		Assert (SeqEq (Collapse (Tps $log)) @(0,50,100,0,50,100,0,50,100)) "B2 mailbox $act per-person bar = 0,50,100 x3" ("tp=" + ((Tps $log) -join ','))
		Assert (SeqEq (TpAtStarts $log) @(0,50,0,50,0,50)) "B2 mailbox ${act}: bar at each cmdlet start = 0 (Full Access), 50 (Send As)" ("starts=" + ((TpAtStarts $log) -join ','))
		Assert (@(TpLabels $log)[0] -like '*shared@contoso.com*') "B2 mailbox ${act}: the per-person label names the target"
	}
	Write-Host "B2 per person: distribution list + Microsoft 365 group 3 people add/remove -> 0,100 x3"
	foreach ($case in @(@{T='dl@contoso.com';K='DistributionList';Ty=$dl}, @{T='grp@contoso.com';K='UnifiedGroup';Ty=$grp})) {
		foreach ($act in 'add','remove') {
			$log = Run-Paste $p3 $case.T $act $case.K $case.Ty
			Assert (SeqEq (Collapse (Tps $log)) @(0,100,0,100,0,100)) "B2 $($case.K) $act per-person bar = 0,100 x3" ("tp=" + ((Tps $log) -join ','))
			Assert (SeqEq (TpAtStarts $log) @(0,0,0)) "B2 $($case.K) ${act}: bar at each member start = 0" ("starts=" + ((TpAtStarts $log) -join ','))
		}
	}
	# each person ends at 100 before the next starts; the run's last tp is 100 (held to the popup)
	Write-Host "B2 each person ends at 100 before the next starts; run ends at 100"
	$log = Run-Paste $p3 'shared@contoso.com' 'add' 'Mailbox' $mbx
	$tps = Tps $log
	$ends = @(); for ($k=1; $k -lt $tps.Count; $k++) { if ($tps[$k] -eq 0 -and $tps[$k-1] -ne 0) { $ends += $tps[$k-1] } }; $ends += $tps[-1]
	Assert (@($ends | Where-Object { $_ -ne 100 }).Count -eq 0) "B2 every person's last bar value is 100 before the next 0" ("ends=" + ($ends -join ','))
	Assert ($tps[-1] -eq 100) "B2 the run's last second-bar value is 100"
	# exactly one mid (50) pump per shared-mailbox pair (L24: at most one extra pump per mailbox pair)
	Assert (@($tps | Where-Object { $_ -eq 50 }).Count -eq 3) "B2 one mid (50%) pump per mailbox pair, no more" ("fifties=" + (@($tps | Where-Object { $_ -eq 50 }).Count))

	# two mailbox targets: each person is 0,50,100; the bar resets to 0 for every new person (and new target)
	Write-Host "B2 two mailbox targets: 0,50,100 per person across both"
	$types2 = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'b@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'c@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 's1@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'}; 's2@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$log = Run-Paste $p3 "s1@contoso.com`ns2@contoso.com" 'add' 'Mailbox' $types2
	$tps = Tps $log
	Assert (SeqEq (Collapse $tps) @(0,50,100,0,50,100,0,50,100,0,50,100,0,50,100,0,50,100)) "B2 two targets: 0,50,100 per person x6" ("tp=" + ($tps -join ','))
	$lbls = @(TpLabels $log)
	Assert ($lbls[0] -like '*s1@contoso.com*' -and $lbls[-1] -like '*s2@contoso.com*') "B2 each target's label names its own target"
	# within a person the bar never decreases (the only drop is a reset to 0 at the next person/target)
	$downWithin = $false; for ($k=1; $k -lt $tps.Count; $k++) { if ($tps[$k] -lt $tps[$k-1] -and $tps[$k] -ne 0) { $downWithin = $true } }
	Assert (-not $downWithin) "B2 within a person the bar never drops (only a boundary reset to 0)"

	# a mailbox pair whose FIRST step fails: no mid-pair value for that pair; target still ends at 100
	Write-Host "B2 mailbox first-step failure: no mid value, ends 100"
	$typesF = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'shared@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$script:FailCmd = 'Add-MailboxPermission'; $script:FailMsg = 'nope'
	$log = Run-Paste 'a@contoso.com' 'shared@contoso.com' 'add' 'Mailbox' $typesF
	$script:FailCmd = ''; $script:FailMsg = ''
	Assert (SeqEq (Collapse (Tps $log)) @(0,100)) "B2 first-step failure: only 0 then 100 (no 50 mid value)" ("tp=" + ((Tps $log) -join ','))

	# an unknown target shows a 'Skipped' label at a full bar
	Write-Host "B2 unknown target: 'Skipped ...' at 100"
	$typesU = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'nope@contoso.com'='UNKNOWN' }
	$log = Run-Paste 'a@contoso.com' 'nope@contoso.com' 'add' 'Mailbox' $typesU
	Assert (SeqEq (Collapse (Tps $log)) @(100)) "B2 unknown target: the per-person bar is 100 (skipped)" ("tp=" + ((Tps $log) -join ','))
	Assert (@(TpLabels $log)[0] -like 'Skipped nope@contoso.com*') "B2 unknown target: label says 'Skipped <target>'" ("label=" + @(TpLabels $log)[0])

	# ---- overall bar: 12 at the first cmdlet start, 100 after the last pair (before unlock), non-decreasing ----
	Write-Host "B2 overall bar: 12 at first start, 100 before unlock, non-decreasing"
	$log = Run-Paste $p3 'dl@contoso.com' 'add' 'DistributionList' $dl
	Assert ((BarBefore $log 'start ') -eq 12) "B2 overall bar is 12 at the first cmdlet start" ("bar=" + (BarBefore $log 'start '))
	Assert ((BarBefore $log 'unlock') -eq 100) "B2 overall bar is 100 before unlock (end of run)" ("bar=" + (BarBefore $log 'unlock'))
	$obars = Bars $log; $omono = $true; for ($k=1; $k -lt $obars.Count; $k++) { if ($obars[$k] -lt $obars[$k-1]) { $omono = $false } }
	Assert $omono "B2 overall bar never goes backward" ("bars=" + ($obars -join ','))
	Write-Host "B2 overall bar: 1 person x 1 list goes 12 -> 100"
	$dl1 = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste 'a@contoso.com' 'dl@contoso.com' 'add' 'DistributionList' $dl1
	Assert ((BarBefore $log 'start ') -eq 12 -and (BarBefore $log 'unlock') -eq 100) "B2 1x1: overall 12 at the start, 100 at the end"
	Write-Host "B2 overall bar still ends at 100 with a failing member and with an external skip"
	$dlBad = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'bad@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste "a@contoso.com`nbad@contoso.com" 'dl@contoso.com' 'add' 'DistributionList' $dlBad
	Assert ((Collapse (Tps $log))[-1] -eq 100 -and (BarBefore $log 'unlock') -eq 100) "B2 a failing member still ends both bars at 100"
	$extTypes = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'ext@partner.co'=@{Details='UserMailbox';Type='UserMailbox'}; 'shared@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$log = Run-Paste "a@contoso.com`next@partner.co" 'shared@contoso.com' 'add' 'Mailbox' $extTypes $false   # No to bring-in -> external skipped
	Assert ((Collapse (Tps $log))[-1] -eq 100 -and (BarBefore $log 'unlock') -eq 100) "B2 an external skip still ends both bars at 100"
	Write-Host "B2 overall bar: an unknown-type target advances it by its member share"
	$twoT = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'nope@contoso.com'='UNKNOWN'; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste 'a@contoso.com' "nope@contoso.com`ndl@contoso.com" 'add' 'DistributionList' $twoT
	Assert ((BarBefore $log 'start ') -eq 56) "B2 unknown target advances overall by its members (12+88*1/2=56 before the good target's work)" ("bar=" + (BarBefore $log 'start '))
	Assert ((BarBefore $log 'unlock') -eq 100) "B2 after the unknown target the good target still ends overall at 100"

	# ---- early exits: swap "go back" and a throw both idle the strip; a pre-lock return leaves it be ----
	Write-Host "B2 early exit: swap 'go back' -> overall 0, second bar hidden, status 'Ready', no popup"
	$swapTypes = @{ 'listish@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'}; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste 'listish@contoso.com' 'dl@contoso.com' 'add' 'DistributionList' $swapTypes $true   # Confirm=true -> swap go back
	Assert ((IdxFirst $log 'lock') -ge 0 -and (IdxFirst $log 'unlock') -ge 0) "B2 swap go-back: locked then unlocked"
	Assert ([int]$progressBar1.Value -eq 0) "B2 swap go-back: overall bar reset to 0" ("bar=" + [int]$progressBar1.Value)
	Assert ("$($script:UI.TargetPanel.Visibility)" -eq 'Hidden') "B2 swap go-back: second bar hidden"
	Assert ("$($script:UI.StatusText.Text)" -eq 'Ready') "B2 swap go-back: left status is 'Ready'"
	Assert ((IdxFirst $log 'popup ') -lt 0) "B2 swap go-back: no result popup"
	Write-Host "B2 early exit: a throw past the per-pair catch -> same idle state, no popup"
	$thrTypes = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	function Complete-ItemProgress { throw 'boom-escape-pair' }   # pair-end helper, OUTSIDE the per-pair catch
	$log = Run-Paste 'a@contoso.com' 'dl@contoso.com' 'add' 'DistributionList' $thrTypes
	. ([scriptblock]::Create(($mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Complete-ItemProgress' }, $false))[0].Extent.Text))   # restore the real one
	Assert ((IdxFirst $log 'threw ') -ge 0) "B2 throw: the exception propagated out (cleanup still ran)"
	Assert ([int]$progressBar1.Value -eq 0) "B2 throw: overall bar reset to 0"
	Assert ("$($script:UI.TargetPanel.Visibility)" -eq 'Hidden') "B2 throw: second bar hidden"
	Assert ("$($script:UI.StatusText.Text)" -eq 'Ready') "B2 throw: left status is 'Ready'"
	Assert ((IdxFirst $log 'popup ') -lt 0) "B2 throw: no result popup"
	Write-Host "B2 early exit: a pre-lock return (no targets) never locks or resets the strip"
	$log = Run-Paste 'a@contoso.com' '' 'add' 'DistributionList' @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'} }
	Assert ((IdxFirst $log 'lock') -lt 0) "B2 no targets: never locked (returned before the lock)"
	Assert ((Tps $log).Count -eq 0) "B2 no targets: the second bar was never shown"
	Assert ((IdxFirst $log 'popup Nothing to do') -ge 0) "B2 no targets: the 'Nothing to do' notice shows"

	# ---- item-done: exactly one unthrottled Update-UiNow, no sleep/hold, leaves the bar at 100 ----
	Write-Host "B2 item-done: one pump to 100, no sleep, no hold variables"
	$cipText = ($mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Complete-ItemProgress' }, $false))[0].Extent.Text
	Assert ((([regex]::Matches($cipText, 'Update-UiNow')).Count) -eq 1) "B2 Complete-ItemProgress calls Update-UiNow exactly once"
	Assert ($cipText -notmatch 'Start-Sleep' -and $cipText -notmatch 'PushFrame' -and $cipText -notmatch 'DispatcherTimer' -and $cipText -notmatch 'while' -and $cipText -notmatch '\bfor\b') "B2 Complete-ItemProgress has no sleep/wait/loop"
	$script:sleepCalled = $false
	$script:Log = [System.Collections.Generic.List[string]]::new()   # isolate this direct unit call
	$script:UI.TargetProgress.Value = 0; $script:UI.TargetPanel.Visibility = 'Hidden'
	function Start-Sleep { param($Milliseconds, $Seconds) $script:sleepCalled = $true }
	Complete-ItemProgress 'x@contoso.com' 'distribution list' 1
	Remove-Item function:Start-Sleep -ErrorAction SilentlyContinue
	Assert (-not $script:sleepCalled) "B2 Complete-ItemProgress never calls Start-Sleep"
	Assert ([int]$script:UI.TargetProgress.Value -eq 100) "B2 Complete-ItemProgress leaves the second bar at 100"
	$allSrc = (Get-Content $mg -Raw) + (@(Get-ChildItem (Join-Path $repo 'src') -Filter *.ps1 | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n")
	Assert ($allSrc -notmatch 'ItemDoneHoldMs' -and $allSrc -notmatch 'ItemDoneHoldBudgetMs' -and $allSrc -notmatch 'HoldBudget') "B2 no item-done hold/budget variables exist anywhere"

	# Get-TargetProgress is pure: 4 people x 1 step -> 0,25,50,75,100 and the Floor rule (2 of 3 = 66)
	Write-Host "B2 Get-TargetProgress units"
	$seq = @(0,1,2,3,4 | ForEach-Object { (Get-TargetProgress 4 1 $_ 0).Percent })
	Assert (SeqEq $seq @(0,25,50,75,100)) "B2 Get-TargetProgress 4x1 = 0,25,50,75,100" ("got=" + ($seq -join ','))
	Assert ((Get-TargetProgress 3 1 2 0).Percent -eq 66) "B2 Get-TargetProgress floors (2 of 3 = 66, not 67)"
	Assert ((Get-StepsPerPerson 'Mailbox') -eq 2 -and (Get-StepsPerPerson 'DistributionList') -eq 1 -and (Get-StepsPerPerson 'UnifiedGroup') -eq 1) "B2 Get-StepsPerPerson: mailbox 2, else 1"
	Assert ((Get-TargetProgress 3 2 9 9).Percent -eq 100) "B2 Get-TargetProgress caps at 100 when over-counted"

	# the NEW progress helpers never log a name, sleep, use a timer, or set an indeterminate bar
	Write-Host "B2 the new progress helpers stay silent + synchronous"
	$progTexts = ''
	foreach ($fn in $mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ('Get-TargetProgress','Set-ItemProgress','Complete-ItemProgress','Set-ItemSkipped','Reset-RunProgress','Clear-TargetProgress','Get-StepsPerPerson' -contains $fn.Name) { $progTexts += "`n" + $fn.Extent.Text } }
	Assert ($progTexts -notmatch 'Write-Host' -and $progTexts -notmatch 'Write-Output' -and $progTexts -notmatch 'Write-Warning' -and $progTexts -notmatch 'Write-Verbose' -and $progTexts -notmatch 'Write-Information' -and $progTexts -notmatch 'Start-Sleep') "B2 progress helpers: no Write-*/Start-Sleep"
	Assert ($progTexts -notmatch 'DispatcherTimer' -and $progTexts -notmatch 'IsIndeterminate') "B2 progress helpers: no timer, no indeterminate bar"
	# each new helper's catch blocks print nothing (AST: no Write-* inside any catch clause)
	$catchClean = $true
	foreach ($fn in $mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
		if ('Set-ItemProgress','Complete-ItemProgress','Set-ItemSkipped','Reset-RunProgress' -notcontains $fn.Name) { continue }
		foreach ($cc in $fn.FindAll({ param($a) $a -is [System.Management.Automation.Language.CatchClauseAst] }, $true)) {
			foreach ($cmd in $cc.FindAll({ param($a) $a -is [System.Management.Automation.Language.CommandAst] }, $true)) {
				if ($cmd.GetCommandName() -like 'Write-*') { $catchClean = $false }
			}
		}
	}
	Assert $catchClean "B2 the new helpers' catch blocks contain no Write-* calls"
	# Set-TargetProgress is gone (per-person replaced per-target): no definition, no caller anywhere
	$srcAll = (Get-Content $mg -Raw) + (@(Get-ChildItem (Join-Path $repo 'src') -Filter *.ps1 | ForEach-Object { Get-Content $_.FullName -Raw }) -join "`n")
	Assert ($srcAll -notmatch 'Set-TargetProgress') "B2 Set-TargetProgress removed from MainGUI + src (no definition, no caller)"

	# the new setters swallow a throwing control: they never throw out of a run
	Write-Host "B2 a throwing target control doesn't escape the new setters"
	$savedLabel = $script:UI.TargetLabel
	$throwLabel = [pscustomobject]@{}; $throwLabel | Add-Member -MemberType ScriptProperty -Name Text -Value { 'x' } -SecondValue { throw 'boom setting label' }
	$script:UI.TargetLabel = $throwLabel
	$threw = $false
	try { Set-ItemProgress 'x@contoso.com' 'shared mailbox' 2 1; Complete-ItemProgress 'x@contoso.com' 'shared mailbox' 2; Set-ItemSkipped 'x@contoso.com'; Reset-RunProgress } catch { $threw = $true }
	$script:UI.TargetLabel = $savedLabel
	Assert (-not $threw) "B2 a throwing TargetLabel setter is swallowed inside the new helpers"
	# and a full run with a throwing control still completes the grants (setters never break the loop)
	$throwLabel2 = [pscustomobject]@{}; $throwLabel2 | Add-Member -MemberType ScriptProperty -Name Text -Value { 'x' } -SecondValue { throw 'boom' }
	$typesT = @{ 'a@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'shared@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$script:people = 'a@contoso.com'; $script:targets = 'shared@contoso.com'; $script:isRemove = $false; $script:kind = 'Mailbox'
	$script:MockTypes = $typesT; $script:ConfirmAnswer = $false; $script:SignedIn = $true; $script:TenantBusy = $false
	$script:Log = [System.Collections.Generic.List[string]]::new(); $progressBar1.Value = 0
	$script:UI.StatusText.Text = ''; $script:UI.StatusDetail.Text = ''; $script:UI.TargetPanel.Visibility = 'Hidden'; $script:UI.TargetProgress.Value = 0; $script:UI.TargetDetail.Text = ''
	$script:UI.TargetLabel = $throwLabel2   # swap AFTER the reset so the reset doesn't hit the throwing setter
	Reset-Throughput; $script:LockDepth = 0; $script:NestedLock = $false
	function Write-Host { param([Parameter(ValueFromRemainingArguments = $true)]$a) $line = ($a -join ' '); if ($line -like 'timing:*' -or $line -like 'Failed:*' -or $line -like 'External addresses:*' -or $line -like '*: external,*') { $script:Log.Add($line) } }
	try { Show-PasteMembersDialog -Action 'add' -TargetKind 'Mailbox' } catch { $script:Log.Add("threw $($_.Exception.Message)") }
	Remove-Item function:Write-Host -ErrorAction SilentlyContinue
	$script:UI.TargetLabel = $savedLabel
	Assert ((IdxFirst $script:Log 'threw ') -lt 0 -and (IdxFirst $script:Log 'start Add-MailboxPermission shared@contoso.com ') -ge 0) "B2 a throwing TargetLabel setter is swallowed; the run still grants"

	# ================= B1: pre-fill + dedupe/merge helpers =================
	Write-Host "B1 Get-PeoplePrefill trims + handles null/blank"
	Assert ((Get-PeoplePrefill $null) -eq '') "B1 Get-PeoplePrefill null -> ''"
	Assert ((Get-PeoplePrefill '   ') -eq '') "B1 Get-PeoplePrefill blank -> ''"
	Assert ((Get-PeoplePrefill "  bob@contoso.com `n") -eq 'bob@contoso.com') "B1 Get-PeoplePrefill trims"
	Write-Host "B1 Test-UntouchedPrefill compares trimmed text"
	Assert (Test-UntouchedPrefill "bob@contoso.com" "bob@contoso.com") "B1 untouched: equal"
	Assert (Test-UntouchedPrefill " bob@contoso.com " "bob@contoso.com") "B1 untouched: ignores surrounding whitespace"
	Assert (-not (Test-UntouchedPrefill "bob@contoso.com`nnew@contoso.com" "bob@contoso.com")) "B1 edited (added a line) -> not untouched"
	Assert (-not (Test-UntouchedPrefill "bob@contoso.com" "")) "B1 no prefill -> never 'untouched'"

	# static: all six Paste List callers pass -PeoplePrefill from the member box
	Write-Host "B1 all six callers pass -PeoplePrefill from the member box"
	$s3 = Join-Path $repo 'src\scripts3.ps1'
	$s1txt = Get-Content $s1 -Raw; $s3txt = Get-Content $s3 -Raw
	$callCount = ([regex]::Matches($s1txt, 'Show-PasteMembersDialog[^\r\n]*-PeoplePrefill')).Count + ([regex]::Matches($s3txt, 'Show-PasteMembersDialog[^\r\n]*-PeoplePrefill')).Count
	Assert ($callCount -ge 5) "B1 at least five Show-PasteMembersDialog callers pass -PeoplePrefill" "got=$callCount"
	$callTotal = ([regex]::Matches($s1txt, 'Show-PasteMembersDialog\b')).Count + ([regex]::Matches($s3txt, 'Show-PasteMembersDialog\b')).Count - 1   # minus the function definition in scripts1
	Assert ($callCount -eq $callTotal) "B1 EVERY Show-PasteMembersDialog call passes -PeoplePrefill" "withPrefill=$callCount calls=$callTotal"

	# the dialog applies the prefill to the paste box AFTER the TextChanged handler is attached (so the
	# preview fills), and the Load-people section exists only in ADD mode. Checked in source (real
	# New-PasteMembersDialog builds live WPF controls that can't run headless).
	$npd = ($s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'New-PasteMembersDialog' }, $false))[0].Extent.Text
	$ixTc = $npd.IndexOf('Add_TextChanged'); $ixPf = $npd.IndexOf('$pasteBox.Text = $pp')
	Assert ($ixTc -ge 0 -and $ixPf -ge 0 -and $ixTc -lt $ixPf) "B1 the dialog applies the prefill after attaching TextChanged"
	Assert ($npd -match '\(-not \$isRemove\) -and \$copyFromBtn') "B1 the Load-people section is add-mode only (guarded by -not isRemove)"

	# ---- B1 merge: drive the REAL CopyFromBtn Add_Click block with fakes ----
	Write-Host "B1 merge: untouched prefill merges loaded people without asking; dupes dropped"
	$copyAst = $s1ast.Find({ param($a) $a -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and $a.Extent.Text -match 'Get-SourceMembers -Source \$source' }, $true)
	if (-not $copyAst) { Write-Host "  FAIL  could not find the CopyFromBtn block" -ForegroundColor Red; exit 1 }
	$script:CopyBlock = $copyAst.ScriptBlock.GetScriptBlock()
	function Get-CopyTenantStamp { return @{ Key = 'tenantA'; Active = $true; Switching = $false } }
	function Run-Copy([string]$BoxText, [string]$Prefill, [string[]]$LoadedEmails, [bool]$Confirm = $false) {
		$script:ConfirmAnswer = $Confirm
		$script:Log = [System.Collections.Generic.List[string]]::new()
		$copyFromInput  = [pscustomobject]@{ Text = 'src@contoso.com' }
		$copyFromNote   = [pscustomobject]@{ Text = ''; Visibility = '' }
		$copyFromWhich  = [pscustomobject]@{ SelectedIndex = 0 }
		$targetsPreview = [pscustomobject]@{ Text = '' }
		$pasteBox       = [pscustomobject]@{ Text = $BoxText }
		$copyState      = [pscustomobject]@{ Stamp = $null }
		$copyNotLoaded  = [pscustomobject]@{ Visibility = ''; Header = '' }
		$copyNotBody    = [pscustomobject]@{ Text = '' }
		$rightsWarning  = $null
		$win            = $null
		$peoplePrefillText = $Prefill
		function Get-SourceMembers { param($Source, $Which, $Skip, $TargetCount)
			@{ Ok = $true; Loaded = @($LoadedEmails | ForEach-Object { @{ Email = $_; Tag = '' } }); N = $LoadedEmails.Count; M = $LoadedEmails.Count;
				SourceType = 'shared mailbox'; SourceName = 'Src'; Excluded = @{}; Orphan = 0; NotCopied = 0; NotChecked = 0; OneRight = 0 }
		}
		. $script:CopyBlock
		return "$($pasteBox.Text)"
	}
	function LinesOf([string]$t) { @($t -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
	function CountAddr([string]$t, [string]$addr) { @(LinesOf $t | Where-Object { $_ -eq $addr }).Count }

	# (a) box = only the pre-filled person; loaded = that same person + two new -> keep once, append new two, no confirm
	$out = Run-Copy 'bob@contoso.com' 'bob@contoso.com' @('bob@contoso.com','jane@contoso.com','joe@contoso.com') $false
	Assert ((CountAddr $out 'bob@contoso.com') -eq 1) "B1(a) the pre-filled person appears once (no duplicate)" "out=$out"
	Assert ((LinesOf $out).Count -eq 3 -and $out -match 'jane@contoso.com' -and $out -match 'joe@contoso.com') "B1(a) the two new people are appended"
	Assert ((IdxFirst $script:Log 'confirm ') -lt 0) "B1(a) no Replace/Add prompt was shown (silent merge)"

	# (b) loaded = ONLY the pre-filled person -> box stays exactly the prefill, nothing appended, no confirm
	$out = Run-Copy 'bob@contoso.com' 'bob@contoso.com' @('bob@contoso.com') $false
	Assert ((LinesOf $out).Count -eq 1 -and (CountAddr $out 'bob@contoso.com') -eq 1) "B1(b) only the pre-filled person -> no change, no duplicate"
	Assert ((IdxFirst $script:Log 'confirm ') -lt 0) "B1(b) no prompt"

	# (c) box was EDITED (no longer the prefill) -> Replace/Add prompt; No (=add) appends
	$out = Run-Copy "bob@contoso.com`r`nedited@contoso.com" 'bob@contoso.com' @('jane@contoso.com') $false
	Assert ((IdxFirst $script:Log 'confirm ') -ge 0) "B1(c) an edited box falls back to the Replace/Add prompt"
	Assert ($out -match 'edited@contoso.com' -and $out -match 'jane@contoso.com') "B1(c) No = add keeps what was typed and appends the loaded"

	# (d) no prefill at all, box typed by hand -> prompt; Yes = replace
	$out = Run-Copy 'typed@contoso.com' '' @('jane@contoso.com') $true
	Assert ((IdxFirst $script:Log 'confirm ') -ge 0 -and (LinesOf $out).Count -eq 1 -and $out -match 'jane@contoso.com') "B1(d) no prefill -> prompt; Yes = replace"

	# ================= F4: de-duplication through the real Add All harness (all 6 variants) =================
	# Three spellings of the same person (mixed case + a "(Full Access + Send As)" tag) must collapse to ONE
	# grant/removal sequence per target: 2 cmdlet calls for a shared mailbox, 1 for a list or group.
	Write-Host "F4 three spellings of one person = one sequence per target"
	$dupPeople = "Jane@Contoso.com`njane@contoso.com`nJANE@contoso.com    (Full Access + Send As)"
	function CountStart($log, [string]$cmd) { @($log | Where-Object { $_ -like "start $cmd *" }).Count }
	# The 3 spellings de-dupe (OrdinalIgnoreCase) to the first-seen 'Jane@Contoso.com'. It runs against the
	# normal mock domain 'contoso.com': the accepted-domain compare is now case-insensitive, so the mixed-case
	# address is internal and ADD no longer trips the "External addresses found" popup (see AcceptedDomain tests).
	# shared mailbox (add + remove) -> 2 steps, each run once
	$tM = @{ 'jane@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'shared@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$log = Run-Paste $dupPeople 'shared@contoso.com' 'add' 'Mailbox' $tM
	Assert ((CountStart $log 'Add-MailboxPermission') -eq 1 -and (CountStart $log 'Add-RecipientPermission') -eq 1) "F4 shared mailbox add: one Full Access + one Send As (deduped)" ("mbx=" + (CountStart $log 'Add-MailboxPermission') + " sa=" + (CountStart $log 'Add-RecipientPermission'))
	$log = Run-Paste $dupPeople 'shared@contoso.com' 'remove' 'Mailbox' $tM
	Assert ((CountStart $log 'Remove-MailboxPermission') -eq 1 -and (CountStart $log 'Remove-RecipientPermission') -eq 1) "F4 shared mailbox remove: one of each (deduped)"
	# distribution list (add + remove) -> 1 step
	$tD = @{ 'jane@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste $dupPeople 'dl@contoso.com' 'add' 'DistributionList' $tD
	Assert ((CountStart $log 'Add-DistributionGroupMember') -eq 1) "F4 distribution list add: one member add (deduped)"
	$log = Run-Paste $dupPeople 'dl@contoso.com' 'remove' 'DistributionList' $tD
	Assert ((CountStart $log 'Remove-DistributionGroupMember') -eq 1) "F4 distribution list remove: one member remove (deduped)"
	# Microsoft 365 group (add + remove) -> 1 step
	$tG = @{ 'jane@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'grp@contoso.com'=@{Details='GroupMailbox';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste $dupPeople 'grp@contoso.com' 'add' 'UnifiedGroup' $tG
	Assert ((CountStart $log 'Add-UnifiedGroupLinks') -eq 1) "F4 Microsoft 365 group add: one member add (deduped)"
	$log = Run-Paste $dupPeople 'grp@contoso.com' 'remove' 'UnifiedGroup' $tG
	Assert ((CountStart $log 'Remove-UnifiedGroupLinks') -eq 1) "F4 Microsoft 365 group remove: one member remove (deduped)"

	# ================= (g) a mixed-case INTERNAL address adds normally, no "External addresses found" popup =======
	Write-Host "(g) mixed-case internal address: no external popup, added"
	$gP = 'Jane@Contoso.com'
	$gTM = @{ 'jane@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'shared@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }
	$log = Run-Paste $gP 'shared@contoso.com' 'add' 'Mailbox' $gTM
	Assert ((IdxFirst $log 'confirm External addresses found') -lt 0) "(g) mailbox: no External-addresses popup for a mixed-case internal address"
	Assert ((CountStart $log 'Add-MailboxPermission') -eq 1 -and (CountStart $log 'Add-RecipientPermission') -eq 1) "(g) mailbox: the internal address is added normally"
	$gTD = @{ 'jane@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'dl@contoso.com'=@{Details='MailUniversalDistributionGroup';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste $gP 'dl@contoso.com' 'add' 'DistributionList' $gTD
	Assert ((IdxFirst $log 'confirm External addresses found') -lt 0 -and (CountStart $log 'Add-DistributionGroupMember') -eq 1) "(g) distribution list: no popup, added normally"
	$gTG = @{ 'jane@contoso.com'=@{Details='UserMailbox';Type='UserMailbox'}; 'grp@contoso.com'=@{Details='GroupMailbox';Type='MailUniversalDistributionGroup'} }
	$log = Run-Paste $gP 'grp@contoso.com' 'add' 'UnifiedGroup' $gTG
	Assert ((IdxFirst $log 'confirm External addresses found') -lt 0 -and (CountStart $log 'Add-UnifiedGroupLinks') -eq 1) "(g) Microsoft 365 group: no popup, added normally"

	# ================= (i) a genuinely external address still pops, No skips it, one counts-only line ===========
	Write-Host "(i) genuinely external address: popup, No skips, counts-only line, skip list still names it"
	$sentinel = 'sentinel9@notatenant.invalid'
	$iTypes = @{ 'shared@contoso.com'=@{Details='SharedMailbox';Type='UserMailbox'} }   # the sentinel person is left unresolved (external)
	$log = Run-Paste $sentinel 'shared@contoso.com' 'add' 'Mailbox' $iTypes $false   # $Confirm=$false => answers No
	Assert ((IdxFirst $log 'confirm External addresses found') -ge 0) "(i) the External-addresses popup still shows for a real external address"
	$extLines = @($log | Where-Object { $_ -like 'External addresses:*' })
	Assert ($extLines.Count -eq 1) "(i) exactly one counts-only line is written" "count=$($extLines.Count)"
	Assert ($extLines[0] -eq 'External addresses: 1 will be skipped (you chose No).') "(i) the counts-only line reads as expected" "line=$($extLines[0])"
	Assert ($extLines[0] -notmatch 'sentinel9' -and $extLines[0] -notmatch 'notatenant') "(i) the counts-only line carries no address"
	Assert ((CountStart $log 'Add-MailboxPermission') -eq 0 -and (CountStart $log 'Add-RecipientPermission') -eq 0) "(i) the external address is NOT granted"
	Assert (@($log | Where-Object { $_ -like "person * external, can't get mailbox access on target *" }).Count -ge 1) "(i) the per-person external mailbox-skip line is present as counts only"
	# Only the handler's own host-stream writes are the transcript (timing / Failed / External / per-person
	# counts lines). The 'pump'/'getrecipient' entries are the on-screen status + lookup mocks, which keep the
	# address on screen by design. None of the transcript lines may name the address.
	$iHost = @($log | Where-Object { $_ -like 'timing:*' -or $_ -like 'Failed:*' -or $_ -like 'External addresses:*' -or $_ -like 'person * external,*' })
	Assert (@($iHost | Where-Object { $_ -like "*$sentinel*" }).Count -eq 0) "(i) no host-stream line names the external address" ("leak=" + ((@($iHost | Where-Object { $_ -like "*$sentinel*" })) -join ' // '))
	Assert ((IdxFirst $log 'popup Add complete') -ge 0) "(i) the Add-complete summary still shows"

	# ================= C2: no address/person/target/exception ever reaches the host stream (transcript) =========
	# Capture EVERY host-stream write (all five Write-* plus *>&1) while the REAL handler runs with sentinel
	# names, across all six variants. The on-screen result popup keeps the addresses; the transcript carries
	# only counts, type words and step names.
	Write-Host "C2 sentinel sweep: counts/labels to the transcript, addresses only on screen"
	$SP = 'zq9.person@contoso.com'          # internal sentinel person (so add/remove actually runs)
	$STt = 'zq9-target@contoso.com'          # sentinel target
	function Run-PasteFull([string]$People, [string]$Targets, [string]$Action, [string]$Kind, [hashtable]$Types, [bool]$Confirm = $false, [string]$FailCmd = '', [string]$FailMsg = '') {
		$script:people = $People; $script:targets = $Targets; $script:isRemove = ($Action -eq 'remove'); $script:kind = $Kind
		$script:MockTypes = $Types; $script:ConfirmAnswer = $Confirm; $script:SignedIn = $true; $script:TenantBusy = $false
		$script:FailCmd = $FailCmd; $script:FailMsg = $FailMsg
		$script:Log = [System.Collections.Generic.List[string]]::new()
		$script:AllHost = [System.Collections.Generic.List[string]]::new()
		$script:LastPopupBody = ''
		$progressBar1.Value = 0; $script:UI.StatusText.Text = ''; $script:UI.StatusDetail.Text = ''
		$script:UI.TargetPanel.Visibility = 'Hidden'; $script:UI.TargetProgress.Value = 0; $script:UI.TargetLabel.Text = ''; $script:UI.TargetDetail.Text = ''
		Reset-Throughput; $script:LockDepth = 0; $script:NestedLock = $false
		function Write-Host { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:AllHost.Add(($a -join ' ')) }
		function Write-Output { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:AllHost.Add(($a -join ' ')) }
		function Write-Warning { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:AllHost.Add(($a -join ' ')) }
		function Write-Verbose { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:AllHost.Add(($a -join ' ')) }
		function Write-Information { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:AllHost.Add(($a -join ' ')) }
		$out = & { Show-PasteMembersDialog -Action $Action -TargetKind $Kind } *>&1
		foreach ($o in @($out)) { $script:AllHost.Add("$o") }
		Remove-Item function:Write-Host, function:Write-Output, function:Write-Warning, function:Write-Verbose, function:Write-Information -ErrorAction SilentlyContinue
		$script:FailCmd = ''; $script:FailMsg = ''
		return $script:AllHost
	}
	function Assert-NoLeak($hostLines, [string]$ctx) {
		$bad = @($hostLines | Where-Object { $_ -match 'zq9' -or $_ -match 'sentinel' -or $_ -match '@' })
		Assert ($bad.Count -eq 0) "C2 ${ctx}: no transcript line carries an address/person/target" ("leak=" + (($bad | Select-Object -First 2) -join ' // '))
	}

	# --- all six variants, plain success: counts + step lines present, nothing identifying ---
	$variantTargets = @{ Mailbox = @{ Kind = 'Mailbox'; TType = @{ Details = 'SharedMailbox'; Type = 'UserMailbox' } }
		DistributionList = @{ Kind = 'DistributionList'; TType = @{ Details = 'MailUniversalDistributionGroup'; Type = 'MailUniversalDistributionGroup' } }
		UnifiedGroup = @{ Kind = 'UnifiedGroup'; TType = @{ Details = 'GroupMailbox'; Type = 'MailUniversalDistributionGroup' } } }
	foreach ($vk in 'Mailbox', 'DistributionList', 'UnifiedGroup') {
		foreach ($act in 'add', 'remove') {
			$v = $variantTargets[$vk]
			$types = @{ "$SP" = @{ Details = 'UserMailbox'; Type = 'UserMailbox' }; "$STt" = $v.TType }
			$h = Run-PasteFull $SP $STt $act $v.Kind $types
			Assert-NoLeak $h "$vk $act"
			Assert (@($h | Where-Object { $_ -like 'person 1 of *' }).Count -ge 1) "C2 $vk ${act}: a 'person 1 of ...' line is present"
			Assert (@($h | Where-Object { $_ -like 'target 1 of *' }).Count -ge 1) "C2 $vk ${act}: a 'target 1 of ...' summary line is present"
			Assert ("$script:LastPopupBody" -like "*$SP*") "C2 $vk ${act}: the on-screen result popup still names the address"
		}
	}

	# --- a real failure whose exception text contains the sentinel address: step words only to the transcript ---
	$types = @{ "$SP" = @{ Details = 'UserMailbox'; Type = 'UserMailbox' }; "$STt" = @{ Details = 'SharedMailbox'; Type = 'UserMailbox' } }
	$h = Run-PasteFull $SP $STt 'add' 'Mailbox' $types $false 'Add-RecipientPermission' "mailbox $SP is on fire"
	Assert-NoLeak $h "failure with a sentinel exception"
	Assert (@($h | Where-Object { $_ -like 'Failed: person 1 of *Full Access was granted, but Send As failed.*' }).Count -ge 1) "C2 failure: the Failed line keeps the step words"
	Assert (@($h | Where-Object { $_ -like '*is on fire*' }).Count -eq 0) "C2 failure: the exception text never reaches the transcript"
	Assert ("$script:LastPopupBody" -like "*$SP*" -and "$script:LastPopupBody" -like '*is on fire*') "C2 failure: the on-screen summary keeps the address and the real reason"

	# --- unknown target (2a) ---
	$types = @{ "$SP" = @{ Details = 'UserMailbox'; Type = 'UserMailbox' } }   # target left unknown
	$h = Run-PasteFull $SP $STt 'add' 'Mailbox' $types
	Assert-NoLeak $h "unknown target"
	Assert (@($h | Where-Object { $_ -like 'Skipping target 1 of 1 *' }).Count -ge 1) "C2 unknown target: a counts-only 'Skipping target' line"

	# --- external No (add only) on a list (SP_SKIP) and a shared mailbox (SP_SKIP_MB) ---
	$ext = 'zq9.ext@sentinel-contoso.test'   # external (not contoso.com)
	$types = @{ "$ext" = @{ Details = 'MailContact'; Type = 'MailContact' }; "$STt" = @{ Details = 'MailUniversalDistributionGroup'; Type = 'MailUniversalDistributionGroup' } }
	$h = Run-PasteFull $ext $STt 'add' 'DistributionList' $types $false   # No to bring-in
	Assert-NoLeak $h "external No on a list"
	Assert (@($h | Where-Object { $_ -like 'External addresses: 1 will be skipped*' }).Count -eq 1) "C2 external No: one counts-only external line"
	Assert (@($h | Where-Object { $_ -like 'person 1 of 1: external, skipped on target 1 of 1 *' }).Count -ge 1) "C2 external No: the per-person skip line is counts only"
	$types = @{ "$ext" = @{ Details = 'MailContact'; Type = 'MailContact' }; "$STt" = @{ Details = 'SharedMailbox'; Type = 'UserMailbox' } }
	$h = Run-PasteFull $ext $STt 'add' 'Mailbox' $types $false
	Assert-NoLeak $h "external shared-mailbox skip"
	Assert (@($h | Where-Object { $_ -like "person 1 of 1: external, can't get mailbox access on target 1 of 1 *" }).Count -ge 1) "C2 external mailbox: the skip line is counts only"

	# --- a harmless 'already there' error -> a counts-only nothing-to-do line, no identifier ---
	$types = @{ "$SP" = @{ Details = 'UserMailbox'; Type = 'UserMailbox' }; "$STt" = @{ Details = 'MailUniversalDistributionGroup'; Type = 'MailUniversalDistributionGroup' } }
	$h = Run-PasteFull $SP $STt 'add' 'DistributionList' $types $false 'Add-DistributionGroupMember' 'The recipient is already a member of the group.'
	Assert-NoLeak $h "harmless already-there"
	Assert (@($h | Where-Object { $_ -like 'person 1 of 1: nothing to do on target 1 of 1 *' }).Count -ge 1) "C2 harmless: a counts-only 'nothing to do' line"

	# ================= C2 static: every Write-* in the handler is counts/labels only (AST) =================
	Write-Host "C2 static: no Write-* in the PasteAddBtn handler carries a person/target/exception variable"
	$blockText = $blockAst.Extent.Text
	$writeCmds = @($blockAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and @('Write-Host', 'Write-Output', 'Write-Warning', 'Write-Verbose', 'Write-Information') -contains "$($n.GetCommandName())" }, $true))
	Assert ($writeCmds.Count -ge 7) "C2 static: found the handler's Write-* calls" "count=$($writeCmds.Count)"
	# forbidden tokens (exact variable refs, plain or ${}-braced): the person/target/line/reason variables
	$forbid = @('m', 'member', 'target', 'lineText', 'msg', 'why', 'failE')
	$badWrites = @()
	foreach ($w in $writeCmds) {
		$txt = $w.Extent.Text
		if ($txt -match 'timing:') { continue }   # the timing lines are exempt (they carry only counts + ms)
		$hit = $false
		foreach ($f in $forbid) {
			if ($txt -match ('\$' + [regex]::Escape($f) + '(?![A-Za-z0-9_])') -or $txt -match ('\$\{' + [regex]::Escape($f) + '\}')) { $hit = $true; break }
		}
		if ($txt -match '\$_(?![A-Za-z0-9_])') { $hit = $true }
		if ($hit) { $badWrites += $txt }
	}
	Assert ($badWrites.Count -eq 0) "C2 static: no non-timing Write-* references a person/target/line/reason variable" ("bad=" + (($badWrites | Select-Object -First 2) -join ' // '))
	# the kept lines still exist
	Assert ($blockText -match 'timing: checking' -and $blockText -match 'timing: pair') "C2 static: the counts-only timing lines are kept"
	Assert ($blockText -match 'External addresses: \{0\} will be skipped') "C2 static: the external counts line is kept"
}
finally {
	Set-Location $start
	Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
if ($script:Fail) { Write-Host "PASTE LIST TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "PASTE LIST TESTS: all passed" -ForegroundColor Green
exit 0
