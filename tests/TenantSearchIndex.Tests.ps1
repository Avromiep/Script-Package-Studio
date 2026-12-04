# TenantSearchIndex.Tests.ps1 - v3.4.11: the recipient search index + prefix cache must never serve
# the PREVIOUS tenant's people after a switch or sign-out. AST-loads the REAL ui.ps1 search/index
# functions + the REAL MainGUI.ps1 tenant handlers, drives them with Exchange mocked, and COUNTS every
# Exchange call. No Pester, no module install, no tenant, no WPF.
#   pwsh -NoProfile -File tests\TenantSearchIndex.Tests.ps1
$ErrorActionPreference = 'Stop'
$script:Fail = 0
$script:Skipped = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}

$repo = Split-Path $PSScriptRoot -Parent
$mg = Join-Path $repo 'MainGUI.ps1'
$uiPath = Join-Path $repo 'src\ui.ps1'

# ---- script state the functions read/write ----
$script:TenantSwitching = $false
$script:ActiveTenant = $null
$script:Settings = [pscustomobject]@{ bgSearch = $true }
$script:AcWorker = $null
$script:AcWorkerFail = ''
$script:AcQ = $null
$script:AcQGen = 0
$script:AcIndex = $null
$script:AcIndexKey = ''
$script:AcIndexPS = $null
$script:AcIndexAsync = $null
$script:AcIndexCap = 5000
$script:AcAnchorTerm = ''
$script:AcAnchorRows = @()
$script:AcAnchorTenant = ''
$script:SuppressTenantEvents = $false
$script:Tenants = [System.Collections.Generic.List[object]]::new()

# ---- load the REAL functions under test (by AST; never run the app) ----
$uiast = [System.Management.Automation.Language.Parser]::ParseFile($uiPath, [ref]$null, [ref]$null)
$mgast = [System.Management.Automation.Language.Parser]::ParseFile($mg, [ref]$null, [ref]$null)
$wantUi = 'Get-AcTenantKey','Reset-AcWorker','Clear-AcIndex','Clear-AcQuery','Step-AcWorker','Request-AcSearch',
	'Step-AcSearch','Start-AcIndex','Step-AcIndex','Test-AcHasIndex','Get-AcIndexMatches','Get-RecipientMatches',
	'Get-AcCacheNarrow','ConvertTo-AcRows','Format-AcMatches','Get-RecipientBucket','Get-RecipientTypeLabel',
	'Test-AcBgEnabled','Test-AcBusy'
$wantMg = 'Connect-Tenant','Add-TenantSignIn'
$texts = @()
foreach ($fn in $uiast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($wantUi -contains $fn.Name) { $texts += $fn.Extent.Text } }
foreach ($fn in $mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($wantMg -contains $fn.Name) { $texts += $fn.Extent.Text } }
. ([scriptblock]::Create($texts -join "`n`n"))
foreach ($n in $wantUi + $wantMg) { if (-not (Get-Command $n -ErrorAction SilentlyContinue)) { Write-Host "  FAIL  function $n not loaded" -ForegroundColor Red; exit 1 } }

# ---- the REAL TenantCombo SelectionChanged handler (for behaviour test h) ----
$selAst = $mgast.Find({ param($a) $a -is [System.Management.Automation.Language.ScriptBlockExpressionAst] -and $a.Extent.Text -match "\`$item\.Tag -eq 'add'" }, $true)
if (-not $selAst) { Write-Host "  FAIL  could not find the TenantCombo SelectionChanged handler" -ForegroundColor Red; exit 1 }
$script:SelHandler = $selAst.ScriptBlock.GetScriptBlock()

# ---- module isolation ----
Import-Module Microsoft.PowerShell.Utility -ErrorAction Stop
Import-Module Microsoft.PowerShell.Management -ErrorAction Stop
$PSModuleAutoLoadingPreference = 'None'

# ---- mocks + call counters ----
$script:SignedIn = $true
$script:MockConn = $null
$script:GciCount = 0            # Get-ConnectionInformation
$script:GetRecipientCount = 0
$script:GetEXORecipientCount = 0
$script:Rendered = $false
$script:DeferredRan = $false

