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
$invokeLookupFn = Fn $s2ast 'Invoke-AdLookup'
$astSingle = HandlerAst $s2ast 'OnBlockButtonClick' 'Disable-OneEmail $email'
$astBulk = HandlerAst $s2ast 'OnDisableBulkButtonClick' 'Import-Csv $csv'
$astMember = Fn $s2ast 'OnTermAddMemberClick'
foreach ($p in @(@{N='Resolve-AdUserForTerminate';A=$resolveFn},@{N='Test-HarmlessMemberError';A=$harmlessFn},@{N='Disable-OneAd';A=$disableOneAdFn},@{N='Invoke-AutoReplyPrompt';A=$autoReplyFn},@{N='Invoke-AdLookup';A=$invokeLookupFn},@{N='OnBlockButtonClick single';A=$astSingle},@{N='OnDisableBulkButtonClick';A=$astBulk},@{N='OnTermAddMemberClick';A=$astMember})) {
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
function Show-LookupLabel($r) { $script:Order.Add("label $($r.State)") }
function Reset-LookupStamp { if ($script:adCtx) { $script:adCtx.Stamp = $null }; if ($script:adUserStatus) { $script:adUserStatus.Text = ''; $script:adUserStatus.Visibility = 'Collapsed' } }
function Resolve-AdUserForTerminate([string]$Text) { $t = "$Text".Trim(); $script:Order.Add("resolve $t"); if ($script:ResolveMap.ContainsKey($t)) { return $script:ResolveMap[$t] }; return @{ State = 'NotFound'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "No AD user with username $t" } }
function Disable-OneAd { param($username) $script:Order.Add("disable-onead $username") }
function Disable-OneEmail { param($email) $script:Order.Add("disable-oneemail $email"); Set-ItemStatus "${email}: removing MFA methods" }
function Set-ItemStatus { param($Text) $script:Order.Add("status: $Text") }
function Set-LoopProgress { param($Done, $Total, $Lo, $Hi) $v = $Lo + [int](($Hi - $Lo) * $Done / $Total); $script:Bar.Add([int]$v) }
function Step-Progress { param($Item, $Index, $Total) }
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
	$progressBar1.Value = 0
}
function Set-SingleControls([bool]$ad, [bool]$email, [string]$adText = 'bob', $stamp = $null, $openTenant = $null, [bool]$members = $false, [bool]$auto = $false) {
	$script:emailInput = [pscustomobject]@{ Text = 'bob@contoso.com' }
	$script:adUserInput = [pscustomobject]@{ Text = $adText }
	$script:blockEmailCheck = [pscustomobject]@{ IsChecked = $email }
	$script:blockAdCheck = [pscustomobject]@{ IsChecked = $ad }
	$script:addMembersCheck = [pscustomobject]@{ IsChecked = $members }
	$script:addAutoReplyCheck = [pscustomobject]@{ IsChecked = $auto }
	$script:form = $script:TermWin
	$script:adUserStatus = $null
	$script:adCtx = [pscustomobject]@{ Stamp = $stamp; Suppress = $false; OpenTenant = $openTenant }
}

# ---- (g) the confirm stamp two-click gate ----
Write-Host "(g) confirm stamp: no stamp -> lookup + label + stop (no disable); current stamp -> disable the sam"
ResetH; $script:ResolveMap['bob'] = @{ State = 'Found'; Sam = 'bob'; DisplayName = 'Bob'; ViaAddress = $false; Message = 'Found: Bob (bob)' }
Set-SingleControls -ad $true -email $false -adText 'bob'    # no stamp
Fire $sbSingle
Assert (Has $script:Order 'resolve bob') "first click runs the lookup"
Assert (Has $script:Order 'label Found') "first click shows the label"
Assert (-not (Has $script:Order 'disable-onead')) "first click disables NOTHING (click again)"
Assert ($script:adCtx.Stamp -and $script:adCtx.Stamp.Sam -eq 'bob') "a Found first click sets the stamp"

ResetH; $script:ResolveMap['bob'] = @{ State = 'Found'; Sam = 'bob'; DisplayName = 'Bob'; ViaAddress = $false; Message = 'Found: Bob (bob)' }
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob' }   # current stamp
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead bob' }).Count -eq 1) "a current, re-verified stamp disables the sam exactly once"

ResetH; $script:ResolveMap['bob'] = @{ State = 'Found'; Sam = 'OTHER'; DisplayName = 'X'; ViaAddress = $false; Message = 'Found: X (OTHER)' }
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'bob'; Sam = 'bob' }   # re-check returns a different sam
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "a re-check that returns a different sam disables nothing"
Assert ($null -eq $script:adCtx.Stamp) "the stale stamp is cleared"

