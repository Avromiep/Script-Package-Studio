# TerminateLookup-Progress.Tests.ps1 - the v3.4.13 "Terminate: confirmed exact AD lookup + honest
# mailbox-member/auto-reply progress" work. Plain PowerShell, no Pester, no install, no tenant, no real AD.
# It AST-loads the REAL lookup (Resolve-AdUserForTerminate, ui.ps1), the REAL Test-HarmlessMemberError
# (scripts1.ps1) and the REAL Terminate handlers (OnBlockButtonClick single, OnDisableBulkButtonClick,
# OnTermAddMemberClick, Invoke-AutoReplyPrompt, Disable-OneAd from scripts2.ps1), and drives them with AD /
# Exchange cmdlets mocked, asserting: the lookup only ever calls Get-ADUser and only with EXACT equals
# filters; strip-vs-address and invalid inputs; the escaped quote; result counts; a same-named different
# person is a Mismatch; an AD error is "couldn't check", never "not found"; the confirm stamp two-click
# gate; the bulk username rules; the tenant gate; honest per-person member results with their own status +
# bar; the add-member lock/restore; the auto-reply status + truthful result; and the fixed one-line log.
# Run:  pwsh -NoProfile -File tests\TerminateLookup-Progress.Tests.ps1
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
function Has($log, [string]$needle) { @($log | Where-Object { $_ -like "*$needle*" }).Count -gt 0 }

$repo = Split-Path $PSScriptRoot -Parent
$ui = Join-Path $repo 'src\ui.ps1'
$s1 = Join-Path $repo 'src\scripts1.ps1'
$s2 = Join-Path $repo 'src\scripts2.ps1'
$uiast = [System.Management.Automation.Language.Parser]::ParseFile($ui, [ref]$null, [ref]$null)
$s1ast = [System.Management.Automation.Language.Parser]::ParseFile($s1, [ref]$null, [ref]$null)
$s2ast = [System.Management.Automation.Language.Parser]::ParseFile($s2, [ref]$null, [ref]$null)

function Fn($ast, [string]$Name) { $ast.Find({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $Name }, $true) }
function HandlerAst($ast, [string]$Name, [string]$Marker) {
	foreach ($fn in $ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $Name }, $true)) {
		if ($fn.Extent.Text -match [regex]::Escape($Marker)) { return $fn }
	}
	return $null
}
$resolveFn = Fn $uiast 'Resolve-AdUserForTerminate'
$harmlessFn = Fn $s1ast 'Test-HarmlessMemberError'
$disableOneAdFn = Fn $s2ast 'Disable-OneAd'
$autoReplyFn = Fn $s2ast 'Invoke-AutoReplyPrompt'
# v3.4.15: the paste-timer Invoke-AdLookup is gone. The AD user box is now a pick-from-list picker, so we
# extract the picker's finder + address helpers (ui.ps1), the real Confirm-YesNo (ui.ps1), and the Terminate
# OnAdUserPicked handler (the ONLY place a confirm stamp is set).
$findFn = Fn $uiast 'Find-AdUsersForTerminatePick'
$toPlainFn = Fn $uiast 'ConvertTo-PlainAddress'
$testPickFn = Fn $uiast 'Test-PickAddress'
$testSamFn = Fn $uiast 'Test-AdSamUsable'
$confirmFn = Fn $uiast 'Confirm-YesNo'
# v3.4.18: the warning is decided at Block time by a pure "does this account carry its OWN different email?" helper
# (no domain logic). The Email box auto-fills the AD user box and invalidates a stale pick (L29).
$termWarnFn = Fn $uiast 'Test-TermEmailWarn'
$onPickedFn = Fn $s2ast 'OnAdUserPicked'
$showPickFn = Fn $s2ast 'Show-AdPickList'
$textChangedFn = Fn $s2ast 'OnAdUserTextChanged'
$cleanEmailFn = Fn $s2ast 'Get-TermCleanEmail'
$compareEmailFn = Fn $s2ast 'Get-TermCompareEmail'
$setFromEmailFn = Fn $s2ast 'Set-TermUserBoxFromEmail'
$emailChangedFn = Fn $s2ast 'OnEmailBoxChanged'
$astSingle = HandlerAst $s2ast 'OnBlockButtonClick' 'Disable-OneEmail $email'
$astBulk = HandlerAst $s2ast 'OnDisableBulkButtonClick' 'Import-Csv $csv'
$astMember = Fn $s2ast 'OnTermAddMemberClick'
foreach ($p in @(@{N='Resolve-AdUserForTerminate';A=$resolveFn},@{N='Test-HarmlessMemberError';A=$harmlessFn},@{N='Disable-OneAd';A=$disableOneAdFn},@{N='Invoke-AutoReplyPrompt';A=$autoReplyFn},@{N='Find-AdUsersForTerminatePick';A=$findFn},@{N='ConvertTo-PlainAddress';A=$toPlainFn},@{N='Test-PickAddress';A=$testPickFn},@{N='Test-AdSamUsable';A=$testSamFn},@{N='Confirm-YesNo';A=$confirmFn},@{N='Test-TermEmailWarn';A=$termWarnFn},@{N='OnAdUserPicked';A=$onPickedFn},@{N='Show-AdPickList';A=$showPickFn},@{N='OnAdUserTextChanged';A=$textChangedFn},@{N='Get-TermCleanEmail';A=$cleanEmailFn},@{N='Get-TermCompareEmail';A=$compareEmailFn},@{N='Set-TermUserBoxFromEmail';A=$setFromEmailFn},@{N='OnEmailBoxChanged';A=$emailChangedFn},@{N='OnBlockButtonClick single';A=$astSingle},@{N='OnDisableBulkButtonClick';A=$astBulk},@{N='OnTermAddMemberClick';A=$astMember})) {
	if (-not $p.A) { Write-Host "  FAIL  could not extract: $($p.N)" -ForegroundColor Red; exit 1 }
}

Import-Module Microsoft.PowerShell.Utility -ErrorAction Stop
Import-Module Microsoft.PowerShell.Management -ErrorAction Stop
$PSModuleAutoLoadingPreference = 'None'

# ---- the real lookup + the real harmless-error helper ----
. ([scriptblock]::Create($resolveFn.Extent.Text))
. ([scriptblock]::Create($harmlessFn.Extent.Text))
$sbSingle = $astSingle.Body.GetScriptBlock()
$sbBulk = $astBulk.Body.GetScriptBlock()
$sbMember = $astMember.Body.GetScriptBlock()

# ===================================================================================================
#  PART A - the read-only exact lookup (tests a, b, c, d, e, f, n)
# ===================================================================================================
$script:ADU = @{}; $script:ADUFilters = $null; $script:ADUCalls = 0; $script:ADUThrow = $false; $script:ADModuleOk = $true
$script:Forbidden = $null; $script:HostLog = $null
function U($sam, $dn, $upn, $mail, $proxies) { [pscustomobject]@{ SamAccountName = $sam; DisplayName = $dn; UserPrincipalName = $upn; mail = $mail; proxyAddresses = $proxies } }
function Test-ADModule { return $script:ADModuleOk }
function Get-ADUser {
	param($Filter, $ResultSetSize, $Properties, $Identity, $ErrorAction)
	$script:ADUCalls++
	$script:ADUFilters.Add("$Filter")
	if ($Identity) { $script:Forbidden.Add('get-aduser-identity') }   # the lookup must NEVER use -Identity
	if ($script:ADUThrow) { throw 'the server is not operational' }
	if ("$Filter" -match "^(\w+)\s+-eq\s+'(.*)'$") {
		$field = $Matches[1].ToLower(); $val = ($Matches[2] -replace "''", "'").ToLower()
		$key = "$field=$val"
		if ($script:ADU.ContainsKey($key)) { return @($script:ADU[$key]) }
	}
	return @()
}
# any other AD write cmdlet is forbidden in the lookup - define them so a stray call is counted, not autoloaded
foreach ($bad in 'Disable-ADAccount', 'Enable-ADAccount', 'Set-ADUser', 'Remove-ADUser', 'New-ADUser', 'Clear-ADAccount', 'Disable-OneAd', 'Disable-OneEmail') {
	Set-Item -Path "function:$bad" -Value ([scriptblock]::Create("param([Parameter(ValueFromRemainingArguments=`$true)]`$a) `$script:Forbidden.Add('$bad')"))
}
function RL { $script:ADU = @{}; $script:ADUFilters = [System.Collections.Generic.List[string]]::new(); $script:ADUCalls = 0; $script:ADUThrow = $false; $script:ADModuleOk = $true; $script:Forbidden = [System.Collections.Generic.List[string]]::new() }
# run the lookup with Write-Host captured locally (so the test's own PASS/FAIL printing is untouched)
function Lookup([string]$text) {
	$script:HostLog = [System.Collections.Generic.List[string]]::new()
	function Write-Host { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:HostLog.Add(($a -join ' ')) }
	return (Resolve-AdUserForTerminate $text)
}

# (a) static: no fuzzy search, no LDAP filter, no wildcard filter
Write-Host "(a) read-only / exact: static check of the lookup source"
$rtext = $resolveFn.Extent.Text
Assert ($rtext -notmatch '(?i)-LDAPFilter') "no -LDAPFilter in the lookup"
Assert ($rtext -notmatch '(?i)anr') "no ANR search in the lookup"
Assert ($rtext -notmatch '(?i)-like') "no -like in the lookup"
Assert ($rtext -notmatch '\-Filter\s+\*') "no '-Filter *' catch-all in the lookup"

# (b) strip vs non-email + invalid-with-no-query
Write-Host "(b) strip the address, reject non-usernames with 0 Get-ADUser calls"
RL; $script:ADU['samaccountname=jsmith'] = @(U 'jsmith' 'J Smith' 'jsmith@contoso.com' 'jsmith@contoso.com' @())
$null = Lookup 'jsmith@contoso.com'
Assert (@($script:ADUFilters | Where-Object { $_ -eq "SamAccountName -eq 'jsmith'" }).Count -eq 1) "'jsmith@contoso.com' queries SamAccountName 'jsmith'" "filters=$($script:ADUFilters -join '|')"
foreach ($bad in 'a@b@c', '@contoso.com', 'jsmith@', 'CN=Jane,OU=x', 'a b@x.com', 'js*@x.com', 'S-1-5-21-1', '{0d8f5a1b-1c2d-3e4f-5a6b-7c8d9e0f1a2b}', 'aaaaaaaaaaaaaaaaaaaaa') {
	RL; $r = Lookup $bad
	Assert ("$($r.State)" -eq 'Invalid' -and $script:ADUCalls -eq 0) "'$bad' is Invalid with 0 Get-ADUser calls" "state=$($r.State) calls=$($script:ADUCalls)"
}
RL; $r = Lookup ('a' * 30 + '@x.com')   # a 30-char local part: not cut to 20, goes to the address lookup only
Assert (@($script:ADUFilters | Where-Object { $_ -like "SamAccountName*" }).Count -eq 0) "a 30-char local part is never queried as a username" "filters=$($script:ADUFilters -join '|')"
Assert (@($script:ADUFilters | Where-Object { $_ -like "UserPrincipalName*" }).Count -ge 1) "a 30-char local part goes to the address lookup"

# (c) escaped exact filter
Write-Host "(c) the single quote is doubled, the filter never has an unescaped quote"
RL; $null = Lookup "o'brien@x.com"
RL; $null = Lookup "o'brien"
# collect the filters from BOTH calls (RL reset between; re-run and gather)
RL; $null = Lookup "o'brien"; $f1 = @($script:ADUFilters)
RL; $null = Lookup "o'brien@x.com"; $f2 = @($script:ADUFilters)
$allF = @($f1 + $f2)
Assert (@($allF | Where-Object { $_ -eq "SamAccountName -eq 'o''brien'" }).Count -ge 1) "the filter text is SamAccountName -eq 'o''brien'" "filters=$($allF -join '|')"
Assert (@($allF | Where-Object { $_ -match "(?<!')'(?!')" -and $_ -notmatch "''" }).Count -eq 0) "no filter carries a lone unescaped quote"

# (d) result counts
Write-Host "(d) 0 -> NotFound, 1 -> Found, 2 -> Ambiguous"
RL; $r = Lookup 'nobody'
Assert ("$($r.State)" -eq 'NotFound' -and $r.Message -eq 'No AD user with username nobody') "0 rows -> NotFound with the username message" "msg=$($r.Message)"
RL; $script:ADU['samaccountname=jsmith'] = @(U 'jsmith' 'J Smith' 'jsmith@x.com' 'jsmith@x.com' @()); $r = Lookup 'jsmith'
Assert ("$($r.State)" -eq 'Found' -and $r.Sam -eq 'jsmith') "1 row -> Found"
RL; $script:ADU['samaccountname=dup'] = @((U 'dup' 'A' 'a@x.com' 'a@x.com' @()), (U 'dup' 'B' 'b@x.com' 'b@x.com' @())); $r = Lookup 'dup'
Assert ("$($r.State)" -eq 'Ambiguous' -and -not $r.Sam) "2 rows -> Ambiguous, no sam"