function Test-SignedIn { return [bool]$script:SignedIn }
function Get-ConnectionInformation { param($ErrorAction) $script:GciCount++; if ($script:MockConn) { return $script:MockConn } return @() }
function Get-Recipient { param($Identity, $Anr, $Filter, $Properties, $ResultSize, $ErrorAction) $script:GetRecipientCount++; @() }
function Get-EXORecipient { param($Identity, $Filter, $Properties, $ResultSize, $ErrorAction) $script:GetEXORecipientCount++; @() }
function Update-AcStatus { }
function Write-BgLog { param($m) }
function Write-BgOnce { param($m) }
function Get-RecipientTypeLabel([string]$Rtd) { 'label' }
function Get-RecipientBucket([string]$Rtd) { 'Any' }
# used only by test h
function Start-DeferredSignIn([scriptblock]$Action) { $script:DeferredRan = $true }   # do NOT run the action
function Confirm-RequiredModules { return $script:ModulesOk }
function Update-TenantCombo { }
$script:ModulesOk = $true

function Set-Conn([string]$Tid, [string]$Org = 'org', [string]$Upn = 'u@x.com') {
	if ($Tid) { $script:MockConn = [pscustomobject]@{ TenantId = $Tid; Organization = $Org; UserPrincipalName = $Upn } }
	else { $script:MockConn = $null }
}
function KeyOf([string]$Tid, [string]$Org = 'org', [string]$Upn = 'u@x.com') { "$Tid|$Org|$Upn" }
function ResetCounts { $script:GciCount = 0; $script:GetRecipientCount = 0; $script:GetEXORecipientCount = 0; $script:Rendered = $false }
function FakeAsync([bool]$Done) { [pscustomobject]@{ IsCompleted = $Done } }
# a fake PowerShell handle whose EndInvoke returns given rows (or throws), tracking the call
function FakePS([object[]]$Rows, [bool]$Throw = $false) {
	$o = [pscustomobject]@{ Ended = $false }
	$o | Add-Member ScriptMethod EndInvoke { param($a) $this.Ended = $true; if ($Throw) { throw 'boom' }; return $Rows }.GetNewClosure()
	$o | Add-Member ScriptMethod Dispose { }
	$o | Add-Member ScriptMethod Stop { }
	return $o
}

$aRows = @([pscustomobject]@{ DisplayName = 'Alice A'; PrimarySmtpAddress = 'alice@a.com'; Alias = 'alice'; RecipientTypeDetails = 'UserMailbox' })

# ========================= a. Test-AcHasIndex binds to the live tenant =========================
Write-Host "a. Test-AcHasIndex: true for the live tenant, false after the live key moves"
$script:SignedIn = $true; $script:TenantSwitching = $false
Set-Conn 'A'
$script:AcWorker = @{ Ready = $true; Key = (KeyOf 'A') }
$script:AcIndex = @([pscustomobject]@{ Name = 'Alice A'; Email = 'alice@a.com'; Alias = 'alice'; Rtd = 'UserMailbox'; Label = 'label' })
$script:AcIndexKey = (KeyOf 'A')
Assert ((Test-AcHasIndex) -eq $true) "index loaded for live tenant A => Test-AcHasIndex true"
Set-Conn 'B'   # live key is now B, index key is still A, no reset
Assert ((Test-AcHasIndex) -eq $false) "live key moved to B, index key still A => Test-AcHasIndex false"
Assert ($null -eq (Get-AcIndexMatches 'al' 'Any' 10)) "Get-AcIndexMatches returns null once the live key moved"