ResetH   # email only, no stamp needed
Set-SingleControls -ad $false -email $true
Fire $sbSingle
Assert (-not (Has $script:Order 'resolve')) "Block email only never runs the AD lookup"
Assert (Has $script:Order 'disable-oneemail bob@contoso.com') "Block email only disables the mailbox with no stamp"

ResetH; $script:ResolveMap['bob'] = @{ State = 'Found'; Sam = 'bob'; DisplayName = 'Bob'; ViaAddress = $false; Message = 'Found: Bob (bob)' }
Set-SingleControls -ad $true -email $false -adText 'bob' -stamp @{ Text = 'STALE'; Sam = 'old' }   # stamp text != box
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "a stamp whose text != the box re-runs the lookup and stops"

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
function Disable-OneEmail { param($email) $script:Order.Add("disable-oneemail $email") }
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
function Disable-OneEmail { param($email) $script:Order.Add("disable-oneemail $email"); if ($script:DisEmailThrow) { throw 'email boom' } }
function Invoke-AddMemberPrompt { param($email, $BarFrom = -1, $BarTo = -1) return @{ Added = @(); Failed = @() } }
function Invoke-AutoReplyPrompt { param($email) return @{ State = 'Skipped'; Reason = '' } }
function Resolve-AdUserForTerminate([string]$Text) { $t = "$Text".Trim(); $script:Order.Add("resolve $t"); if ($script:ResolveMap.ContainsKey($t)) { return $script:ResolveMap[$t] }; return @{ State = 'NotFound'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "No AD user with username $t" } }
function Show-Notice([string]$Title, [string]$Message, [string]$Kind = 'Info') { $script:Order.Add("popup $Title"); if ($script:NoticeThrow) { throw 'notice boom' } }
function Test-ScriptRunBusy { param($ctl) return $false }
# clear only the transient logs, keeping $adCtx / $adUserInput / $ResolveMap so a second click sees the first click's state
function ClearLogs { $script:Order = [System.Collections.Generic.List[string]]::new(); $script:HostLog = [System.Collections.Generic.List[string]]::new(); $script:Bar = [System.Collections.Generic.List[int]]::new(); $script:LockLog = [System.Collections.Generic.List[string]]::new(); $script:Threw = $false; $script:LockThrow = $false; $progressBar1.Value = 0 }
function FoundRes($sam) { @{ State = 'Found'; Sam = $sam; DisplayName = "D $sam"; ViaAddress = $false; Message = "Found: D $sam ($sam)" } }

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
Assert (Has $script:Order 'resolve bob') "(va) the second click ran a fresh lookup"
Assert (Has $script:Order 'popup Check the name') "(va) the second click took the 'Check the name' path"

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

# ---- (vd) after the reset, a fresh two-click confirmation works again ----
Write-Host "(vd) after the reset, a fresh confirmation (click, then click again) disables once"
ResetH; $script:ResolveMap['bob'] = (FoundRes 'bob')
Set-SingleControls -ad $true -email $false -adText 'bob'   # no stamp
Fire $sbSingle
Assert (-not (Has $script:Order 'disable-onead')) "(vd) the first click only confirms, it disables nothing"
Assert ($script:adCtx.Stamp -and $script:adCtx.Stamp.Sam -eq 'bob') "(vd) the first click sets a fresh stamp"
ClearLogs
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead bob' }).Count -eq 1) "(vd) the second click disables once"
Assert ($null -eq $script:adCtx.Stamp) "(vd) that run clears the stamp again"

# ---- (ve) the bulk handler never touches the confirm stamp ----
Write-Host "(ve) the bulk handler never reads or writes the confirm stamp"
Assert ($astBulk.Extent.Text -notmatch '\$adCtx\.Stamp') "(ve) OnDisableBulkButtonClick makes 0 reads/writes of `$adCtx.Stamp"

