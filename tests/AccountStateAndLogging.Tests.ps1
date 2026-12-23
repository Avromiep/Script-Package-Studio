# AccountStateAndLogging.Tests.ps1 - v3.4.19
#   Piece 3: the Enable / Disable AD account tool's helpers (Find-AdUsersForEnableDisable, Read-AdAccount-
#            Status, Enable-OneAdAccount, Disable-OneAdAccount) - read-only finder, fail-closed status read,
#            enable-also-unlocks, disable.
#   Piece 2: the run-history logging helpers (Get-SpsRunStamp carries no address, Write-SpsAllLog masks
#            emails on disk, Limit-SpsLogFile trims, the Start-Transcript shadow forces -Append + a header).
# AST-loaded, mock-only, no AD, no tenant, no real transcript. Works with TEMP/TMP set or unset (its own
# temp dir lives under the tests folder, not %TEMP%).
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
$repo = Split-Path $PSScriptRoot -Parent
$ui = Join-Path $repo 'src\ui.ps1'
$s2 = Join-Path $repo 'src\scripts2.ps1'
$mg = Join-Path $repo 'MainGUI.ps1'
function Fn-Text($file, $name) {
	$ast = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$null, [ref]$null)
	$fn = @($ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name }, $true))[0]
	if (-not $fn) { Write-Host "  FAIL  could not extract $name from $file" -ForegroundColor Red; exit 1 }
	return $fn.Extent.Text
}

# ---- shared AD mocks ----
$script:AdModule = $true
$script:AdUsers = @()
$script:AdThrow = $false
$script:LastLdap = ''
$script:LastFilter = ''
$script:Calls = [System.Collections.Generic.List[string]]::new()
$script:UnlockThrow = $false
function Test-ADModule { $script:AdModule }
function Import-Module { param([Parameter(ValueFromRemainingArguments = $true)]$a) }
function Set-ItemStatus { param($t) }
function Get-ADUser {
	param($Identity, $Filter, $LDAPFilter, $ResultSetSize, $Properties, $ErrorAction)
	if ($LDAPFilter) { $script:LastLdap = $LDAPFilter }
	if ($Filter) { $script:LastFilter = $Filter }
	if ($script:AdThrow) { throw [System.InvalidOperationException]::new('the AD server is down') }
	return $script:AdUsers
}
function Enable-ADAccount { param($Identity, $ErrorAction) $script:Calls.Add("enable:$Identity") }
function Disable-ADAccount { param($Identity, $ErrorAction) $script:Calls.Add("disable:$Identity") }
function Unlock-ADAccount { param($Identity, $ErrorAction) $script:Calls.Add("unlock:$Identity"); if ($script:UnlockThrow) { throw 'cannot unlock' } }

. ([scriptblock]::Create((Fn-Text $ui 'Find-AdUsersForEnableDisable')))
. ([scriptblock]::Create((Fn-Text $ui 'Read-AdAccountStatus')))
. ([scriptblock]::Create((Fn-Text $s2 'Enable-OneAdAccount')))
. ([scriptblock]::Create((Fn-Text $s2 'Disable-OneAdAccount')))