# ========================= b. while switching: everything refuses =========================
Write-Host "b. TenantSwitching: no index, no worker ready, no live search"
$script:TenantSwitching = $true
Set-Conn 'A'; $script:AcWorker = @{ Ready = $true; Key = (KeyOf 'A') }; $script:AcIndex = @([pscustomobject]@{ Name='x'; Email='x@a.com'; Alias='x'; Rtd='UserMailbox'; Label='l' }); $script:AcIndexKey = (KeyOf 'A')
Assert ((Test-AcHasIndex) -eq $false) "switching => Test-AcHasIndex false"
Assert ($null -eq (Get-AcIndexMatches 'x' 'Any' 10)) "switching => Get-AcIndexMatches null"
# leftover worker whose connect is complete: Step-AcWorker must not EndInvoke or mark it ready
$ps = FakePS @('ok')
$script:AcWorker = @{ Ready = $false; Key = (KeyOf 'A'); ConnPS = $ps; ConnAsync = (FakeAsync $true); Started = [datetime]::Now; RS = $null }
$before = $script:AcWorker
$res = Step-AcWorker
Assert ($res -eq 'wait') "Step-AcWorker returns 'wait' while switching" "got=$res"
Assert (($script:AcWorker -eq $before) -and (-not $script:AcWorker.Ready) -and (-not $ps.Ended)) "no EndInvoke, Ready stays false, no new worker"
# live search refuses before any Get-ConnectionInformation / Get-Recipient
ResetCounts
$m = @(Get-RecipientMatches 'alice' 'Any' 10)
Assert ($m.Count -eq 0 -and $script:GetRecipientCount -eq 0 -and $script:GetEXORecipientCount -eq 0 -and $script:GciCount -eq 0) "Get-RecipientMatches @() with 0 Get-Recipient and 0 Get-ConnectionInformation while switching" "n=$($m.Count) gr=$($script:GetRecipientCount) gci=$($script:GciCount)"
$script:TenantSwitching = $false

# ========================= d. after the flag clears, tenant B works again =========================
Write-Host "d. after the switch: index key B + live B => Test-AcHasIndex true again"
$script:SignedIn = $true; $script:TenantSwitching = $false
Set-Conn 'B'
$script:AcWorker = @{ Ready = $true; Key = (KeyOf 'B') }
$script:AcIndex = @([pscustomobject]@{ Name='Bob B'; Email='bob@b.com'; Alias='bob'; Rtd='UserMailbox'; Label='label' })
$script:AcIndexKey = (KeyOf 'B')
Assert ((Test-AcHasIndex) -eq $true) "new tenant B index is usable after the switch clears"

# ========================= f. no stale write after a reset / key change =========================
Write-Host "f. in-flight results for the old tenant are dropped (index, search, worker, failed fallback)"
# in-flight INDEX load for A finishes while live key is now B -> dropped, cache emptied
$script:SignedIn = $true; $script:TenantSwitching = $false
Set-Conn 'B'
$script:AcIndex = $null
$script:AcIndexPS = FakePS $aRows
$script:AcIndexAsync = FakeAsync $true
$script:AcIndexKey = (KeyOf 'A')
$script:AcAnchorTerm = 'SENT'; $script:AcAnchorRows = @('x'); $script:AcAnchorTenant = 'A'
Step-AcIndex
Assert ($null -eq $script:AcIndex) "Step-AcIndex drops A's rows when the live key is B"
Assert ($script:AcAnchorTerm -eq '' -and $script:AcAnchorRows.Count -eq 0 -and $script:AcAnchorTenant -eq '') "the prefix cache is cleared after the drop"

# in-flight SEARCH completes for A while live is B -> no Render, no cache write
Set-Conn 'B'
$script:AcAnchorTerm = 'SENT'
$script:Rendered = $false
$script:AcQ = @{ PS = (FakePS $aRows); Async = (FakeAsync $true); Stamp = (KeyOf 'A'); Render = { $script:Rendered = $true }; Term = 'al'; Prefer = 'Any'; Max = 10 }
Step-AcSearch
Assert (-not $script:Rendered) "Step-AcSearch makes no Render call when the live key moved since the query"
Assert ($script:AcAnchorTerm -eq 'SENT') "Step-AcSearch writes no prefix cache for a stale result"

# stale worker: Request-AcSearch starts no query when worker.Key != live
$rs = [runspacefactory]::CreateRunspace(); $rs.Open()
try {
	Set-Conn 'B'
	$script:AcWorker = @{ Ready = $true; Key = (KeyOf 'A'); RS = $rs }
	$script:AcQ = $null
	Request-AcSearch 'al' 'Any' 10 { }
	Assert ($null -eq $script:AcQ) "Request-AcSearch starts no query when the worker belongs to a different tenant (G9)"
	# keys match: the query is stamped with the live key from Get-AcTenantKey
	$script:AcWorker.Key = (KeyOf 'B')
	Request-AcSearch 'al' 'Any' 10 { }
	Assert ($null -ne $script:AcQ -and $script:AcQ.Stamp -eq (KeyOf 'B')) "a started query carries the live key as its stamp" "stamp=$($script:AcQ.Stamp)"
	Clear-AcQuery
}
finally { try { $rs.Close(); $rs.Dispose() } catch {} }