# ---- (vf) C4 via the REAL Invoke-AdLookup: a Found pasted email becomes the username; a Mismatch leaves it ----
Write-Host "(vf) C4: a pasted email that resolves is rewritten to the sAMAccountName (not only ViaAddress)"
Remove-Item function:Resolve-AdUserForTerminate -ErrorAction SilentlyContinue
function Resolve-AdUserForTerminate([string]$Text) { $t = "$Text".Trim(); $script:Order.Add("resolve $t"); if ($script:ResolveMap.ContainsKey($t)) { return $script:ResolveMap[$t] }; return @{ State = 'NotFound'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "No AD user with username $t" } }
. ([scriptblock]::Create($invokeLookupFn.Extent.Text))
function Set-LookupControls([string]$boxText) {
	$script:Order = [System.Collections.Generic.List[string]]::new()
	$script:adUserInput = [pscustomobject]@{ Text = $boxText }
	$script:blockAdCheck = [pscustomobject]@{ IsChecked = $true }
	$script:adCtx = [pscustomobject]@{ Stamp = $null; Suppress = $false; OpenTenant = $null }
	$script:adUserStatus = $null
	$script:adLookupTimer = [pscustomobject]@{}
	$script:adLookupTimer | Add-Member ScriptMethod Stop { } -Force
	$script:adLookupTimer | Add-Member ScriptMethod Start { } -Force
}
# name part 'jsmith' Found directly (ViaAddress $false) - the old code would NOT have replaced the box
Set-LookupControls 'jsmith@contoso.com'
$script:ResolveMap = @{ 'jsmith@contoso.com' = @{ State = 'Found'; Sam = 'jsmith'; DisplayName = 'J Smith'; ViaAddress = $false; Message = 'Found: J Smith (jsmith)' } }
Invoke-AdLookup $true
Assert ($script:adUserInput.Text -eq 'jsmith') "(vf) a pasted email whose name part is Found becomes the sAMAccountName"
Assert ($script:adCtx.Stamp -and $script:adCtx.Stamp.Text -eq 'jsmith' -and $script:adCtx.Stamp.Sam -eq 'jsmith') "(vf) the stamp is the resolved username"
Assert (Has $script:Order 'label Found') "(vf) the label shows Found"
Set-LookupControls 'jsmith@contoso.com'
$script:ResolveMap = @{ 'jsmith@contoso.com' = @{ State = 'Mismatch'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = 'That username belongs to a different account' } }
Invoke-AdLookup $true
Assert ($script:adUserInput.Text -eq 'jsmith@contoso.com') "(vf) a Mismatch paste leaves the box unchanged"
Assert ($null -eq $script:adCtx.Stamp) "(vf) a Mismatch paste sets no stamp"

# ---- (vf2) C4 on the Block-click path: the first click rewrites the pasted email, the second click disables ----
Write-Host "(vf2) Block-click: the first click rewrites the pasted email; the second disables the username once"
ResetH
$script:ResolveMap = @{
	'jsmith@contoso.com' = @{ State = 'Found'; Sam = 'jsmith'; DisplayName = 'J Smith'; ViaAddress = $false; Message = 'Found: J Smith (jsmith)' }
	'jsmith'             = @{ State = 'Found'; Sam = 'jsmith'; DisplayName = 'J Smith'; ViaAddress = $false; Message = 'Found: J Smith (jsmith)' }
}
Set-SingleControls -ad $true -email $false -adText 'jsmith@contoso.com'   # no stamp
Fire $sbSingle
Assert ($script:adUserInput.Text -eq 'jsmith') "(vf2) the first click rewrites the pasted email to the username"
Assert ($script:adCtx.Stamp -and $script:adCtx.Stamp.Text -eq 'jsmith' -and $script:adCtx.Stamp.Sam -eq 'jsmith') "(vf2) the first click stamps the resolved username"
Assert (-not (Has $script:Order 'disable-onead')) "(vf2) the first click disables no AD account"
Assert (-not (Has $script:Order 'disable-oneemail')) "(vf2) the first click disables no mailbox"
ClearLogs
Fire $sbSingle
Assert (@($script:Order | Where-Object { $_ -eq 'disable-onead jsmith' }).Count -eq 1) "(vf2) the second click disables the resolved username once"

# ---- (vg) the real Invoke-AdLookup: LostFocus never stamps; a result for changed text is dropped ----
Write-Host "(vg) the real Invoke-AdLookup: LostFocus never stamps; a stale result (text changed mid-lookup) is dropped"
Set-LookupControls 'jsmith'
$script:ResolveMap = @{ 'jsmith' = @{ State = 'Found'; Sam = 'jsmith'; DisplayName = 'J'; ViaAddress = $false; Message = 'Found: J (jsmith)' } }
Invoke-AdLookup $false   # LostFocus
Assert ($null -eq $script:adCtx.Stamp) "(vg) a LostFocus Found sets no stamp"
Assert ($script:adUserInput.Text -eq 'jsmith') "(vg) LostFocus never changes the box"
Assert (Has $script:Order 'label Found') "(vg) LostFocus still shows the label"
Set-LookupControls 'jsmith'
Remove-Item function:Resolve-AdUserForTerminate -ErrorAction SilentlyContinue
function Resolve-AdUserForTerminate([string]$Text) { $script:adUserInput.Text = 'edited'; return @{ State = 'Found'; Sam = 'jsmith'; DisplayName = 'J'; ViaAddress = $false; Message = 'Found' } }
Invoke-AdLookup $true   # the box text changes WHILE the lookup runs
Assert (-not (Has $script:Order 'label')) "(vg) a result for text that changed mid-lookup shows no label"
Assert ($null -eq $script:adCtx.Stamp) "(vg) a stale result sets no stamp"
Assert ($script:adUserInput.Text -eq 'edited') "(vg) the box keeps the user's newer text"

Write-Host ""
if ($script:Fail) { Write-Host "TERMINATE LOOKUP TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "TERMINATE LOOKUP TESTS: all passed" -ForegroundColor Green
exit 0