# ================= Find-AdUsersForEnableDisable =================
Write-Host "Find-AdUsersForEnableDisable (read-only dropdown finder)"
$script:AdModule = $true; $script:AdThrow = $false
Assert ((@(Find-AdUsersForEnableDisable 'a')).Count -eq 0) "finder: under 2 chars returns nothing (no list, never 'not found')"
$script:AdUsers = @(
	[pscustomobject]@{ DisplayName = 'Jane Doe'; Name = 'Jane Doe'; SamAccountName = 'jdoe'; UserPrincipalName = 'jdoe@contoso.com'; mail = ''; Enabled = $true },
	[pscustomobject]@{ DisplayName = 'Jack Doe'; Name = 'Jack Doe'; SamAccountName = 'jack'; UserPrincipalName = 'jack@contoso.com'; mail = ''; Enabled = $false }
)
$r = @(Find-AdUsersForEnableDisable 'do')
Assert ($r.Count -eq 2 -and (@($r | Where-Object { $_.IsInfo }).Count -eq 0) -and (@($r | Where-Object { -not $_.Pickable }).Count -eq 0)) "finder: returns pickable rows for matches" "count=$($r.Count)"
Assert (($r | Where-Object { $_.Sam -eq 'jdoe' }).QueryText -eq 'do') "finder: rows carry QueryText (for the picker's stale-row guard)"
Assert ((($r | Where-Object { $_.Sam -eq 'jack' }).Enabled) -eq $false) "finder: a row reflects Enabled = false"
$script:AdUsers = @()
$null = Find-AdUsersForEnableDisable 'a*)(b'
Assert ($script:LastLdap -eq '(anr=a\2a\29\28b)') "finder: the ANR filter escapes * ( )" "got=$($script:LastLdap)"
$r = @(Find-AdUsersForEnableDisable 'zzz')
Assert ($r.Count -eq 1 -and $r[0].IsInfo -and -not $r[0].Pickable -and $r[0].Reason -match 'No AD user found') "finder: no hits -> one non-pickable info row"
$script:AdThrow = $true
$r = @(Find-AdUsersForEnableDisable 'jo'); $script:AdThrow = $false
Assert ($r.Count -eq 1 -and $r[0].IsInfo -and $r[0].Reason -match "Couldn't check AD" -and $r[0].Reason -notmatch 'server is down') "finder: an AD error -> info row 'Couldn't check AD' (no raw message, never 'not found')"
$script:AdModule = $false
$r = @(Find-AdUsersForEnableDisable 'jo'); $script:AdModule = $true
Assert ($r.Count -eq 1 -and $r[0].IsInfo -and $r[0].Reason -match "isn't available") "finder: no AD module -> info row"

# ================= Read-AdAccountStatus =================
Write-Host "Read-AdAccountStatus (fail-closed status read)"
$script:AdUsers = @([pscustomobject]@{ DisplayName = 'Jane'; Name = 'Jane'; SamAccountName = 'jdoe'; Enabled = $true; LockedOut = $false })
$st = Read-AdAccountStatus 'jdoe'
Assert ($st.Found -and $st.Enabled -and -not $st.LockedOut -and $st.Sam -eq 'jdoe') "status: enabled, not locked"
$script:AdUsers = @([pscustomobject]@{ DisplayName = 'Jane'; Name = 'Jane'; SamAccountName = 'jdoe'; Enabled = $false; LockedOut = $true })
$st = Read-AdAccountStatus 'jdoe'
Assert ((-not $st.Enabled) -and $st.LockedOut -and $st.Found) "status: disabled + locked out"
$script:AdUsers = @()
$st = Read-AdAccountStatus 'nope'
Assert ((-not $st.Found) -and $st.Error -eq '') "status: not found -> Found = false, no error"
$script:AdThrow = $true
$st = Read-AdAccountStatus 'jdoe'; $script:AdThrow = $false
Assert ((-not $st.Found) -and $st.Error) "status: an AD error fails CLOSED (Found = false, Error set - never a safe state)"
$script:AdUsers = @()
$null = Read-AdAccountStatus "o'brien"
Assert ($script:LastFilter -eq "SamAccountName -eq 'o''brien'") "status: the exact filter doubles the apostrophe" "got=$($script:LastFilter)"

