# CopyMembers.Tests.ps1 - drives the REAL "Copy members from..." backend (Get-SourceMembers,
# Select-DelegateEntries, Resolve-UsersByFilter, Get-CopyTenantStamp) loaded by AST from scripts1.ps1,
# with every Exchange/Graph cmdlet mocked. Plain PowerShell, no Pester, no module install, no tenant.
#   pwsh -NoProfile -File tests\CopyMembers.Tests.ps1
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}

$repo = Split-Path $PSScriptRoot -Parent
$s1 = Join-Path $repo 'src\scripts1.ps1'
$s1ast = [System.Management.Automation.Language.Parser]::ParseFile($s1, [ref]$null, [ref]$null)

# ---- load the real functions by AST at THIS scope ----
$wantS1 = 'Get-RecipientTypeName', 'Get-CopyTenantStamp', 'Select-DelegateEntries', 'Resolve-UsersByFilter', 'Get-SourceMembers'
$texts = @()
foreach ($fn in $s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($wantS1 -contains $fn.Name) { $texts += $fn.Extent.Text } }
. ([scriptblock]::Create($texts -join "`n`n"))

# ---- the CopyFromBtn and Add All script blocks (static UI checks only) ----
$copyBlockAst = $s1ast.Find({ param($a) $a -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and $a.Extent.Text -match 'Get-SourceMembers -Source' }, $true)
$addBlockAst = $s1ast.Find({ param($a) $a -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and $a.Extent.Text -match 'Get-EmailsFromText \$previewBox\.Text' }, $true)

# ---- module isolation: an unmocked Exchange/Graph name must FAIL, not autoload ----
Import-Module Microsoft.PowerShell.Utility -ErrorAction Stop
Import-Module Microsoft.PowerShell.Management -ErrorAction Stop
$PSModuleAutoLoadingPreference = 'None'

# ---- recording + mock state ----
$script:Calls = [System.Collections.Generic.List[string]]::new()
$script:Recips = @{}; $script:FaRows = @(); $script:SaRows = @(); $script:Members = @()
$script:Users = @(); $script:UG = $null; $script:UserFail = $false; $script:DomFail = $false
$script:Domains = @('contoso.com'); $script:Confirm = $true; $script:LastFilters = [System.Collections.Generic.List[string]]::new()

function script:LogCall([string]$N) { $script:Calls.Add($N) }
function Get-Recipient { param($Identity, $ErrorAction) LogCall "Get-Recipient"; if (-not $script:Recips.ContainsKey("$Identity")) { throw "recipient not found: $Identity" }; return $script:Recips["$Identity"] }
function Get-AcceptedDomain { param($ErrorAction) LogCall "Get-AcceptedDomain"; if ($script:DomFail) { throw 'cannot read domains' }; return @($script:Domains | ForEach-Object { [pscustomobject]@{ DomainName = $_ } }) }
function Get-EXOMailboxPermission { param($Identity, $ResultSize, $ErrorAction) LogCall "Get-EXOMailboxPermission rs=$ResultSize"; return $script:FaRows }
function Get-MailboxPermission { param($Identity, $ResultSize, $ErrorAction) LogCall "Get-MailboxPermission rs=$ResultSize"; return $script:FaRows }
function Get-RecipientPermission { param($Identity, $ResultSize, $ErrorAction) LogCall "Get-RecipientPermission rs=$ResultSize"; return $script:SaRows }
function Get-DistributionGroupMember { param($Identity, $ResultSize, $ErrorAction) LogCall "Get-DistributionGroupMember rs=$ResultSize"; return $script:Members }
function Get-UnifiedGroupLinks { param($Identity, $LinkType, $ResultSize, $ErrorAction) LogCall "Get-UnifiedGroupLinks rs=$ResultSize"; return $script:Members }
function Get-UnifiedGroup { param($Identity, $ErrorAction) LogCall "Get-UnifiedGroup"; return $script:UG }
function Get-User {
	param($Filter, $ErrorAction)
	LogCall "Get-User"; $script:LastFilters.Add("$Filter")
	if ($script:UserFail) { throw 'directory service unavailable' }
	$out = @()
	foreach ($u in $script:Users) {
		$up = ("$($u.UserPrincipalName)" -replace "'", "''"); $we = ("$($u.WindowsEmailAddress)" -replace "'", "''")
		if (("$Filter" -like "*'$up'*") -or ("$Filter" -like "*'$we'*")) { $out += $u }
	}
	return $out
}
function Confirm-YesNo([string]$Title, [string]$Message, [string]$Icon = '') { $script:Calls.Add("confirm $Title"); return $script:Confirm }

# every mocked name must resolve to a FUNCTION (not an autoloaded real cmdlet)
foreach ($n in 'Get-Recipient', 'Get-AcceptedDomain', 'Get-EXOMailboxPermission', 'Get-MailboxPermission', 'Get-RecipientPermission', 'Get-DistributionGroupMember', 'Get-UnifiedGroupLinks', 'Get-UnifiedGroup', 'Get-User', 'Confirm-YesNo') {
	$c = Get-Command $n -ErrorAction SilentlyContinue
	if (-not $c -or $c.CommandType -ne 'Function') { Write-Host "  FAIL  mock $n is not a Function" -ForegroundColor Red; exit 1 }
}