# (e) email vs a different person / proxy / UPN / ambiguous
Write-Host "(e) a same-named different account is a Mismatch; a real address match is Found"
RL; $script:ADU['samaccountname=jsmith'] = @(U 'jsmith' 'Jane Other' 'jsmith@other.com' 'jane@other.com' @('SMTP:jsmith@other.com'))
$r = Lookup 'jsmith@contoso.com'
Assert ("$($r.State)" -eq 'Mismatch' -and -not $r.Sam) "a username that belongs to a different account is a Mismatch"
Assert (@($script:ADUFilters | Where-Object { $_ -like 'UserPrincipalName*' -or $_ -like 'mail*' }).Count -eq 0) "no UPN/mail filter runs after a Mismatch" "filters=$($script:ADUFilters -join '|')"
RL; $script:ADU['samaccountname=jsmith'] = @(U 'jsmith' 'J Smith' 'jsmith@other.com' 'jsmith@contoso.com' @())   # mail = pasted
$r = Lookup 'jsmith@contoso.com'
Assert ("$($r.State)" -eq 'Found') "mail = the pasted address -> Found"
RL; $script:ADU['samaccountname=jsmith'] = @(U 'jsmith' 'J Smith' 'jsmith@other.com' 'jsmith@other.com' @('SMTP:jsmith@contoso.com', 'smtp:alias@x.com'))
$r = Lookup 'jsmith@contoso.com'
Assert ("$($r.State)" -eq 'Found') "a proxyAddresses SMTP entry (raw string not compared) -> Found"
RL; $script:ADU['samaccountname=jsmith'] = @(U 'jsmith' 'J Smith' 'jsmith@other.com' 'jsmith@other.com' @('SMTP:JSMITH@CONTOSO.COM'))
$r = Lookup 'jsmith@contoso.com'
Assert ("$($r.State)" -eq 'Found') "the address compare ignores case"
RL; $script:ADU['userprincipalname=newhire@contoso.com'] = @(U 'nh001' 'New Hire' 'newhire@contoso.com' '' @())   # sam missing, UPN matches
$r = Lookup 'newhire@contoso.com'
Assert ("$($r.State)" -eq 'Found' -and $r.ViaAddress -and $r.Sam -eq 'nh001') "sam not found but exact UPN matches -> Found via address, sam returned" "state=$($r.State) sam=$($r.Sam)"
RL; $script:ADU['samaccountname=dup'] = @((U 'dup' 'A' 'a@x.com' 'a@x.com' @()), (U 'dup' 'B' 'b@x.com' 'b@x.com' @()))
$r = Lookup 'dup@contoso.com'
Assert ("$($r.State)" -eq 'Ambiguous') "two sam matches on the name part -> Ambiguous"
Assert (@($script:ADUFilters | Where-Object { $_ -like 'UserPrincipalName*' -or $_ -like 'mail*' }).Count -eq 0) "no UPN/mail filter after an ambiguous name"

# (f) errors + unavailable (never NotFound)
Write-Host "(f) an AD error is 'couldn't check', a missing module is Unavailable"
RL; $script:ADUThrow = $true; $r = Lookup 'jsmith'
Assert ("$($r.State)" -eq 'Error' -and $r.Message -like "Couldn't check AD*") "a Get-ADUser throw is Error, worded 'couldn't check'" "state=$($r.State) msg=$($r.Message)"
Assert ($r.Message -notlike '*No AD user*') "an error is never worded 'No AD user'"
RL; $script:ADModuleOk = $false; $r = Lookup 'jsmith'
Assert ("$($r.State)" -eq 'Unavailable' -and $script:ADUCalls -eq 0) "no AD module -> Unavailable, 0 Get-ADUser calls" "state=$($r.State) calls=$($script:ADUCalls)"

# (a) cont'd + (n) logging: across every case above, only Get-ADUser among AD cmdlets, and the only lookup
# log lines match the fixed pattern.
Write-Host "(a)/(n) only Get-ADUser is ever called, and every log line is the fixed one-liner"
$script:Forbidden = [System.Collections.Generic.List[string]]::new()
$logRx = '^AD lookup: (found|not found|couldn''t check)$'
$allLogsOk = $true
foreach ($case in @(
		@{ T = 'jsmith'; Setup = { $script:ADU['samaccountname=jsmith'] = @(U 'jsmith' 'J' 'j@x.com' 'j@x.com' @()) } },
		@{ T = 'nobody'; Setup = {} },
		@{ T = 'o''brien@x.com'; Setup = {} },
		@{ T = 'S-1-5-21-1'; Setup = {} })) {
	RL; & $case.Setup
	$null = Lookup $case.T
	foreach ($ln in $script:HostLog) { if ($ln -notmatch $logRx) { $allLogsOk = $false; Write-Host "    bad log line: [$ln]" -ForegroundColor Yellow } }
	Assert ($script:HostLog.Count -eq 1) "'$($case.T)': exactly one log line" "count=$($script:HostLog.Count)"
}
RL; $script:ADUThrow = $true; $null = Lookup 'jsmith'
Assert ($script:HostLog.Count -eq 1 -and $script:HostLog[0] -eq "AD lookup: couldn't check") "an error logs 'couldn't check'" "log=$($script:HostLog -join '|')"
Assert $allLogsOk "every lookup log line matches ^AD lookup: (found|not found|couldn't check)$"
Assert ($script:Forbidden.Count -eq 0) "no non-Get-ADUser AD cmdlet, and no -Identity, in any lookup" "forbidden=$($script:Forbidden -join ',')"

# clean up the lookup mocks before loading the handlers (they bring their own)
foreach ($n in 'Get-ADUser', 'Test-ADModule', 'Disable-ADAccount', 'Enable-ADAccount', 'Set-ADUser', 'Remove-ADUser', 'New-ADUser', 'Clear-ADAccount', 'Disable-OneAd', 'Disable-OneEmail') { Remove-Item "function:$n" -ErrorAction SilentlyContinue }

# ===================================================================================================
#  PART B - the handlers (tests g, i, j, k, l, m)
# ===================================================================================================
$script:Order = [System.Collections.Generic.List[string]]::new()
$script:HostLog = [System.Collections.Generic.List[string]]::new()
$script:Threw = $false
$script:Bar = [System.Collections.Generic.List[int]]::new()
$progressBar1 = [pscustomobject]@{ Value = 0 }
$script:ResolveMap = @{}
$script:TenantNow = @{ Key = 'T'; Active = 'A'; Switching = $false }

function Confirm-ADAvailable { return $true }
function Test-SignedIn { return $true }
function Get-TermTenantStamp { return $script:TenantNow }
# v3.4.15: Show-LookupLabel now takes a {State;Message} hashtable (hint vs problem). Log both so the inline
# text is assertable. (Legacy callers passed a resolve result, which also has .State/.Message - still fine.)
function Show-LookupLabel($r) { $script:Order.Add("label $($r.State)"); $script:Order.Add("labeltext $($r.Message)") }
function Reset-LookupStamp { if ($script:adCtx) { $script:adCtx.Stamp = $null }; if ($script:adUserStatus) { $script:adUserStatus.Text = ''; $script:adUserStatus.Visibility = 'Collapsed' } }
function Test-ScriptRunBusy { param($ctl) return [bool]$script:Busy }
$script:Busy = $false
# the picker finder mock: returns $script:FindRows (default empty) and counts calls
$script:FindRows = @(); $script:FindCalls = 0
function Find-AdUsersForTerminatePick([string]$Text) { $script:FindCalls++; $script:Order.Add("find $("$Text".Trim())"); return @($script:FindRows) }
# the picker-handle mock: counts Open calls and records the rows it was handed
$script:OpenCalls = 0; $script:OpenRows = $null
function New-PickerMock { $h = [pscustomobject]@{}; $h | Add-Member ScriptMethod Open { param($rows, $hint) $script:OpenCalls++; $script:OpenRows = @($rows); $script:Order.Add("open n=$(@($rows).Count)") } -Force; $h | Add-Member ScriptMethod Close { } -Force; return $h }
# the Confirm-YesNo mock: returns $script:ConfirmAnswer and records title / -DefaultNo / message
$script:ConfirmAnswer = $false; $script:ConfirmCalls = 0; $script:ConfirmSeen = $null
function Confirm-YesNo([string]$Title, [string]$Message, [string]$Icon = '', [switch]$DefaultNo) { $script:ConfirmCalls++; $script:ConfirmSeen = @{ Title = $Title; Message = $Message; DefaultNo = [bool]$DefaultNo }; $script:Order.Add("confirm $Title"); return $script:ConfirmAnswer }
function Resolve-AdUserForTerminate([string]$Text) { $t = "$Text".Trim(); $script:Order.Add("resolve $t"); if ($script:ResolveMap.ContainsKey($t)) { return $script:ResolveMap[$t] }; return @{ State = 'NotFound'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "No AD user with username $t" } }
function Disable-OneAd { param($username) $script:Order.Add("disable-onead $username") }
function Disable-OneEmail { param($email, $SubBase = -1, $SubTotal = 0) $script:Order.Add("disable-oneemail $email"); Set-ItemStatus "${email}: removing MFA methods" }
function Set-ItemStatus { param($Text) $script:Order.Add("status: $Text") }
function Set-LoopProgress { param($Done, $Total, $Lo, $Hi) $v = $Lo + [int](($Hi - $Lo) * $Done / $Total); $script:Bar.Add([int]$v) }
function Step-Progress { param($Item, $Index, $Total) }
function Step-SubProgress { param($Units, $UnitsTotal) if ($null -ne $script:Sub) { $script:Sub.Add([pscustomobject]@{ U = [double]$Units; T = [double]$UnitsTotal }) } }
function Reset-Throughput {}
function Complete-Progress { param($Text) $script:Order.Add("complete $Text") }
function Show-Notice([string]$Title, [string]$Message, [string]$Kind = 'Info') { $script:Order.Add("popup $Title") }
function Show-AccountResults { param($What, $Created, $Failed, [switch]$Preview, $DoneWord, $FailWord) $script:Order.Add("summary done=$(@($Created).Count) failed=$(@($Failed).Count)") }
$script:LockLog = [System.Collections.Generic.List[string]]::new(); $script:LockThrow = $false
$script:TermWin = [pscustomobject]@{ Name = 'term'; Enabled = $false }
$script:AddWin = [pscustomobject]@{ Name = 'add'; Enabled = $true }
function Lock-ScriptWindow($Window) { $script:LockLog.Add("lock $($Window.Name)"); if ($script:LockThrow) { throw 'lock boom' }; $script:LockedWindow = $Window; if ($Window) { $Window.Enabled = $false } }
function Unlock-ScriptWindow { $w = $script:LockedWindow; $script:LockedWindow = $null; if ($w) { $w.Enabled = $true }; $script:LockLog.Add('unlock') }
$script:AddResult = @{ Added = @(); Failed = @() }
function Invoke-AddMemberPrompt { param($email, $BarFrom = -1, $BarTo = -1) $script:Order.Add("addmember-open bf=$BarFrom bt=$BarTo"); return $script:AddResult }
$script:AutoResult = @{ State = 'Skipped'; Reason = '' }
function Invoke-AutoReplyPrompt { param($email) $script:Order.Add('autoreply-open'); return $script:AutoResult }
# the REAL Terminate picker handlers (the only non-null stamp writer + the Block "no pick" list opener), plus the
# REAL email helpers they call (Get-TermCleanEmail/Get-TermCompareEmail/Set-TermUserBoxFromEmail/OnEmailBoxChanged) and
# the pure warn helper + its address cleaners (ConvertTo-PlainAddress / Test-PickAddress).
. ([scriptblock]::Create($toPlainFn.Extent.Text))
. ([scriptblock]::Create($testPickFn.Extent.Text))
. ([scriptblock]::Create($termWarnFn.Extent.Text))
. ([scriptblock]::Create($cleanEmailFn.Extent.Text))
. ([scriptblock]::Create($compareEmailFn.Extent.Text))
. ([scriptblock]::Create($setFromEmailFn.Extent.Text))
. ([scriptblock]::Create($onPickedFn.Extent.Text))
. ([scriptblock]::Create($showPickFn.Extent.Text))
. ([scriptblock]::Create($textChangedFn.Extent.Text))
. ([scriptblock]::Create($emailChangedFn.Extent.Text))

function Fire($sb) {
	$ErrorActionPreference = 'Continue'
	function Write-Host { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:HostLog.Add(($a -join ' ')) }
	try { . $sb } catch { $script:Threw = $true }
}
function ResetH {
	$script:Order = [System.Collections.Generic.List[string]]::new()
	$script:HostLog = [System.Collections.Generic.List[string]]::new()
	$script:Bar = [System.Collections.Generic.List[int]]::new()
	$script:LockLog = [System.Collections.Generic.List[string]]::new()
	$script:Threw = $false; $script:LockThrow = $false
	$script:ResolveMap = @{}; $script:AddResult = @{ Added = @(); Failed = @() }; $script:AutoResult = @{ State = 'Skipped'; Reason = '' }
	$script:TenantNow = @{ Key = 'T'; Active = 'A'; Switching = $false }
	$script:FindRows = @(); $script:FindCalls = 0; $script:OpenCalls = 0; $script:OpenRows = $null
	$script:ConfirmAnswer = $false; $script:ConfirmCalls = 0; $script:ConfirmSeen = $null; $script:Busy = $false
	$script:Sub = [System.Collections.Generic.List[object]]::new()   # v3.4.18: records Step-SubProgress calls
	$progressBar1.Value = 0
}
function Set-SingleControls([bool]$ad, [bool]$email, [string]$adText = 'bob', $stamp = $null, $openTenant = $null, [bool]$members = $false, [bool]$auto = $false, [string]$emailText = 'bob@contoso.com') {
	$script:emailInput = [pscustomobject]@{ Text = $emailText }
	$script:adUserInput = [pscustomobject]@{ Text = $adText; IsEnabled = $true }
	$script:blockEmailCheck = [pscustomobject]@{ IsChecked = $email }
	$script:blockAdCheck = [pscustomobject]@{ IsChecked = $ad }
	$script:addMembersCheck = [pscustomobject]@{ IsChecked = $members }
	$script:addAutoReplyCheck = [pscustomobject]@{ IsChecked = $auto }
	$script:form = $script:TermWin
	$script:adUserStatus = $null
	$script:adPicker = New-PickerMock
	# v3.4.18: a pick is valid only for the email it was picked under. A passed-in stamp that doesn't say which email
	# it was picked for is treated as "picked for whatever is in the Email box now", so a plain current-pick test still
	# passes Block's L29 belt-and-braces. Tests that exercise an email change set PickedForEmail (or emailText) on purpose.
	if ($stamp -is [hashtable] -and -not $stamp.ContainsKey('PickedForEmail')) { $stamp = @{} + $stamp; $stamp['PickedForEmail'] = (Get-TermCleanEmail $emailText) }
	$script:adCtx = [pscustomobject]@{ Stamp = $stamp; Suppress = $false; OpenTenant = $openTenant; AutoFilled = ''; PastedEmail = '' }
}

# ---- (g) the pick-to-confirm gate (v3.4.15: picking IS the confirmation; Block w/o a pick opens the list) ----
Write-Host "(g) pick gate: no pick -> open the list + hint + stop (no disable, no popup); a current pick -> disable the sam"
ResetH
Set-SingleControls -ad $true -email $false -adText 'bob'    # no stamp (no pick yet)
$script:FindRows = @(@{ Name = 'Bob'; Sam = 'bob'; Upn = 'bob@x'; Enabled = $true; How = 'username'; QueryText = 'bob'; QueryAddress = ''; IsInfo = $false; Pickable = $true; Reason = ''; Tag = '' })
Fire $sbSingle
Assert ($script:FindCalls -eq 1) "(B/g) a Block with no pick runs the finder once"
Assert ($script:OpenCalls -eq 1) "(B/g) ...and opens the list once"
Assert (Has $script:Order 'labeltext Pick the person from the list, then click Block.') "(B/g) the inline hint is set"
Assert (-not (Has $script:Order 'popup')) "(B/g) no modal 'Check the name' popup"
Assert (-not (Has $script:Order 'disable-onead')) "(B/g) a first click (no pick) disables NOTHING"
Assert ($null -eq $script:adCtx.Stamp) "(B/g) a first click sets NO stamp (only a pick does)"