# ================= Enable-OneAdAccount / Disable-OneAdAccount =================
Write-Host "Enable-OneAdAccount / Disable-OneAdAccount (write helpers)"
$script:Calls.Clear(); $script:UnlockThrow = $false
Enable-OneAdAccount 'jdoe'
Assert (($script:Calls -contains 'enable:jdoe') -and ($script:Calls -contains 'unlock:jdoe')) "enable: calls Enable-ADAccount AND clears the lockout (Unlock-ADAccount)" "calls=$($script:Calls -join ',')"
$script:Calls.Clear(); $script:UnlockThrow = $true
$threw = $false; try { Enable-OneAdAccount 'jdoe' } catch { $threw = $true }
$script:UnlockThrow = $false
Assert ((-not $threw) -and ($script:Calls -contains 'enable:jdoe')) "enable: a failed unlock doesn't throw - the enable still succeeded" "threw=$threw calls=$($script:Calls -join ',')"
$script:Calls.Clear()
Disable-OneAdAccount 'jdoe'
Assert ($script:Calls -contains 'disable:jdoe') "disable: calls Disable-ADAccount" "calls=$($script:Calls -join ',')"

# ================= logging helpers (piece 2) =================
Write-Host "run-history logging helpers"
. ([scriptblock]::Create((Fn-Text $mg 'Get-SpsRunStamp')))
. ([scriptblock]::Create((Fn-Text $mg 'Write-SpsAllLog')))
. ([scriptblock]::Create((Fn-Text $mg 'Limit-SpsLogFile')))
$emailRx = [regex]'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}'
$script:ActiveTenant = [pscustomobject]@{ name = 'Contoso Ltd'; tenantId = '11111111-2222-3333-4444-555555555555' }
$stamp = Get-SpsRunStamp
Assert ($stamp -match 'ran by' -and $stamp -match 'Contoso Ltd' -and $stamp -match '555555555555') "stamp: carries operator + tenant name + tenant id"
Assert (-not $emailRx.IsMatch($stamp)) "stamp: contains no email address" "stamp=$stamp"
$script:ActiveTenant = $null
Assert ((Get-SpsRunStamp) -match 'not signed in') "stamp: says 'not signed in' when there's no active tenant"

$tmp = Join-Path $PSScriptRoot ("_tmp_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
try {
	$script:SpsLogDir = $tmp
	$script:SpsAllLogPath = Join-Path $tmp '_All.log'
	$script:SpsLogCap = 1048576
	$script:LogEmailRegex = $emailRx
	Write-SpsAllLog '[1:00:00 PM]  blocked leaver@contoso.com - 1 account, 2 licenses'
	$content = Get-Content -LiteralPath $script:SpsAllLogPath -Raw
	Assert ($content -match '\*\*\*' -and $content -notmatch 'leaver@contoso\.com') "_All.log: email addresses are masked on disk (counts/text kept)"
	Assert ($content -match '1 account, 2 licenses') "_All.log: the non-address text is preserved"

	$big = Join-Path $tmp 'big.txt'
	Set-Content -LiteralPath $big -Value (("some log line here`r`n") * 400) -NoNewline
	$before = (Get-Item -LiteralPath $big).Length
	Limit-SpsLogFile $big 500
	$after = (Get-Item -LiteralPath $big).Length
	Assert ($before -gt 500 -and $after -lt $before -and (Get-Content -LiteralPath $big -Raw) -match 'older entries trimmed') "Limit-SpsLogFile: trims an oversized log (oldest first) and marks it" "before=$before after=$after"
} finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }

$stText = Fn-Text $mg 'Start-Transcript'
Assert ($stText.Contains('$fwd[''Append''] = $true')) "Start-Transcript shadow: forces -Append (so each run's log is kept, not overwritten)"
Assert ($stText.Contains('Get-SpsRunStamp')) "Start-Transcript shadow: stamps the operator/tenant run header"
Assert ($stText.Contains('Microsoft.PowerShell.Host\Start-Transcript')) "Start-Transcript shadow: calls the real cmdlet (Microsoft.PowerShell.Host, not .Utility)"

Write-Host ""
if ($script:Fail) { Write-Host "ACCOUNT-STATE + LOGGING TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "ACCOUNT-STATE + LOGGING TESTS: all passed" -ForegroundColor Green
exit 0
