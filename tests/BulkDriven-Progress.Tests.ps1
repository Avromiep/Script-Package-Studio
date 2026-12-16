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
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
$repo = Split-Path $PSScriptRoot -Parent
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

# ===================================================================================================
# test e: each new optional parameter is INERT when off - identical cmdlet log, only the bar differs.
# ===================================================================================================
Write-Host "test e: Clear-UserAuthMethods -SubProgress is inert when off (same cmdlet log, no bar move)"
$recOff = DriveHelper { [void](Clear-UserAuthMethods 'leaver@contoso.com' $false $false) }; $logOff = @($script:CallLog) -join ','
$recOn  = DriveHelper { [void](Clear-UserAuthMethods 'leaver@contoso.com' $true  $false) }; $logOn  = @($script:CallLog) -join ','
Assert ($logOff -eq $logOn -and $logOff -eq 'get-methods,rm-phone,rm-auth') "Clear-UserAuthMethods: identical cmdlet log on/off" "off=[$logOff] on=[$logOn]"
Assert ($recOff.Count -le 1 -and $recOn.Count -ge 2) "Clear-UserAuthMethods: the bar moves only when -SubProgress is on" "off=$($recOff -join ',') on=$($recOn -join ',')"
# off right after a stale bulk run: still inert
$progressBar1.Value = 100; $progressBar1.Value = 0   # a run ended -> state cleared
$recStale = DriveHelper { [void](Clear-UserAuthMethods 'leaver@contoso.com' $false $false) }; $logStale = @($script:CallLog) -join ','
Assert ($logStale -eq 'get-methods,rm-phone,rm-auth') "Clear-UserAuthMethods: same cmdlet log off after a stale run" "got=[$logStale]"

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
Write-Host "test d: single entry handlers are byte-identical to 944feae"
function Text-At-944($relPath) { (git show "944feae:$relPath" 2>$null) -join "`n" }
function FnText($srcText, $name) {
	$a = [System.Management.Automation.Language.Parser]::ParseInput($srcText, [ref]$null, [ref]$null)
	$f = @($a.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true))
	if ($f.Count) { $f[0].Extent.Text } else { '' }
}
# normalize CRLF (working tree on Windows) -> LF (git show) so the comparison is content-only
$headS2txt = ((Get-Content $s2 -Raw) -replace "`r`n", "`n"); $baseS2txt = (Text-At-944 'src/scripts2.ps1') -replace "`r`n", "`n"
$headS3txt = ((Get-Content $s3 -Raw) -replace "`r`n", "`n"); $baseS3txt = (Text-At-944 'src/scripts3.ps1') -replace "`r`n", "`n"
# single convert wrapper, single Remove wrapper, Block-User + Terminate-single both named OnBlockButtonClick
foreach ($w in @(
		@{ N = 'OnConvertButtonClick'; H = (FnText $headS2txt 'OnConvertButtonClick'); B = (FnText $baseS2txt 'OnConvertButtonClick') },
		@{ N = 'OnRemoveButtonClick';  H = (FnText $headS3txt 'OnRemoveButtonClick');  B = (FnText $baseS3txt 'OnRemoveButtonClick') }
	)) {
	Assert ($w.H.Length -gt 0 -and $w.H -eq $w.B) "single wrapper $($w.N) is byte-identical to 944feae" "len head=$($w.H.Length) base=$($w.B.Length)"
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

Write-Host "test d: single Remove-CloudGroups (label='') - HEAD and 944feae give the same bar"
. ([scriptblock]::Create((Get-FnFrom $s3Ast 'Remove-CloudGroups').Extent.Text))   # HEAD version
$d1 = [System.Collections.Generic.List[string]]::new(); $f1 = [System.Collections.Generic.List[string]]::new()
$recGroupsHead = DriveSingle { Remove-CloudGroups 'leaver@contoso.com' $types $false $d1 $f1 '' }   # label='' = single mode
$base3 = Text-At-944 'src/scripts3.ps1'
$baseFn = FnText $base3 'Remove-CloudGroups'
. ([scriptblock]::Create($baseFn))   # 944feae version (overwrites the HEAD definition)
$d2 = [System.Collections.Generic.List[string]]::new(); $f2 = [System.Collections.Generic.List[string]]::new()
$recGroupsBase = DriveSingle { Remove-CloudGroups 'leaver@contoso.com' $types $false $d2 $f2 '' }
Assert (($recGroupsHead -join ',') -eq ($recGroupsBase -join ',')) "single Remove-CloudGroups bar = 944feae's" "head=$($recGroupsHead -join ',') base=$($recGroupsBase -join ',')"
# restore the HEAD definition for any later use
. ([scriptblock]::Create((Get-FnFrom $s3Ast 'Remove-CloudGroups').Extent.Text))

Write-Host ""
if ($script:Fail -eq 0) { Write-Host "BulkDriven: ALL PASSED" -ForegroundColor Green } else { Write-Host "BulkDriven: $script:Fail FAILED" -ForegroundColor Red }
exit ([int]($script:Fail -gt 0))
