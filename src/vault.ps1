# vault.ps1 - the encrypted "recently terminated" vault (v3.4.19)
# ---------------------------------------------------------------------------------------------------------
# WHY THIS EXISTS, AND WHY IT'S ALLOWED TO HOLD ADDRESSES
# The rest of SPS never writes a username or email address to disk (see CLAUDE.md). This one small store is
# the single, deliberate exception: it keeps the most recent terminated people so the admin can glance back
# and copy a username or address. It is safe because NOTHING is ever stored in the clear:
#   * A new entry is ENCRYPTED to an RSA public key and appended with NO password - so recording a
#     termination never interrupts the offboarding.
#   * The matching RSA private key is what's needed to READ the list, and it is locked. Until the admin sets
#     a view password it is wrapped with Windows DPAPI (only this Windows user on this PC can unwrap it); the
#     first time they open the viewer they set a password, and the private key is re-wrapped under that
#     password (PBKDF2 -> AES-GCM) and the DPAPI copy removed. From then on the list can't be read without it.
#   * Removing an entry (the trash icon) just drops that one encrypted line; the rest stay encrypted.
#   * The file is local only, never leaves the machine, and is capped to the most recent 50.
# Everything here is composed from well-tested .NET primitives (RSA-3072 / AES-256-GCM / PBKDF2-SHA256 /
# DPAPI); there is no home-grown cipher. Every function fails closed and the recording path never throws out.
# ---------------------------------------------------------------------------------------------------------

$script:SpsVaultCap = 50
$script:SpsVaultIters = 200000
# The vault MUST live in a STABLE per-user location so the view password and the list survive app updates,
# reinstalls, and running the portable zip from a fresh extraction. Using the app folder (<app>\Vault) moved
# with every update / re-extraction, so the saved password was never read back - the viewer kept asking to
# create one. %LOCALAPPDATA%\Script-Package-Studio\Vault is per-user, always writable, and never moves.
if (-not $script:SpsVaultDir) {
	$base = $env:LOCALAPPDATA
	if (-not $base) { $base = Join-Path $env:USERPROFILE 'AppData\Local' }
	if (-not $base) { $base = (Split-Path $PSScriptRoot -Parent) }   # last-resort fallback
	$script:SpsVaultDir = Join-Path $base 'Script-Package-Studio\Vault'
}

function Get-SpsVaultPaths([string]$Dir = $script:SpsVaultDir) {
	@{ Dir = $Dir; Meta = (Join-Path $Dir 'vault.meta.json'); Dat = (Join-Path $Dir 'vault.dat') }
}

# ---- low-level crypto ------------------------------------------------------------------------------------
function ConvertTo-SpsB64([byte[]]$b) { [Convert]::ToBase64String($b) }
function ConvertFrom-SpsB64([string]$s) { [Convert]::FromBase64String($s) }

function New-SpsGcmBlob([byte[]]$Key, [byte[]]$Plain) {
	# returns @{ Nonce=[byte[]12]; Blob=[byte[] cipher+tag16] }
	$nonce = [byte[]]::new(12); [System.Security.Cryptography.RandomNumberGenerator]::Fill($nonce)
	$cipher = [byte[]]::new($Plain.Length)
	$tag = [byte[]]::new(16)
	$aes = [System.Security.Cryptography.AesGcm]::new($Key, 16)
	try { $aes.Encrypt($nonce, $Plain, $cipher, $tag, $null) } finally { $aes.Dispose() }
	@{ Nonce = $nonce; Blob = ($cipher + $tag) }
}
function Open-SpsGcmBlob([byte[]]$Key, [byte[]]$Nonce, [byte[]]$Blob) {
	# throws CryptographicException on a wrong key / tampering (caller treats that as "wrong password")
	$tag = $Blob[($Blob.Length - 16)..($Blob.Length - 1)]
	$cipher = if ($Blob.Length -eq 16) { [byte[]]::new(0) } else { $Blob[0..($Blob.Length - 17)] }
	$plain = [byte[]]::new($cipher.Length)
	$aes = [System.Security.Cryptography.AesGcm]::new($Key, 16)
	try { $aes.Decrypt($Nonce, $cipher, $tag, $plain, $null) } finally { $aes.Dispose() }
	return $plain
}
function Get-SpsPwKey([string]$Password, [byte[]]$Salt, [int]$Iters) {
	[System.Security.Cryptography.Rfc2898DeriveBytes]::Pbkdf2(
		[System.Text.Encoding]::UTF8.GetBytes($Password), $Salt, $Iters,
		[System.Security.Cryptography.HashAlgorithmName]::SHA256, 32)
}