ResetH; $script:ResolveMap['bob'] = @{ State = 'Found'; Sam = 'bob'; DisplayName = 'Bob'; ViaAddress = $false; Message = 'Found: Bob (bob)' }
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob'; Name = 'Bob'; EmailMismatch = $false; EnteredEmail = '' }   # a current pick
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead bob' }).Count -eq 1) "(B/g) a current, re-verified pick disables the sam exactly once"
Assert ($script:OpenCalls -eq 0) "(B/g) a current pick never opens the list"

ResetH; $script:ResolveMap['bob'] = @{ State = 'Found'; Sam = 'OTHER'; DisplayName = 'X'; ViaAddress = $false; Message = 'Found: X (OTHER)' }
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob'; Name = 'Bob'; EmailMismatch = $false; EnteredEmail = '' }   # re-verify returns a different sam
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "(B/g) a re-verify that returns a different sam disables nothing"
Assert ($null -eq $script:adCtx.Stamp) "(B/g) the stale pick is cleared"
Assert (Has $script:Order 'labeltext Couldn''t confirm bob in AD - pick the person again.') "(B/g) an inline 'pick again' label is shown"

ResetH   # email only, no pick needed
Set-SingleControls -ad $false -email $true
Fire $sbSingle
Assert (-not (Has $script:Order 'resolve')) "Block email only never re-verifies an AD user"
Assert ($script:FindCalls -eq 0 -and $script:OpenCalls -eq 0) "Block email only never opens the AD list"
Assert (Has $script:Order 'disable-oneemail bob@contoso.com') "Block email only disables the mailbox with no pick"

ResetH
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'STALE'; Sam = 'old'; Name = 'Old'; EmailMismatch = $false; EnteredEmail = '' }   # pick text != box
$script:FindRows = @(@{ Name = 'Bob'; Sam = 'bob'; Upn = 'bob@x'; Enabled = $true; How = 'username'; QueryText = 'bob'; QueryAddress = ''; IsInfo = $false; Pickable = $true; Reason = ''; Tag = '' })
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "a pick whose text != the box reopens the list and stops"
Assert ($script:OpenCalls -eq 1) "...the list was reopened"

# ---- (i) tenant gate ----
Write-Host "(i) tenant gate: a switch / changed tenant stops email work before any change"
ResetH; Set-SingleControls -ad $false -email $true -openTenant @{ Key = 'T'; Active = 'A' }
$script:TenantNow = @{ Key = 'T'; Active = 'A'; Switching = $true }
Fire $sbSingle
Assert (Has $script:Order 'popup') "single: a tenant switch mid-flight stops with a notice"
Assert (-not (Has $script:Order 'disable-oneemail')) "single: nothing disabled while switching"
Assert ($script:LockLog.Count -eq 0) "single: no lock while switching"
ResetH; Set-SingleControls -ad $false -email $true -openTenant @{ Key = 'T'; Active = 'A' }
$script:TenantNow = @{ Key = 'T2'; Active = 'A'; Switching = $false }
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-oneemail')) "single: a changed tenant stops before any change"

# ---- (j) status text + (k)/(l) via OnTermAddMemberClick ----
Write-Host "(j) the status before each prompt opens never shows MFA; Disable-OneAd/member status are right"
ResetH; $script:ResolveMap['bob'] = @{ State = 'Found'; Sam = 'bob'; DisplayName = 'Bob'; ViaAddress = $false; Message = 'Found: Bob (bob)' }
$script:AddResult = @{ Added = @('x'); Failed = @() }
Set-SingleControls -ad $false -email $true -members $true -auto $true
Fire $sbSingle
$iMfa = -1; $iAdd = -1; $iAuto = -1
for ($z = 0; $z -lt $script:Order.Count; $z++) {
	if ($script:Order[$z] -like 'status: *MFA*') { $iMfa = $z }
	if ($script:Order[$z] -eq 'addmember-open bf=50 bt=90') { $iAdd = $z }
	if ($script:Order[$z] -eq 'autoreply-open') { $iAuto = $z }
}
$lastStatusBeforeAdd = ($script:Order[0..($iAdd - 1)] | Where-Object { $_ -like 'status: *' } | Select-Object -Last 1)
$lastStatusBeforeAuto = ($script:Order[0..($iAuto - 1)] | Where-Object { $_ -like 'status: *' } | Select-Object -Last 1)
Assert ($iAdd -ge 0 -and $lastStatusBeforeAdd -notlike '*MFA*' -and $lastStatusBeforeAdd -like '*waiting for you to add mailbox members*') "the status before add-members opens is 'waiting...', not MFA" "got=$lastStatusBeforeAdd"
Assert ($iAuto -ge 0 -and $lastStatusBeforeAuto -notlike '*MFA*' -and $lastStatusBeforeAuto -like '*waiting for you to set the auto-reply*') "the status before auto-reply opens is 'waiting...', not MFA" "got=$lastStatusBeforeAuto"
Assert ($script:AddResult.Added.Count -eq 1 -and (Has $script:Order 'complete Done: blocked bob@contoso.com, 1 mailbox member(s) added')) "the single Done text names the mailbox members added" "order=$($script:Order -join ' / ')"

# the real Disable-OneAd sets its own status before Get-ADUser / Disable-ADAccount
Write-Host "(j) the real Disable-OneAd sets 'disabling the AD account' before the AD calls"
Remove-Item function:Disable-OneAd -ErrorAction SilentlyContinue
. ([scriptblock]::Create($disableOneAdFn.Extent.Text))
$script:Order = [System.Collections.Generic.List[string]]::new()
function Import-Module { param([Parameter(ValueFromRemainingArguments = $true)]$a) }
function Get-ADUser { param($Identity, $Properties, $ErrorAction) $script:Order.Add('get-aduser'); [pscustomobject]@{ Enabled = $true } }
function Disable-ADAccount { param($Identity, $ErrorAction) $script:Order.Add('disable-adaccount') }
Disable-OneAd 'bob'
$iStatus = $script:Order.IndexOf('status: bob: disabling the AD account')
$iGet = $script:Order.IndexOf('get-aduser'); $iDis = $script:Order.IndexOf('disable-adaccount')
Assert ($iStatus -ge 0 -and $iStatus -lt $iGet -and $iStatus -lt $iDis) "Disable-OneAd sets its status before the AD calls" "status=$iStatus get=$iGet dis=$iDis"
Remove-Item function:Get-ADUser, function:Disable-ADAccount, function:Import-Module -ErrorAction SilentlyContinue

# ---- (k)/(l) honest member results + lock/bar, via the real OnTermAddMemberClick ----
Write-Host "(k) honest per-person results: a real Send As failure after Full Access -> that person failed"
$script:Grants = [System.Collections.Generic.List[string]]::new()
$script:FaFail = @{}; $script:SaFail = @{}
function Add-MailboxPermission { param($Identity, $User, $AccessRights, $InheritanceType, $AutoMapping, $ErrorAction) $script:Order.Add("fa $User"); $script:Grants.Add("fa $User"); if ($script:FaFail.ContainsKey($User)) { throw $script:FaFail[$User] } }
function Add-RecipientPermission { param($Identity, $Trustee, $AccessRights, $Confirm, $ErrorAction) $script:Order.Add("sa $Trustee"); $script:Grants.Add("sa $Trustee"); if ($script:SaFail.ContainsKey($Trustee)) { throw $script:SaFail[$Trustee] } }
function Set-MemberControls([string]$people, [int]$bf = -1, [int]$bt = -1) {
	$script:Order = [System.Collections.Generic.List[string]]::new()
	$script:LockLog = [System.Collections.Generic.List[string]]::new()
	$script:Grants = [System.Collections.Generic.List[string]]::new()
	$script:Bar = [System.Collections.Generic.List[int]]::new()
	$script:Threw = $false
	$script:email = 'shared@contoso.com'
	$script:BarFrom = $bf; $script:BarTo = $bt
	$script:addedAll = [System.Collections.Generic.List[string]]::new()
	$script:failedAll = [System.Collections.Generic.List[string]]::new()
	$script:addMemberBox = [pscustomobject]@{ Text = $people }
	$script:addMemberHint = [pscustomobject]@{ Text = '' }
	$script:d = $script:AddWin
	$script:adCtx = [pscustomobject]@{ Stamp = $null; Suppress = $false; OpenTenant = $null }
	$script:TermWin.Enabled = $false; $script:AddWin.Enabled = $true; $script:LockedWindow = $script:TermWin
}
$script:SaFail = @{ 'b' = 'the mailbox could not be updated (Send As)' }; $script:FaFail = @{}
Set-MemberControls 'a;b;c' 50 90
Fire $sbMember
Assert ($script:addedAll.Count -eq 2 -and ($script:addedAll -contains 'a') -and ($script:addedAll -contains 'c')) "two fully-granted people are Added" "added=$($script:addedAll -join ',')"
Assert ($script:failedAll.Count -eq 1 -and $script:failedAll[0] -like 'b - Full Access was granted, but Send As failed:*') "the half-done person is Failed, and the reason says what worked" "failed=$($script:failedAll -join '|')"
$iFirstFa = ($script:Order | Where-Object { $_ -like 'fa *' } | Select-Object -First 1)
$iStatus1 = ($script:Order[0..($script:Order.IndexOf('fa a'))] | Where-Object { $_ -like 'status: Adding mailbox member 1 of 3*' } | Select-Object -First 1)
Assert ($null -ne $iStatus1) "the status before the first grant says 'Adding mailbox member 1 of 3'"

Write-Host "(k) an 'already has' error counts as already there; 'couldn't be found' on add is a failure"
$script:FaFail = @{ 'a' = 'user already has FullAccess on this mailbox' }; $script:SaFail = @{}
Set-MemberControls 'a' ; Fire $sbMember
Assert ($script:addedAll.Count -eq 1) "'already has' -> the person counts as added"
$script:FaFail = @{ 'a' = "the recipient couldn't be found" }; $script:SaFail = @{}
Set-MemberControls 'a' ; Fire $sbMember
Assert ($script:addedAll.Count -eq 0 -and $script:failedAll.Count -eq 1) "'couldn't be found' on an add is a failure, never 'already there'"
$script:FaFail = @{ 'a' = 'boom1' }; $script:SaFail = @{ 'a' = 'boom2' }
Set-MemberControls 'a' ; Fire $sbMember
Assert ($script:addedAll.Count -eq 0) "when both grants throw, nobody is added"

Write-Host "(l) the add-member dialog is locked and unlocked; the Terminate window is restored and never re-enabled"
$script:FaFail = @{}; $script:SaFail = @{}
Set-MemberControls 'a;b' 50 90
Fire $sbMember
Assert (($script:LockLog -join ',') -like 'lock add,unlock*') "it locked the add-member window and unlocked it"
Assert ($script:LockedWindow -eq $script:TermWin) "LockedWindow is restored to the Terminate window"
Assert ($script:TermWin.Enabled -eq $false) "the Terminate window was never re-enabled"
Assert ($script:AddWin.Enabled -eq $true) "the add-member window was re-enabled"
$ok = $true; $prev = 49; foreach ($v in $script:Bar) { if ($v -lt 50 -or $v -gt 90 -or $v -lt $prev) { $ok = $false }; $prev = $v }
Assert ($ok -and $script:Bar.Count -gt 0) "the bar only climbs, within 50..90" "bar=$($script:Bar -join ',')"

Write-Host "(l) a throw from Lock does not run Unlock, and leaves the Terminate window locked"
$script:FaFail = @{}; $script:SaFail = @{}
Set-MemberControls 'a'
$script:LockThrow = $true
Fire $sbMember
Assert ($script:Threw) "the Lock throw propagated"
Assert (-not (Has $script:LockLog 'unlock')) "Unlock was NOT called after a Lock throw"
Assert ($script:LockedWindow -eq $script:TermWin -and $script:TermWin.Enabled -eq $false) "the Terminate window stays locked after a Lock throw"
$script:LockThrow = $false

Write-Host "(l) with NO bar parameters the bar proxy is never touched"
Set-MemberControls 'a;b'
Fire $sbMember
Assert ($script:Bar.Count -eq 0) "bulk-style (no BarFrom/BarTo) leaves the bar alone" "bar=$($script:Bar -join ',')"

Write-Host "(i) the member grant refuses when the tenant changed since the window opened"
Set-MemberControls 'a'
$script:adCtx = [pscustomobject]@{ Stamp = $null; Suppress = $false; OpenTenant = @{ Key = 'T'; Active = 'A' } }
$script:TenantNow = @{ Key = 'T2'; Active = 'A'; Switching = $false }
Fire $sbMember
Assert (Has $script:Order 'popup') "a changed tenant stops the member grant with a notice"
Assert ($script:Grants.Count -eq 0 -and $script:LockLog.Count -eq 0) "nothing granted and no lock when the tenant changed"
Remove-Item function:Add-MailboxPermission, function:Add-RecipientPermission -ErrorAction SilentlyContinue