# failed query whose live key changed since the request -> no Render, no cache
Set-Conn 'B'
$script:Rendered = $false
$script:AcQ = @{ PS = (FakePS @() $true); Async = (FakeAsync $true); Stamp = (KeyOf 'A'); Render = { $script:Rendered = $true }; Term = 'al'; Prefer = 'Any'; Max = 10 }
Step-AcSearch
Assert (-not $script:Rendered) "a failed query with a changed live key makes no Render call and no sync fallback"

# ========================= g. not signed in / empty live key =========================
Write-Host "g. not signed in (or empty live key): no index, no live lookup"
# not signed in
$script:SignedIn = $false; $script:TenantSwitching = $false
Set-Conn 'A'
$script:AcWorker = @{ Ready = $true; Key = (KeyOf 'A') }; $script:AcIndex = @([pscustomobject]@{ Name='x'; Email='x@a.com'; Alias='x'; Rtd='UserMailbox'; Label='l' }); $script:AcIndexKey = (KeyOf 'A')
$script:AcAnchorTerm = 'x'; $script:AcAnchorRows = @('x'); $script:AcAnchorTenant = 'A'
Assert ((Test-AcHasIndex) -eq $false) "not signed in => Test-AcHasIndex false (even with a leftover index)"
Assert ($null -eq (Get-AcIndexMatches 'x' 'Any' 10)) "not signed in => Get-AcIndexMatches null"
ResetCounts
$m = @(Get-RecipientMatches 'alice' 'Any' 10)
Assert ($m.Count -eq 0 -and $script:GetRecipientCount -eq 0 -and $script:GetEXORecipientCount -eq 0 -and $script:GciCount -eq 0) "not signed in: @() with 0 Get-Recipient / Get-EXORecipient / Get-ConnectionInformation" "gci=$($script:GciCount)"
# signed in but no live connection (empty key): still no lookup
$script:SignedIn = $true
Set-Conn ''   # Get-ConnectionInformation returns nothing -> Get-AcTenantKey ''
Assert ((Test-AcHasIndex) -eq $false) "empty live key => Test-AcHasIndex false"
ResetCounts
$m = @(Get-RecipientMatches 'alice' 'Any' 10)
Assert ($m.Count -eq 0 -and $script:GetRecipientCount -eq 0 -and $script:GetEXORecipientCount -eq 0) "empty live key: @() with no Get-Recipient / Get-EXORecipient lookup"

# ========================= h. "+ Add a tenant" branch + the early-return flag resets =========================
Write-Host "h. '+ Add a tenant' branch sets the flag + resets; early returns clear the flag"
$script:SignedIn = $true; $script:TenantSwitching = $false; $script:ActiveTenant = $null; $script:DeferredRan = $false
# leftover index + prefix cache that the branch must clear (via the REAL Reset-AcWorker)
$script:AcWorker = @{ Ready = $true; Key = (KeyOf 'A') }
$script:AcIndex = @([pscustomobject]@{ Name='x'; Email='x@a.com'; Alias='x'; Rtd='UserMailbox'; Label='l' }); $script:AcIndexKey = (KeyOf 'A')
$script:AcAnchorTerm = 'x'; $script:AcAnchorRows = @('x'); $script:AcAnchorTenant = 'A'
$fakeS = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ Tag = 'add' }; IsDropDownOpen = $true; SelectedIndex = 0 }
& $script:SelHandler $fakeS $null
Assert ($script:TenantSwitching -eq $true) "the '+ Add a tenant' branch set TenantSwitching true"
Assert ($script:DeferredRan) "the branch deferred the interactive sign-in"
Assert ($null -eq $script:AcIndex -and $script:AcAnchorTerm -eq '') "Reset-AcWorker ran: the index and prefix cache are empty"
# Add-TenantSignIn with modules missing clears the flag (so scripts aren't stuck refused)
$script:TenantSwitching = $true; $script:ModulesOk = $false
Add-TenantSignIn
Assert ($script:TenantSwitching -eq $false) "Add-TenantSignIn modules-missing return clears TenantSwitching"
$script:ModulesOk = $true
# deferred Connect-Tenant $null (as after the saved-tenant branch) clears the flag
$script:TenantSwitching = $true
Connect-Tenant $null
Assert ($script:TenantSwitching -eq $false) "Connect-Tenant `$null (deferred) clears TenantSwitching (G11)"