# ---- meta (keypair + how the private key is locked) ------------------------------------------------------
function Read-SpsVaultMeta([string]$Dir = $script:SpsVaultDir) {
	$p = Get-SpsVaultPaths $Dir
	if (-not (Test-Path -LiteralPath $p.Meta)) { return $null }
	try { Get-Content -LiteralPath $p.Meta -Raw -ErrorAction Stop | ConvertFrom-Json } catch { $null }
}
function Write-SpsVaultMeta([object]$Meta, [string]$Dir = $script:SpsVaultDir) {
	$p = Get-SpsVaultPaths $Dir
	if (-not (Test-Path -LiteralPath $p.Dir)) { New-Item -ItemType Directory -Path $p.Dir -Force -ErrorAction Stop | Out-Null }
	$Meta | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $p.Meta -Encoding UTF8
}

# Create the vault if it isn't there yet: a fresh keypair, the private key DPAPI-wrapped (no password yet).
function Initialize-SpsVault([string]$Dir = $script:SpsVaultDir) {
	$meta = Read-SpsVaultMeta $Dir
	if ($meta) { return $meta }
	# SAFETY: never recreate over an existing meta file. If the file is there but didn't parse, it's corrupt,
	# not absent - recreating would silently wipe the password and make every saved entry unreadable. Surface
	# it instead. (A genuinely absent file is the only case that creates a fresh keypair below.)
	$p = Get-SpsVaultPaths $Dir
	if (Test-Path -LiteralPath $p.Meta) { throw "The recently-terminated vault file is unreadable ($($p.Meta)). Use Reset list to start fresh." }
	$rsa = [System.Security.Cryptography.RSA]::Create(3072)
	try {
		$pubXml = $rsa.ToXmlString($false)            # public key (XML text; PowerShell-friendly, no ByRef span)
		$privXml = $rsa.ToXmlString($true)            # full private key
	} finally { $rsa.Dispose() }
	$priv = [System.Text.Encoding]::UTF8.GetBytes($privXml)
	$dpapi = [System.Security.Cryptography.ProtectedData]::Protect($priv, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
	[Array]::Clear($priv, 0, $priv.Length)
	$meta = [ordered]@{
		ver     = 1
		pwset   = $false
		pub     = $pubXml
		privMode = 'dpapi'
		priv    = (ConvertTo-SpsB64 $dpapi)
		salt    = ''
		iters   = $script:SpsVaultIters
		nonce   = ''
	}
	Write-SpsVaultMeta $meta $Dir
	return (Read-SpsVaultMeta $Dir)
}

function Test-SpsVaultPasswordSet([string]$Dir = $script:SpsVaultDir) {
	$m = Read-SpsVaultMeta $Dir
	return [bool]($m -and $m.pwset)
}
function Test-SpsVaultExists([string]$Dir = $script:SpsVaultDir) {
	$p = Get-SpsVaultPaths $Dir
	return (Test-Path -LiteralPath $p.Meta)
}

# Set the view password the first time (private key moves from DPAPI to password protection). Returns $true.
function Set-SpsVaultPassword([string]$Password, [string]$Dir = $script:SpsVaultDir) {
	$meta = Initialize-SpsVault $Dir
	if ($meta.pwset) { throw 'A password is already set for the vault.' }
	$privBytes = [System.Security.Cryptography.ProtectedData]::Unprotect((ConvertFrom-SpsB64 $meta.priv), $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
	$salt = [byte[]]::new(16); [System.Security.Cryptography.RandomNumberGenerator]::Fill($salt)
	$key = Get-SpsPwKey $Password $salt $script:SpsVaultIters
	$wrapped = New-SpsGcmBlob $key $privBytes
	[Array]::Clear($privBytes, 0, $privBytes.Length); [Array]::Clear($key, 0, $key.Length)
	$meta.pwset = $true
	$meta.privMode = 'pw'
	$meta.priv = (ConvertTo-SpsB64 $wrapped.Blob)
	$meta.nonce = (ConvertTo-SpsB64 $wrapped.Nonce)
	$meta.salt = (ConvertTo-SpsB64 $salt)
	$meta.iters = $script:SpsVaultIters
	Write-SpsVaultMeta $meta $Dir
	return $true
}

# Unlock the private key. With a password set, a wrong password returns $null (never throws out). Before a
# password is set, DPAPI unwraps it with no password (used only to migrate; the viewer forces a password).
function Unlock-SpsVaultPrivateKey([string]$Password, [string]$Dir = $script:SpsVaultDir) {
	$meta = Read-SpsVaultMeta $Dir
	if (-not $meta) { return $null }
	try {
		if ($meta.privMode -eq 'pw') {
			$key = Get-SpsPwKey $Password (ConvertFrom-SpsB64 $meta.salt) ([int]$meta.iters)
			return (Open-SpsGcmBlob $key (ConvertFrom-SpsB64 $meta.nonce) (ConvertFrom-SpsB64 $meta.priv))
		} else {
			return [System.Security.Cryptography.ProtectedData]::Unprotect((ConvertFrom-SpsB64 $meta.priv), $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
		}
	} catch { return $null }
}

# ---- entries ---------------------------------------------------------------------------------------------
# Append ONE entry, encrypted to the public key. No password. Never throws out (returns $true/$false).
function Add-SpsVaultEntry([string]$Username, [string]$Email, [string]$Tenant, [string]$Dir = $script:SpsVaultDir) {
	try {
		$meta = Initialize-SpsVault $Dir
		$p = Get-SpsVaultPaths $Dir
		$record = @{ u = "$Username"; e = "$Email"; t = "$Tenant"; w = (Get-Date).ToString('o') } | ConvertTo-Json -Compress
		$aesKey = [byte[]]::new(32); [System.Security.Cryptography.RandomNumberGenerator]::Fill($aesKey)
		$g = New-SpsGcmBlob $aesKey ([System.Text.Encoding]::UTF8.GetBytes($record))
		$rsa = [System.Security.Cryptography.RSA]::Create()
		try {
			$rsa.FromXmlString($meta.pub)
			$wrappedKey = $rsa.Encrypt($aesKey, [System.Security.Cryptography.RSAEncryptionPadding]::OaepSHA256)
		} finally { $rsa.Dispose() }
		[Array]::Clear($aesKey, 0, $aesKey.Length)
		$line = @{ id = ([guid]::NewGuid().ToString('N')); k = (ConvertTo-SpsB64 $wrappedKey); n = (ConvertTo-SpsB64 $g.Nonce); c = (ConvertTo-SpsB64 $g.Blob) } | ConvertTo-Json -Compress
		$existing = @()
		if (Test-Path -LiteralPath $p.Dat) { $existing = @(Get-Content -LiteralPath $p.Dat -ErrorAction Stop | Where-Object { "$_".Trim() }) }
		$all = @($existing + $line)
		if ($all.Count -gt $script:SpsVaultCap) { $all = $all[($all.Count - $script:SpsVaultCap)..($all.Count - 1)] }
		Set-Content -LiteralPath $p.Dat -Value $all -Encoding UTF8
		return $true
	} catch { return $false }
}

# Decrypt and return all entries, newest first. Undecryptable lines are skipped. $Priv is from Unlock-...
function Get-SpsVaultEntries([byte[]]$Priv, [string]$Dir = $script:SpsVaultDir) {
	$out = [System.Collections.Generic.List[object]]::new()
	if (-not $Priv) { return @() }
	$p = Get-SpsVaultPaths $Dir
	if (-not (Test-Path -LiteralPath $p.Dat)) { return @() }
	$rsa = [System.Security.Cryptography.RSA]::Create()
	try { $rsa.FromXmlString([System.Text.Encoding]::UTF8.GetString($Priv)) } catch { $rsa.Dispose(); return @() }
	try {
		foreach ($ln in (Get-Content -LiteralPath $p.Dat -ErrorAction Stop)) {
			if (-not "$ln".Trim()) { continue }
			try {
				$o = $ln | ConvertFrom-Json
				$aesKey = $rsa.Decrypt((ConvertFrom-SpsB64 $o.k), [System.Security.Cryptography.RSAEncryptionPadding]::OaepSHA256)
				$json = [System.Text.Encoding]::UTF8.GetString((Open-SpsGcmBlob $aesKey (ConvertFrom-SpsB64 $o.n) (ConvertFrom-SpsB64 $o.c)))
				[Array]::Clear($aesKey, 0, $aesKey.Length)
				$r = $json | ConvertFrom-Json
				$out.Add([pscustomobject]@{ Id = $o.id; Username = "$($r.u)"; Email = "$($r.e)"; Tenant = "$($r.t)"; When = "$($r.w)" })
			} catch { continue }
		}
	} finally { $rsa.Dispose() }
	$arr = $out.ToArray(); [Array]::Reverse($arr)   # newest first
	return $arr
}

# Remove one entry by its id (the trash icon). The other encrypted lines are untouched. Returns $true/$false.
function Remove-SpsVaultEntry([string]$Id, [string]$Dir = $script:SpsVaultDir) {
	try {
		$p = Get-SpsVaultPaths $Dir
		if (-not (Test-Path -LiteralPath $p.Dat)) { return $false }
		$kept = @(Get-Content -LiteralPath $p.Dat -ErrorAction Stop | Where-Object {
				$t = "$_".Trim(); if (-not $t) { return $false }
				try { ($t | ConvertFrom-Json).id -ne $Id } catch { $true }
			})
		Set-Content -LiteralPath $p.Dat -Value $kept -Encoding UTF8
		return $true
	} catch { return $false }
}

# Wipe the vault (forgotten password, or a fresh start). A new keypair is made on the next Add.
function Reset-SpsVault([string]$Dir = $script:SpsVaultDir) {
	try {
		$p = Get-SpsVaultPaths $Dir
		if (Test-Path -LiteralPath $p.Dat) { Remove-Item -LiteralPath $p.Dat -Force -ErrorAction SilentlyContinue }
		if (Test-Path -LiteralPath $p.Meta) { Remove-Item -LiteralPath $p.Meta -Force -ErrorAction SilentlyContinue }
		return $true
	} catch { return $false }
}