# ---- (m) auto-reply status + truthful result, via the real Invoke-AutoReplyPrompt ----
Write-Host "(m) auto-reply sets its status before the config call; a throw is a Failure, not 'Set'"
Remove-Item function:Invoke-AutoReplyPrompt -ErrorAction SilentlyContinue
. ([scriptblock]::Create($autoReplyFn.Extent.Text))
$script:Order = [System.Collections.Generic.List[string]]::new()
$script:ReplyTag = @{ Skip = $false; UseSchedule = $false; Internal = 'i'; External = 'e' }
$script:SmacThrow = $false
function New-TermAutoReplyDialog([string]$Email) { $o = [pscustomobject]@{ Tag = $script:ReplyTag }; $o | Add-Member ScriptMethod ShowDialog { } -Force; return $o }
function Set-MailboxAutoReplyConfiguration { param($Identity, $AutoReplyState, $StartTime, $EndTime, $InternalMessage, $ExternalMessage, $ExternalAudience, $Confirm, $ErrorAction) $script:Order.Add('smac'); if ($script:SmacThrow) { throw 'the mailbox is not available' } }
function Set-ItemStatus { param($Text) $script:Order.Add("status: $Text") }
$ar = Invoke-AutoReplyPrompt 'leaver@contoso.com'
$iSt = ($script:Order | Where-Object { $_ -like 'status: *setting the auto-reply*' } | Select-Object -First 1)
$iStIx = $script:Order.IndexOf('status: leaver@contoso.com: setting the auto-reply'); $iSmac = $script:Order.IndexOf('smac')
Assert ($null -ne $iSt -and $iStIx -ge 0 -and $iStIx -lt $iSmac) "the 'setting the auto-reply' status is set before the config call" "st=$iStIx smac=$iSmac"
Assert ("$($ar.State)" -eq 'Set') "a clean auto-reply returns Set"
$script:Order = [System.Collections.Generic.List[string]]::new(); $script:SmacThrow = $true
$ar = Invoke-AutoReplyPrompt 'leaver@contoso.com'
Assert ("$($ar.State)" -eq 'Failed' -and $ar.Reason -like '*not available*') "a throwing auto-reply returns Failed with the reason, never 'Set'"
$script:ReplyTag = @{ Skip = $true }; $script:Order = [System.Collections.Generic.List[string]]::new()
$ar = Invoke-AutoReplyPrompt 'leaver@contoso.com'
Assert ("$($ar.State)" -eq 'Skipped' -and -not (Has $script:Order 'smac')) "Skip returns Skipped and never calls the config cmdlet"
Remove-Item function:Set-MailboxAutoReplyConfiguration, function:New-TermAutoReplyDialog -ErrorAction SilentlyContinue

# ===================================================================================================
#  PART C - the bulk username rules (test h)
# ===================================================================================================
Write-Host "(h) bulk: a Found username disables the resolved sam; an email/bad/unknown username fails the row, email part skipped, run continues"
function Resolve-AdUserForTerminate([string]$Text) { $t = "$Text".Trim(); $script:Order.Add("resolve $t"); if ($script:ResolveMap.ContainsKey($t)) { return $script:ResolveMap[$t] }; return @{ State = 'NotFound'; Sam = ''; Message = "No AD user with username $t" } }
function Disable-OneAd { param($username) $script:Order.Add("disable-onead $username") }
function Disable-OneEmail { param($email, $SubBase = -1, $SubTotal = 0) $script:Order.Add("disable-oneemail $email") }
function Invoke-AddMemberPrompt { param($email, $BarFrom = -1, $BarTo = -1) return @{ Added = @(); Failed = @() } }
function Invoke-AutoReplyPrompt { param($email) return @{ State = 'Skipped'; Reason = '' } }