# ========================= c. static: flag/reset wiring in MainGUI (all 4 switch contexts) =========================
Write-Host "c. static: Reset-AcWorker after the flag set + before any Connect/Disconnect/defer; no pumps added; early returns clear the flag"
function FnText([string]$Name) { foreach ($f in $mgast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $a.Name -eq $Name }, $true)) { return $f.Extent.Text }; return '' }
$connText = FnText 'Connect-Tenant'
$addText  = FnText 'Add-TenantSignIn'
$selText  = $selAst.Extent.Text
$splitIx  = $selText.IndexOf('if ($script:ActiveTenant -ne $item.Tag)')
$addBranch   = if ($splitIx -ge 0) { $selText.Substring(0, $splitIx) } else { $selText }
$savedBranch = if ($splitIx -ge 0) { $selText.Substring($splitIx) } else { $selText }

# ordering: flag=$true ... Reset-AcWorker ... (first Connect-*/Disconnect-*/Start-DeferredSignIn)
function OrderOk([string]$Text, [string]$What) {
	$flag = $Text.IndexOf('$script:TenantSwitching = $true')
	$reset = $Text.IndexOf('Reset-AcWorker', [Math]::Max(0, $flag))
	$mnext = [regex]::Match($Text.Substring([Math]::Max(0, $flag)), 'Connect-ExchangeOnline|Connect-MgGraph|Disconnect-ExchangeOnline|Disconnect-MgGraph|Start-DeferredSignIn')
	$next = if ($mnext.Success) { $flag + $mnext.Index } else { [int]::MaxValue }
	$ok = ($flag -ge 0 -and $reset -ge 0 -and $flag -lt $reset -and $reset -lt $next)
	Assert $ok "${What}: Reset-AcWorker is after the flag set and before any Connect/Disconnect/defer" "flag=$flag reset=$reset next=$next"
}
OrderOk $connText 'Connect-Tenant'
OrderOk $addText 'Add-TenantSignIn'
OrderOk $savedBranch 'saved-tenant combo branch'
OrderOk $addBranch '"+ Add a tenant" combo branch'

# no pump calls added between the flag set and its finally (Connect-Tenant / Add-TenantSignIn)
function NoPumpsBetween([string]$Text, [string]$What) {
	$flag = $Text.IndexOf('$script:TenantSwitching = $true')
	$fin  = $Text.IndexOf('finally { $script:TenantSwitching = $false }')
	$seg  = if ($flag -ge 0 -and $fin -gt $flag) { $Text.Substring($flag, $fin - $flag) } else { '' }
	$hit  = [regex]::IsMatch($seg, 'Update-UiNow|Set-ItemStatus|Step-Progress|Complete-Progress')
	Assert ($seg -and -not $hit) "${What}: no Update-UiNow/Set-ItemStatus/Step-Progress/Complete-Progress between the flag set and its finally"
}
NoPumpsBetween $connText 'Connect-Tenant'
NoPumpsBetween $addText 'Add-TenantSignIn'

# the two early returns set the flag to $false
Assert ([regex]::IsMatch($connText, 'if \(-not \$Tenant\) \{ \$script:TenantSwitching = \$false; return \}')) "Connect-Tenant empty-tenant return sets the flag false"
Assert ([regex]::IsMatch($addText, 'if \(-not \(Confirm-RequiredModules\)\) \{ \$script:TenantSwitching = \$false; return \}')) "Add-TenantSignIn modules-missing return sets the flag false"

Write-Host ""
$msg = "TENANT SEARCH INDEX TESTS:"
if ($script:Skipped) { $msg += " $($script:Skipped) skipped;" }
if ($script:Fail) { Write-Host "$msg $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "$msg all passed" -ForegroundColor Green
exit 0
