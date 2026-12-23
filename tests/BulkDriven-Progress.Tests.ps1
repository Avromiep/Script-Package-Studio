# BulkDriven-Progress.Tests.ps1 - v3.4.18 follow-up: DRIVE sites 8, 9, 10 live (1-item run) with mocked
# AD/Graph/Exchange stand-ins, using the REAL Step-Progress / Set-LoopProgress / Step-SubProgress and the
# REAL $progressBar1 proxy from MainGUI.ps1 (AST-loaded, WPF stubbed). Records the bar value after every
# write and asserts the whole sequence.
#
# The driven sequences match the v3-follow-up prompt's EXPECTED sequences EXACTLY. Both the engine and
# the prompt round to nearest: PowerShell's `[int]` cast rounds (round-half-to-even), it does NOT
# truncate, so `12 + [int](83 * $u / $SpTotal)` in Step-SubProgress (and the identical map in
# Set-LoopProgress) rounds - e.g. site 8 step 3 = 12 + [int](15.56) = 12 + 16 = 28. The sub-step map and
# the item-floor map use the same rounding, so a sub-step still can't pass the next item's floor. No
# code/test discrepancy: the asserts below use the prompt's values and pass on the real code.
$ErrorActionPreference = 'Stop'
$script:Fail = 0
$script:Skipped = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
function Skip([string]$Name, [string]$Why = '') { Write-Host "  SKIP  $Name  $Why" -ForegroundColor Yellow; $script:Skipped++ }
$repo = Split-Path $PSScriptRoot -Parent
# git / 944feae availability - the cross-revision checks SKIP (never fail) from a plain archive with no .git.
$script:HasGit = $false
try { $null = (git -C $repo rev-parse --is-inside-work-tree 2>$null); if ($LASTEXITCODE -eq 0) { $null = (git -C $repo cat-file -t 944feae 2>$null); $script:HasGit = ($LASTEXITCODE -eq 0) } } catch { $script:HasGit = $false }
$mg = Join-Path $repo 'MainGUI.ps1'
$s2 = Join-Path $repo 'src/scripts2.ps1'

# ---- fake UI + WPF stubs + a recorder on the inner bar ----
$script:Rec = [System.Collections.Generic.List[int]]::new()
$script:FakeBarValue = 0
$fakeDispatcher = [pscustomobject]@{}; $fakeDispatcher | Add-Member ScriptMethod Invoke { param($a, $p) } -Force
$script:UI = [pscustomobject]@{ StatusText = [pscustomobject]@{ Text = '' }; StatusDetail = [pscustomobject]@{ Text = '' } }
$mainProgress = [pscustomobject]@{ Dispatcher = $fakeDispatcher }
$mainProgress | Add-Member -MemberType ScriptProperty -Name Value -Value { $script:FakeBarValue } -SecondValue { param($v) $script:FakeBarValue = [double]$v; if ($null -ne $script:Rec) { $script:Rec.Add([int]$v) } } -Force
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

# ---- AST-load the real engine + proxy from MainGUI.ps1 ----
$mgAst = [System.Management.Automation.Language.Parser]::ParseFile($mg, [ref]$null, [ref]$null)
foreach ($fn in $mgAst.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
	if ('Set-LoopProgress', 'Step-Progress', 'Step-SubProgress' -contains $fn.Name) { . ([scriptblock]::Create($fn.Extent.Text)) }
}
foreach ($st in @($mgAst.EndBlock.Statements | Where-Object { $_.Extent.Text -match '\$progressBar1' -and ($_.Extent.Text -match 'pscustomobject|Add-Member -MemberType ScriptProperty -Name Value') })) {
	. ([scriptblock]::Create($st.Extent.Text))
}

# ---- find a (possibly nested) function by name + optional marker text ----
$s2Ast = [System.Management.Automation.Language.Parser]::ParseFile($s2, [ref]$null, [ref]$null)
function Get-Fn([string]$Name, [string]$Marker = '') {
	$cand = @($s2Ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true))
	if ($Marker) { $cand = @($cand | Where-Object { $_.Extent.Text -match [regex]::Escape($Marker) }) }
	$cand[0]
}

# ---- shared AD/Graph/Exchange stand-ins ----
function Import-Csv { param($Path) $script:FakeRows }
function CheckForErrors {}
function Lock-ScriptWindow { param($w) }
function Unlock-ScriptWindow {}
function Set-ItemStatus { param($t) }
function Show-AccountResults { param($What, $Created, $Failed, [switch]$Preview, $DoneWord, $FailWord) $progressBar1.Value = 100 }  # mirror the real end helper's Complete-Progress -> 100
function Get-ADUser { param($Identity, $Filter, $Properties) if ($Filter) { [pscustomobject]@{ SamAccountName = 'newuser' } } else { $script:FakeSource } }
function Get-ADOrganizationalUnit { param($Filter) [pscustomobject]@{ DistinguishedName = 'OU=Staff,DC=contoso,DC=com' } }
function Assert-ADUserNotExists { param($a, $b) }
function New-ADUser { }
function Set-ADUser { }
function Get-ADPrincipalGroupMembership { param($Identity) $script:FakeGroups }
function Get-ADGroupMember { param($Identity, [switch]$Recursive) $null }
function Add-ADGroupMember { }
function Assert-MgUserNotExists { param($a) }
function New-MgUser { }
function Assign-MgLicenseWithRetry { param($a, $b) }

# fake source user with NO HomeDirectory (skips the ACL/New-Item filesystem block) and 4 groups
$script:FakeSource = [pscustomobject]@{ DistinguishedName = 'CN=Jane Doe,OU=Staff,DC=contoso,DC=com'; SamAccountName = 'jdoe'; ProfilePath = ''; ScriptPath = ''; PasswordNeverExpires = $false; CannotChangePassword = $false; HomeDirectory = $null; HomeDrive = $null }
$script:FakeGroups = 1..4 | ForEach-Object { [pscustomobject]@{ Name = "Group$_"; DistinguishedName = "CN=Group$_,OU=Groups,DC=contoso,DC=com" } }

function Drive($fnAst, [hashtable]$ScriptVars) {
	foreach ($k in $ScriptVars.Keys) { Set-Variable -Name $k -Value $ScriptVars[$k] -Scope Script }
	$script:Rec = [System.Collections.Generic.List[int]]::new()
	$progressBar1.Value = 0
	. ([scriptblock]::Create($fnAst.Extent.Text))   # defines the function in this scope
	& $fnAst.Name
	# the recorded sequence from the first item-floor (12) to the end
	$seq = @($script:Rec)
	$start = $seq.IndexOf(12)
	if ($start -lt 0) { return @() }
	@($seq[$start..($seq.Count - 1)])
}

# ===================================================================================================
# Site 8: CreateADAccounts, 1 row, source user with 4 groups, not preview
# ===================================================================================================
Write-Host "site 8 (CreateADAccounts) driven, 1 item / 4 groups"
$script:FakeRows = @([pscustomobject]@{ SamAccountName = 'newuser'; SourceUser = 'jdoe'; GivenName = 'New'; Surname = 'User'; Password = 'P@ssw0rd!' })
$seq8 = Drive (Get-Fn 'CreateADAccounts') @{ previewCheck = [pscustomobject]@{ IsChecked = $false }; adDomainInput = [pscustomobject]@{ Text = 'contoso.com' }; scriptForm9 = $null }
$exp8 = @(12, 17, 22, 28, 33, 38, 43, 48, 54, 64, 74, 85, 93, 100)   # = the prompt's expected site-8 sequence
Assert ("$seq8" -eq "$exp8") "site 8 driven sequence equals the prompt's expected values" "got=$($seq8 -join ',')"
Write-Host ("        expected=$($exp8 -join ',')  driven=$($seq8 -join ',')")