$start = Get-Location
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('sps-termbulk-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path (Join-Path $tmp 'Templates') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $tmp 'Logs') -Force | Out-Null
@'
Username,Email
alice,alice@contoso.com
a@b.com,
jsmith@contoso.com,extra@contoso.com
bob,
carol,
'@ | Out-File (Join-Path $tmp 'Templates\Terminate-Disable-ADAndEmailAccounts.csv') -Encoding UTF8
Set-Location $tmp
try {
	ResetH
	$script:ResolveMap = @{ 'alice' = @{ State = 'Found'; Sam = 'alice'; Message = 'Found' }; 'bob' = @{ State = 'NotFound'; Sam = ''; Message = 'No AD user with username bob' }; 'carol' = @{ State = 'Ambiguous'; Sam = ''; Message = 'More than one' } }
	$script:emailInput = [pscustomobject]@{ Text = '' }
	$script:blockEmailCheck = [pscustomobject]@{ IsChecked = $true }
	$script:blockAdCheck = [pscustomobject]@{ IsChecked = $true }
	$script:addMembersCheck = [pscustomobject]@{ IsChecked = $false }
	$script:addAutoReplyCheck = [pscustomobject]@{ IsChecked = $false }
	$script:form = $script:TermWin
	$script:adCtx = [pscustomobject]@{ Stamp = $null; Suppress = $false; OpenTenant = $null }
	$script:LockedWindow = $null
	Fire $sbBulk
	Assert (Has $script:Order 'disable-onead alice') "a Found username disables the resolved sam"
	Assert (Has $script:Order 'disable-oneemail alice@contoso.com') "the Found row's email part ran"
	Assert (-not (Has $script:Order 'resolve a@b.com')) "an '@' username is never looked up (0 Get-ADUser)"
	Assert (-not (Has $script:Order 'resolve jsmith@contoso.com')) "an email in the Username column is never looked up"
	Assert (-not (Has $script:Order 'disable-oneemail extra@contoso.com')) "a failed username row NEVER runs its email part"
	Assert (Has $script:Order 'resolve carol') "the run continued to the last row after earlier failures"
	$sum = @($script:Order | Where-Object { $_ -like 'summary *' })[0]
	Assert ($sum -eq 'summary done=1 failed=4') "the summary counts are real: 1 done, 4 failed" "got=$sum"
	# v3.4.18: the bulk loop drives the overall bar on this row's real sub-steps (alice = AD resolve + disable,
	# UnitsTotal = 2 AD + 6 email = 8). Disable-OneEmail is mocked, so only the loop's own 2 AD calls record.
	$adSub = @($script:Sub | Where-Object { $_.T -eq 8 })
	Assert ($adSub.Count -ge 2) "site 13: the bulk loop fired Step-SubProgress for the AD steps (UnitsTotal 8)" "got=$($adSub.Count)"
	Assert (($adSub | ForEach-Object { [double]$_.U }) -join ',' -eq '1,2') "site 13: AD sub-steps count 1 then 2 of the row total" "got=$(($adSub | ForEach-Object { $_.U }) -join ',')"
}
finally { Set-Location $start; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }

# ===================================================================================================
#  PART D - v3.4.14: the AD confirm stamp is cleared after EVERY Block run (C1); a pasted email that
#  resolves becomes the sAMAccountName, not only when found via an address (C4).
# ===================================================================================================
Write-Host ""
Write-Host "PART D (v3.4.14): the confirm stamp clears after every run; a pasted email becomes the username"

# fresh, isolated handler mocks with throw flags so a run can fail partway on purpose
$script:DisAdThrow = $false; $script:DisEmailThrow = $false; $script:NoticeThrow = $false
function Disable-OneAd { param($username) $script:Order.Add("disable-onead $username"); if ($script:DisAdThrow) { throw 'ad boom' } }
function Disable-OneEmail { param($email, $SubBase = -1, $SubTotal = 0) $script:Order.Add("disable-oneemail $email"); if ($script:DisEmailThrow) { throw 'email boom' } }
function Invoke-AddMemberPrompt { param($email, $BarFrom = -1, $BarTo = -1) return @{ Added = @(); Failed = @() } }
function Invoke-AutoReplyPrompt { param($email) return @{ State = 'Skipped'; Reason = '' } }
function Resolve-AdUserForTerminate([string]$Text) { $t = "$Text".Trim(); $script:Order.Add("resolve $t"); if ($script:ResolveMap.ContainsKey($t)) { return $script:ResolveMap[$t] }; return @{ State = 'NotFound'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "No AD user with username $t" } }
function Show-Notice([string]$Title, [string]$Message, [string]$Kind = 'Info') { $script:Order.Add("popup $Title"); if ($script:NoticeThrow) { throw 'notice boom' } }
function Test-ScriptRunBusy { param($ctl) return $false }
# clear only the transient logs, keeping $adCtx / $adUserInput / $ResolveMap so a second click sees the first click's state
function ClearLogs { $script:Order = [System.Collections.Generic.List[string]]::new(); $script:HostLog = [System.Collections.Generic.List[string]]::new(); $script:Bar = [System.Collections.Generic.List[int]]::new(); $script:LockLog = [System.Collections.Generic.List[string]]::new(); $script:Threw = $false; $script:LockThrow = $false; $progressBar1.Value = 0 }
function FoundRes($sam, $mail = '', $proxies = @()) { @{ State = 'Found'; Sam = $sam; DisplayName = "D $sam"; ViaAddress = $false; Message = "Found: D $sam ($sam)"; Mail = $mail; ProxyAddresses = @($proxies) } }

# ---- (va) a current stamp disables once; the run then clears the stamp, so a second click only re-checks ----
Write-Host "(va) a completed Block-AD run clears the confirm stamp; a second click disables nothing"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob')
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob' }
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead bob' }).Count -eq 1) "(va) the first click disables the confirmed sam once"
Assert ($null -eq $script:adCtx.Stamp) "(va) the confirm stamp is cleared after the run (C1)"
ClearLogs
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "(va) a second click with no edit disables no AD account"
Assert (-not (Has $script:Order 'disable-oneemail')) "(va) a second click disables no mailbox"
Assert ($script:OpenCalls -eq 1) "(va) the second click opened the list once"
Assert (-not (Has $script:Order 'popup')) "(va) the second click shows NO modal (no 'Check the name')"

# ---- (vb) Block email + AD: after a completed run, a second click does no email work and takes no lock ----
Write-Host "(vb) Block email+AD: after a run, a second click disables no mailbox and takes no lock"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob')
Set-SingleControls -ad $true -email $true -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob' }
Fire $sbSingle
Assert (Has $script:Order 'disable-onead bob') "(vb) the first click disables AD"
Assert (Has $script:Order 'disable-oneemail bob@contoso.com') "(vb) the first click disables the mailbox"
Assert ($null -eq $script:adCtx.Stamp) "(vb) the stamp is cleared after the run"
ClearLogs
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-oneemail')) "(vb) a second click makes no Disable-OneEmail call"
Assert ($script:LockLog.Count -eq 0) "(vb) a second click takes no lock (it stops at 'Check the name')"

# ---- (vc) a run that throws partway still clears the stamp and still unlocks ----
Write-Host "(vc) a run that throws partway still clears the stamp and still unlocks"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob')
Set-SingleControls -ad $true -email $true -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob' }
$script:DisEmailThrow = $true; Fire $sbSingle; $script:DisEmailThrow = $false
Assert ($null -eq $script:adCtx.Stamp) "(vc) stamp cleared after a run where Disable-OneEmail throws"
Assert (Has $script:LockLog 'unlock') "(vc) Unlock ran despite the email throw"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob')
Set-SingleControls -ad $true -email $true -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob' }
$script:DisAdThrow = $true; Fire $sbSingle; $script:DisAdThrow = $false
Assert ($null -eq $script:adCtx.Stamp) "(vc) stamp cleared after a run where Disable-OneAd throws"
Assert (Has $script:LockLog 'unlock') "(vc) Unlock ran despite the AD throw"

# ---- (vc2) a Show-Notice throw inside the try after a run still clears the stamp and still unlocks ----
Write-Host "(vc2) a notice throw inside the try after a run still clears the stamp and still unlocks"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob')
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob' }
$script:NoticeThrow = $true; Fire $sbSingle; $script:NoticeThrow = $false
Assert ($script:Threw) "(vc2) the notice throw propagated out of the handler"
Assert ($null -eq $script:adCtx.Stamp) "(vc2) the stamp is still cleared when a notice throws after the run"
Assert (Has $script:LockLog 'unlock') "(vc2) Unlock still ran"

# ---- (vd) after a run clears the pick, the picker still works: open the list, pick, then Block disables once ----
Write-Host "(vd) after the reset, a fresh pick (open list -> pick -> Block) disables once"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob')
Set-SingleControls -ad $true -email $false -adText 'bob'   # no pick
$script:FindRows = @(@{ Name = 'Bob'; Sam = 'bob'; Upn = 'bob@x'; Enabled = $true; How = 'username'; QueryText = 'bob'; QueryAddress = ''; IsInfo = $false; Pickable = $true; Reason = ''; Tag = '' })
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "(vd) the first click (no pick) disables nothing"
Assert ($script:OpenCalls -eq 1 -and $null -eq $script:adCtx.Stamp) "(vd) the first click opens the list and sets no pick"
# the user now picks the person from the list
OnAdUserPicked @{ Name = 'Bob'; Sam = 'bob'; How = 'username'; QueryAddress = ''; IsInfo = $false; Pickable = $true }
Assert ($script:adCtx.Stamp -and $script:adCtx.Stamp.Sam -eq 'bob') "(vd) picking sets the confirm stamp"
ClearLogs
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead bob' }).Count -eq 1) "(vd) Block right after the pick disables once"
Assert ($null -eq $script:adCtx.Stamp) "(vd) that run clears the pick again"

# ---- (ve) the bulk handler never touches the confirm stamp ----
Write-Host "(ve) the bulk handler never reads or writes the confirm stamp"
Assert ($astBulk.Extent.Text -notmatch '\$adCtx\.Stamp') "(ve) OnDisableBulkButtonClick makes 0 reads/writes of `$adCtx.Stamp"

# ===================================================================================================
#  PART E - v3.4.15: the pick-from-list picker; OnAdUserPicked; the email "doesn't match" Yes/No gate;
#  the real finder (ConvertTo-PlainAddress / Test-PickAddress / Test-AdSamUsable / Find-AdUsersForTerminatePick);
#  and the real Confirm-YesNo -DefaultNo.
# ===================================================================================================
Write-Host ""
Write-Host "PART E (v3.4.15): the AD user picker, the email mismatch gate, the real finder, Confirm-YesNo -DefaultNo"

# honor a Busy flag now (PART D forced it false); OnAdUserPicked must no-op while a run is busy
function Test-ScriptRunBusy { param($ctl) return [bool]$script:Busy }

# ---- (a) pick then Block: OnAdUserPicked sets the box + stamp; Block disables once, no popup ----
Write-Host "(a) a matching pick then Block: disables the sam once, no Confirm-YesNo"
ResetH; $script:ResolveMap['jsmith'] = (FoundRes 'jsmith')
Set-SingleControls -ad $true -email $false -adText 'something'
OnAdUserPicked @{ Name = 'J Smith'; Sam = 'jsmith'; How = 'username'; QueryAddress = ''; IsInfo = $false; Pickable = $true }
Assert ($script:adUserInput.Text -eq 'jsmith') "(a) picking sets the box to the sam"
Assert ($script:adCtx.Stamp.Sam -eq 'jsmith' -and $script:adCtx.Stamp.Text -eq 'jsmith' -and $script:adCtx.Stamp.PickedForEmail -eq 'bob@contoso.com') "(a) picking stamps the sam and the email it was picked under"
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead jsmith' }).Count -eq 1) "(a) Block disables the picked sam once"
Assert ($script:ConfirmCalls -eq 0) "(a) a matching pick never asks the email Yes/No"
Assert (-not (Has $script:Order 'confirm') -and -not (Has $script:Order 'open ')) "(a) no mismatch confirm, no list opened"
# (a) no notice (popup) appears before the work starts (the disable stands in for "before/at the lock")
$iPop = -1; for ($z = 0; $z -lt $script:Order.Count; $z++) { if ($script:Order[$z] -like 'popup*') { $iPop = $z; break } }
$iDis = -1; for ($z = 0; $z -lt $script:Order.Count; $z++) { if ($script:Order[$z] -eq 'disable-onead jsmith') { $iDis = $z; break } }
Assert ($iPop -eq -1 -or ($iDis -ge 0 -and $iPop -gt $iDis)) "(a) no notice pops before the disable (nothing before the lock)" "popup=$iPop disable=$iDis"

# ---- (d2-pick) a pick records the email it was picked under (PickedForEmail); the warning is decided later at Block ----
Write-Host "(d2) a pick records PickedForEmail = the email to compare at pick time (no stamp-time mismatch flag)"
ResetH; Set-SingleControls -ad $true -email $false -adText 'jsmith' -emailText 'jsmith@contoso.com'
OnAdUserPicked @{ Name = 'J Smith'; Sam = 'jsmith'; How = 'username'; QueryAddress = ''; IsInfo = $false; Pickable = $true }
Assert ($script:adCtx.Stamp.PickedForEmail -eq 'jsmith@contoso.com') "(d2) the pick records the Email box address it was picked under"
# with no address in the Email box, the pick falls back to the email pasted into the AD user box (PastedEmail)
ResetH; Set-SingleControls -ad $true -email $false -adText 'jsmith' -emailText ''
$script:adCtx.PastedEmail = 'jsmith@contoso.com'
OnAdUserPicked @{ Name = 'J Smith'; Sam = 'jsmith'; How = 'username'; QueryAddress = ''; IsInfo = $false; Pickable = $true }
Assert ($script:adCtx.Stamp.PickedForEmail -eq 'jsmith@contoso.com') "(d2) with no Email box address, the pick uses the pasted-into-AD-box email"

# ---- (f2/g) OnAdUserPicked ignores info rows, non-pickable rows, empty Sam, a disabled box, and a busy run ----
Write-Host "(f2/g) OnAdUserPicked ignores info/non-pickable/empty-sam/disabled/busy"
ResetH; Set-SingleControls -ad $true -email $false -adText 'jo'
OnAdUserPicked @{ Name = ''; Sam = ''; IsInfo = $true; Pickable = $false; Reason = 'No AD user found for that'; How = 'username'; QueryAddress = '' }
Assert ($null -eq $script:adCtx.Stamp -and $script:adUserInput.Text -eq 'jo') "(f2) an info row picks nothing and leaves the box"
OnAdUserPicked @{ Name = 'Bad'; Sam = 'has space'; IsInfo = $false; Pickable = $false; Reason = 'unusable'; How = 'username'; QueryAddress = '' }
Assert ($null -eq $script:adCtx.Stamp) "(f2) a non-pickable row picks nothing"
OnAdUserPicked @{ Name = 'X'; Sam = ''; IsInfo = $false; Pickable = $true; How = 'username'; QueryAddress = '' }
Assert ($null -eq $script:adCtx.Stamp) "(f2) an empty-sam row picks nothing"
$script:Busy = $true
OnAdUserPicked @{ Name = 'Bob'; Sam = 'bob'; IsInfo = $false; Pickable = $true; How = 'username'; QueryAddress = '' }
Assert ($null -eq $script:adCtx.Stamp) "(g) a pick while a run is busy does nothing"
$script:Busy = $false
$script:adUserInput.IsEnabled = $false
OnAdUserPicked @{ Name = 'Bob'; Sam = 'bob'; IsInfo = $false; Pickable = $true; How = 'username'; QueryAddress = '' }
Assert ($null -eq $script:adCtx.Stamp) "(g) a pick while the box is disabled does nothing"

# ---- (b/p) editing the box clears the pick (flag and entered email too) ----
Write-Host "(b/p) a text change clears the pick, including the mismatch flag and the entered email"
ResetH; Set-SingleControls -ad $true -email $false -adText 'jsmith'
$script:adCtx.Stamp = @{ Text = 'jsmith'; Sam = 'jsmith'; Name = 'J'; EmailMismatch = $true; EnteredEmail = 'jsmith@contoso.com' }
OnAdUserTextChanged
Assert ($null -eq $script:adCtx.Stamp) "(b/p) a non-suppressed text change clears the whole stamp"
$script:adCtx.Stamp = @{ Text = 'jsmith'; Sam = 'jsmith' }; $script:adCtx.Suppress = $true
OnAdUserTextChanged
Assert ($null -ne $script:adCtx.Stamp) "(b/p) a suppressed change (our own box-set) keeps the pick"

# ---- (m) Block warns when the picked account has its OWN different email + Yes disables the sam only ----
Write-Host "(m) the account carries a different own email -> Block asks; Yes disables the sam only; Confirm saw name, sam, address, -DefaultNo"
ResetH; $script:ResolveMap['jsmith'] = (FoundRes 'jsmith' 'jsmith@realbox.com')   # its OWN mail differs from the terminated email
Set-SingleControls -ad $true -email $false -adText 'jsmith' -emailText 'jsmith@contoso.com' -stamp @{ Text = 'jsmith'; Sam = 'jsmith'; Name = 'J Smith' }
$script:ConfirmAnswer = $true
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead jsmith' }).Count -eq 1) "(m) Yes disables the picked sam once"
Assert ($script:ConfirmSeen.Title -eq "Email doesn't match" -and $script:ConfirmSeen.DefaultNo) "(m) Confirm-YesNo used the right title and -DefaultNo"
Assert ($script:ConfirmSeen.Message -like '*J Smith*' -and $script:ConfirmSeen.Message -like '*jsmith*' -and $script:ConfirmSeen.Message -like '*jsmith@contoso.com*') "(m) the message names the name, sam and terminated address"

# ---- (n) a warned pick + No (email also ticked): nothing runs, no lock, the pick is kept, and it asks again ----
Write-Host "(n) warned pick + No -> 0 disables, 0 lock, the pick is KEPT, the next Block asks again"
ResetH; $script:ResolveMap['jsmith'] = (FoundRes 'jsmith' 'jsmith@realbox.com')
Set-SingleControls -ad $true -email $true -adText 'jsmith' -emailText 'jsmith@contoso.com' -stamp @{ Text = 'jsmith'; Sam = 'jsmith'; Name = 'J Smith' }
$script:ConfirmAnswer = $false
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead') -and -not (Has $script:Order 'disable-oneemail')) "(n) No disables neither AD nor the mailbox"
Assert ($script:LockLog.Count -eq 0) "(n) No takes no lock"
Assert ($null -ne $script:adCtx.Stamp) "(n) the pick is kept after No"
$before = $script:ConfirmCalls; Fire $sbSingle
Assert ($script:ConfirmCalls -eq ($before + 1)) "(n) the next Block asks Yes/No again (no 'don't ask again')"

# ---- (n2) the Confirm window closed == No (same mock result): same outcome ----
Write-Host "(n2) a closed Confirm window behaves like No"
ResetH; $script:ResolveMap['jsmith'] = (FoundRes 'jsmith' 'jsmith@realbox.com')
Set-SingleControls -ad $true -email $true -adText 'jsmith' -emailText 'jsmith@contoso.com' -stamp @{ Text = 'jsmith'; Sam = 'jsmith'; Name = 'J Smith' }
$script:ConfirmAnswer = $false   # -DefaultNo: a closed window returns $false
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead') -and $script:LockLog.Count -eq 0 -and $null -ne $script:adCtx.Stamp) "(n2) a closed window disables nothing, locks nothing, keeps the pick"

# ---- (o) an account with no own email, and one whose own email equals the terminated email: 0 Confirm, runs once ----
Write-Host "(o) a non-warning pick never asks Yes/No and Block runs once"
# jsmith: no own mail/proxy -> never warns (even though the email box has an address); bob: its own mail EQUALS the email
ResetH; $script:ResolveMap['jsmith'] = (FoundRes 'jsmith')
Set-SingleControls -ad $true -email $false -adText 'jsmith' -emailText 'leaver@contoso.com' -stamp @{ Text = 'jsmith'; Sam = 'jsmith'; Name = 'J' }
Fire $sbSingle
Assert ($script:ConfirmCalls -eq 0 -and (@($script:Order | Where-Object { $_ -eq 'disable-onead jsmith' }).Count -eq 1)) "(o) 'jsmith' (no own email): 0 Confirm, disables once"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob' 'bob@contoso.com')
Set-SingleControls -ad $true -email $false -adText 'bob' -emailText 'bob@contoso.com' -stamp @{ Text = 'bob'; Sam = 'bob'; Name = 'B' }
Fire $sbSingle
Assert ($script:ConfirmCalls -eq 0 -and (@($script:Order | Where-Object { $_ -eq 'disable-onead bob' }).Count -eq 1)) "(o) 'bob' (own mail equals the email): 0 Confirm, disables once"

# ---- (r) a failing re-verify stops BEFORE the mismatch popup: 0 disables, pick cleared; order re-verify, no Confirm, no Lock ----
Write-Host "(r) a failing re-verify -> 0 disables, pick cleared; re-verify runs before the mismatch popup (never reached) and before Lock"
ResetH; $script:ResolveMap['jsmith'] = @{ State = 'Found'; Sam = 'DIFFERENT'; DisplayName = 'X'; ViaAddress = $false; Message = 'Found: X (DIFFERENT)'; Mail = 'x@realbox.com'; ProxyAddresses = @() }
Set-SingleControls -ad $true -email $false -adText 'jsmith' -emailText 'jsmith@contoso.com' -stamp @{ Text = 'jsmith'; Sam = 'jsmith'; Name = 'J Smith' }
$script:ConfirmAnswer = $true
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "(r) a failing re-verify disables nothing"
Assert ($null -eq $script:adCtx.Stamp) "(r) the pick is cleared when the re-verify fails"
$iConfirm = $script:Order.IndexOf('confirm Email doesn''t match'); $iResolve = $script:Order.IndexOf('resolve jsmith'); $iLock = ($script:Order | ForEach-Object { $_ } | Where-Object { $_ -like 'lock *' } | Select-Object -First 1)
Assert ($iResolve -ge 0 -and $iConfirm -eq -1) "(r) the re-verify runs and the mismatch popup is never reached (re-verify failed first)"
Assert ($null -eq $iLock) "(r) nothing was locked (the re-verify failed before Lock)"

# ---- (q) no new output carries the address, name or sam (AST over the new source + a sentinel run) ----
Write-Host "(q) the new picker code never logs the address, name or sam; the sentinel only reaches Confirm-YesNo"
$newSrc = $findFn.Extent.Text + "`n" + $toPlainFn.Extent.Text + "`n" + $testPickFn.Extent.Text + "`n" + $onPickedFn.Extent.Text + "`n" + $showPickFn.Extent.Text + "`n" + $textChangedFn.Extent.Text + "`n" + $emailChangedFn.Extent.Text + "`n" + $cleanEmailFn.Extent.Text + "`n" + $compareEmailFn.Extent.Text + "`n" + $setFromEmailFn.Extent.Text + "`n" + $termWarnFn.Extent.Text
$writeRx = '(?im)(Write-Host|Write-Output|Write-Verbose|Write-Warning|Write-Information|Set-ItemStatus).*(\$Text|\$Addr|\$row\.|QueryAddress|\$raw|\$clean|\$local|\$cmpEmail|PastedEmail|\.Sam|\.Name)'
Assert ($newSrc -notmatch $writeRx) "(q) no Write-*/Set-ItemStatus in the new picker code carries the address/name/sam"
# a live mismatch run with a sentinel address (Email box) + name, capturing Write-Host: the account carries its OWN
# different email, so Block warns, and the sentinel must appear ONLY in the Confirm-YesNo message.
$script:HostLog2 = [System.Collections.Generic.List[string]]::new()
function Write-Host { param([Parameter(ValueFromRemainingArguments = $true)]$a) $script:HostLog2.Add(($a -join ' ')) }
ResetH; $script:ResolveMap['zzuser'] = (FoundRes 'zzuser' 'zzuser@realbox.com')
Set-SingleControls -ad $true -email $false -adText 'zzuser' -emailText 'zz-sentinel@contoso.com' -stamp @{ Text = 'zzuser'; Sam = 'zzuser'; Name = 'Zephyr Sentinel' }
$script:ConfirmAnswer = $false
Fire $sbSingle
Remove-Item function:Write-Host -ErrorAction SilentlyContinue
$leaked = @($script:HostLog2 | Where-Object { $_ -like '*zz-sentinel@contoso.com*' -or $_ -like '*Zephyr Sentinel*' })
Assert ($leaked.Count -eq 0) "(q) the sentinel address/name never reached Write-Host" "leaked=$($leaked -join '|')"
Assert ($script:ConfirmSeen.Message -like '*zz-sentinel@contoso.com*') "(q) the entered address appears only in the Confirm-YesNo message"

# ===================================================================================================
#  PART F - the REAL finder + address helpers (swap OUT the Find mock)
# ===================================================================================================
Write-Host ""
Write-Host "PART F (v3.4.15): the real Find-AdUsersForTerminatePick + ConvertTo-PlainAddress + Test-PickAddress + Test-AdSamUsable"
Remove-Item function:Find-AdUsersForTerminatePick -ErrorAction SilentlyContinue
. ([scriptblock]::Create($testSamFn.Extent.Text))
. ([scriptblock]::Create($toPlainFn.Extent.Text))
. ([scriptblock]::Create($testPickFn.Extent.Text))
. ([scriptblock]::Create($findFn.Extent.Text))

$script:ADU = @{}; $script:ADUFilters = $null; $script:ADUCalls = 0; $script:ADUThrow = $false; $script:ModuleOk = $true; $script:ModuleChecks = 0
$script:PickCalls = 0
function U2($sam, $dn, $upn, $mail, $proxies) { [pscustomobject]@{ SamAccountName = $sam; DisplayName = $dn; UserPrincipalName = $upn; mail = $mail; proxyAddresses = $proxies; Enabled = $true } }
function Test-ADModule { $script:ModuleChecks++; return $script:ModuleOk }
function Test-PickAddress([string]$Addr, [string]$Original) { $script:PickCalls++; return (Test-PickAddressReal $Addr $Original) }
$testPickReal = [scriptblock]::Create(($testPickFn.Extent.Text -replace 'function\s+Test-PickAddress', 'function Test-PickAddressReal')); . $testPickReal
function Get-ADUser {
	param($Filter, $LDAPFilter, $ResultSetSize, $Properties, $Identity, $ErrorAction)
	$script:ADUCalls++
	$script:ADUFilters.Add("$Filter$LDAPFilter")
	if ($script:ADUThrow) { throw 'the server is not operational' }
	if ("$Filter" -match "^(\w+)\s+-eq\s+'(.*)'$") {
		$field = $Matches[1].ToLower(); $val = ($Matches[2] -replace "''", "'").ToLower()
		if ($field -eq 'proxyaddresses') { $val = $val -replace '^smtp:', '' }   # key proxy hits by the bare address
		if ($script:ADU.ContainsKey("$field=$val")) { return @($script:ADU["$field=$val"]) }
	} elseif ("$LDAPFilter" -match '^\(anr=') {
		if ($script:ADU.ContainsKey('anr')) { return @($script:ADU['anr']) }
	}
	return @()
}
function RF { $script:ADU = @{}; $script:ADUFilters = [System.Collections.Generic.List[string]]::new(); $script:ADUCalls = 0; $script:ADUThrow = $false; $script:ModuleOk = $true; $script:PickCalls = 0; $script:AdPickModuleFailed = $false }

# ---- (d) a pasted email in several shapes resolves to the account via UPN/mail/proxy ----
Write-Host "(d) a pasted email (Outlook form, trailing ';', trailing/leading zero-width) finds the account; How='email'"
foreach ($paste in @('John Smith <jsmith@contoso.com>', 'jsmith@contoso.com;', "jsmith@contoso.com$([char]0x200B)", "$([char]0xFEFF)jsmith@contoso.com")) {
	RF
	# UPN differs (jsmith@corp.local), mail is empty, the proxy carries the pasted address -> found via proxy, How 'email'
	$script:ADU['proxyaddresses=jsmith@contoso.com'] = @(U2 'jsmith' 'J Smith' 'jsmith@corp.local' '' @('SMTP:jsmith@contoso.com'))
	$rows = @(Find-AdUsersForTerminatePick $paste)
	$pick = @($rows | Where-Object { $_.Sam -eq 'jsmith' })
	Assert ($pick.Count -eq 1 -and $pick[0].How -eq 'email' -and $pick[0].QueryAddress -eq 'jsmith@contoso.com') "(d) '$paste' -> a jsmith row, How email, QueryAddress cleaned" "rows=$(@($rows | ForEach-Object { $_.Sam + ':' + $_.How }) -join ',')"
}

# ---- (d2) username-only (sam = name part, address on no account) tags the row username-only, How='username' ----
Write-Host "(d2) the address on no account but sam=name part -> a username-only row"
RF
$script:ADU['userprincipalname=jsmith@contoso.com'] = @(); $script:ADU['mail=jsmith@contoso.com'] = @(); $script:ADU['proxyaddresses=jsmith@contoso.com'] = @()
$script:ADU['samaccountname=jsmith'] = @(U2 'jsmith' 'J Smith' 'jsmith@corp.local' '' @())
$rows = @(Find-AdUsersForTerminatePick 'jsmith@contoso.com')
$u = @($rows | Where-Object { $_.Sam -eq 'jsmith' })
Assert ($u.Count -eq 1 -and $u[0].How -eq 'username' -and $u[0].QueryAddress -eq 'jsmith@contoso.com' -and $u[0].Tag -eq '') "(d2) a username-only row: How username, no 'username only' label (v3.4.18)"
# the address ALSO on a different account -> both rows, the address match first
RF
$script:ADU['userprincipalname=jsmith@contoso.com'] = @(U2 'other' 'Someone Else' 'jsmith@contoso.com' '' @())
$script:ADU['mail=jsmith@contoso.com'] = @(); $script:ADU['proxyaddresses=jsmith@contoso.com'] = @()
$script:ADU['samaccountname=jsmith'] = @(U2 'jsmith' 'J Smith' 'jsmith@corp.local' '' @())
$rows = @(Find-AdUsersForTerminatePick 'jsmith@contoso.com')
Assert ($rows.Count -ge 2 -and $rows[0].How -eq 'email' -and $rows[0].Sam -eq 'other') "(d2) the verified address match is listed first"

# ---- (e) every exact filter is '-eq' with the quote doubled, ResultSetSize<=2; Test-PickAddress runs before each ----
Write-Host "(e) exact filters are -eq with '' doubling and ResultSetSize<=2; no -Identity/-LDAPFilter; PickAddress gated"
RF
$script:ADU["userprincipalname=o'brien@x.com"] = @(U2 'obrien' "O'Brien" "o'brien@x.com" '' @())
$rows = @(Find-AdUsersForTerminatePick "o'brien@x.com")
Assert (@($script:ADUFilters | Where-Object { $_ -eq "UserPrincipalName -eq 'o''brien@x.com'" }).Count -eq 1) "(e) the UPN filter doubles the quote" "filters=$($script:ADUFilters -join '|')"
Assert ($findFn.Extent.Text -notmatch '(?i)-Identity') "(e) the finder never uses -Identity"
Assert (@([regex]::Matches($findFn.Extent.Text, '(?i)-LDAPFilter')).Count -eq 1 -and $findFn.Extent.Text -match '(?i)-LDAPFilter\s+"\(anr=') "(e) the only -LDAPFilter is the escaped (anr=...) name query, never raw text"
Assert ($findFn.Extent.Text -notmatch '(?i)-Filter\s+\*') "(e) no '-Filter *' catch-all in the finder"
Assert ($findFn.Extent.Text -match '(?i)-ResultSetSize\s+2') "(e) the finder caps exact queries at ResultSetSize 2"
# exactly 6: once up front + once before each of the 5 exact queries (UPN, mail, proxy smtp:, proxy SMTP:, sam-of-name-part)
Assert ($script:PickCalls -eq 6) "(e) Test-PickAddress runs exactly 6 times (1 up front + 1 before each of the 5 exact queries)" "pickcalls=$($script:PickCalls)"

# ---- (e2) the allow-list: junk pastes make one info row and 0 Get-ADUser calls ----
Write-Host "(e2) junk email pastes -> one info row, 0 Get-ADUser calls"
foreach ($bad in @('a@x.com b@x.com', "a$([char]0x01)@x.com", "a$([char]0x200B)b@x.com", 'a b@x.com', 'a*@x.com', 'a\b@x.com', 'a(b@x.com', ('a' * 250 + '@x.com'))) {
	RF; $rows = @(Find-AdUsersForTerminatePick $bad)
	Assert ($rows.Count -eq 1 -and $rows[0].IsInfo -and $script:ADUCalls -eq 0) "(e2) '$([regex]::Escape($bad).Substring(0,[Math]::Min(18,$bad.Length)))...' -> 1 info row, 0 queries" "calls=$($script:ADUCalls) rows=$($rows.Count)"
}
RF; $rows = @(Find-AdUsersForTerminatePick "jo$([char]0x01)hn")   # a no-@ text with a control char
Assert ($rows.Count -eq 1 -and $rows[0].IsInfo -and $script:ADUCalls -eq 0) "(e2) a no-@ text with a control char -> info row, 0 queries"

# ---- (e3) parity: the extracted nested Test-UsableSam vs the new Test-AdSamUsable agree on a table ----
Write-Host "(e3) Test-AdSamUsable matches Resolve's nested Test-UsableSam byte-for-byte in behavior"
$nested = $resolveFn.Find({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'Test-UsableSam' }, $true)
Assert ($null -ne $nested) "(e3) the nested Test-UsableSam was found in Resolve"
. ([scriptblock]::Create($nested.Extent.Text))
$cases = @('', 'ok', ('a' * 21), ' lead', 'trail ', "ab$([char]0x01)cd", 'a@b', 'a"b', 'a/b', 'a\b', 'a[b', 'a]b', 'a:b', 'a;b', 'a|b', 'a=b', 'a,b', 'a+b', 'a*b', 'a?b', 'a<b', 'a>b', 'S-1-5-21-1-2-3', '{0d8f5a1b-1c2d-3e4f-5a6b-7c8d9e0f1a2b}', 'normal')
$mismatch = @($cases | Where-Object { [bool](Test-UsableSam $_) -ne [bool](Test-AdSamUsable $_) })
Assert ($mismatch.Count -eq 0) "(e3) the two agree on every case" "disagree=$($mismatch -join '|')"
Assert ($resolveFn.Extent.Text -eq $rtext) "(e3) Resolve-AdUserForTerminate was not edited"

# ---- (e4) an unrelated account from an address query is never tagged 'email' ----
Write-Host "(e4) an address query returning an unrelated account is dropped, never 'email'"
RF
$script:ADU['userprincipalname=jsmith@contoso.com'] = @(U2 'other' 'Someone' 'someone@else.com' 'someone@else.com' @())   # doesn't carry the address
$script:ADU['mail=jsmith@contoso.com'] = @(); $script:ADU['proxyaddresses=jsmith@contoso.com'] = @(); $script:ADU['samaccountname=jsmith'] = @()
$rows = @(Find-AdUsersForTerminatePick 'jsmith@contoso.com')
Assert (@($rows | Where-Object { $_.How -eq 'email' }).Count -eq 0) "(e4) no 'email' row for an account that lacks the address"
# proxy match is case-insensitive like AD
RF
$script:ADU['userprincipalname=jsmith@contoso.com'] = @(); $script:ADU['mail=jsmith@contoso.com'] = @()
$script:ADU['proxyaddresses=jsmith@contoso.com'] = @(U2 'jsmith' 'J' 'jsmith@corp.local' '' @('SMTP:JSMITH@CONTOSO.COM'))
$rows = @(Find-AdUsersForTerminatePick 'jsmith@contoso.com')
Assert (@($rows | Where-Object { $_.Sam -eq 'jsmith' -and $_.How -eq 'email' }).Count -eq 1) "(e4) a proxy address matches case-insensitively"

# ---- (e5) an address query that returns only an unrelated account -> the 'couldn't verify' info row ----
Write-Host "(e5) all address rows dropped -> 'Couldn't verify that email...' info, not 'No AD user found'"
RF
$script:ADU['userprincipalname=jsmith@contoso.com'] = @(U2 'other' 'Someone' 'someone@else.com' 'someone@else.com' @())
$script:ADU['mail=jsmith@contoso.com'] = @(); $script:ADU['proxyaddresses=jsmith@contoso.com'] = @(); $script:ADU['samaccountname=jsmith'] = @()
$rows = @(Find-AdUsersForTerminatePick 'jsmith@contoso.com')
Assert ($rows.Count -eq 1 -and $rows[0].IsInfo -and $rows[0].Reason -like "*verify that email*") "(e5) the info row says couldn't verify" "reason=$($rows[0].Reason)"

# ---- (h) a throwing Get-ADUser -> "Couldn't check AD" info (never "not found"); a failed module check is cached ----
Write-Host "(h) AD errors -> 'Couldn't check AD' info (both paths); a failed module check is cached (one import)"
RF; $script:ADUThrow = $true
$rows = @(Find-AdUsersForTerminatePick 'jsmith')          # username path
Assert ($rows.Count -eq 1 -and $rows[0].IsInfo -and $rows[0].Reason -like "Couldn't check AD*" -and $rows[0].Reason -notlike '*server is not operational*') "(h) a username-path throw -> 'Couldn't check AD', no raw text"
RF; $script:ADUThrow = $true
$rows = @(Find-AdUsersForTerminatePick 'jsmith@contoso.com')   # address path
Assert ($rows.Count -eq 1 -and $rows[0].IsInfo -and $rows[0].Reason -like "Couldn't check AD*") "(h) an address-path throw -> 'Couldn't check AD'"
# a no-hit username is "No AD user found", never an error
RF; $rows = @(Find-AdUsersForTerminatePick 'ghost')
Assert ($rows.Count -eq 1 -and $rows[0].IsInfo -and $rows[0].Reason -like '*No AD user found*') "(h) a real no-hit says 'No AD user found'"
# a cached module failure: three finder calls, one Test-ADModule import attempt
RF; $script:ModuleOk = $false; $script:ModuleChecks = 0
$null = Find-AdUsersForTerminatePick 'jsmith'; $null = Find-AdUsersForTerminatePick 'jsmith2'; $r3 = @(Find-AdUsersForTerminatePick 'jsmith3')
Assert ($script:ModuleChecks -eq 1) "(h) the failed module check is cached (checked once across three finder calls)" "checks=$($script:ModuleChecks)"
Assert ($r3.Count -eq 1 -and $r3[0].IsInfo -and $r3[0].Reason -like "*isn't available*") "(h) each call still returns the 'module isn't available' info row"
# under 2 chars -> empty (no list, never 'not found')
RF; $rows = @(Find-AdUsersForTerminatePick 'a')
Assert ($rows.Count -eq 0 -and $script:ADUCalls -eq 0) "(h) under 2 characters returns no rows and runs no query"

# ===================================================================================================
#  PART G - the real Confirm-YesNo -DefaultNo (test k) and the picker-return AST guards (test j)
# ===================================================================================================
Write-Host ""
Write-Host "PART G (v3.4.15): Confirm-YesNo -DefaultNo auto-answer, and the Enable-ADUserAutocomplete AST guards"
Remove-Item function:Confirm-YesNo -ErrorAction SilentlyContinue
function New-ConfirmDialog([string]$Title, [string]$Message, [string]$Icon) { throw 'New-ConfirmDialog must not run under SP_TEST' }
. ([scriptblock]::Create($confirmFn.Extent.Text))
$env:SP_TEST = '1'
$script:AutoConfirmAnswer = $null
Assert ((Confirm-YesNo 'T' 'M') -eq $true) "(k) without -DefaultNo the auto-answer stays Yes"
Assert ((Confirm-YesNo 'T' 'M' -DefaultNo) -eq $false) "(k) with -DefaultNo the auto-answer is No"
$script:AutoConfirmAnswer = $true
Assert ((Confirm-YesNo 'T' 'M' -DefaultNo) -eq $true) "(k) AutoConfirmAnswer overrides -DefaultNo when set"
$script:AutoConfirmAnswer = $null
Remove-Item env:SP_TEST -ErrorAction SilentlyContinue

# (k) AST: the only -DefaultNo caller is Terminate; (j) picker-return + param-default guards on Enable-ADUserAutocomplete
$enableFn = Fn $uiast 'Enable-ADUserAutocomplete'
Assert ($null -ne $enableFn) "(j) Enable-ADUserAutocomplete was found"
$termFn = Fn $s2ast 'Terminate-Disable-ADAndEmailAccounts'
$blockUserFn = Fn $s2ast 'Block-User'
$defaultNoCallers = @()
foreach ($f in @(@{N='Terminate';A=$termFn}, @{N='Block-User';A=$blockUserFn}, @{N='Enable';A=$enableFn})) {
	if ($f.A -and $f.A.Extent.Text -match '(?i)-DefaultNo') { $defaultNoCallers += $f.N }
}
Assert (($defaultNoCallers -contains 'Terminate') -and ($defaultNoCallers -notcontains 'Block-User')) "(k) the -DefaultNo caller is Terminate (not Block-User)"
# every new param of Enable-ADUserAutocomplete has a default; the only `return <value>` is inside if ($PassThru)
$enAst = $enableFn
$params = $enAst.Body.ParamBlock
if (-not $params) { $params = $enAst.Parameters }
$pp = if ($enAst.Body.ParamBlock) { $enAst.Body.ParamBlock.Parameters } else { $enAst.Parameters }
$noDefault = @($pp | Where-Object { $_.Name.VariablePath.UserPath -in @('OnPick','Finder','AlwaysOn','PassThru') -and -not $_.DefaultValue })
# switches legitimately have no DefaultValue node; only OnPick/Finder must carry one
$needDefault = @($pp | Where-Object { $_.Name.VariablePath.UserPath -in @('OnPick','Finder') -and -not $_.DefaultValue })
Assert ($needDefault.Count -eq 0) "(j) the new scriptblock params (OnPick/Finder) have defaults" "missing=$(@($needDefault | ForEach-Object { $_.Name.VariablePath.UserPath }) -join ',')"
$returns = $enableFn.FindAll({ param($a) $a -is [System.Management.Automation.Language.ReturnStatementAst] -and $a.Pipeline }, $true)
$badReturn = @($returns | Where-Object {
	$r = $_
	$inPassThru = $false
	$p = $r.Parent
	while ($p) {
		if ($p -is [System.Management.Automation.Language.IfStatementAst] -and ($p.Clauses[0].Item1.Extent.Text -match '(?i)\$PassThru')) { $inPassThru = $true; break }
		$p = $p.Parent
	}
	-not $inPassThru
})
Assert ($badReturn.Count -eq 0) "(j) the only 'return <value>' in Enable-ADUserAutocomplete is inside if (`$PassThru)" "bad=$($badReturn.Count)"

# ===================================================================================================
#  PART H - the -PassThru handle's deferred Open() (T1/T2), name-path escaping (T3), stale drop (f),
#  the real $choose (f2), one-stamp-writer AST (g), and the email-only mode pins.
# ===================================================================================================
Write-Host ""
Write-Host "PART H (v3.4.15 follow-up): Block opens the list with the REAL rows (deferred Open), + f/f2/g/modes"

# ---- T1: the deferred Open() keeps its rows/hint when WPF runs the action after Open has returned ----
Write-Host "(T1) the handle's Open() defers the real rows+hint (not an empty list)"
$ifBlock = @($enableFn.FindAll({ param($a) $a -is [System.Management.Automation.Language.IfStatementAst] -and ($a.Clauses[0].Item1.Extent.Text -match '(?i)\$PassThru') -and ($a.Extent.Text -match 'BeginInvoke') }, $true))[0]
Assert ($null -ne $ifBlock) "(T1) found the real 'if (`$PassThru) { ... }' block"
$ifInner = (($ifBlock.Clauses[0].Item2.Statements | ForEach-Object { $_.Extent.Text }) -join "`n") -replace '\[System\.Windows\.Threading\.DispatcherPriority\]::Input', '0'

# fakes: a TextBox whose Dispatcher queues the action and a Focus that counts; an $openList that records its args
function New-FakeTB {
	$q = [System.Collections.Generic.List[object]]::new()
	$disp = [pscustomobject]@{ Q = $q }; $disp | Add-Member ScriptMethod BeginInvoke { param($pri, $act) $this.Q.Add($act); return $null } -Force
	$tb = [pscustomobject]@{ Text = ''; CaretIndex = 0; FocusCount = 0; Dispatcher = $disp }
	$tb | Add-Member ScriptMethod Focus { $this.FocusCount++ } -Force
	return $tb
}
$script:OLrows = $null; $script:OLhint = $null; $script:OLcalls = 0
# NOTE: no .GetNewClosure() here - a closure would rebind $script: to its own module scope, so these writes
# must hit the real script scope the asserts read. (The deferred $cb still closes over THIS block as $ol.)
function New-OL { { param($rows, $hint) $script:OLcalls++; $script:OLrows = @($rows); $script:OLhint = "$hint" } }
# build a handle from an Open-method body, call Open from a helper that RETURNS, then run the queued action
function Run-DeferredOpen([string]$buildStatements) {
	$script:OLrows = $null; $script:OLhint = $null; $script:OLcalls = 0
	$tb = New-FakeTB; $popup = [pscustomobject]@{ IsOpen = $false }; $openList = New-OL
	$builder = [scriptblock]::Create("param(`$TextBox, `$openList, `$popup)`n$buildStatements")
	$handle = & $builder $tb $openList $popup
	$err = $null
	$caller = { param($h) $h.Open(@('r1', 'r2'), 'HINT') }   # a frame that returns before the action runs
	try { & $caller $handle } catch { $err = "$_" }
	$queued = $tb.Dispatcher.Q.Count
	if ($queued -ge 1) { try { $tb.Dispatcher.Q[0].Invoke() } catch { $err = "$_" } }
	return @{ Queued = $queued; Rows = $script:OLrows; Hint = $script:OLhint; Focus = $tb.FocusCount; Err = $err }
}
$rNew = Run-DeferredOpen $ifInner
Assert ($rNew.Queued -eq 1) "(T1) exactly one action was queued (the deferred path ran, not the catch)" "queued=$($rNew.Queued) err=$($rNew.Err)"
Assert (@($rNew.Rows).Count -eq 2 -and $rNew.Hint -eq 'HINT') "(T1) `$openList got the 2 real rows and the hint" "rows=$(@($rNew.Rows).Count) hint=$($rNew.Hint)"
Assert ($rNew.Focus -eq 1 -and -not $rNew.Err) "(T1) Focus ran once, no error"

# da9f16d's text: the [action] block is NOT a closure, so the rows are lost when the action runs later
$da9Body = @'
$handle = [pscustomobject]@{ Popup = $popup }
$handle | Add-Member -MemberType ScriptMethod -Name Open -Value {
	param($rows, $hint)
	try { $TextBox.Dispatcher.BeginInvoke(0, [action]{ & $openList $rows $hint; try { $TextBox.Focus() } catch {} }) | Out-Null }
	catch { & $openList $rows $hint }
}.GetNewClosure()
return $handle
'@
$rOld = Run-DeferredOpen $da9Body
Assert (@($rOld.Rows).Count -ne 2) "(T1) FAILS on da9f16d's text: the deferred action loses the rows" "rows=$(@($rOld.Rows).Count)"
Write-Host "    da9f16d result: queued=$($rOld.Queued) rows=$(@($rOld.Rows).Count) hint=[$($rOld.Hint)] focus=$($rOld.Focus)"

# the bare form: GetNewClosure on a block that still names $openList/$rows/$hint directly - report, do not assume
$bareBody = @'
$handle = [pscustomobject]@{ Popup = $popup }
$handle | Add-Member -MemberType ScriptMethod -Name Open -Value {
	param($rows, $hint)
	$cb = { & $openList $rows $hint; try { [void]$TextBox.Focus() } catch {} }.GetNewClosure()
	try { $TextBox.Dispatcher.BeginInvoke(0, [action]$cb) | Out-Null }
	catch { & $openList $rows $hint }
}.GetNewClosure()
return $handle
'@
$rBare = Run-DeferredOpen $bareBody
Write-Host "    bare-form (GetNewClosure naming `$rows/`$hint directly) result: queued=$($rBare.Queued) rows=$(@($rBare.Rows).Count) hint=[$($rBare.Hint)] focus=$($rBare.Focus)"

# ---- T2: a real WPF TextBox/Popup. Headless the Dispatcher can't be pumped reliably (no running frame / STA),
# and the Popup visual tree isn't realized without a window, so this is a SKIP; T1 proves the deferral logic
# headless, and the live popup is confirmed by a manual check in the app (Block with no pick -> the list shows). ----
Write-Host "  SKIP  (T2) real-WPF Open isn't practical in the headless runner; covered by T1 + a manual app check"

# ---- T3 (f2-escaping): the name path sends the escaped ANR filter, ResultSetSize 12 ----
Write-Host "(T3) the username path escapes \ * ( ) / into the (anr=...) filter, ResultSetSize 12"
RF
$script:ADU['anr'] = @()   # no hits; we only inspect the filter sent
$null = Find-AdUsersForTerminatePick 'a*)(uid=*'
$f1 = "$($script:ADUFilters[0])"
RF; $script:ADU['anr'] = @(); $null = Find-AdUsersForTerminatePick 'x\y/z'
$f2 = "$($script:ADUFilters[0])"
Assert ($f1 -eq '(anr=a\2a\29\28uid=\2a)') "(T3) 'a*)(uid=*' -> (anr=a\2a\29\28uid=\2a)" "got=$f1"
Assert ($f2 -eq '(anr=x\5cy\2fz)') "(T3) 'x\y/z' -> (anr=x\5cy\2fz)" "got=$f2"
Assert ($findFn.Extent.Text -match '(?i)-ResultSetSize\s+12') "(T3) the name query uses -ResultSetSize 12"

# ---- (f) stale search: the box text changes while the finder runs -> Show-AdPickList opens nothing ----
Write-Host "(f) a stale search (box changed during the finder) opens no list, sets no stamp, changes no label"
Remove-Item function:Find-AdUsersForTerminatePick -ErrorAction SilentlyContinue
ResetH; Set-SingleControls -ad $true -email $false -adText 'jo'
function Find-AdUsersForTerminatePick([string]$Text) { $script:FindCalls++; $script:adUserInput.Text = 'joh'; return @(@{ Name = 'X'; Sam = 'x'; IsInfo = $false; Pickable = $true; How = 'username'; QueryText = 'jo'; QueryAddress = ''; Tag = ''; Enabled = $true }) }
Show-AdPickList 'jo'
Assert ($script:OpenCalls -eq 0) "(f) a stale search opens no list"
Assert ($null -eq $script:adCtx.Stamp) "(f) a stale search sets no stamp"
Assert (-not (Has $script:Order 'label')) "(f) a stale search changes no label"

# ---- (f2) the REAL $choose: a stale row never picks, a current row picks once, info/non-pickable pick nothing ----
Write-Host "(f2) the real `$choose: stale row re-queries (0 OnPick); current row picks once; info/non-pickable pick nothing"
$chooseAsg = $enableFn.Find({ param($a) $a -is [System.Management.Automation.Language.AssignmentStatementAst] -and $a.Left.Extent.Text -eq '$choose' }, $true)
Assert ($null -ne $chooseAsg) "(f2) found the real `$choose assignment"
function Make-Choose($row, [string]$boxText) {
	$script:OnPickCount = 0; $script:TimerStops = 0; $script:TimerStarts = 0
	$list = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ DataContext = $row } }
	$popup = [pscustomobject]@{ IsOpen = $true }
	$timer = [pscustomobject]@{}; $timer | Add-Member ScriptMethod Stop { $script:TimerStops++ } -Force; $timer | Add-Member ScriptMethod Start { $script:TimerStarts++ } -Force
	$TextBox = [pscustomobject]@{ Text = $boxText; CaretIndex = 0 }; $TextBox | Add-Member ScriptMethod Focus { } -Force
	$state = [pscustomobject]@{ Suppress = $false }
	$picker = $true
	$OnPick = { param($r) $script:OnPickCount++; $script:PickedRow = $r }
	$runQuery = { }
	$mk = [scriptblock]::Create(($chooseAsg.Extent.Text) + "`n`$choose")
	return (. $mk)   # dot-source so GetNewClosure captures THESE fakes (same-scope, like the real function)
}
# a stale row (QueryText 'jo' != box 'joh')
$c = Make-Choose @{ QueryText = 'jo'; Sam = 'bob'; IsInfo = $false; Pickable = $true } 'joh'; & $c
Assert ($script:OnPickCount -eq 0 -and $script:TimerStarts -ge 1) "(f2) a stale row makes no OnPick and restarts the timer"
# a current row
$c = Make-Choose @{ QueryText = 'bob'; Sam = 'bob'; IsInfo = $false; Pickable = $true } 'bob'; & $c
Assert ($script:OnPickCount -eq 1 -and $script:TimerStops -ge 1 -and $script:PickedRow.Sam -eq 'bob') "(f2) a current row calls OnPick once and stops the timer"
# an info row / a non-pickable row
$c = Make-Choose @{ QueryText = 'bob'; Sam = ''; IsInfo = $true; Pickable = $false } 'bob'; & $c
Assert ($script:OnPickCount -eq 0) "(f2) an info row picks nothing"
$c = Make-Choose @{ QueryText = 'bob'; Sam = 'has space'; IsInfo = $false; Pickable = $false } 'bob'; & $c
Assert ($script:OnPickCount -eq 0) "(f2) a non-pickable row picks nothing"