# ---- row/user builders ----
function Fa($User, [bool]$Inh = $false, [bool]$Deny = $false, $Rights = 'FullAccess') { [pscustomobject]@{ User = $User; AccessRights = $Rights; IsInherited = $Inh; Deny = $Deny } }
function Sa($Trustee, $Ctl = 'Allow', [bool]$Inh = $false, $Rights = 'SendAs') { [pscustomobject]@{ Trustee = $Trustee; AccessControlType = $Ctl; AccessRights = $Rights; IsInherited = $Inh } }
function Usr($Upn, $Smtp, $Det = 'UserMailbox', [bool]$Disabled = $false) { [pscustomobject]@{ UserPrincipalName = $Upn; WindowsEmailAddress = $Smtp; RecipientTypeDetails = $Det; AccountDisabled = $Disabled } }
function Mem($Smtp, $Det = 'UserMailbox', $Disp = '') { [pscustomobject]@{ PrimarySmtpAddress = $Smtp; RecipientTypeDetails = $Det; DisplayName = $Disp; Name = $Disp } }
function Rec($Det, $Disp = '') { [pscustomobject]@{ RecipientTypeDetails = $Det; DisplayName = $Disp } }

function Reset-State {
	$script:Calls = [System.Collections.Generic.List[string]]::new(); $script:LastFilters = [System.Collections.Generic.List[string]]::new()
	$script:Recips = @{}; $script:FaRows = @(); $script:SaRows = @(); $script:Members = @()
	$script:Users = @(); $script:UG = $null; $script:UserFail = $false; $script:DomFail = $false
	$script:Domains = @('contoso.com'); $script:Confirm = $true
}
function Emails($r) { @($r.Loaded | ForEach-Object { $_.Email }) }   # callers use $r.N for counts and -contains for membership (both survive the pipeline's 1-element unroll)
function TagOf($r, $email) { ($r.Loaded | Where-Object { $_.Email -eq $email } | Select-Object -First 1).Tag }
function WriteVerbCalls { @($script:Calls | Where-Object { $_ -match '^(Add|Set|Remove|New|Invoke|Enable|Disable|Update|Grant)-' }) }

# =====================================================================================
Write-Host "Get-SourceMembers / Select-DelegateEntries"