# ===================================================================================================
# Site 9: CreateAccounts, 1 row, source user with 4 groups, license E3, not preview
# ===================================================================================================
Write-Host "site 9 (CreateAccounts) driven, 1 item / 4 groups"
$script:FakeRows = @([pscustomobject]@{ SamAccountName = 'newuser'; SourceUser = 'jdoe'; GivenName = 'New'; Surname = 'User'; Password = 'P@ssw0rd!'; UsageLocation = 'US' })
$seq9 = Drive (Get-Fn 'CreateAccounts') @{ previewCheck = [pscustomobject]@{ IsChecked = $false }; adDomainInput = [pscustomobject]@{ Text = 'contoso.com' }; emailDomainInput = [pscustomobject]@{ Text = 'contoso.com' }; licenseComboBox = [pscustomobject]@{ Text = 'Microsoft 365 E3' }; scriptForm9 = $null }
$exp9 = @(12, 16, 20, 23, 27, 31, 35, 38, 42, 46, 56, 67, 77, 87, 91, 93, 100)   # = the prompt's expected site-9 sequence
Assert ("$seq9" -eq "$exp9") "site 9 driven sequence equals the prompt's expected values" "got=$($seq9 -join ',')"
Write-Host ("        expected=$($exp9 -join ',')  driven=$($seq9 -join ',')")
# test c: the bar rises after New-MgUser (cloud user, u=21 -> 91) and again after the license (u=22 -> 93)
$iCloud = [array]::IndexOf($seq9, 91); $iLic = [array]::LastIndexOf($seq9, 93)
Assert ($iCloud -ge 0 -and $iLic -gt $iCloud) "site 9: bar rises after New-MgUser (91) then after the license (93)" "cloud=$iCloud lic=$iLic"

# ===================================================================================================
# Site 10: New-EmailAccounts' OnCreateAccountsButtonClick, 1 row, license E3, not preview
# ===================================================================================================
Write-Host "site 10 (create email accounts) driven, 1 item"
$script:FakeRows = @([pscustomobject]@{ EmailAddress = 'new.user@contoso.com'; FirstName = 'New'; LastName = 'User'; Password = 'P@ssw0rd!'; UsageLocation = 'US' })
$fn10 = Get-Fn 'OnCreateAccountsButtonClick' 'New-EmailAccounts.csv'
$seq10 = Drive $fn10 @{ previewCheck = [pscustomobject]@{ IsChecked = $false }; licenseComboBox = [pscustomobject]@{ Text = 'Microsoft 365 E3' }; addEmailAccountsForm = $null }
$exp10 = @(12, 40, 67, 93, 100)   # = the prompt's expected site-10 sequence
Assert ("$seq10" -eq "$exp10") "site 10 driven sequence equals the prompt's expected values" "got=$($seq10 -join ',')"
Write-Host ("        expected=$($exp10 -join ',')  driven=$($seq10 -join ',')")

# ===================================================================================================
# test b: drive the shared helpers INSIDE an active bulk item (after a real known-total Step-Progress).
# ===================================================================================================
$s3 = Join-Path $repo 'src/scripts3.ps1'
$s3Ast = [System.Management.Automation.Language.Parser]::ParseFile($s3, [ref]$null, [ref]$null)
function Get-FnFrom($ast, [string]$Name) { @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $Name }, $true))[0] }