# ---- (g) exactly one non-null stamp writer, inside OnAdUserPicked; no paste/lostfocus/tick/Invoke-AdLookup wiring ----
Write-Host "(g) Terminate has one non-null `$adCtx.Stamp writer (OnAdUserPicked); no paste-timer/lostfocus lookup"
$stampAsg = @($termFn.FindAll({ param($a) $a -is [System.Management.Automation.Language.AssignmentStatementAst] -and ($a.Left.Extent.Text -match '\$adCtx\.Stamp') }, $true))
$nonNull = @($stampAsg | Where-Object { $_.Right.Extent.Text.Trim() -ne '$null' })
Assert ($nonNull.Count -eq 1) "(g) exactly one non-null `$adCtx.Stamp assignment" "count=$($nonNull.Count)"
$inPicked = $false; $pp = $nonNull[0].Parent
while ($pp) { if ($pp -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $pp.Name -eq 'OnAdUserPicked') { $inPicked = $true; break }; $pp = $pp.Parent }
Assert $inPicked "(g) the one non-null stamp writer is inside OnAdUserPicked"
$tt = $termFn.Extent.Text
Assert ($tt -notmatch '(?i)Invoke-AdLookup') "(g) no Invoke-AdLookup in Terminate"
Assert ($tt -notmatch '(?i)AddPastingHandler' -and $tt -notmatch '(?i)Add_Tick') "(g) no paste-timer wiring in Terminate"
Assert ($tt -notmatch '(?i)Add_LostKeyboardFocus') "(g) no LostKeyboardFocus lookup wiring in Terminate"

