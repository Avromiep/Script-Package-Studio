# Vault.Tests.ps1 - v3.4.19
# The encrypted "recently terminated" vault (src/vault.ps1): silent append to a public key, private key
# DPAPI-locked until a view password is set then password-locked, decrypt/roundtrip, wrong password fails
# closed, remove-by-id, 50-cap, nothing stored in the clear, reset. Real .NET crypto, local temp dir only.
$ErrorActionPreference = 'Stop'
$script:Fail = 0
function Assert([bool]$Cond, [string]$Name, [string]$Got = '') {
	if ($Cond) { Write-Host "  PASS  $Name" } else { Write-Host "  FAIL  $Name  $Got" -ForegroundColor Red; $script:Fail++ }
}
$repo = Split-Path $PSScriptRoot -Parent
. (Join-Path $repo 'src\vault.ps1')

$tmp = Join-Path $PSScriptRoot ("_vault_" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$script:SpsVaultDir = $tmp
try {
	# ---- silent create + append (no password) ----
	Write-Host "silent append (public key, no password)"
	Assert (-not (Test-SpsVaultExists)) "vault doesn't exist before first use"
	Assert (Add-SpsVaultEntry 'jdoe' 'jane.doe@contoso.com' 'Contoso Ltd') "Add-SpsVaultEntry succeeds with no password"
	Assert (Test-SpsVaultExists) "the vault exists after the first entry"
	$meta = Read-SpsVaultMeta
	Assert ($meta -and -not $meta.pwset -and $meta.privMode -eq 'dpapi' -and $meta.pub) "fresh vault: no password yet, private key DPAPI-wrapped, public key present"
	$null = Add-SpsVaultEntry 'bsmith' 'bob.smith@contoso.com' 'Contoso Ltd'
	$null = Add-SpsVaultEntry 'ckent' 'clark@contoso.com' 'Contoso Ltd'

	# ---- nothing is stored in the clear ----
	Write-Host "nothing stored in the clear"
	$raw = Get-Content -LiteralPath (Join-Path $tmp 'vault.dat') -Raw
	Assert ($raw -notmatch 'jdoe' -and $raw -notmatch 'contoso\.com' -and $raw -notmatch 'jane\.doe' -and $raw -notmatch 'Contoso') "the .dat file holds no plaintext username, email or tenant"

	# ---- read BEFORE a password is set (DPAPI unwrap), newest first ----
	Write-Host "read + roundtrip"
	$priv = Unlock-SpsVaultPrivateKey ''
	Assert ($priv -and $priv.Length -gt 0) "before a password is set, the private key unwraps via DPAPI"
	$e = @(Get-SpsVaultEntries $priv)
	Assert ($e.Count -eq 3) "all three entries decrypt" "count=$($e.Count)"
	Assert ($e[0].Username -eq 'ckent' -and $e[2].Username -eq 'jdoe') "entries are newest-first"
	Assert ($e[0].Email -eq 'clark@contoso.com' -and $e[0].Tenant -eq 'Contoso Ltd' -and $e[0].When) "username, email, tenant and time roundtrip"
	Assert ($e[0].Id -and $e[1].Id -and $e[0].Id -ne $e[1].Id) "each entry carries a stable id"

	# ---- set the view password; from now on only the password reads it ----
	Write-Host "set password -> password gate"
	Assert (Set-SpsVaultPassword 'Correct horse 42') "Set-SpsVaultPassword succeeds the first time"
	$meta = Read-SpsVaultMeta
	Assert ($meta.pwset -and $meta.privMode -eq 'pw' -and $meta.salt -and $meta.nonce) "after setup: pwset, private key is password-wrapped, salt + nonce stored"
	$threw = $false; try { Set-SpsVaultPassword 'again' } catch { $threw = $true }
	Assert $threw "setting a password a second time is refused"
	$privGood = Unlock-SpsVaultPrivateKey 'Correct horse 42'
	Assert ($privGood -and $privGood.Length -gt 0) "the right password unlocks the private key"
	$privBad = Unlock-SpsVaultPrivateKey 'wrong password'
	Assert ($null -eq $privBad) "a WRONG password fails closed (returns nothing, never throws)"
	$e2 = @(Get-SpsVaultEntries $privGood)
	Assert ($e2.Count -eq 3 -and $e2[0].Username -eq 'ckent') "the same entries still decrypt with the password-unlocked key"
	# a new entry added AFTER the password is set (silent) still decrypts with the password
	Assert (Add-SpsVaultEntry 'dprince' 'diana@contoso.com' 'Contoso Ltd') "a later entry is still appended silently (no password needed to write)"
	$e3 = @(Get-SpsVaultEntries (Unlock-SpsVaultPrivateKey 'Correct horse 42'))
	Assert ($e3.Count -eq 4 -and $e3[0].Username -eq 'dprince') "the post-password entry decrypts too"

	# ---- remove one entry by id ----
	Write-Host "remove by id"
	$removeId = $e3[1].Id   # bsmith... actually whichever is second-newest
	$removedUser = $e3[1].Username
	Assert (Remove-SpsVaultEntry $removeId) "Remove-SpsVaultEntry succeeds"
	$e4 = @(Get-SpsVaultEntries (Unlock-SpsVaultPrivateKey 'Correct horse 42'))
	Assert ($e4.Count -eq 3 -and -not ($e4 | Where-Object { $_.Id -eq $removeId })) "the removed entry is gone, the rest remain" "left=$($e4.Username -join ',')"
	Assert (-not ($e4 | Where-Object { $_.Username -eq $removedUser -and $_.Id -eq $removeId })) "the removed person's card is gone"

	# ---- 50-cap ----
	Write-Host "50-cap"
	for ($i = 0; $i -lt 60; $i++) { $null = Add-SpsVaultEntry ("user$i") ("user$i@contoso.com") 'Contoso Ltd' }
	$capLines = @(Get-Content -LiteralPath (Join-Path $tmp 'vault.dat') | Where-Object { "$_".Trim() })
	Assert ($capLines.Count -eq 50) "the vault is capped at the most recent 50 lines" "count=$($capLines.Count)"
	$eCap = @(Get-SpsVaultEntries (Unlock-SpsVaultPrivateKey 'Correct horse 42'))
	Assert ($eCap[0].Username -eq 'user59') "the newest entry is kept after the cap trims the oldest"

	# ---- safety: a corrupt meta file is never silently recreated (would wipe the password + entries) ----
	Write-Host "corrupt meta is not silently recreated"
	$metaPath = Join-Path $tmp 'vault.meta.json'
	$goodMeta = Get-Content -LiteralPath $metaPath -Raw
	Set-Content -LiteralPath $metaPath -Value '{ this is not valid json' -Encoding UTF8
	$threw = $false; try { Initialize-SpsVault | Out-Null } catch { $threw = $true }
	Assert $threw "Initialize throws on a corrupt (but present) meta instead of recreating it"
	Assert ((Get-Content -LiteralPath $metaPath -Raw) -match 'not valid json') "the corrupt meta file was left untouched, not overwritten with a fresh keypair"
	Assert (-not (Add-SpsVaultEntry 'x' 'x@y.com' 'Z')) "Add fails closed on a corrupt meta (never wipes it)"
	Assert ((Get-Content -LiteralPath $metaPath -Raw) -match 'not valid json') "Add did not overwrite the corrupt meta either"
	Set-Content -LiteralPath $metaPath -Value $goodMeta -Encoding UTF8   # restore so reset test runs clean

	# ---- reset ----
	Write-Host "reset"
	Assert (Reset-SpsVault) "Reset-SpsVault succeeds"
	Assert (-not (Test-SpsVaultExists)) "the vault is wiped after reset"
} finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }

Write-Host ""
if ($script:Fail) { Write-Host "VAULT TESTS: $($script:Fail) FAILED" -ForegroundColor Red; exit 1 }
Write-Host "VAULT TESTS: all passed" -ForegroundColor Green
exit 0