# ---- T1: shared mailbox, 'either' - FA-only, SA-only, both; labels + OneRight ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'Help Desk')
$script:FaRows = @((Fa 'amy@contoso.com'), (Fa 'both@contoso.com'))
$script:SaRows = @((Sa 'sa@contoso.com'), (Sa 'both@contoso.com'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'), (Usr 'sa@contoso.com' 'sa@contoso.com'), (Usr 'both@contoso.com' 'both@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'either' -TargetCount 1
Assert ($r.Ok -and $r.N -eq 3) "T1 either loads all 3" "N=$($r.N)"
Assert ((TagOf $r 'amy@contoso.com') -eq 'Full Access') "T1 FA-only label"
Assert ((TagOf $r 'sa@contoso.com') -eq 'Send As') "T1 SA-only label"
Assert ((TagOf $r 'both@contoso.com') -eq 'Full Access + Send As') "T1 both label"
Assert ($r.OneRight -eq 2) "T1 OneRight counts the two single-right people" "oneRight=$($r.OneRight)"
Assert ((WriteVerbCalls).Count -eq 0) "T1 no write-verb cmdlet was ever called" ((WriteVerbCalls) -join ',')
$allowed = @($script:Calls | Where-Object { $_ -notmatch '^confirm ' } | ForEach-Object { ($_ -split ' ')[0] } | Select-Object -Unique)
$okNames = 'Get-Recipient', 'Get-AcceptedDomain', 'Get-EXOMailboxPermission', 'Get-MailboxPermission', 'Get-RecipientPermission', 'Get-DistributionGroupMember', 'Get-UnifiedGroupLinks', 'Get-UnifiedGroup', 'Get-User'
Assert (@($allowed | Where-Object { $okNames -notcontains $_ }).Count -eq 0) "T1 only allow-listed cmdlets called" ($allowed -join ',')

# ---- which=both / full / sendas ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD')
$script:FaRows = @((Fa 'amy@contoso.com'), (Fa 'both@contoso.com'))
$script:SaRows = @((Sa 'sa@contoso.com'), (Sa 'both@contoso.com'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'), (Usr 'sa@contoso.com' 'sa@contoso.com'), (Usr 'both@contoso.com' 'both@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'both'
Assert ($r.N -eq 1 -and ((Emails $r) -contains 'both@contoso.com') -and $r.OneRight -eq 0) "which=both -> only the person with both, OneRight 0"
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'amy@contoso.com'), (Fa 'both@contoso.com')); $script:SaRows = @((Sa 'sa@contoso.com'), (Sa 'both@contoso.com'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'), (Usr 'sa@contoso.com' 'sa@contoso.com'), (Usr 'both@contoso.com' 'both@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert ($r.N -eq 2 -and ((Emails $r) -contains 'amy@contoso.com') -and ((Emails $r) -contains 'both@contoso.com') -and ((@($script:Calls | Where-Object { $_ -like 'Get-RecipientPermission*' }).Count) -eq 0)) "which=full -> FA holders only, Send As never read"
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'amy@contoso.com')); $script:SaRows = @((Sa 'sa@contoso.com'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'), (Usr 'sa@contoso.com' 'sa@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'sendas'
Assert ($r.N -eq 1 -and ((Emails $r) -contains 'sa@contoso.com') -and ((@($script:Calls | Where-Object { $_ -like 'Get-EXOMailboxPermission*' }).Count) -eq 0)) "which=sendas -> SA holders only, Full Access never read"

# ---- default Which is 'either' ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'amy@contoso.com')); $script:SaRows = @((Sa 'sa@contoso.com'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'), (Usr 'sa@contoso.com' 'sa@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com'
Assert ($r.N -eq 2) "default Which=either loads FA and SA holders"

# ---- Allow vs Deny, inherited, SELF/S-1 orphans dropped & counted (Select-DelegateEntries) ----
$rows = @((Fa 'keep@contoso.com'), (Fa 'den@contoso.com' $false $true), (Fa 'inh@contoso.com' $true), (Fa 'NT AUTHORITY\SELF'), (Fa 'S-1-5-21-1'), (Fa 'S-1-12-1-2'), (Fa 'GroupName'))
$sel = Select-DelegateEntries -Rows $rows -Kind FullAccess
Assert (@($sel.Keep).Count -eq 1 -and $sel.Keep[0] -eq 'keep@contoso.com') "Deny + inherited + SELF + SID + bare-name all dropped from Keep"
Assert ($sel.Orphan -eq 2) "both S-1-5 and S-1-12 counted as orphan" "orphan=$($sel.Orphan)"
Assert (@($sel.NoAt).Count -eq 1 -and $sel.NoAt[0] -eq 'GroupName') "a bare name (no @) goes to NoAt, never Keep"
$selSa = Select-DelegateEntries -Rows @((Sa 'ok@contoso.com'), (Sa 'deny@contoso.com' 'Deny'), (Sa 'inh@contoso.com' 'Allow' $true)) -Kind SendAs
Assert (@($selSa.Keep).Count -eq 1 -and $selSa.Keep[0] -eq 'ok@contoso.com') "Send As: non-Allow and inherited dropped"

# ---- orphan surfaced on a full run (mailbox) ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'amy@contoso.com'), (Fa 'S-1-5-21-9'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert ($r.N -eq 1 -and $r.Orphan -eq 1) "full run: the orphan SID is counted, not loaded"

# ---- guest / contact / mail user / outside-domain excluded ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD')
$script:FaRows = @((Fa 'good@contoso.com'), (Fa 'guest@contoso.com'), (Fa 'contact@contoso.com'), (Fa 'mu@contoso.com'), (Fa 'far@partner.co'))
$script:Users = @(
	(Usr 'good@contoso.com' 'good@contoso.com' 'UserMailbox'),
	(Usr 'guest@contoso.com' 'guest@contoso.com' 'GuestMailUser'),
	(Usr 'contact@contoso.com' 'contact@contoso.com' 'MailContact'),
	(Usr 'mu@contoso.com' 'mu@contoso.com' 'MailUser'),
	(Usr 'far@partner.co' 'far@partner.co' 'UserMailbox'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert ($r.N -eq 1 -and ((Emails $r) -contains 'good@contoso.com')) "guest/contact/mailuser/outside-domain all excluded" "N=$($r.N) emails=[$((Emails $r) -join ',')]"
Assert ($r.NotCopied -eq 4) "the four excluded are counted as not copied" "notCopied=$($r.NotCopied)"

# ---- non-user mailbox flagged in the line note ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'ops@contoso.com')); $script:SaRows = @((Sa 'ops@contoso.com'))
$script:Users = @((Usr 'ops@contoso.com' 'ops@contoso.com' 'SharedMailbox'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'either'
Assert ((TagOf $r 'ops@contoso.com') -eq 'Full Access + Send As - shared mailbox') "a non-user mailbox trustee is flagged in its tag" "tag=$(TagOf $r 'ops@contoso.com')"

# ---- mailbox trustee with no Get-User match -> "couldn't confirm", not loaded ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'ghost@contoso.com'))
$script:Users = @()
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert ($r.N -eq 0 -and $r.Excluded.Contains("couldn't confirm who this is")) "mailbox trustee that won't resolve is not loaded, flagged couldn't-confirm"

# ---- primary-SMTP dedupe, including a different-case UPN ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'Amy@contoso.com'), (Fa 'amy@contoso.com'))
$script:Users = @((Usr 'Amy@contoso.com' 'amy@contoso.com'), (Usr 'amy@contoso.com' 'amy@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert ($r.N -eq 1) "same primary SMTP from a different-case UPN is loaded once" "N=$($r.N)"

# ---- target in the source is skipped ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'amy@contoso.com'), (Fa 'inlist@contoso.com'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'), (Usr 'inlist@contoso.com' 'inlist@contoso.com'))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full' -Skip @('inlist@contoso.com')
Assert ($r.N -eq 1 -and ((Emails $r) -contains 'amy@contoso.com')) "a person who is also a target is skipped"

# ---- disabled excluded + named ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'live@contoso.com'), (Fa 'dead@contoso.com'))
$script:Users = @((Usr 'live@contoso.com' 'live@contoso.com'), (Usr 'dead@contoso.com' 'dead@contoso.com' 'UserMailbox' $true))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert ($r.N -eq 1 -and $r.Excluded.Contains('sign-in is disabled') -and ($r.Excluded['sign-in is disabled'] -contains 'dead@contoso.com')) "a disabled account is excluded and named"

# ---- apostrophe in a UPN is escaped in the filter ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa "o'brien@contoso.com"))
$script:Users = @((Usr "o'brien@contoso.com" "o'brien@contoso.com"))
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert (($script:LastFilters -join ' ') -like "*o''brien@contoso.com*" -and $r.N -eq 1) "an apostrophe in a UPN is doubled for the OData filter"

# ---- a value with a double-quote is not filtered on -> couldn't confirm ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'weird"name@contoso.com'))
$script:Users = @()
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert ($r.N -eq 0 -and $r.Excluded.Contains("couldn't confirm who this is")) "a trustee with a double-quote is never filtered on, flagged couldn't-confirm"

# ---- -ResultSize Max+1 is used on the permission reads ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:FaRows = @((Fa 'amy@contoso.com')); $script:SaRows = @((Sa 'amy@contoso.com'))
$script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'))
$null = Get-SourceMembers -Source 'hd@contoso.com' -Which 'either'
Assert (($script:Calls | Where-Object { $_ -eq 'Get-EXOMailboxPermission rs=1001' }).Count -eq 1 -and ($script:Calls | Where-Object { $_ -eq 'Get-RecipientPermission rs=1001' }).Count -eq 1) "permission reads pass ResultSize = Max+1 (1001)"

# ---- >1000 people -> refused, nothing loaded ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD')
$script:FaRows = @(1..1001 | ForEach-Object { Fa "p$_@contoso.com" })
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert (-not $r.Ok -and $r.Note -match 'too big') ">1000 people refused, nothing loaded"

# ---- size confirm: >50 loaded with No -> nothing; Yes -> loads ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD')
$script:FaRows = @(1..60 | ForEach-Object { Fa "p$_@contoso.com" })
$script:Users = @(1..60 | ForEach-Object { Usr "p$_@contoso.com" "p$_@contoso.com" })
$script:Confirm = $false
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full' -TargetCount 1 -WarnPeople 50 -WarnPairs 500
Assert (-not $r.Ok) ">50 with No loads nothing (never a partial load)"
$script:Confirm = $true; $script:Calls = [System.Collections.Generic.List[string]]::new()
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full' -TargetCount 1 -WarnPeople 50 -WarnPairs 500
Assert ($r.Ok -and $r.N -eq 60 -and ($script:Calls | Where-Object { $_ -like 'confirm Large load*' }).Count -eq 1) ">50 with Yes loads all 60 after the Large-load confirm"

# ---- pairs gate: 10 people x 60 targets > 500 triggers the confirm ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD')
$script:FaRows = @(1..10 | ForEach-Object { Fa "q$_@contoso.com" })
$script:Users = @(1..10 | ForEach-Object { Usr "q$_@contoso.com" "q$_@contoso.com" })
$script:Confirm = $false
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full' -TargetCount 60 -WarnPeople 50 -WarnPairs 500
Assert (-not $r.Ok) "10 people x 60 targets (>500 pairs) triggers the size confirm; No loads nothing"

# ---- distribution list members, sign-in checked via WindowsEmailAddress ----
Reset-State
$script:Recips['dl@contoso.com'] = (Rec 'MailUniversalDistributionGroup' 'Sales DL')
$script:Members = @((Mem 'a@contoso.com'), (Mem 'b@contoso.com'), (Mem 'nested@contoso.com' 'MailUniversalDistributionGroup' 'Nested'))
$script:Users = @((Usr 'a@contoso.com' 'a@contoso.com'), (Usr 'b@contoso.com' 'b@contoso.com'))
$r = Get-SourceMembers -Source 'dl@contoso.com'
Assert ($r.Ok -and $r.N -eq 2 -and (Emails $r) -contains 'a@contoso.com') "distribution list loads its user members"
Assert ($r.Excluded.Contains('a group inside this one (members not expanded)')) "a nested group is listed, never expanded"
Assert (($script:Calls | Where-Object { $_ -like 'Get-DistributionGroupMember rs=1001' }).Count -eq 1) "list read uses ResultSize = Max+1"
Assert ((TagOf $r 'a@contoso.com') -eq '') "a list member's line has no rights tag"

# ---- list member: Get-User no-match / chunk throw -> loaded with 'sign-in status not checked' ----
Reset-State
$script:Recips['dl@contoso.com'] = (Rec 'MailUniversalDistributionGroup' 'DL'); $script:Members = @((Mem 'a@contoso.com'))
$script:Users = @(); $script:UserFail = $true
$r = Get-SourceMembers -Source 'dl@contoso.com'
Assert ($r.Ok -and $r.N -eq 1 -and (TagOf $r 'a@contoso.com') -eq 'sign-in status not checked' -and $r.NotChecked -eq 1) "a list member is kept when sign-in can't be checked, tagged + counted"

# ---- Microsoft 365 group: M comes from GroupMemberCount ----
Reset-State
$script:Recips['team@contoso.com'] = (Rec 'GroupMailbox' 'Team')
$script:Members = @((Mem 'a@contoso.com'), (Mem 'b@contoso.com'))
$script:Users = @((Usr 'a@contoso.com' 'a@contoso.com'), (Usr 'b@contoso.com' 'b@contoso.com'))
$script:UG = [pscustomobject]@{ GroupMemberCount = 9 }
$r = Get-SourceMembers -Source 'team@contoso.com'
Assert ($r.Ok -and $r.N -eq 2 -and $r.M -eq 9 -and ($script:Calls -contains 'Get-UnifiedGroupLinks rs=1001')) "M365 group loads members; M = GroupMemberCount"

# ---- list too big -> refused ----
Reset-State
$script:Recips['dl@contoso.com'] = (Rec 'MailUniversalDistributionGroup' 'DL')
$script:Members = @(1..1001 | ForEach-Object { Mem "m$_@contoso.com" })
$r = Get-SourceMembers -Source 'dl@contoso.com'
Assert (-not $r.Ok -and $r.Note -match 'too big') "a list with >1000 members is refused"

# ---- dynamic distribution list refused ----
Reset-State
$script:Recips['dyn@contoso.com'] = (Rec 'DynamicDistributionGroup' 'All Staff')
$r = Get-SourceMembers -Source 'dyn@contoso.com'
Assert (-not $r.Ok -and $r.Note -match 'computed by a rule') "a dynamic distribution list is refused"

# ---- a plain person / other type refused ----
Reset-State
$script:Recips['pub@contoso.com'] = (Rec 'PublicFolder' 'PF')
$r = Get-SourceMembers -Source 'pub@contoso.com'
Assert (-not $r.Ok -and $r.Note -match 'only a shared mailbox') "an unsupported recipient type is refused plainly"

# ---- personal mailbox: confirm No -> nothing; Yes -> loads ----
Reset-State
$script:Recips['bob@contoso.com'] = (Rec 'UserMailbox' 'Bob'); $script:FaRows = @((Fa 'amy@contoso.com')); $script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'))
$script:Confirm = $false
$r = Get-SourceMembers -Source 'bob@contoso.com' -Which 'full'
Assert (-not $r.Ok -and ($script:Calls | Where-Object { $_ -like 'confirm Personal mailbox*' }).Count -eq 1) "personal mailbox asks first; No loads nothing"
Reset-State
$script:Recips['bob@contoso.com'] = (Rec 'UserMailbox' 'Bob'); $script:FaRows = @((Fa 'amy@contoso.com')); $script:Users = @((Usr 'amy@contoso.com' 'amy@contoso.com'))
$script:Confirm = $true
$r = Get-SourceMembers -Source 'bob@contoso.com' -Which 'full'
Assert ($r.Ok -and $r.N -eq 1 -and $r.SourceType -eq "user's mailbox") "personal mailbox: Yes copies who has access"

# ---- zero / two recipients refused ----
Reset-State
$script:Recips['two@contoso.com'] = @((Rec 'SharedMailbox' 'A'), (Rec 'SharedMailbox' 'B'))
$r = Get-SourceMembers -Source 'two@contoso.com'
Assert (-not $r.Ok -and $r.Note -match 'matched 2 recipients') "an ambiguous (2-match) source is refused"
Reset-State
$r = Get-SourceMembers -Source 'missing@contoso.com'
Assert (-not $r.Ok -and $r.Note -match "Couldn't find") "a source that resolves to nothing is refused"

# ---- no domains / domain read error -> nothing loaded ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:DomFail = $true
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert (-not $r.Ok -and $r.Note -match "domains") "a domain read error loads nothing"
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD'); $script:Domains = @()
$r = Get-SourceMembers -Source 'hd@contoso.com' -Which 'full'
Assert (-not $r.Ok -and $r.Note -match "domains") "no accepted domains loads nothing"

# ---- a permission read that throws bubbles up (handler converts to 'nothing loaded') ----
Reset-State
$script:Recips['hd@contoso.com'] = (Rec 'SharedMailbox' 'HD')
function Get-EXOMailboxPermission { param($Identity, $ResultSize, $ErrorAction) throw 'service unavailable' }
$threw = $false
try { Get-SourceMembers -Source 'hd@contoso.com' -Which 'full' } catch { $threw = $true }
Assert $threw "a throwing permission read propagates (the CopyFromBtn handler catches it)"
function Get-EXOMailboxPermission { param($Identity, $ResultSize, $ErrorAction) LogCall "Get-EXOMailboxPermission rs=$ResultSize"; return $script:FaRows }

# =====================================================================================
Write-Host "Get-CopyTenantStamp + static UI guards"

# ---- Get-CopyTenantStamp reflects the live script scope ----
function Get-AcTenantKey { return $script:Tk }
$script:Tk = 'tid|org|me@contoso.com'; $script:ActiveTenant = [pscustomobject]@{ name = 'Contoso' }; $script:TenantSwitching = $false
$st = Get-CopyTenantStamp
Assert ($st.Key -eq 'tid|org|me@contoso.com' -and $st.Active -eq 'Contoso' -and $st.Switching -eq $false) "Get-CopyTenantStamp reads Key, Active, Switching from script scope"
$script:TenantSwitching = $true
Assert ((Get-CopyTenantStamp).Switching -eq $true) "Get-CopyTenantStamp sees a switch in progress"
$script:TenantSwitching = $false

# ---- the CopyFromBtn block: tenant-guarded, counts-only console, add-not-replace default ----
$cb = if ($copyBlockAst) { $copyBlockAst.Extent.Text } else { '' }
Assert ($cb -match 'Get-CopyTenantStamp' -and $cb -match 'Tenant changed while loading') "CopyFromBtn stamps the tenant at T0 and re-checks at T1"
Assert ($cb -match 'Lock-ScriptWindow \$win' -and $cb -match 'Unlock-ScriptWindow') "CopyFromBtn locks the window and unlocks in a finally"
Assert ($cb -notmatch 'Reset-Throughput' -and $cb -notmatch 'Complete-Progress') "CopyFromBtn never touches the throughput/complete progress readout"
Assert ($cb -match "load people: source=" -and $cb -notmatch 'Write-Host.*\$_\.Email') "the load-people console line is counts-only (no address/name)"
Assert ($cb -match 'No = add to them' -and $cb -match 'TrimEnd\(\) \+' ) "closing the Replace question ADDS, never destroys the typed list"

# ---- the Add All block: refuses + clears a list whose tenant changed since copy ----
$ab = if ($addBlockAst) { $addBlockAst.Extent.Text } else { '' }
Assert ($ab -match '\$copyState' -and $ab -match 'Get-CopyTenantStamp' -and $ab -match '\$pasteBox\.Text = ''''') "Add All compares the copy stamp and clears PasteInput on a tenant change"
Assert ($ab -match 'load them again') "Add All tells the user to load the people again"

# =====================================================================================
Write-Host 'Rename + (i) tooltips + docs (commit A)'

# ---- pull the $copyBlock XAML here-string (the add-only load section) by AST ----
$cbXaml = ($s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $a.Value -match 'CopyFromInfo' }, $true) | Select-Object -First 1).Value
Assert ([bool]$cbXaml) "found the add-only load-section XAML here-string"

# parse it as XML wrapped with the WPF presentation + x namespaces
$ns = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'"
$xmlOk = $true
try { [xml]$cx = "<sp $ns>`n$cbXaml`n</sp>" } catch { $xmlOk = $false }
Assert $xmlOk "the load section parses as XML under the WPF + x namespaces"
$nodes = if ($xmlOk) { @($cx.SelectNodes('//*')) } else { @() }
function NodeByName($name) { $nodes | Where-Object { $_.GetAttribute('x:Name') -eq $name } | Select-Object -First 1 }

# both (i) icons exist with the right glyph + help cursor
$info1 = NodeByName 'CopyFromInfo'; $info2 = NodeByName 'CopyFromWhichInfo'
Assert ([bool]$info1 -and [bool]$info2) "both (i) icons (CopyFromInfo, CopyFromWhichInfo) exist"
Assert ($info1 -and $info1.GetAttribute('Cursor') -eq 'Help' -and $info1.GetAttribute('Text') -eq ([char]0xEA88).ToString()) "header icon uses the info glyph and a Help cursor"
Assert ($info2 -and $info2.GetAttribute('ToolTipService.ShowDuration') -eq '30000' -and $info2.GetAttribute('ToolTipService.InitialShowDelay') -eq '200') "dropdown icon sets the long ShowDuration + short InitialShowDelay"

# tooltips equal the exact A3 text (after trimming)
$ttHeader = @'
Load people from a mailbox or group... only READS. Type a shared mailbox, distribution list or Microsoft 365 group, then click the button: its people's email addresses are put in the paste box below so you can review them and delete anyone. Nothing is changed on the source, and nothing is added anywhere until you press Add All. Nested groups, guests, contacts, disabled accounts and addresses outside your tenant's domains are left out and listed under Not loaded. To give someone the same access as one existing person, use Copy access from a user... instead (a button on the Add Mailbox Member screen).
'@
$ttWhich = @'
For Load people from a mailbox or group..., this is used only when the source is a shared mailbox. For a distribution list or Microsoft 365 group this dropdown is ignored. It picks who to load, based on who has direct access to that mailbox: either Full Access or Send As (default) = anyone with at least one of them; both = only people with both; Full Access = only people who can open the mailbox; Send As = only people who can send as it. This only reads the access list. Note: Add All gives everyone loaded Full Access, Send As and Outlook auto-mapping on each shared mailbox target, even if they had only one right at the source.
'@
Assert ($info1 -and $info1.GetAttribute('ToolTip').Trim() -eq $ttHeader.Trim()) "header tooltip is exactly the A3 text"
Assert ($info2 -and $info2.GetAttribute('ToolTip').Trim() -eq $ttWhich.Trim()) "dropdown tooltip is exactly the A3 text"
# no short forms of the long type names
foreach ($tt in @($ttHeader, $ttWhich)) {
	$short = ($tt -match '\bM365\b') -or ($tt -match '\bDLs?\b') -or ($tt -match '\bdistro\b') -or ($tt -match 'Microsoft365')
	Assert (-not $short) "no short form of distribution list / Microsoft 365 group in a tooltip"
}

# the icon x:Names appear ONLY inside the load section, nowhere else in scripts1.ps1
$s1Text = Get-Content $s1 -Raw
foreach ($nm in 'CopyFromInfo', 'CopyFromWhichInfo') {
	$inFile = ([regex]::Matches($s1Text, [regex]::Escape($nm))).Count
	$inBlock = ([regex]::Matches($cbXaml, [regex]::Escape($nm))).Count
	Assert ($inBlock -ge 1 -and $inFile -eq $inBlock) "$nm appears only inside the load section ($inFile in file, $inBlock in block)"
}

# structure: first child is the heading Grid (old leading Divider gone); button + expander renamed
if ($xmlOk) {
	$first = $cx.DocumentElement.ChildNodes | Where-Object { $_.NodeType -eq 'Element' } | Select-Object -First 1
	Assert ($first -and $first.LocalName -eq 'Grid') "first child of the load section is the heading Grid (no leading Divider)"
}
$btn = $nodes | Where-Object { $_.LocalName -eq 'Button' -and $_.GetAttribute('x:Name') -eq 'CopyFromBtn' } | Select-Object -First 1
Assert ($btn -and $btn.GetAttribute('Content') -eq 'Load people from a mailbox or group...') "the button Content is the new name"
$exp = $nodes | Where-Object { $_.LocalName -eq 'Expander' } | Select-Object -First 1
Assert ($exp -and $exp.GetAttribute('Header') -eq 'Not loaded') "the Not-loaded expander header is renamed"

# no visible string (Text/Content/Header/ToolTip) still says the old phrases ('copy from' excludes x:Names)
$visible = @()
foreach ($n in $nodes) { foreach ($a in 'Text', 'Content', 'Header', 'ToolTip') { $v = $n.GetAttribute($a); if ($v) { $visible += $v } } }
$vis = ($visible -join ' || ')
Assert ($vis -notmatch '(?i)Copy members from' -and $vis -notmatch '(?i)Not copied' -and $vis -notmatch '(?i)copy from ') "no visible string says 'Copy members from', 'Not copied' or 'copy from'"

# the load section sits BEFORE the PasteInput grid in the dialog body, and only exists in add mode
$body = ($s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.ExpandableStringExpressionAst] -and $a.Value -match 'PasteInput' }, $true) | Select-Object -First 1).Extent.Text
Assert ([bool]$body -and $body.IndexOf('$copyBlock') -ge 0 -and $body.IndexOf('$copyBlock') -lt $body.IndexOf('PasteInput')) "the load section is placed before the PasteInput grid"
$fn = ($s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'New-PasteMembersDialog' }, $true) | Select-Object -First 1).Extent.Text
Assert ($fn -match "(?s)\`$copyBlock = ''[^\n]*\n\s*\`$rightsBlock = ''[^\n]*\n\s*if \(-not \`$isRemove\) \{\s*\n\s*\`$copyBlock = @'") "the load section is assigned only inside 'if (-not `$isRemove)' (absent in remove mode)"

# ---- docs: in-app help rows, README paragraph, no 'straight away', CLAUDE.md rule, scripts2 comment ----
$helpExact = 'In Paste List, "Load people from a mailbox or group..." loads the people of a shared mailbox, distribution list or Microsoft 365 group into the paste box so you can review them first. It only reads - nothing changes until you press Add All. For a shared mailbox the dropdown picks who to load (Full Access or Send As, both, only Full Access, only Send As). Add All gives everyone Full Access, Send As and Outlook auto-mapping on a shared mailbox target, or adds them as members of a list or group. Hover the (i) icons for details. To give someone the same access as one existing person, use Copy access from a user... on the Add Mailbox Member screen instead.'
$mainText = Get-Content (Join-Path $repo 'MainGUI.ps1') -Raw
$readmeText = Get-Content (Join-Path $repo 'README.md') -Raw
$claudeText = Get-Content (Join-Path $repo 'CLAUDE.md') -Raw
$s2Text = Get-Content (Join-Path $repo 'src\scripts2.ps1') -Raw
Assert (([regex]::Matches($mainText, [regex]::Escape($helpExact))).Count -ge 3) "the exact Load-people Steps entry is in all three Add help rows"
Assert ($readmeText -match [regex]::Escape($helpExact)) "the exact Load-people paragraph is in the README"
Assert ($mainText -notmatch 'straight away' -and $readmeText -notmatch 'straight away') "Terminate help + README no longer say 'straight away'"
Assert (([regex]::Matches($claudeText, [regex]::Escape("update that script's in-app instructions to match"))).Count -eq 1) "the CLAUDE.md docs-rule bullet is present exactly once"
Assert ($s2Text -notmatch 'once a lookup CONFIRMED') "scripts2.ps1 no longer has the stale v3.4.13 comment"

# =====================================================================================
Write-Host 'Paste List instructions placement (add mode: between the Load section and the paste box)'

# Build the REAL dialog body for each mode: load New-PasteMembersDialog by AST and capture the
# -BodyXaml it hands to New-StyledDialog (mocked to record it and stop before any WPF / FindName).
# This checks the built child order per mode, not just the order of lines in the source.
$pmdAst = ($s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq 'New-PasteMembersDialog' }, $true) | Select-Object -First 1)
Assert ([bool]$pmdAst) "found New-PasteMembersDialog by AST"
. ([scriptblock]::Create($pmdAst.Extent.Text))
$script:CapturedBody = $null
function New-StyledDialog { param($Title, $Icon, $BodyXaml) $script:CapturedBody = $BodyXaml; throw 'STOP_AFTER_BODY' }
function Get-PasteBody([string]$Action) {
	$script:CapturedBody = $null
	try { New-PasteMembersDialog -Action $Action | Out-Null } catch { if ($_.Exception.Message -ne 'STOP_AFTER_BODY') { throw } }
	return $script:CapturedBody
}
$nsWpf = "xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'"
function Get-BodyKids([string]$body) {
	[xml]$doc = "<root $nsWpf>`n$body`n</root>"
	$outer   = $doc.DocumentElement.ChildNodes | Where-Object { $_.LocalName -eq 'StackPanel' } | Select-Object -First 1
	$border  = $outer.ChildNodes  | Where-Object { $_.LocalName -eq 'Border' }    | Select-Object -First 1
	$content = $border.ChildNodes | Where-Object { $_.LocalName -eq 'StackPanel' } | Select-Object -First 1
	return @($content.ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
}
function IdxWhere($kids, [scriptblock]$pred) { for ($i = 0; $i -lt $kids.Count; $i++) { if (& $pred $kids[$i]) { return $i } }; return -1 }
function IsText($n, [string]$t) { $n.LocalName -eq 'TextBlock' -and $n.GetAttribute('Text') -eq $t }
function IsDivider($n)          { $n.LocalName -eq 'Border' -and $n.GetAttribute('Style') -eq '{DynamicResource Divider}' }
function HasPasteInput($n)       { $n.LocalName -eq 'Grid' -and $n.OuterXml -match 'PasteInput' }

$hintText  = 'Top = the PEOPLE. Bottom = WHERE they go.'
$addStep1  = 'STEP 1 - WHO to add (the people): load them from a mailbox or group, or paste their emails or any text containing them'
$remStep1  = 'STEP 1 - WHO to remove (the people): paste their emails or any text containing them'
$pasteLine = '- or paste or type the people here -'

# ---- ADD mode: Load controls, Divider, hint, STEP 1, "- or paste...", then the PasteInput grid ----
$addKids = Get-BodyKids (Get-PasteBody 'add')
$aDiv   = IdxWhere $addKids { param($n) IsDivider $n }
$aHint  = IdxWhere $addKids { param($n) IsText $n $hintText }
$aStep  = IdxWhere $addKids { param($n) IsText $n $addStep1 }
$aPaste = IdxWhere $addKids { param($n) IsText $n $pasteLine }
$aPI    = IdxWhere $addKids { param($n) HasPasteInput $n }
Assert ($aDiv -ge 0 -and $aHint -ge 0 -and $aStep -ge 0 -and $aPaste -ge 0 -and $aPI -ge 0) "add mode: all placement anchors are present" "div=$aDiv hint=$aHint step=$aStep paste=$aPaste pi=$aPI"
Assert ($aDiv -lt $aHint)   "add mode: the Divider comes before the hint line"
Assert ($aHint -lt $aStep)  "add mode: the hint line comes before the STEP 1 line"
Assert ($aStep -lt $aPaste) "add mode: the STEP 1 line comes before the '- or paste...' line"
Assert (($aPI - $aPaste) -eq 1) "add mode: the '- or paste...' line is directly above the PasteInput grid"
Assert ($aHint -gt 0 -and (IsDivider $addKids[$aHint - 1])) "add mode: the Divider is directly above the hint line"
$aBtn = IdxWhere $addKids { param($n) $n.GetAttribute('x:Name') -eq 'CopyFromBtn' }
Assert ($aBtn -ge 0 -and $aBtn -lt $aHint) "add mode: the Load section (its button) sits above the instructions"

# ---- REMOVE mode: hint, STEP 1, then the PasteInput grid - no Divider, no '- or paste...' before it ----
$remBody = Get-PasteBody 'remove'
$remKids = Get-BodyKids $remBody
$rHint = IdxWhere $remKids { param($n) IsText $n $hintText }
$rStep = IdxWhere $remKids { param($n) IsText $n $remStep1 }
$rPI   = IdxWhere $remKids { param($n) HasPasteInput $n }
Assert ($rHint -eq 0) "remove mode: the hint line is the first child" "rHint=$rHint"
Assert ($rStep -eq 1) "remove mode: the STEP 1 line is the second child" "rStep=$rStep"
Assert ($rPI -eq 2)   "remove mode: the PasteInput grid is the third child" "rPI=$rPI"
$remHead = @($remKids[0..($rPI - 1)])
Assert (-not ($remHead | Where-Object { IsDivider $_ })) "remove mode: no Divider sits before the PasteInput grid"
Assert ($remBody -notmatch [regex]::Escape($pasteLine)) "remove mode: the '- or paste...' line is absent"

# ---- texts unchanged; each instruction line appears exactly once per mode; styles + margins kept ----
Assert ((@($addKids | Where-Object { IsText $_ $hintText })).Count -eq 1) "add mode: the hint line appears exactly once"
Assert ((@($addKids | Where-Object { IsText $_ $addStep1 })).Count -eq 1) "add mode: the STEP 1 line appears exactly once"
Assert ((@($remKids | Where-Object { IsText $_ $hintText })).Count -eq 1) "remove mode: the hint line appears exactly once"
Assert ((@($remKids | Where-Object { IsText $_ $remStep1 })).Count -eq 1) "remove mode: the STEP 1 line appears exactly once"
$hintNode = $addKids[$aHint]; $stepNode = $addKids[$aStep]
Assert ($hintNode.GetAttribute('Style') -eq '{DynamicResource Dim}' -and $hintNode.GetAttribute('TextWrapping') -eq 'Wrap' -and $hintNode.GetAttribute('Margin') -eq '0,0,0,8') "add mode: the hint line keeps its Style, TextWrapping and Margin"
Assert ($stepNode.GetAttribute('Style') -eq '{DynamicResource Dim}' -and $stepNode.GetAttribute('TextWrapping') -eq 'Wrap' -and $stepNode.GetAttribute('Margin') -eq '0,0,0,4') "add mode: the STEP 1 line keeps its Style, TextWrapping and Margin"

Write-Host ""
if ($script:Fail) { Write-Host "COPY MEMBERS TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "COPY MEMBERS TESTS: all passed" -ForegroundColor Green
exit 0