# ---- modes: email-only needs no pick / no list / no Yes/No; AD-only bulk needs no pick either ----
Write-Host "(modes) email-only (single + bulk) runs the mailbox with no picker; AD-only bulk uses no picker"
Remove-Item function:Find-AdUsersForTerminatePick -ErrorAction SilentlyContinue
function Find-AdUsersForTerminatePick([string]$Text) { $script:FindCalls++; $script:Order.Add("find $("$Text".Trim())"); return @($script:FindRows) }
function Confirm-YesNo([string]$Title, [string]$Message, [string]$Icon = '', [switch]$DefaultNo) { $script:ConfirmCalls++; $script:Order.Add("confirm $Title"); return $script:ConfirmAnswer }
# single, AD unticked, email ticked, AD box empty, no pick
ResetH; Set-SingleControls -ad $false -email $true -adText ''
Fire $sbSingle
Assert ((@($script:Order | Where-Object { $_ -eq 'disable-oneemail bob@contoso.com' }).Count -eq 1)) "(modes) email-only disables the mailbox once"
Assert ($script:FindCalls -eq 0 -and $script:OpenCalls -eq 0 -and $script:ConfirmCalls -eq 0) "(modes) email-only: 0 finder, 0 list opens, 0 Confirm-YesNo"
# single, email-only, but a leftover mismatch stamp + a pasted email in the box: still no list / no Yes/No
ResetH; Set-SingleControls -ad $false -email $true -adText 'jsmith@contoso.com' -stamp @{ Text = 'x'; Sam = 'x'; Name = 'X'; EmailMismatch = $true; EnteredEmail = 'jsmith@contoso.com' }
Fire $sbSingle
Assert ((@($script:Order | Where-Object { $_ -eq 'disable-oneemail bob@contoso.com' }).Count -eq 1) -and $script:FindCalls -eq 0 -and $script:OpenCalls -eq 0 -and $script:ConfirmCalls -eq 0) "(modes) email-only ignores a leftover AD stamp (no list, no Yes/No)"