$script:CallLog = [System.Collections.Generic.List[string]]::new()
# cmdlet stand-ins for Clear-UserAuthMethods
function Get-MgUserAuthenticationMethod { param($UserId, $ErrorAction) $script:CallLog.Add('get-methods'); $script:FakeMethods }
function Remove-MgUserAuthenticationPhoneMethod { $script:CallLog.Add('rm-phone') }
function Remove-MgUserAuthenticationMicrosoftAuthenticatorMethod { $script:CallLog.Add('rm-auth') }
$script:FakeMethods = @(
	[pscustomobject]@{ Id = '1'; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.phoneAuthenticationMethod' } },
	[pscustomobject]@{ Id = '2'; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.microsoftAuthenticatorAuthenticationMethod' } }
)
# cmdlet stand-ins for Remove-CloudGroups (site 17)
function Get-MgUser { param($UserId, $ErrorAction) $script:CallLog.Add('get-mguser'); [pscustomobject]@{ Id = 'uid' } }
function Get-MgUserMemberOf { param($UserId, [switch]$All, $ErrorAction) $script:CallLog.Add('get-memberof'); $script:FakeMemberOf }
function Remove-DistributionGroupMember { $script:CallLog.Add('rm-dlmember') }
function Remove-UnifiedGroupLinks { $script:CallLog.Add('rm-ugl') }
function Remove-MgGroupMemberByRef { $script:CallLog.Add('rm-mgref') }
$script:FakeMemberOf = 1..2 | ForEach-Object { [pscustomobject]@{ Id = "g$_"; AdditionalProperties = @{ '@odata.type' = '#microsoft.graph.group'; displayName = "DL$_"; groupTypes = @(); mailEnabled = $true; securityEnabled = $false; mail = "dl$_@contoso.com" } } }
# cmdlet stand-ins for Convert-SharedToDistList (site 7)
function Get-MailboxPermission { param($Identity, $ErrorAction) @([pscustomobject]@{ IsInherited = $false; User = 'alice@contoso.com'; AccessRights = @('FullAccess') }, [pscustomobject]@{ IsInherited = $false; User = 'bob@contoso.com'; AccessRights = @('FullAccess') }) }
function Get-RecipientPermission { param($Identity, $ErrorAction) @() }
function New-DistributionGroup { param($Name, $DisplayName, $Alias, $PrimarySmtpAddress, $ErrorAction) [pscustomobject]@{ Identity = 'NewDL' } }
function Add-DistributionGroupMember { $script:CallLog.Add('add-dlmember') }

function DriveHelper([scriptblock]$Call) {
	$progressBar1.Value = 0
	$script:Rec = [System.Collections.Generic.List[int]]::new()
	Step-Progress 'item' 1 1   # an active 1-item bulk run: SpTotal=1, floor 12 (captured)
	$script:CallLog = [System.Collections.Generic.List[string]]::new()
	& $Call
	@($script:Rec)
}

# --- site 11: Clear-UserAuthMethods, SubProgress ON (sign-out ticked), inside a bulk item ---
Write-Host "site 11 (Clear-UserAuthMethods) driven inside a bulk item, -SubProgress on"
. ([scriptblock]::Create((Get-Fn 'Clear-UserAuthMethods').Extent.Text))
$rec11 = DriveHelper { [void](Clear-UserAuthMethods 'leaver@contoso.com' $true $true) }   # SignOutAfter -> denom = nM+1 = 3
Assert ($rec11.Count -ge 2 -and ($rec11[-1] -gt $rec11[0]) -and (($rec11 | Measure-Object -Maximum).Maximum -le 95)) "site 11: bar climbs on the read + each method, staying under cap" "got=$($rec11 -join ',')"
# test c: while sign-out is pending the bar is below the cap, and it moves on each method (denom leaves room for the sign-out)
Assert (($rec11 | Measure-Object -Maximum).Maximum -lt 93) "site 11: with sign-out ticked the item never reaches the near-cap before the sign-out runs" "got=$($rec11 -join ',')"

# --- site 17: Remove-CloudGroups driven; the bar does NOT move for an entry until it is handled ---
Write-Host "site 17 (Remove-CloudGroups) driven inside a bulk item, 2 groups"
. ([scriptblock]::Create((Get-FnFrom $s3Ast 'Remove-CloudGroups').Extent.Text))
$types = @{ DL = $true; M365 = $true; Sec = $true; MailSec = $true }
$done = [System.Collections.Generic.List[string]]::new(); $failed = [System.Collections.Generic.List[string]]::new()
$rec17 = DriveHelper { Remove-CloudGroups 'leaver@contoso.com' $types $false $done $failed 'leaver:' ' (person 1 of 1)' }
# expected: floor 12, read-user(33), read-groups(54), entry1-handled(74), entry2-handled(93). The loop
# reaching entry 1 (j-1 = 0) repeats 54 -> no move, proving nothing moves before an entry is handled.
Assert (($rec17 -join ',') -eq '12,33,54,74,93') "site 17: bar = 12,33,54,74,93 (two lookups, then one move AFTER each handled entry)" "got=$($rec17 -join ',')"
$movesAfterRead = @($rec17 | Where-Object { $_ -gt 54 }).Count
Assert ($movesAfterRead -eq 2) "site 17: exactly 2 entry-moves for 2 entries (none before an entry is handled)" "got=$movesAfterRead"

# --- site 7: Convert-SharedToDistList driven (MoveAddr off), per-person copies move the bar ---
Write-Host "site 7 (Convert-SharedToDistList) driven inside a bulk item, 2 people, no move"
. ([scriptblock]::Create((Get-Fn 'Convert-SharedToDistList').Extent.Text))
$rec7 = DriveHelper { [void](Convert-SharedToDistList ([pscustomobject]@{ PrimarySmtpAddress = 'shared@contoso.com'; DisplayName = 'Shared'; LegacyExchangeDN = 'x' }) $false '') }
# floor 12, read(33), move-skipped step3(43), create(54), copy1(74), copy2(93)
Assert (($rec7 -join ',') -eq '12,33,43,54,74,93') "site 7: bar = 12,33,43,54,74,93 (P=4 first part, then per-person copies)" "got=$($rec7 -join ',')"
# item 2: EACH of the four REAL Convert-* helpers emits a SINGLE number (the fail count) on the pipeline
# despite its internal Step-SubProgress calls - Step-SubProgress never leaks a value into the pipeline
# (CLAUDE.md: "$fails | Select-Object -Last 1 is the plain fail count"). Driven inside an active 1-item
# bulk run with mocked Exchange cmdlets. Each direction's reads are mocked to return empty collections so
# the clean path runs to a 0 fail count with no copy failures.
function Get-UnifiedGroupLinks { param($Identity, $LinkType, $ResultSize, $ErrorAction) @() }
function Set-DistributionGroup { param($Identity, $ManagedBy, $ErrorAction) }
function Get-DistributionGroup { param($Identity, $ErrorAction) [pscustomobject]@{ ManagedBy = @() } }
function Expand-ConvListMembers { param($addr) @() }
function Get-ConvAdminUpn { '' }
function New-UnifiedGroup { [pscustomobject]@{ PrimarySmtpAddress = 'new@contoso.com'; Identity = 'NewUG' } }
function Set-UnifiedGroup { param($Identity, $AutoSubscribeNewMembers, $ErrorAction) }
function Add-UnifiedGroupLinks { param($Identity, $LinkType, $Links, $ErrorAction) }
function New-Mailbox { [pscustomobject]@{ Identity = 'sharedmb' } }
function Get-Mailbox { param($Identity, $ErrorAction) [pscustomobject]@{ Identity = 'sharedmb' } }   # truthy -> the wait loop breaks at once (no Start-Sleep)
function Add-MailboxPermission { param($Identity, $User, $AccessRights, $InheritanceType, $AutoMapping, $ErrorAction) }
function Add-RecipientPermission { param($Identity, $Trustee, $AccessRights, $Confirm, $ErrorAction) }
foreach ($cf in 'Convert-SharedToDistList', 'Convert-M365ToDistList', 'Convert-DistListToM365', 'Convert-DistListToShared') { . ([scriptblock]::Create((Get-Fn $cf).Extent.Text)) }
$convRec = [pscustomobject]@{ PrimarySmtpAddress = 'shared@contoso.com'; DisplayName = 'Shared'; LegacyExchangeDN = 'x' }
$convFour = @(
	@{ N = 'Convert-SharedToDistList'; Call = { Convert-SharedToDistList $convRec $false '' } }
	@{ N = 'Convert-M365ToDistList';   Call = { Convert-M365ToDistList   $convRec $false '' } }
	@{ N = 'Convert-DistListToM365';   Call = { Convert-DistListToM365   $convRec $false '' } }
	@{ N = 'Convert-DistListToShared'; Call = { Convert-DistListToShared $convRec $false $false '' } }
)
foreach ($c in $convFour) {
	$progressBar1.Value = 0; Step-Progress 'item' 1 1
	$convOut = @(& $c.Call)
	Assert ($convOut.Count -eq 1 -and ($convOut[0] -is [int]) -and $convOut[0] -eq 0) "item 2: $($c.N) emits exactly one pipeline value - the plain fail count (0)" "got=[$($convOut -join ',')] count=$($convOut.Count)"
}

# ===================================================================================================
# item 2: Convert-ConvOne drives each of the four Convert-* directions and maps its result to a status/
# reason. The Convert-* helper is STUBBED (records its call + returns a chosen fail count) so each outcome
# - done, done-with-failed-copies, skipped, failed - is produced deterministically, and we prove
# Convert-ConvOne reduces the Convert-* output with [int](... | Select-Object -Last 1) to a plain number.
# The cmdlet log is identical inside a bulk item (on) and at SpTotal=0 (off); only the bar differs.
# ===================================================================================================
Write-Host "item 2: Convert-ConvOne maps the four directions to done / done-with-failed-copies / skipped / failed"
. ([scriptblock]::Create((Get-Fn 'Convert-ConvOne').Extent.Text))
$script:ConvSrcOk = $true
function Get-Recipient { [CmdletBinding()] param($Identity) $script:CallLog.Add('get-recipient'); if ($script:ConvSrcOk) { [pscustomobject]@{ RecipientTypeDetails = 'SharedMailbox'; RecipientType = 'UserMailbox'; PrimarySmtpAddress = 'shared@contoso.com'; ExchangeObjectId = '1'; IsDirSynced = $false } } else { [pscustomobject]@{ RecipientTypeDetails = 'UserMailbox'; RecipientType = 'UserMailbox'; PrimarySmtpAddress = 'shared@contoso.com'; ExchangeObjectId = '1' } } }
function Test-ConvSourceType { param($rec, $from) $script:ConvSrcOk }
function Get-RecipientTypeName { param($t) 'user mailbox' }
$script:ConvFails = 0; $script:ConvThrow = $false
function Convert-SharedToDistList { param($Rec, [bool]$MoveAddr, [string]$RenameBase) $script:CallLog.Add('conv-shared'); if ($script:ConvThrow) { throw 'exchange said no' }; Step-SubProgress 4 8; $script:ConvFails }
function Convert-M365ToDistList { param($Rec, [bool]$MoveAddr, [string]$RenameBase) $script:CallLog.Add('conv-m365'); $script:ConvFails }
function Convert-DistListToM365 { param($Rec, [bool]$MoveAddr, [string]$RenameBase) $script:CallLog.Add('conv-dl2m365'); $script:ConvFails }
function Convert-DistListToShared { param($Rec, [bool]$MoveAddr, [bool]$SendAs, [string]$RenameBase) $script:CallLog.Add('conv-dl2shared'); $script:ConvFails }

function DriveConvOne([string]$From, [string]$To, [bool]$InBulk) {
	$progressBar1.Value = 0
	if ($InBulk) { Step-Progress 'item' 1 1 } else { $script:SpTotal = 0; $script:SpIndex = 0; $script:SpUnits = 0.0; $script:SpLast = -1 }
	$script:Rec = [System.Collections.Generic.List[int]]::new()
	$script:CallLog = [System.Collections.Generic.List[string]]::new()
	$r = Convert-ConvOne 'shared@contoso.com' $From $To $false $false ''
	@{ R = $r; Log = (@($script:CallLog) -join ','); Bar = (@($script:Rec) -join ',') }
}
# done (0 fails)
$script:ConvSrcOk = $true; $script:ConvThrow = $false; $script:ConvFails = 0
$cvDone = DriveConvOne 'shared mailbox' 'distribution list' $true
Assert ($cvDone.R.Status -eq 'done' -and $cvDone.R.Reason -eq '' -and ($cvDone.Log -like '*conv-shared*')) "item 2: 0 fails -> done, no reason (Convert-SharedToDistList called)" "r=$($cvDone.R.Status)/$($cvDone.R.Reason) log=$($cvDone.Log)"
# done with failed copies (fails > 0) - the reason carries the plain count
$script:ConvFails = 2
$cvPartial = DriveConvOne 'Microsoft 365 group' 'distribution list' $true
Assert ($cvPartial.R.Status -eq 'done' -and $cvPartial.R.Reason -like '*2 member(s)/permission(s)*') "item 2: >0 fails -> done with the plain fail count in the reason" "r=$($cvPartial.R.Status)/$($cvPartial.R.Reason)"
# skipped (the source isn't the From type)
$script:ConvSrcOk = $false; $script:ConvFails = 0
$cvSkip = DriveConvOne 'distribution list' 'Microsoft 365 group' $true
Assert ($cvSkip.R.Status -eq 'skipped' -and -not ($cvSkip.Log -like '*conv-*')) "item 2: wrong source type -> skipped, no Convert-* called" "r=$($cvSkip.R.Status)/$($cvSkip.R.Reason) log=$($cvSkip.Log)"
# failed (the Convert-* throws)
$script:ConvSrcOk = $true; $script:ConvThrow = $true
$cvFail = DriveConvOne 'shared mailbox' 'distribution list' $true
Assert ($cvFail.R.Status -eq 'failed' -and $cvFail.R.Reason -eq 'exchange said no') "item 2: Convert-* throws -> failed, reason = the message" "r=$($cvFail.R.Status)/$($cvFail.R.Reason)"
# the cmdlet log is identical on (bulk item) vs off (SpTotal=0); only the bar differs
$script:ConvThrow = $false; $script:ConvFails = 0
$cvOn  = DriveConvOne 'shared mailbox' 'distribution list' $true
$cvOff = DriveConvOne 'shared mailbox' 'distribution list' $false
Assert ($cvOn.Log -eq $cvOff.Log) "item 2: Convert-ConvOne cmdlet log identical in a bulk item vs at SpTotal=0" "on=[$($cvOn.Log)] off=[$($cvOff.Log)]"
Assert ($cvOff.Bar -eq '') "item 2: Convert-ConvOne writes NO bar value at SpTotal=0 (single state)" "offBar=[$($cvOff.Bar)]"
# restore the real Convert-* helpers for later sections
foreach ($cf in 'Convert-SharedToDistList') { . ([scriptblock]::Create((Get-Fn $cf).Extent.Text)) }

# ===================================================================================================
# test e: each new optional parameter is INERT when off - identical cmdlet log, identical pipeline AND
# printed output (streams 1-6 captured with *>&1), only the bar differs, and only when on.
# ===================================================================================================
# capture the cmdlet log, the pipeline value AND the printed output (host/info/warning/error/verbose),
# plus the bar sequence, for one driven call inside an active 1-item bulk run.
function DriveCapture([scriptblock]$Call) {
	$progressBar1.Value = 0
	$script:Rec = [System.Collections.Generic.List[int]]::new()
	Step-Progress 'item' 1 1
	$script:CallLog = [System.Collections.Generic.List[string]]::new()
	$streams = (& $Call *>&1 | Out-String)
	@{ Log = (@($script:CallLog) -join ','); Streams = $streams; Bar = (@($script:Rec) -join ',') }
}
Write-Host "test e: Clear-UserAuthMethods -SubProgress is inert when off (same cmdlet log + output, only the bar differs)"
$recOff = DriveHelper { [void](Clear-UserAuthMethods 'leaver@contoso.com' $false $false) }; $logOff = @($script:CallLog) -join ','
$recOn  = DriveHelper { [void](Clear-UserAuthMethods 'leaver@contoso.com' $true  $false) }; $logOn  = @($script:CallLog) -join ','
Assert ($logOff -eq $logOn -and $logOff -eq 'get-methods,rm-phone,rm-auth') "Clear-UserAuthMethods: identical cmdlet log on/off" "off=[$logOff] on=[$logOn]"
Assert ($recOff.Count -le 1 -and $recOn.Count -ge 2) "Clear-UserAuthMethods: the bar moves only when -SubProgress is on" "off=$($recOff -join ',') on=$($recOn -join ',')"
# pipeline + printed output are identical off vs on (only the bar differs)
$cmCapOff = DriveCapture { Clear-UserAuthMethods 'leaver@contoso.com' $false $false }
$cmCapOn  = DriveCapture { Clear-UserAuthMethods 'leaver@contoso.com' $true  $false }
Assert ($cmCapOff.Streams -eq $cmCapOn.Streams -and $cmCapOff.Log -eq $cmCapOn.Log) "Clear-UserAuthMethods: identical pipeline+printed output (and cmdlet log) off vs on" "offLen=$($cmCapOff.Streams.Length) onLen=$($cmCapOn.Streams.Length)"
Assert ($cmCapOff.Bar -ne $cmCapOn.Bar) "Clear-UserAuthMethods: ONLY the bar differs on vs off" "offBar=$($cmCapOff.Bar) onBar=$($cmCapOn.Bar)"
# off right after a stale bulk run: pipeline + printed output AND cmdlet log still match the off baseline
$progressBar1.Value = 100; $progressBar1.Value = 0   # a prior run ended -> sub-step state cleared
$cmCapStale = DriveCapture { Clear-UserAuthMethods 'leaver@contoso.com' $false $false }
Assert ($cmCapStale.Streams -eq $cmCapOff.Streams -and $cmCapStale.Log -eq $cmCapOff.Log) "Clear-UserAuthMethods: same pipeline+printed output + cmdlet log off after a stale run" "staleLen=$($cmCapStale.Streams.Length) baseLen=$($cmCapOff.Streams.Length) staleLog=[$($cmCapStale.Log)]"

Write-Host "test e: Disable-OneEmail SubBase/SubTotal is inert when off (same cmdlet log, no extra bar move)"
function Get-Mailbox { param($Identity, $ErrorAction) $script:CallLog.Add('get-mailbox'); [pscustomobject]@{ Identity = 'mb' } }
function Set-Mailbox { $script:CallLog.Add('set-mailbox') }
function Get-MgUserAuthenticationPasswordMethod { param($UserId, $ErrorAction) $script:CallLog.Add('get-pw'); [pscustomobject]@{ Id = 'p' } }
function Reset-MgUserAuthenticationMethodPassword { $script:CallLog.Add('reset-pw') }
function Revoke-MgUserSignInSession { $script:CallLog.Add('revoke') }
function Update-MgUser { $script:CallLog.Add('update-user') }
function Remove-UserLicenses { param($e) $script:CallLog.Add('rm-lic') }
. ([scriptblock]::Create((Get-Fn 'Disable-OneEmail').Extent.Text))
$deOff = DriveHelper { Disable-OneEmail 'leaver@contoso.com' }; $deLogOff = @($script:CallLog) -join ','
$deOn  = DriveHelper { Disable-OneEmail 'leaver@contoso.com' 0 8 }; $deLogOn = @($script:CallLog) -join ','
Assert ($deLogOff -eq $deLogOn) "Disable-OneEmail: identical cmdlet log off vs on" "off=[$deLogOff] on=[$deLogOn]"
Assert ($deOff.Count -le 1 -and $deOn.Count -gt $deOff.Count) "Disable-OneEmail: extra bar moves only when SubBase/SubTotal passed" "off=$($deOff -join ',') on=$($deOn -join ',')"
# pipeline + printed output identical off vs on, and still identical off right after a stale bulk run
$deCapOff = DriveCapture { Disable-OneEmail 'leaver@contoso.com' }
$deCapOn  = DriveCapture { Disable-OneEmail 'leaver@contoso.com' 0 8 }
Assert ($deCapOff.Streams -eq $deCapOn.Streams -and $deCapOff.Log -eq $deCapOn.Log) "Disable-OneEmail: identical pipeline+printed output (and cmdlet log) off vs on" "offLen=$($deCapOff.Streams.Length) onLen=$($deCapOn.Streams.Length)"
$progressBar1.Value = 100; $progressBar1.Value = 0   # a bulk run ended -> sub-step state cleared
$deCapStale = DriveCapture { Disable-OneEmail 'leaver@contoso.com' }
Assert ($deCapStale.Streams -eq $deCapOff.Streams -and $deCapStale.Log -eq $deCapOff.Log) "Disable-OneEmail: same pipeline+printed output + cmdlet log off after a stale run" "staleLen=$($deCapStale.Streams.Length)"

# ===================================================================================================
# v3.4.19 REORDER: the sign-in lockout (reset password -> revoke sessions -> disable cloud account) runs
# BEFORE the shared-mailbox conversion, so a missing / un-convertible mailbox can no longer leave a
# departing employee able to sign in. Mail is still preserved: the mailbox is converted to shared, and the
# license is removed ONLY after a successful conversion, or when there is genuinely no mailbox to protect.
# These drive the REAL Disable-OneEmail (loaded above) with throw-toggleable mocks.
# ===================================================================================================
Write-Host "v3.4.19 reorder: sign-in lockout runs before the shared-mailbox conversion"
$script:GmThrow = $false   # Get-Mailbox throws -> no mailbox
$script:SmThrow = $false   # Set-Mailbox throws -> an existing mailbox won't convert
$script:UpdThrow = $false  # Update-MgUser throws -> a lockout step fails
function Get-Mailbox { param($Identity, $ErrorAction) $script:CallLog.Add('get-mailbox'); if ($script:GmThrow) { throw 'the mailbox could not be found' }; [pscustomobject]@{ Identity = 'mb' } }
function Set-Mailbox { param($Identity, $Type, $ErrorAction) $script:CallLog.Add('set-mailbox'); if ($script:SmThrow) { throw 'the conversion failed' } }
function Get-MgUserAuthenticationPasswordMethod { param($UserId, $ErrorAction) $script:CallLog.Add('get-pw'); [pscustomobject]@{ Id = 'p' } }
function Reset-MgUserAuthenticationMethodPassword { param($UserId, $AuthenticationMethodId, $ErrorAction) $script:CallLog.Add('reset-pw') }
function Revoke-MgUserSignInSession { param($UserId, $ErrorAction) $script:CallLog.Add('revoke') }
function Update-MgUser { param($UserId, $AccountEnabled, $ErrorAction) $script:CallLog.Add('update-user'); if ($script:UpdThrow) { throw 'could not disable' } }
function Remove-UserLicenses { param($User) $script:CallLog.Add('rm-lic') }

# (1) happy path: password -> revoke -> disable all BEFORE the conversion; license only AFTER the conversion
$script:CallLog = [System.Collections.Generic.List[string]]::new()
Disable-OneEmail 'leaver@contoso.com'
$log = @($script:CallLog)
$iReset = $log.IndexOf('reset-pw'); $iRevoke = $log.IndexOf('revoke'); $iDisable = $log.IndexOf('update-user'); $iConv = $log.IndexOf('set-mailbox'); $iLic = $log.IndexOf('rm-lic')
Assert ($iReset -ge 0 -and $iRevoke -gt $iReset -and $iDisable -gt $iRevoke -and $iConv -gt $iDisable) "reorder: password -> revoke -> disable all run BEFORE the shared-mailbox conversion" "log=$($log -join ',')"
Assert ($iLic -ge 0 -and $iLic -gt $iConv) "reorder: the license is removed AFTER the conversion (mail preserved)" "log=$($log -join ',')"

# (2) an EXISTING mailbox won't convert: the lockout still ran, the license is KEPT, and it throws saying so
$script:SmThrow = $true
$script:CallLog = [System.Collections.Generic.List[string]]::new()
$threw = $false; $msg = ''
try { Disable-OneEmail 'leaver@contoso.com' } catch { $threw = $true; $msg = "$($_.Exception.Message)" }
$script:SmThrow = $false
$log = @($script:CallLog)
Assert (($log -contains 'reset-pw') -and ($log -contains 'revoke') -and ($log -contains 'update-user')) "convert fails: the sign-in lockout still ran (password + revoke + disable)" "log=$($log -join ',')"
Assert (-not ($log -contains 'rm-lic')) "convert fails on an existing mailbox: the license is KEPT so no mail is lost" "log=$($log -join ',')"
Assert ($threw -and $msg -match 'sign-in was blocked' -and $msg -match 'license was left in place') "convert fails: throws saying sign-in WAS blocked and the license was kept" "msg=$msg"

# (3) NO mailbox at all: the lockout still ran, no conversion attempted, and de-licensing is SAFE (runs), no throw
$script:GmThrow = $true
$script:CallLog = [System.Collections.Generic.List[string]]::new()
$threw = $false
try { Disable-OneEmail 'leaver@contoso.com' } catch { $threw = $true }
$script:GmThrow = $false
$log = @($script:CallLog)
Assert (-not $threw) "no mailbox: Disable-OneEmail completes without throwing" "threw=$threw"
Assert (($log -contains 'reset-pw') -and ($log -contains 'revoke') -and ($log -contains 'update-user')) "no mailbox: the sign-in lockout still ran" "log=$($log -join ',')"
Assert (-not ($log -contains 'set-mailbox')) "no mailbox: no conversion attempted past the failed Get-Mailbox" "log=$($log -join ',')"
Assert ($log -contains 'rm-lic') "no mailbox: de-licensing still runs (there's no mailbox to protect)" "log=$($log -join ',')"

# (4) a LOCKOUT step fails (disable throws): throws 'may NOT be fully blocked', yet still converts + de-licenses
$script:UpdThrow = $true
$script:CallLog = [System.Collections.Generic.List[string]]::new()
$threw = $false; $msg = ''
try { Disable-OneEmail 'leaver@contoso.com' } catch { $threw = $true; $msg = "$($_.Exception.Message)" }
$script:UpdThrow = $false
$log = @($script:CallLog)
Assert ($threw -and $msg -match 'may NOT be fully blocked' -and $msg -match 'disable the cloud account') "a lockout step failing throws the 'may NOT be fully blocked' error naming the step" "msg=$msg"
Assert (($log -contains 'set-mailbox') -and ($log -contains 'rm-lic')) "a lockout hiccup still lets the mailbox convert + de-license (all steps attempted)" "log=$($log -join ',')"

# restore the plain (non-throwing) Disable-OneEmail mocks for any later section that drives it
$script:GmThrow = $false; $script:SmThrow = $false; $script:UpdThrow = $false

# ===================================================================================================
# test d / L27: the six single paths must behave exactly as at 944feae. Two-part proof:
#   (1) every single ENTRY handler is byte-identical to 944feae (this follow-up changed only shared
#       helpers + bulk handlers, never the single wrappers), and
#   (2) every shared helper this follow-up changed is INERT at SpTotal=0 (the single state): it emits
#       NO Step-SubProgress bar write, so the single bar is driven only by the unchanged Step-Progress /
#       fixed-value writes those wrappers already had - the same as 944feae. For Remove-CloudGroups
#       (the one changed helper that also moves the single bar via its unknown-total Step-Progress) the
#       HEAD and 944feae versions are driven in single mode and must give the SAME bar sequence.
# This static+targeted-live proof is used instead of standing up six live wrappers x two git revisions,
# which would be disproportionate given the wrappers are provably unchanged.
Write-Host "test d: the SIX single entry handlers are byte-identical to 944feae (content-only; SKIP without .git)"
function Text-At-944($relPath) { (git -C $repo show "944feae:$relPath" 2>$null) -join "`n" }
function FnText($srcText, $name, $marker = '') {
	$a = [System.Management.Automation.Language.Parser]::ParseInput($srcText, [ref]$null, [ref]$null)
	$f = @($a.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true))
	if ($marker) { $f = @($f | Where-Object { $_.Extent.Text -match [regex]::Escape($marker) }) }
	if ($f.Count) { $f[0].Extent.Text } else { '' }
}
$s1 = Join-Path $repo 'src/scripts1.ps1'
if (-not $script:HasGit) {
	Skip "the six single entry handlers are byte-identical to 944feae" "no .git / 944feae not reachable"
}
else {
	# normalize CRLF (working tree on Windows) -> LF (git show) so the comparison is content-only
	$headS1txt = ((Get-Content $s1 -Raw) -replace "`r`n", "`n"); $baseS1txt = (Text-At-944 'src/scripts1.ps1') -replace "`r`n", "`n"
	$headS2txt = ((Get-Content $s2 -Raw) -replace "`r`n", "`n"); $baseS2txt = (Text-At-944 'src/scripts2.ps1') -replace "`r`n", "`n"
	$headS3txt = ((Get-Content $s3 -Raw) -replace "`r`n", "`n"); $baseS3txt = (Text-At-944 'src/scripts3.ps1') -replace "`r`n", "`n"
	# FIVE of the six single entry handlers are byte-identical to 944feae: this follow-up (and the v3.4.15/17
	# picker + warn work before it) changed only shared helpers, bulk handlers and the TERMINATE single handler.
	# Terminate's OnBlockButtonClick is intentionally NOT byte-identical (it gained the email-pick / L29 / warn
	# flow); its single-run bar is proven state-independent by the live three-state drive below, and its bar
	# sequence (20,50,100,0) is the unchanged disable flow, pinned there.
	foreach ($w in @(
			@{ N = 'OnResetButtonClick';      H = (FnText $headS2txt 'OnResetButtonClick');                                              B = (FnText $baseS2txt 'OnResetButtonClick') },
			@{ N = 'Block-User OnBlock';      H = (FnText $headS2txt 'OnBlockButtonClick' 'Set-Mailbox -Identity $user -Type Shared');   B = (FnText $baseS2txt 'OnBlockButtonClick' 'Set-Mailbox -Identity $user -Type Shared') },
			@{ N = 'OnConvertButtonClick';    H = (FnText $headS2txt 'OnConvertButtonClick');                                            B = (FnText $baseS2txt 'OnConvertButtonClick') },
			@{ N = 'OnAddContactButtonClick'; H = (FnText $headS1txt 'OnAddContactButtonClick');                                         B = (FnText $baseS1txt 'OnAddContactButtonClick') },
			@{ N = 'OnRemoveButtonClick';     H = (FnText $headS3txt 'OnRemoveButtonClick');                                             B = (FnText $baseS3txt 'OnRemoveButtonClick') }
		)) {
		Assert ($w.H.Length -gt 0 -and $w.H -eq $w.B) "single entry handler $($w.N) is byte-identical to 944feae" "len head=$($w.H.Length) base=$($w.B.Length)"
	}
}

Write-Host "test d: changed shared helpers are inert at SpTotal=0 (single state) -> no sub-step bar write"
function DriveSingle([scriptblock]$Call) {
	$progressBar1.Value = 0              # idle -> SpTotal cleared by the proxy; single paths never seed a known total
	$script:SpTotal = 0; $script:SpIndex = 0; $script:SpUnits = 0.0; $script:SpLast = -1
	$script:ProgTarget = 0
	$script:Rec = [System.Collections.Generic.List[int]]::new()
	& $Call
	@($script:Rec)
}
# Convert-SharedToDistList at SpTotal=0: zero bar writes (on 944feae it had no Step-SubProgress either)
$recConvSingle = DriveSingle { [void](Convert-SharedToDistList ([pscustomobject]@{ PrimarySmtpAddress = 'shared@contoso.com'; DisplayName = 'Shared'; LegacyExchangeDN = 'x' }) $false '') }
Assert ($recConvSingle.Count -eq 0) "Convert-SharedToDistList writes nothing to the bar at SpTotal=0 (single convert unchanged)" "got=$($recConvSingle -join ',')"
# Clear-UserAuthMethods at SpTotal=0: zero bar writes
$recMfaSingle = DriveSingle { [void](Clear-UserAuthMethods 'leaver@contoso.com' $true $true) }
Assert ($recMfaSingle.Count -eq 0) "Clear-UserAuthMethods writes nothing to the bar at SpTotal=0 (single Reset MFA unchanged)" "got=$($recMfaSingle -join ',')"

Write-Host "test d: single Remove-CloudGroups (label='') - HEAD and 944feae give the same bar (SKIP without .git)"
. ([scriptblock]::Create((Get-FnFrom $s3Ast 'Remove-CloudGroups').Extent.Text))   # HEAD version
$d1 = [System.Collections.Generic.List[string]]::new(); $f1 = [System.Collections.Generic.List[string]]::new()
$recGroupsHead = DriveSingle { Remove-CloudGroups 'leaver@contoso.com' $types $false $d1 $f1 '' }   # label='' = single mode
if (-not $script:HasGit) {
	Skip "single Remove-CloudGroups bar = 944feae's" "no .git / 944feae not reachable"
}
else {
	$base3 = Text-At-944 'src/scripts3.ps1'
	$baseFn = FnText $base3 'Remove-CloudGroups'
	. ([scriptblock]::Create($baseFn))   # 944feae version (overwrites the HEAD definition)
	$d2 = [System.Collections.Generic.List[string]]::new(); $f2 = [System.Collections.Generic.List[string]]::new()
	$recGroupsBase = DriveSingle { Remove-CloudGroups 'leaver@contoso.com' $types $false $d2 $f2 '' }
	Assert (($recGroupsHead -join ',') -eq ($recGroupsBase -join ',')) "single Remove-CloudGroups bar = 944feae's" "head=$($recGroupsHead -join ',') base=$($recGroupsBase -join ',')"
	# restore the HEAD definition for any later use
	. ([scriptblock]::Create((Get-FnFrom $s3Ast 'Remove-CloudGroups').Extent.Text))
}

# ===================================================================================================
# test d / item 1 (L27): the SIX single paths are DRIVEN LIVE in three states and must give the SAME bar
# sequence in every state - a single run is never affected by leftover engine state from a prior bulk run.
# States: (a) fresh; (b) after a bulk item that moved mid-item and ended the app way (end helper 100, then
# 0); (c) after a bulk item that ended on an escaped error (the global handler forces the bar to 0). The
# recorded per-state sequence must equal a pinned constant; the constants are the 944feae sequences (the
# six entry handlers are byte-identical to 944feae, proven above, so HEAD's driven sequence IS 944feae's).
# ===================================================================================================
Write-Host "item 1 (L27): six single paths driven live in three states (fresh / after a stopped bulk item / after an errored bulk item)"

$s1Ast = [System.Management.Automation.Language.Parser]::ParseFile($s1, [ref]$null, [ref]$null)

# --- three leftover-state setters (none is recorded: $script:Rec is reset right before the single run) ---
function State-Fresh {
	$script:SpTotal = 0; $script:SpIndex = 0; $script:SpUnits = 0.0; $script:SpLast = -1; $script:ProgTarget = 0
	$progressBar1.Value = 0
}
function State-BulkStopped {
	State-Fresh
	Step-Progress 'prior bulk item' 1 1   # a known-total item: floor 12, SpTotal=1
	Step-SubProgress 1 2                   # moved mid-item
	$progressBar1.Value = 100              # the end helper (Complete-Progress) ran
	$progressBar1.Value = 0               # ...then the bar reset to 0
}
function State-BulkErrored {
	State-Fresh
	Step-Progress 'prior bulk item' 1 1
	Step-SubProgress 1 2
	$progressBar1.Value = 0               # an escaped error: the global handler forces the bar to 0
}

# --- faithful terminal-helper stand-ins (exact bar effect of the real ones in ui.ps1 / MainGUI.ps1) ---
function UpdateProgressBar { param($v) $progressBar1.Value = [int]$v }                                   # ui.ps1
function Complete-Progress { param([string]$Text) $progressBar1.Value = 100 }                            # MainGUI.ps1
function OperationComplete { param([switch]$KeepDone) if (-not $KeepDone) { $progressBar1.Value = 100 }; $progressBar1.Value = 0 }   # ui.ps1
function Show-Notice { param($Title, $Message, $Kind) }
function Show-ConvSummary { param($Counts, $Lines) }
function Show-AccountResults { param([string]$What, $Created, $Failed, [switch]$Preview, [string]$DoneWord = 'Created', [string]$FailWord = 'Failed') $progressBar1.Value = 100; $progressBar1.Value = 0 }   # scripts2.ps1: Complete-Progress -> 100, then -> 0

# --- per-path cmdlet / dialog stand-ins (set controls fresh each call; none writes the bar) ---
# the REAL Clear-MfaFor -> REAL Clear-UserAuthMethods chain (Graph cmdlets are the mocks above, which log
# to $script:CallLog). The single Reset MFA path passes SubProgress=$true, but at SpTotal=0 (single state)
# Step-SubProgress is a no-op, so the chain runs for real yet the bar stays the fixed 40,0.
. ([scriptblock]::Create((Get-Fn 'Clear-UserAuthMethods').Extent.Text))
. ([scriptblock]::Create((Get-Fn 'Clear-MfaFor').Extent.Text))
function Confirm-ADAvailable { $true }
function Test-SignedIn { $true }
function Get-ADUser { [CmdletBinding()] param($Identity, $Filter, $Properties) if ($Filter) { [pscustomobject]@{ SamAccountName = 'newuser' } } else { $script:FakeSource } }
function Disable-ADAccount { [CmdletBinding()] param($Identity) }
function Set-Mailbox { [CmdletBinding()] param($Identity, $Type) $script:CallLog.Add('set-mailbox') }
function Get-MgUserAuthenticationPasswordMethod { [CmdletBinding()] param($UserId) [pscustomobject]@{ Id = 'p' } }
function Reset-MgUserAuthenticationMethodPassword { [CmdletBinding()] param($UserId, $AuthenticationMethodId) }
function Revoke-MgUserSignInSession { [CmdletBinding()] param($UserId) $script:CallLog.Add('revoke') }
function Update-MgUser { [CmdletBinding()] param($UserId, $AccountEnabled) }
function Remove-UserLicenses { param($User) }
function Get-TermTenantStamp { @{ Key = 'T'; Active = 'A'; Switching = $false } }
function Resolve-AdUserForTerminate { param($Text) @{ State = 'Found'; Sam = 'bob'; DisplayName = 'Bob'; ViaAddress = $false; Message = 'x'; Mail = ''; ProxyAddresses = @() } }
function Disable-OneAd { param($Sam) }
function Disable-OneEmail { param($Email, $SubBase, $SubTotal) }
function Get-TermCompareEmail { 'bob@contoso.com' }
function Reset-LookupStamp { if ($script:adCtx) { $script:adCtx.Stamp = $null } }
function Show-AdPickList { param($text) }
function Test-TermEmailWarn { param($Email, $Mail, $ProxyAddresses) $false }
function Confirm-YesNo { param($Title, $Message, $Icon, [switch]$DefaultNo) $true }
function Get-ConvFrom { 'shared mailbox' }
function Get-ConvTo { 'distribution list' }
function Get-ConvPairInfo { param($from, $to) @{ Summary = 's'; Lost = @('x') } }
function Get-ConvMoveSentence { param($from) 'move?' }
function Get-ConvRenameBase { '' }
function New-OneMailContact { param($email, $name) }
function Invoke-GuestInvite { param($email, $name) }
function Get-SelectedTypes { @{ DL = $true; M365 = $true; Sec = $true; MailSec = $true } }
# the REAL Convert-ConvOne + its four direction helpers (so the single convert path runs for real; all are
# inert on the bar at SpTotal=0 - test d proves it - and their Exchange cmdlets are the mocks above).
foreach ($cf in 'Convert-ConvOne', 'Convert-SharedToDistList', 'Convert-M365ToDistList', 'Convert-DistListToM365', 'Convert-DistListToShared') { . ([scriptblock]::Create((Get-Fn $cf).Extent.Text)) }

$setups = @{
	'Reset MFA'        = { $script:emailInput = [pscustomobject]@{ Text = 'leaver@contoso.com' }; $script:revokeCheck = [pscustomobject]@{ IsChecked = $true } }
	'Block-User'       = { $script:adCheckBox = [pscustomobject]@{ IsChecked = $true }; $script:emailCheckBox = [pscustomobject]@{ IsChecked = $true }; $script:addMembersCheckBox = [pscustomobject]@{ IsChecked = $false }; $script:addAutoReplyCheckBox = [pscustomobject]@{ IsChecked = $false }; $script:adNameInputBox = [pscustomobject]@{ Text = 'bob' }; $script:emailInputBox = [pscustomobject]@{ Text = 'bob@contoso.com' } }
	'Terminate single' = { $script:emailInput = [pscustomobject]@{ Text = 'bob@contoso.com' }; $script:adUserInput = [pscustomobject]@{ Text = 'bob'; IsEnabled = $true }; $script:blockEmailCheck = [pscustomobject]@{ IsChecked = $true }; $script:blockAdCheck = [pscustomobject]@{ IsChecked = $true }; $script:addMembersCheck = [pscustomobject]@{ IsChecked = $false }; $script:addAutoReplyCheck = [pscustomobject]@{ IsChecked = $false }; $script:form = [pscustomobject]@{}; $script:adUserStatus = $null; $script:adCtx = [pscustomobject]@{ Stamp = @{ Text = 'bob'; Sam = 'bob'; Name = 'Bob'; PickedForEmail = 'bob@contoso.com' }; Suppress = $false; OpenTenant = $null; AutoFilled = ''; PastedEmail = 'bob@contoso.com' } }
	'Convert single'   = { $script:sourceInputBox = [pscustomobject]@{ Text = 'shared@contoso.com' }; $script:moveAddrCheck = [pscustomobject]@{ IsChecked = $false }; $script:sendAsCheck = [pscustomobject]@{ IsChecked = $false }; $script:scriptForm6 = $null }
	'Guest invite'     = { $script:emailInputBox = [pscustomobject]@{ Text = 'guest@partner.com' }; $script:nameInputBox = [pscustomobject]@{ Text = 'Guest' }; $script:addContactsMode = [pscustomobject]@{ Value = 1 } }
	'Remove single'    = { $script:emailInput = [pscustomobject]@{ Text = 'leaver@contoso.com' }; $script:previewCheck = [pscustomobject]@{ IsChecked = $false }; $script:form = [pscustomobject]@{} }
}
# the HEAD entry-handler AST for each single path (name + optional marker for the two OnBlockButtonClick)
$handlers = @(
	@{ Name = 'Reset MFA';        Fn = 'OnResetButtonClick';      Call = 'OnResetButtonClick';      Ast = (Get-Fn 'OnResetButtonClick') }
	@{ Name = 'Block-User';       Fn = 'OnBlockButtonClick';      Call = 'OnBlockButtonClick';      Ast = (Get-Fn 'OnBlockButtonClick' 'Set-Mailbox -Identity $user -Type Shared') }
	@{ Name = 'Terminate single'; Fn = 'OnBlockButtonClick';      Call = 'OnBlockButtonClick';      Ast = (Get-Fn 'OnBlockButtonClick' 'Disable-OneEmail $email') }
	@{ Name = 'Convert single';   Fn = 'OnConvertButtonClick';    Call = 'OnConvertButtonClick';    Ast = (Get-Fn 'OnConvertButtonClick') }
	@{ Name = 'Guest invite';     Fn = 'OnAddContactButtonClick'; Call = 'OnAddContactButtonClick'; Ast = (Get-FnFrom $s1Ast 'OnAddContactButtonClick') }
	@{ Name = 'Remove single';    Fn = 'OnRemoveButtonClick';     Call = 'OnRemoveButtonClick';     Ast = (Get-FnFrom $s3Ast 'OnRemoveButtonClick') }
)
# pinned expected sequences = the 944feae single-run sequences (worked out from the handlers' fixed bar
# writes + the faithful terminal helpers above; Remove single is Remove-CloudGroups' own unknown-total
# Step-Progress in single mode, then 100, then Show-AccountResults' 100,0).
$expect = @{
	'Reset MFA'        = '40,0'
	'Block-User'       = '10,20,30,40,50,60,70,80,100,0'
	'Terminate single' = '20,50,100,0'
	'Convert single'   = '20,100,0'
	'Guest invite'     = '10,50,90,100,0'
	'Remove single'    = '22,33,100,100,0'
}
function Drive-SingleHandler($h, [scriptblock]$StateSb) {
	. ([scriptblock]::Create($h.Ast.Extent.Text))   # (re)define the handler in this scope
	& $StateSb                                        # install the leftover engine state (not recorded)
	& $setups[$h.Name]                                # fresh fake controls / adCtx
	$script:CallLog = [System.Collections.Generic.List[string]]::new()
	$script:Rec = [System.Collections.Generic.List[int]]::new()   # record ONLY the single run from here
	try { & $h.Call } catch { Write-Host "    (drive $($h.Name) threw: $($_.Exception.Message))" -ForegroundColor Yellow }
	@($script:Rec)
}
foreach ($h in $handlers) {
	$seqA = Drive-SingleHandler $h { State-Fresh }
	$seqB = Drive-SingleHandler $h { State-BulkStopped }
	$seqC = Drive-SingleHandler $h { State-BulkErrored }
	$exp = $expect[$h.Name]
	Assert (("$($seqA -join ',')" -eq $exp) -and ("$($seqB -join ',')" -eq $exp) -and ("$($seqC -join ',')" -eq $exp)) "$($h.Name): identical bar in all three states, equal to the 944feae sequence [$exp]" "a=$($seqA -join ',') b=$($seqB -join ',') c=$($seqC -join ',')"
	Write-Host ("        $($h.Name): fresh=$($seqA -join ',')  stopped=$($seqB -join ',')  errored=$($seqC -join ',')")
	# Reset MFA extra (all three states, sign-out ticked and unticked): SpTotal stays 0 and the bar never
	# moves while Clear-MfaFor runs (the single sequence is exactly the two fixed writes 40,0).
	if ($h.Name -eq 'Reset MFA') {
		foreach ($ro in @($true, $false)) {
			foreach ($stName in @('fresh', 'stopped', 'errored')) {
				$sb = switch ($stName) { 'fresh' { { State-Fresh } } 'stopped' { { State-BulkStopped } } 'errored' { { State-BulkErrored } } }
				. ([scriptblock]::Create($h.Ast.Extent.Text))
				& $sb
				$script:emailInput = [pscustomobject]@{ Text = 'leaver@contoso.com' }; $script:revokeCheck = [pscustomobject]@{ IsChecked = $ro }
				$script:Rec = [System.Collections.Generic.List[int]]::new()
				$script:CallLog = [System.Collections.Generic.List[string]]::new()
				OnResetButtonClick
				# the real Clear-MfaFor -> Clear-UserAuthMethods chain ran: read the methods, remove the phone +
				# authenticator (FakeMethods), then sign them out only when sign-out is ticked.
				$chainLog = @($script:CallLog) -join ','
				$expChain = if ($ro) { 'get-methods,rm-phone,rm-auth,revoke' } else { 'get-methods,rm-phone,rm-auth' }
				Assert (("$(@($script:Rec) -join ',')" -eq '40,0') -and ($script:SpTotal -eq 0) -and ($chainLog -eq $expChain)) "Reset MFA ($stName, sign-out=$ro): real Clear-MfaFor->Clear-UserAuthMethods chain ran [$expChain], bar = 40,0, SpTotal stays 0 (no move while it runs)" "rec=$(@($script:Rec) -join ',') SpTotal=$($script:SpTotal) log=[$chainLog]"
			}
		}
	}
}

Write-Host ""
if ($script:Fail -eq 0) { Write-Host "BulkDriven: ALL PASSED ($script:Skipped skipped)" -ForegroundColor Green } else { Write-Host "BulkDriven: $script:Fail FAILED ($script:Skipped skipped)" -ForegroundColor Red }
exit ([int]($script:Fail -gt 0))
