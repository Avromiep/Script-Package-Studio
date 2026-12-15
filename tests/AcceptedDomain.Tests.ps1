# AcceptedDomain.Tests.ps1 - the accepted-domain compare is case-insensitive and shape-proof.
# Drives the REAL Get-AcceptedDomainList / Test-IsExternalAddress / Add-OneAlias (AST-loaded from
# scripts1.ps1) with mocked Get-AcceptedDomain + Set-Mailbox. No tenant, no real cmdlets.
# Plain PowerShell, no Pester.  Run:  pwsh -NoProfile -File tests\AcceptedDomain.Tests.ps1
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
$repo = Split-Path $PSScriptRoot -Parent
$s1 = Join-Path $repo 'src\scripts1.ps1'
$s1ast = [System.Management.Automation.Language.Parser]::ParseFile($s1, [ref]$null, [ref]$null)
$want = 'Get-AcceptedDomainList','Test-IsExternalAddress','Add-OneAlias'
$texts = @()
foreach ($fn in $s1ast.FindAll({ param($a) $a -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) { if ($want -contains $fn.Name) { $texts += $fn.Extent.Text } }
foreach ($n in $want) { if (-not ($texts -join "`n" | Select-String -SimpleMatch "function $n")) { Write-Host "  FAIL  could not extract $n from scripts1.ps1" -ForegroundColor Red; exit 1 } }

# ---- module isolation + mocks (defined BEFORE the real functions are dot-sourced) ----
Import-Module Microsoft.PowerShell.Utility -ErrorAction Stop
$PSModuleAutoLoadingPreference = 'None'
$script:Domains = @('contoso.com')   # what the tenant "returns"
$script:ThrowAD = $false
function Get-AcceptedDomain { param($ErrorAction) if ($script:ThrowAD) { throw 'AD lookup exploded' }; $script:Domains | ForEach-Object { [pscustomobject]@{ DomainName = $_ } } }
$script:SetMbx = [System.Collections.Generic.List[string]]::new()
function Set-Mailbox { param($Identity,$WindowsEmailAddress,$EmailAddresses,$ErrorAction) $script:SetMbx.Add("$Identity|$WindowsEmailAddress|$($EmailAddresses.Add)") }
foreach ($n in 'Get-AcceptedDomain','Set-Mailbox') { $c = Get-Command $n -EA SilentlyContinue; if (-not $c -or $c.CommandType -ne 'Function') { Write-Host "  FAIL  mock $n is not a Function" -ForegroundColor Red; exit 1 } }

. ([scriptblock]::Create($texts -join "`n`n"))

$HS = [System.Collections.Generic.HashSet[string]]

# ===================== (a) one object of type HashSet, never an unrolled array/string =====================
Write-Host "(a) Get-AcceptedDomainList returns a single HashSet object"
$script:Domains = @('contoso.com')
$one = Get-AcceptedDomainList
Assert ($one -is $HS) "(a) one domain -> a HashSet (not a bare string)" "type=$($one.GetType().Name)"
Assert ((@(Get-AcceptedDomainList)).Count -eq 1) "(a) one domain -> the result does not unroll"
$script:Domains = @('contoso.com','fabrikam.com')
$many = Get-AcceptedDomainList
Assert ($many -is $HS) "(a) several domains -> a HashSet (not an Object[])" "type=$($many.GetType().Name)"
Assert ((@(Get-AcceptedDomainList)).Count -eq 1 -and $many.Count -eq 2) "(a) several domains -> one object holding 2 entries"

# ===================== (b) several accepted domains: all casings/trims internal =====================
Write-Host "(b) several domains: mixed case, trailing space, trailing dot all internal"
$script:Domains = @('contoso.com','fabrikam.com')
$acc = Get-AcceptedDomainList
foreach ($addr in 'Jane@Contoso.com','JANE@CONTOSO.COM','jane@contoso.com','jane@contoso.com   ','jane@contoso.com.') {
	Assert (-not (Test-IsExternalAddress $addr $acc)) "(b) internal: '$addr'"
}
Assert (-not (Test-IsExternalAddress 'bob@fabrikam.com' $acc)) "(b) the second accepted domain is internal too"

# ===================== (c) one accepted domain: no substring, no suffix match =====================
Write-Host "(c) one domain: exact match only (no substring, no subdomain)"
$script:Domains = @('contoso.com')
$acc1 = Get-AcceptedDomainList
Assert (-not (Test-IsExternalAddress 'Jane@Contoso.com' $acc1)) "(c) exact (mixed case) is internal"
Assert (Test-IsExternalAddress 'x@ntoso.com' $acc1) "(c) a substring of the domain is external (no substring test)"
Assert (Test-IsExternalAddress 'x@a.contoso.com' $acc1) "(c) a subdomain is external (exact match, not a suffix match)"
Assert (Test-IsExternalAddress 'x@contoso.com.evil.com' $acc1) "(c) a domain that merely starts with it is external"

# ===================== (d) mock returns mixed-case domain, address lower =====================
Write-Host "(d) tenant returns 'Contoso.com', address lower-case: internal"
$script:Domains = @('Contoso.com')
$accD = Get-AcceptedDomainList
Assert (-not (Test-IsExternalAddress 'jane@contoso.com' $accD)) "(d) mixed-case accepted domain still matches a lower-case address"

# ===================== (e) a real external address, and no-@ =====================
Write-Host "(e) real external is external; no '@' is not flagged"
$script:Domains = @('contoso.com')
$accE = Get-AcceptedDomainList
Assert (Test-IsExternalAddress 'user@other.com' $accE) "(e) other.com is external"
Assert (-not (Test-IsExternalAddress 'nosignhere' $accE)) "(e) an address with no '@' is not flagged external"

# ===================== (f) empty list / throwing lookup => $null, nothing flagged =====================
Write-Host "(f) empty list and a throwing lookup both return null; nothing external"
$script:Domains = @()
$accEmpty = Get-AcceptedDomainList
Assert ($null -eq $accEmpty) "(f) an empty accepted list returns null"
Assert (-not (Test-IsExternalAddress 'user@other.com' $accEmpty)) "(f) with a null set nothing is flagged external"
$script:Domains = @('contoso.com'); $script:ThrowAD = $true
$accThrow = Get-AcceptedDomainList
$script:ThrowAD = $false
Assert ($null -eq $accThrow) "(f) a throwing lookup returns null (fails safe)"
Assert (-not (Test-IsExternalAddress 'user@other.com' $accThrow)) "(f) with a null set (lookup failed) nothing is flagged external"

# shape-proofing: even if $Accepted arrives as an Object[] or a bare string, the answer is right
Write-Host "(f2) shape-proof: array or bare string still compared case-insensitively"
Assert (-not (Test-IsExternalAddress 'Jane@Contoso.com' @('contoso.com','fabrikam.com'))) "(f2) array shape: internal, case-insensitive"
Assert (Test-IsExternalAddress 'x@other.com' @('contoso.com')) "(f2) array shape: external"
Assert (-not (Test-IsExternalAddress 'Jane@Contoso.com' 'contoso.com')) "(f2) bare-string shape: internal, not a substring test"
Assert (Test-IsExternalAddress 'x@ntoso.com' 'contoso.com') "(f2) bare-string shape: a substring of it is still external"

# ===================== (j) alias paths: internal proceeds to Set-Mailbox, external is skipped =====================
Write-Host "(j) Add-OneAlias: an accepted-domain alias proceeds; a foreign one is skipped"
$script:Domains = @('contoso.com')
$accJ = Get-AcceptedDomainList
# incremental / bulk path (AsPrimary = $false): Set-Mailbox -EmailAddresses @{Add=...}
$script:SetMbx.Clear()
$r = Add-OneAlias 'bob@contoso.com' 'Sales@Contoso.com' $false $accJ
Assert ($r.Status -eq 'done') "(j) a mixed-case accepted alias is accepted (incremental/bulk path)" "status=$($r.Status) msg=$($r.Message)"
Assert ($script:SetMbx.Count -eq 1 -and $script:SetMbx[0] -like '*|Sales@Contoso.com') "(j) it reached Set-Mailbox with EmailAddresses Add" "calls=$($script:SetMbx -join ';')"
# single + primary path (AsPrimary = $true): Set-Mailbox -WindowsEmailAddress
$script:SetMbx.Clear()
$r = Add-OneAlias 'bob@contoso.com' 'Sales@Contoso.com' $true $accJ
Assert ($r.Status -eq 'done' -and $script:SetMbx.Count -eq 1 -and $script:SetMbx[0] -like '*|Sales@Contoso.com|*') "(j) the primary (single) path reaches Set-Mailbox -WindowsEmailAddress"
# a foreign domain is still skipped with the existing message, and never calls Set-Mailbox
$script:SetMbx.Clear()
$r = Add-OneAlias 'bob@contoso.com' 'x@other.com' $false $accJ
Assert ($r.Status -eq 'skipped' -and $r.Message -like "*isn't an accepted domain*") "(j) a foreign-domain alias is skipped with the existing message" "status=$($r.Status) msg=$($r.Message)"
Assert ($script:SetMbx.Count -eq 0) "(j) a skipped alias never calls Set-Mailbox"
# bulk-preview logic: the same classifier decides which aliases a preview would skip
Assert ((-not (Test-IsExternalAddress 'Sales@Contoso.com' $accJ)) -and (Test-IsExternalAddress 'x@other.com' $accJ)) "(j) preview classifies accepted vs foreign the same way"

# ===================== summary =====================
if ($script:Fail -eq 0) { Write-Host "ACCEPTED DOMAIN TESTS: all passed" -ForegroundColor Green }
else { Write-Host "ACCEPTED DOMAIN TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