# bulk pins: build a small CSV and run $sbBulk under each tick combination
function Run-BulkMode([bool]$ad, [bool]$email) {
	$start = Get-Location
	$tmp = Join-Path ([IO.Path]::GetTempPath()) ('sps-modes-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
	New-Item -ItemType Directory -Path (Join-Path $tmp 'Templates') -Force | Out-Null
	New-Item -ItemType Directory -Path (Join-Path $tmp 'Logs') -Force | Out-Null
	@"
Username,Email
alice,alice@contoso.com
bob,
,carol@contoso.com
"@ | Out-File (Join-Path $tmp 'Templates\Terminate-Disable-ADAndEmailAccounts.csv') -Encoding UTF8
	Set-Location $tmp
	try {
		ResetH
		$script:ResolveMap = @{ 'alice' = @{ State = 'Found'; Sam = 'alice'; Message = 'Found' }; 'bob' = @{ State = 'Found'; Sam = 'bob'; Message = 'Found' } }
		$script:emailInput = [pscustomobject]@{ Text = '' }
		$script:blockEmailCheck = [pscustomobject]@{ IsChecked = $email }
		$script:blockAdCheck = [pscustomobject]@{ IsChecked = $ad }
		$script:addMembersCheck = [pscustomobject]@{ IsChecked = $false }
		$script:addAutoReplyCheck = [pscustomobject]@{ IsChecked = $false }
		$script:form = $script:TermWin
		$script:adCtx = [pscustomobject]@{ Stamp = $null; Suppress = $false; OpenTenant = $null }
		$script:LockedWindow = $null
		Fire $sbBulk
	}
	finally { Set-Location $start; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
Run-BulkMode -ad $false -email $true
Assert ((Has $script:Order 'disable-oneemail alice@contoso.com') -and (Has $script:Order 'disable-oneemail carol@contoso.com')) "(modes) email-only bulk disables each row's mailbox"
Assert (-not (Has $script:Order 'resolve') -and -not (Has $script:Order 'disable-onead') -and $script:OpenCalls -eq 0 -and $script:ConfirmCalls -eq 0) "(modes) email-only bulk: 0 Resolve, 0 Disable-OneAd, 0 list, 0 Yes/No"
Run-BulkMode -ad $true -email $false
Assert ((Has $script:Order 'disable-onead alice') -and -not (Has $script:Order 'disable-oneemail')) "(modes) AD-only bulk disables AD, runs no mailbox"
Assert ($script:OpenCalls -eq 0 -and $script:ConfirmCalls -eq 0) "(modes) AD-only bulk uses no picker and no Yes/No"

# ===================================================================================================
#  PART I - v3.4.18: the pure Test-TermEmailWarn; the Email-box auto-fill into the AD user box; a pasted
#  email in the AD user box; the L29 "a pick belongs to one email" rule; and the Block "Email doesn't
#  match" popup decided from the picked account's OWN addresses (no domain or sign-in logic).
# ===================================================================================================
Write-Host ""
Write-Host "PART I (v3.4.18): Test-TermEmailWarn + email->AD-user auto-fill + L29 pick-per-email + account-own-email warning"

# ---- (J1) the pure warn helper: warn only when the account has its OWN different email ----
Write-Host "(J1) Test-TermEmailWarn: own different email -> warn; equal / no-own-email -> no warn"
Assert ((Test-TermEmailWarn 'leaver@contoso.com' '' @()) -eq $false) "(J1) no own mail/proxy -> no warn"
Assert ((Test-TermEmailWarn 'leaver@contoso.com' 'leaver@contoso.com' @()) -eq $false) "(J1) mail equals the email -> no warn"
Assert ((Test-TermEmailWarn 'LEAVER@Contoso.com' '  leaver@contoso.com ' @()) -eq $false) "(J1) mail equals case/space-folded -> no warn"
Assert ((Test-TermEmailWarn 'leaver@contoso.com' '' @('SMTP:leaver@contoso.com')) -eq $false) "(J1) an smtp proxy equals the email -> no warn"
Assert ((Test-TermEmailWarn 'leaver@contoso.com' 'other@contoso.com' @()) -eq $true) "(J1) a different own mail -> warn"
Assert ((Test-TermEmailWarn 'leaver@contoso.com' '' @('smtp:other@contoso.com')) -eq $true) "(J1) a different own smtp proxy -> warn"
Assert ((Test-TermEmailWarn 'leaver@contoso.com' '' @('x500:/o=x', 'SIP:leaver@contoso.com')) -eq $false) "(J1) x500:/SIP: are not email -> no own email -> no warn"
Assert ((Test-TermEmailWarn '' 'other@contoso.com' @()) -eq $false) "(J1) no email to compare -> no warn"

# ---- (J2) Email box auto-fills the AD user box with the local part (which opens the dropdown via the picker) ----
Write-Host "(J2) a complete email in the Email box fills an empty AD user box with the local part"
ResetH; Set-SingleControls -ad $true -email $true -adText '' -emailText 'mjones@contoso.com'
OnEmailBoxChanged
Assert ($script:adUserInput.Text -eq 'mjones' -and $script:adCtx.AutoFilled -eq 'mjones') "(J2) an empty AD box is auto-filled with the local part"
$script:emailInput.Text = 'kpatel@contoso.com'; OnEmailBoxChanged
Assert ($script:adUserInput.Text -eq 'kpatel') "(J2) a new complete email replaces the earlier auto-fill"
ResetH; Set-SingleControls -ad $true -email $true -adText 'typedname' -emailText 'mjones@contoso.com'
OnEmailBoxChanged
Assert ($script:adUserInput.Text -eq 'typedname') "(J2) typed text is never overwritten by auto-fill"
ResetH; Set-SingleControls -ad $false -email $true -adText '' -emailText 'mjones@contoso.com'
OnEmailBoxChanged
Assert ($script:adUserInput.Text -eq '') "(J2) Block AD unticked -> no auto-fill"
$script:blockAdCheck.IsChecked = $true; OnEmailBoxChanged
Assert ($script:adUserInput.Text -eq 'mjones') "(J2) Block AD ticked again -> auto-fill runs"

# ---- (J3) an email pasted straight into the AD user box becomes the local part and is remembered ----
Write-Host "(J3) a complete email typed into the AD user box becomes the local part; PastedEmail is remembered until a plain edit"
ResetH; Set-SingleControls -ad $true -email $false -adText '' -emailText ''
$script:adUserInput.Text = 'dlee@contoso.com'; OnAdUserTextChanged
Assert ($script:adUserInput.Text -eq 'dlee' -and $script:adCtx.PastedEmail -eq 'dlee@contoso.com') "(J3) the AD box email becomes the local part, PastedEmail kept"
$script:adUserInput.Text = 'dlee2'; OnAdUserTextChanged
Assert ($script:adCtx.PastedEmail -eq '') "(J3) a plain edit clears PastedEmail"

# ---- (J4) exactly one match still opens the list and never auto-picks ----
Write-Host "(J4) one match opens the list; nothing is picked or stamped until the row is clicked"
ResetH; Set-SingleControls -ad $true -email $false -adText 'mjones'
$script:FindRows = @(@{ Name = 'M Jones'; Sam = 'mjones'; Upn = 'mjones@x'; Enabled = $true; How = 'username'; QueryText = 'mjones'; QueryAddress = ''; IsInfo = $false; Pickable = $true; Reason = ''; Tag = '' })
Show-AdPickList 'mjones'
Assert ($script:OpenCalls -eq 1 -and $null -eq $script:adCtx.Stamp) "(J4) one match opens the list and stamps nothing"

# ---- (J6) Block never asks when there's no email to compare (the account's own different mail is irrelevant then) ----
Write-Host "(J6) no email to compare -> no popup, Block disables once"
ResetH; $script:ResolveMap['mjones'] = (FoundRes 'mjones' 'other@contoso.com')
Set-SingleControls -ad $true -email $false -adText 'mjones' -emailText '' -stamp @{ Text = 'mjones'; Sam = 'mjones'; Name = 'M Jones' }
Fire $sbSingle
Assert ($script:ConfirmCalls -eq 0 -and (@($script:Order | Where-Object { $_ -eq 'disable-onead mjones' }).Count -eq 1)) "(J6) no email to compare -> no popup, disables once"

# ---- (E51) a pick belongs to one email (L29): changing or clearing the Email box clears the pick ----
Write-Host "(E51) pick A, then change the Email box to B -> the pick is cleared; Block opens the list and disables nothing"
ResetH; $script:ResolveMap['alice'] = (FoundRes 'alice')
Set-SingleControls -ad $true -email $false -adText 'alice' -emailText 'alice@contoso.com' -stamp @{ Text = 'alice'; Sam = 'alice'; Name = 'Alice' }
$script:emailInput.Text = 'bob@contoso.com'; OnEmailBoxChanged
Assert ($null -eq $script:adCtx.Stamp) "(E51) changing the Email box to a different address clears the pick"
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead') -and $script:OpenCalls -ge 1) "(E51) Block then opens the list and disables nothing"

Write-Host "(E51) pick A, then clear the Email box -> the pick is cleared; Block disables nothing"
ResetH; $script:ResolveMap['alice'] = (FoundRes 'alice')
Set-SingleControls -ad $true -email $false -adText 'alice' -emailText 'alice@contoso.com' -stamp @{ Text = 'alice'; Sam = 'alice'; Name = 'Alice' }
$script:emailInput.Text = ''; OnEmailBoxChanged
Assert ($null -eq $script:adCtx.Stamp) "(E51) clearing the Email box clears the pick"
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "(E51) Block disables nothing after the Email box is cleared"

Write-Host "(E51) belt-and-braces: a stamp picked for a different email is rejected at Block"
ResetH; $script:ResolveMap['alice'] = (FoundRes 'alice')
Set-SingleControls -ad $true -email $false -adText 'alice' -emailText 'bob@contoso.com' -stamp @{ Text = 'alice'; Sam = 'alice'; Name = 'Alice'; PickedForEmail = 'alice@contoso.com' }
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead') -and $null -eq $script:adCtx.Stamp -and $script:OpenCalls -ge 1) "(E51) a pick for a different email is cleared, the list opens, nothing disabled"

# ---- (E51-fill) after the Email box changes to B, the AD box follows only when it held the pick or the auto-fill ----
Write-Host "(E51-fill) the AD box follows the new email when it held the picked username or the auto-fill, not typed text"
ResetH; $script:ResolveMap['alice'] = (FoundRes 'alice')
Set-SingleControls -ad $true -email $false -adText 'alice' -emailText 'alice@contoso.com' -stamp @{ Text = 'alice'; Sam = 'alice'; Name = 'Alice' }
$script:emailInput.Text = 'bob@contoso.com'; OnEmailBoxChanged
Assert ($script:adUserInput.Text -eq 'bob') "(E51-fill) the box held the picked username 'alice' -> replaced by the new local part 'bob'"
ResetH; Set-SingleControls -ad $true -email $false -adText 'typedname' -emailText 'alice@contoso.com'
$script:emailInput.Text = 'bob@contoso.com'; OnEmailBoxChanged
Assert ($script:adUserInput.Text -eq 'typedname') "(E51-fill) typed text is not replaced when the email changes"

# ---- (E52) fail closed: a re-verify that returns a different account stops Block and clears the pick ----
Write-Host "(E52) a re-verify returning a different account stops Block, clears the pick, disables nothing"
ResetH; $script:ResolveMap['alice'] = @{ State = 'Found'; Sam = 'OTHER'; DisplayName = 'X'; ViaAddress = $false; Message = 'Found'; Mail = ''; ProxyAddresses = @() }
Set-SingleControls -ad $true -email $false -adText 'alice' -emailText 'alice@contoso.com' -stamp @{ Text = 'alice'; Sam = 'alice'; Name = 'Alice' }
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead') -and $null -eq $script:adCtx.Stamp) "(E52) a different re-verify account stops Block and clears the pick"

Write-Host ""
if ($script:Fail) { Write-Host "TERMINATE LOOKUP TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "TERMINATE LOOKUP TESTS: all passed" -ForegroundColor Green
exit 0
