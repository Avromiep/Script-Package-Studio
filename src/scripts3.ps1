# Script-Package - script dialogs (Remove-* .. Show-Information)

function Remove-DistributionListMember {
	Start-Transcript -IncludeInvocationHeader -Path ".\Logs\Remove-DistributionListMember.txt"
	Write-Host "Running Remove-DistributionListMember script..."
	$progressBar1.Value = 10
	function OnRemoveMemberButtonClick {
		Write-Host "RemoveMember button clicked."
		$progressBar1.Value = 10
		$member = $memberInputBox.Text
		$group = $groupInputBox.Text
		Invoke-SingleMemberChange -Target $group -Member $member -Expected 'DistributionList' -Action 'remove'
	}
	function OnOpenTemplateButtonClick {
		Write-Host "OpenTemplate button clicked."
		$progressBar1.Value = 10
		Invoke-Item ".\Templates\Remove-DistributionListMember.csv"
		$progressBar1.Value = 100
		CheckForErrors
		$progressBar1.Value = 0
	}
	function OnRemoveBulkMembersButtonClick {
		Write-Host "RemoveBulkMembers button clicked."
		$typeCache = @{}
		$corrected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
		$counts = @{ done = 0; noop = 0; failed = 0; skipped = 0 }
		$rows = @(Import-Csv ".\Templates\Remove-DistributionListMember.csv" | Where-Object { "$($_.Member)".Trim() -and "$($_.Group)".Trim() })
		$tot = $rows.Count; $i = 0
		Reset-Throughput
		Lock-ScriptWindow $scriptForm8
		try {
		$rows | ForEach-Object {
			$i++                         # Invoke-MemberRoute paints each step of this row and names the person
			$member = $_.Member
			$group = $_.Group
			switch (Invoke-BulkMemberRow -Target $group -Member $member -Expected 'DistributionList' -Action 'remove' -Cache $typeCache -Corrected $corrected -RowIndex $i -RowTotal $tot) {
				'done'    { $counts.done++ }
				'noop'    { $counts.noop++ }
				'failed'  { $counts.failed++ }
				'unknown' { $counts.skipped++ }
			}
		}
		Show-BulkSummary $counts 'remove' $corrected
		} finally { Unlock-ScriptWindow }
	}

	$scriptForm8 = New-MemberGroupDialog -Title 'Remove-DistributionListMember' -ActionText 'Remove Member' -BulkText 'Remove Members' -WithPaste
	$memberInputBox = $scriptForm8.FindName('MemberInput')
	$groupInputBox = $scriptForm8.FindName('GroupInput')
	Enable-RecipientAutocomplete $memberInputBox 'User'
	Enable-RecipientAutocomplete $groupInputBox 'Group'
	$scriptForm8.FindName('ActionBtn').Add_Click({ OnRemoveMemberButtonClick })
	$scriptForm8.FindName('OpenTemplateBtn').Add_Click({ OnOpenTemplateButtonClick })
	$scriptForm8.FindName('BulkBtn').Add_Click({ OnRemoveBulkMembersButtonClick })
	$scriptForm8.FindName('PasteBtn').Add_Click({ Show-PasteMembersDialog -TargetPrefill $groupInputBox.Text -Action 'remove' -TargetKind 'DistributionList' -PeoplePrefill $memberInputBox.Text })

	Write-Host "Loaded ScriptForm8."
	$progressBar1.Value = 0

	[void]$scriptForm8.ShowDialog()

	Stop-Transcript
}

# ---------------------------------------------------------------------------
function Remove-EmailAlias {
	Start-Transcript -IncludeInvocationHeader -Path ".\Logs\Remove-EmailAlias.txt"
	Write-Host "Running Remove-EmailAlias script..."
	$progressBar1.Value = 10

	function OnRemoveAliasButtonClick {
		Write-Host "removeAliasButton clicked."
		switch ($incrementalCheckBox.IsChecked) {
			$true {
				Write-Host "Removing incremental aliases..."
				$progressBar1.Value = 10
				$mailbox = $mailboxTextBox.Text
				$alias = $aliasTextBox.Text
				$splitAlias = $alias -split '\@'
				$aliasName = $splitAlias[0]
				$aliasDomain = $splitAlias[1]
				$progressBar1.Value = 30
					$tot = [int]$numericUpDown1.Value + 1
				Lock-ScriptWindow $emailAliasForm
				try {
				for ($i = 0; $i -le $numericUpDown1.Value; $i++) {
						Step-Progress "Removing alias $aliasName$i@$aliasDomain..." ($i + 1) $tot
					$completeAlias = $aliasName + [string]$i + "@" + $aliasDomain
					try {
						Set-Mailbox $mailbox -EmailAddresses @{Remove= $completeAlias} -ErrorAction Stop
						Write-Host "Removed $completeAlias from $mailbox."
					} catch { Write-Host "  $completeAlias wasn't present - skipped." -ForegroundColor DarkGray }
				}
				$progressBar1.Value = 90
				CheckForErrors
				OperationComplete
				} finally { Unlock-ScriptWindow }
			}
			$false {
				Write-Host "Removing single alias..."
				$progressBar1.Value = 10
				$mailbox = $mailboxTextBox.Text
				$alias = $aliasTextBox.Text
				$progressBar1.Value = 30
				Set-Mailbox $mailbox -EmailAddresses @{Remove= $alias}
				$progressBar1.Value = 50
				Write-Host "Removed $alias from $mailbox."
				$progressBar1.Value = 80
				CheckForErrors
				OperationComplete
			}
			Default {
				Write-Host "An error seems to have occurred."
				CheckForErrors
			}
		}
	}
	function OnOpenTemplateButtonClick {
		$progressBar1.Value = 10
		Invoke-Item ".\Templates\Remove-EmailAlias.csv"
		$progressBar1.Value = 100
		CheckForErrors
		$progressBar1.Value = 0
	}
	function OnRemoveAliasBulkButtonClick {
		$rows = @(Import-Csv ".\Templates\Remove-EmailAlias.csv" | Where-Object { "$($_.Mailbox)".Trim() -and "$($_.Alias)".Trim() })
		$tot = $rows.Count; $i = 0
		Lock-ScriptWindow $emailAliasForm
		try {
		$rows | ForEach-Object {
			$i++; Step-Progress "Removing alias $($_.Alias) from $($_.Mailbox)..." $i $tot
			$mailbox = $_.Mailbox
			$alias = $_.Alias
			Set-Mailbox $mailbox -EmailAddresses @{Remove= $alias}
			Write-Host "Removed $alias from $mailbox."
		}
		CheckForErrors
		OperationComplete
		} finally { Unlock-ScriptWindow }
	}
	function OnIncrementalCheckBoxChecked {
		if ($incrementalCheckBox.IsChecked -eq $true) {
			$numericUpDown1.Enabled = $true
			$removeAliasButton.Content = "Remove Aliases"
		} elseif ($incrementalCheckBox.IsChecked -eq $false) {
			$numericUpDown1.Enabled = $false
			$removeAliasButton.Content = "Remove Alias"
		}
	}
	function OnGetAliasButtonClick {
		Write-Host "GetAliasButton clicked."
		$progressBar1.Value = 10
		$infoTextBox.Text = Get-Mailbox $mailboxTextBox.Text | Select-Object -ExpandProperty emailaddresses
		$progressBar1.Value = 100
		CheckForErrors
		$progressBar1.Value = 0
	}
	function OnCopyButtonClick {
		Write-Host "CopyButton clicked."
		$progressBar1.Value = 10
		Get-Mailbox $mailboxTextBox.Text | Select-Object -ExpandProperty emailaddresses | Set-Clipboard
		$progressBar1.Value = 80
		CheckForErrors
		OperationComplete
	}

	$emailAliasForm = New-EmailAliasDialog -Title 'Remove-EmailAlias' -ActionText 'Remove Alias' -BulkText 'Remove Aliases' -CheckText 'Remove Incremental Aliases'
	$mailboxTextBox = $emailAliasForm.FindName('MailboxInput')
	Enable-RecipientAutocomplete $mailboxTextBox 'Mailbox'
	$aliasTextBox = $emailAliasForm.FindName('AliasInput')
	$incrementalCheckBox = $emailAliasForm.FindName('IncrementalCheck')
	$removeAliasButton = $emailAliasForm.FindName('ActionBtn')
	$infoTextBox = $emailAliasForm.FindName('InfoBox')
	$numericUpDown1 = New-NumericProxy ($emailAliasForm.FindName('CountBox')) 100
	$incrementalCheckBox.Add_Checked({ OnIncrementalCheckBoxChecked })
	$incrementalCheckBox.Add_Unchecked({ OnIncrementalCheckBoxChecked })
	$removeAliasButton.Add_Click({ OnRemoveAliasButtonClick })
	$emailAliasForm.FindName('OpenTemplateBtn').Add_Click({ OnOpenTemplateButtonClick })
	$emailAliasForm.FindName('BulkBtn').Add_Click({ OnRemoveAliasBulkButtonClick })
	$emailAliasForm.FindName('GetAliasBtn').Add_Click({ OnGetAliasButtonClick })
	$emailAliasForm.FindName('CopyBtn').Add_Click({ OnCopyButtonClick })

	$progressBar1.Value = 100
	Write-Host "Loaded EmailAliasForm."
	$progressBar1.Value = 0

	[void]$emailAliasForm.ShowDialog()

	Stop-Transcript
}

# ---------------------------------------------------------------------------
function Remove-UnifiedGroupMember {
	Start-Transcript -IncludeInvocationHeader -Path ".\Logs\Remove-UnifiedGroupMember.txt"
	Write-Host "Running Remove-UnifiedGroupMember script..."
	$progressBar1.Value = 10
	function OnRemoveMemberButtonClick {
		Write-Host "RemoveMember button clicked."
		$progressBar1.Value = 10
		$member = $memberInputBox.Text
		$group = $groupInputBox.Text
		Invoke-SingleMemberChange -Target $group -Member $member -Expected 'UnifiedGroup' -Action 'remove'
	}
	function OnOpenTemplateButtonClick {
		Write-Host "OpenTemplate button clicked."
		$progressBar1.Value = 10
		Invoke-Item ".\Templates\Remove-UnifiedGroupMember.csv"
		$progressBar1.Value = 100
		CheckForErrors
		$progressBar1.Value = 0
	}
	function OnRemoveBulkMembersButtonClick {
		Write-Host "RemoveBulkMembers button clicked."
		$typeCache = @{}
		$corrected = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
		$counts = @{ done = 0; noop = 0; failed = 0; skipped = 0 }
		$rows = @(Import-Csv ".\Templates\Remove-UnifiedGroupMember.csv" | Where-Object { "$($_.Member)".Trim() -and "$($_.Group)".Trim() })
		$tot = $rows.Count; $i = 0
		Reset-Throughput
		Lock-ScriptWindow $scriptForm8
		try {
		$rows | ForEach-Object {
			$i++                         # Invoke-MemberRoute paints each step of this row and names the person
			$member = $_.Member
			$group = $_.Group
			switch (Invoke-BulkMemberRow -Target $group -Member $member -Expected 'UnifiedGroup' -Action 'remove' -Cache $typeCache -Corrected $corrected -RowIndex $i -RowTotal $tot) {
				'done'    { $counts.done++ }
				'noop'    { $counts.noop++ }
				'failed'  { $counts.failed++ }
				'unknown' { $counts.skipped++ }
			}
		}
		Show-BulkSummary $counts 'remove' $corrected
		} finally { Unlock-ScriptWindow }
	}

	$scriptForm8 = New-MemberGroupDialog -Title 'Remove-UnifiedGroupMember' -ActionText 'Remove Member' -BulkText 'Remove Members' -WithPaste
	$memberInputBox = $scriptForm8.FindName('MemberInput')
	$groupInputBox = $scriptForm8.FindName('GroupInput')
	Enable-RecipientAutocomplete $memberInputBox 'User'
	Enable-RecipientAutocomplete $groupInputBox 'Group'
	$scriptForm8.FindName('ActionBtn').Add_Click({ OnRemoveMemberButtonClick })
	$scriptForm8.FindName('OpenTemplateBtn').Add_Click({ OnOpenTemplateButtonClick })
	$scriptForm8.FindName('BulkBtn').Add_Click({ OnRemoveBulkMembersButtonClick })
	$scriptForm8.FindName('PasteBtn').Add_Click({ Show-PasteMembersDialog -TargetPrefill $groupInputBox.Text -Action 'remove' -TargetKind 'UnifiedGroup' -PeoplePrefill $memberInputBox.Text })

	Write-Host "Loaded ScriptForm8."
	$progressBar1.Value = 0

	[void]$scriptForm8.ShowDialog()

	Stop-Transcript
}

# ---------------------------------------------------------------------------
function New-RemoveGroupsDialog {
	New-StyledDialog -Title 'Remove-UserFromAllGroups' -Icon '&#xED75;' -BodyXaml @'
<StackPanel Margin="16" Width="380">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<TextBlock Text="Single" Style="{DynamicResource H3}"/>
			<Grid Margin="0,12,0,0">
				<Grid.ColumnDefinitions><ColumnDefinition Width="90"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
				<TextBlock Text="Email" Style="{DynamicResource Dim}" VerticalAlignment="Center"/>
				<TextBox x:Name="EmailInput" Grid.Column="1"/>
			</Grid>
			<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
				<StackPanel>
					<CheckBox x:Name="AllCheck" Content="All groups" FontWeight="SemiBold"/>
					<Border Style="{DynamicResource Divider}"/>
					<CheckBox x:Name="DlCheck" Content="Distribution lists" IsChecked="True"/>
					<CheckBox x:Name="M365Check" Content="Microsoft 365 / Teams groups" IsChecked="True" Margin="0,6,0,0"/>
					<CheckBox x:Name="SecCheck" Content="Security groups" IsChecked="True" Margin="0,6,0,0"/>
					<CheckBox x:Name="MailSecCheck" Content="Mail-enabled security groups" IsChecked="True" Margin="0,6,0,0"/>
				</StackPanel>
			</Border>
			<CheckBox x:Name="PreviewCheck" Content="Preview only (list, don't remove)" Margin="0,12,0,0"/>
			<Button x:Name="RemoveBtn" Style="{DynamicResource BtnPrimary}" Content="Remove from Groups" Margin="0,12,0,0"/>
		</StackPanel>
	</Border>
	<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
		<StackPanel>
			<TextBlock Text="Bulk" Style="{DynamicResource H3}"/>
			<TextBlock Text="Uses the group types + preview chosen above for every row in the CSV." Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="0,4,0,0"/>
			<Button x:Name="OpenTemplateBtn" Style="{DynamicResource BtnSecondary}" Content="Open Template" Margin="0,10,0,0"/>
			<Button x:Name="BulkBtn" Style="{DynamicResource BtnPrimary}" Content="Remove from Groups (bulk)" Margin="0,8,0,0"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
}

function Remove-UserFromAllGroups {
	Start-Transcript -IncludeInvocationHeader -Path ".\Logs\Remove-UserFromAllGroups.txt"
	Write-Host "Running Remove-UserFromAllGroups script..."
	$progressBar1.Value = 10
	$script:RgSync = $false

	# Remove a user's CLOUD group memberships for the selected types. $types is a hashtable of
	# DL/M365/Sec/MailSec booleans. Classifies each group by mailEnabled/securityEnabled/Unified,
	# skips dynamic + AD-synced groups (reported), and removes via EXO (DL/mail-enabled/M365) or
	# Graph (pure security). Appends result lines to $done / $failed.
	function Remove-CloudGroups([string]$email, $types, [bool]$preview, $done, $failed, [string]$label, [string]$PersonSuffix = '') {
		$uid = $null
		Set-ItemStatus "Reading $email's groups...$PersonSuffix"
		try { $uid = (Get-MgUser -UserId $email -ErrorAction Stop).Id } catch { $failed.Add("$label cloud lookup - $($_.Exception.Message)"); return }
		Step-SubProgress 1 4   # bulk: looked up the user (first of two lookups)
		$objs = @()
		try { $objs = Get-MgUserMemberOf -UserId $email -All -ErrorAction Stop } catch { $failed.Add("$label memberOf lookup - $($_.Exception.Message)"); return }
		$nObjs = @($objs).Count; $ei = 0
		Step-SubProgress 2 4   # bulk: read their groups (second lookup; end of the first part)
		foreach ($o in $objs) {
			if (-not $label) { Step-Progress }   # single op climbs the bar per item; in bulk the outer loop owns the accurate fill
			# Count entries ALREADY handled ($ei = the j-1 before this one), so the bar never moves for a
			# group until that group has been dealt with; the after-loop call below counts the last entry.
			if ($nObjs -gt 0) { Step-SubProgress (2 + 2 * $ei / $nObjs) 4 }
			$ei++
			$ap = $o.AdditionalProperties
			if ("$($ap['@odata.type'])" -notlike '*group') { continue }   # skip directory roles / admin units
			$name = "$($ap['displayName'])"; $gt = @($ap['groupTypes']); $mail = [bool]$ap['mailEnabled']; $sec = [bool]$ap['securityEnabled']; $gmail = "$($ap['mail'])"
			if ($gt -contains 'DynamicMembership') { $failed.Add("$label $name - skipped (dynamic group; membership is rule-based)"); continue }
			if ($ap['onPremisesSyncEnabled'] -eq $true) { $failed.Add("$label $name - skipped (synced from AD; use the Active Directory option)"); continue }
			$cat = if ($gt -contains 'Unified') { 'M365' } elseif ($mail -and $sec) { 'MailSec' } elseif ($mail) { 'DL' } elseif ($sec) { 'Sec' } else { 'Other' }
			if (-not $types[$cat]) { continue }   # this type not selected
			Set-ItemStatus "$(if ($preview) { 'Would remove' } else { 'Removing' }) $email from $name..."
			if ($preview) { $done.Add("$label $name ($cat)"); continue }
			try {
				switch ($cat) {
					'M365'    { Remove-UnifiedGroupLinks -Identity $gmail -LinkType Members -Links $email -Confirm:$false -ErrorAction Stop }
					'DL'      { Remove-DistributionGroupMember -Identity $gmail -Member $email -Confirm:$false -ErrorAction Stop }
					'MailSec' { Remove-DistributionGroupMember -Identity $gmail -Member $email -Confirm:$false -ErrorAction Stop }
					'Sec'     { Remove-MgGroupMemberByRef -GroupId $o.Id -DirectoryObjectId $uid -ErrorAction Stop }
				}
				Write-Host "  removed $email from $name ($cat)."
				$done.Add("$label $name ($cat)")
			} catch { Write-Host "  failed on $name`: $($_.Exception.Message)" -ForegroundColor Yellow; $failed.Add("$label $name ($cat) - $($_.Exception.Message)") }
		}
		if ($nObjs -gt 0) { Step-SubProgress (2 + 2 * $ei / $nObjs) 4 }   # bulk: the last entry handled (every continue path counts via the next-iteration / this after-loop call)
	}
	function Get-SelectedTypes { @{ DL = ($dlCheck.IsChecked -eq $true); M365 = ($m365Check.IsChecked -eq $true); Sec = ($secCheck.IsChecked -eq $true); MailSec = ($mailSecCheck.IsChecked -eq $true) } }

	function OnRemoveButtonClick {
		$email = $emailInput.Text.Trim()
		$types = Get-SelectedTypes
		if (-not ($types.Values -contains $true)) { Show-Notice 'Nothing selected' 'Tick at least one group type.' 'Warn'; return }
		if (-not $email) { Show-Notice 'Missing info' 'Enter the user email.' 'Warn'; return }
		if (-not (Test-SignedIn)) { Show-Notice 'Not connected' "Connect to the tenant first (top bar)." 'Warn'; return }
		$preview = ($previewCheck.IsChecked -eq $true)
		$done = [System.Collections.Generic.List[string]]::new(); $failed = [System.Collections.Generic.List[string]]::new()
		Lock-ScriptWindow $form
		Remove-CloudGroups $email $types $preview $done $failed ''
		$progressBar1.Value = 100
		Show-AccountResults "Remove $email from groups" $done $failed -Preview:$preview -DoneWord 'Removed from' -FailWord 'Skipped/failed'
		Unlock-ScriptWindow
	}
	function OnOpenTemplateButtonClick {
		$progressBar1.Value = 10
		$csv = ".\Templates\Remove-UserFromAllGroups.csv"
		if (-not (Test-Path $csv)) { "Email" | Out-File $csv -Encoding UTF8 }
		Invoke-Item $csv
		$progressBar1.Value = 0
		CheckForErrors
	}
	function OnBulkButtonClick {
		$csv = ".\Templates\Remove-UserFromAllGroups.csv"
		if (-not (Test-Path $csv)) { Show-Notice 'No template' 'Use Open Template to create the CSV first.' 'Warn'; return }
		$rows = @(Import-Csv $csv)
		if (-not $rows.Count) { Show-Notice 'Empty template' 'The template has no rows.' 'Warn'; return }
		$types = Get-SelectedTypes
		if (-not ($types.Values -contains $true)) { Show-Notice 'Nothing selected' 'Tick at least one group type.' 'Warn'; return }
		if (-not (Test-SignedIn)) { Show-Notice 'Not connected' "Connect to the tenant first." 'Warn'; return }
		$preview = ($previewCheck.IsChecked -eq $true)
		$done = [System.Collections.Generic.List[string]]::new(); $failed = [System.Collections.Generic.List[string]]::new()
		$people = @($rows | Where-Object { "$($_.Email)".Trim() })
		Lock-ScriptWindow $form
		$tot = $people.Count; $i = 0
		foreach ($row in $people) {
			$email = "$($row.Email)".Trim()
			$i++; Step-Progress '' $i $tot
			Write-Host "Processing $email..."
			Remove-CloudGroups $email $types $preview $done $failed "${email}:" " (person $i of $tot)"
		}
		Show-AccountResults 'Remove users from groups' $done $failed -Preview:$preview -DoneWord 'Removed from' -FailWord 'Skipped/failed'
		Unlock-ScriptWindow
	}

	$form = New-RemoveGroupsDialog
	$emailInput = $form.FindName('EmailInput')
	Enable-RecipientAutocomplete $emailInput 'User'
	$allCheck = $form.FindName('AllCheck')
	$dlCheck = $form.FindName('DlCheck'); $m365Check = $form.FindName('M365Check'); $secCheck = $form.FindName('SecCheck'); $mailSecCheck = $form.FindName('MailSecCheck')
	$previewCheck = $form.FindName('PreviewCheck')
	$childChecks = @($dlCheck, $m365Check, $secCheck, $mailSecCheck)
	# "All groups" master: ticks/unticks every type; a type toggle keeps the master in sync.
	$allCheck.Add_Checked({ if (-not $script:RgSync) { $script:RgSync = $true; foreach ($c in $childChecks) { $c.IsChecked = $true }; $script:RgSync = $false } })
	$allCheck.Add_Unchecked({ if (-not $script:RgSync) { $script:RgSync = $true; foreach ($c in $childChecks) { $c.IsChecked = $false }; $script:RgSync = $false } })
	$syncMaster = { if (-not $script:RgSync) { $script:RgSync = $true; $allCheck.IsChecked = [bool](@($childChecks | Where-Object { $_.IsChecked -ne $true }).Count -eq 0); $script:RgSync = $false } }
	foreach ($c in $childChecks) { $c.Add_Checked($syncMaster); $c.Add_Unchecked($syncMaster) }
	$form.FindName('RemoveBtn').Add_Click({ OnRemoveButtonClick })
	$form.FindName('OpenTemplateBtn').Add_Click({ OnOpenTemplateButtonClick })
	$form.FindName('BulkBtn').Add_Click({ OnBulkButtonClick })
	Write-Host "Loaded RemoveGroupsForm."
	$progressBar1.Value = 0
	[void]$form.ShowDialog()
	Stop-Transcript
}


# ---------------------------------------------------------------------------
# Launch a detached helper that waits for THIS instance to fully exit (so the
# updated files are unlocked and settings are saved), then starts the new app.
function Restart-App {
	# Tell the main window's Closing handler to SKIP the (slow, UI-thread) Disconnect-* calls -
	# the process is about to die anyway and the relaunched app reconnects fresh. Without this the
	# close froze for seconds, so "Relaunch now" looked dead and users clicked it again = extra
	# windows. Set from this top-level function so it lands in the real script scope (a $script:
	# write inside the button's GetNewClosure would not).
	$script:Relaunching = $true
	$appRoot = Split-Path $script:SrcDir -Parent
	$bat     = Join-Path $appRoot 'Script-Package-Studio.bat'
	$mainPs1 = Join-Path $appRoot 'MainGUI.ps1'
	$pwshExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
	$logPath = Join-Path $appRoot 'Logs\Restart-App.txt'
	try { New-Item -ItemType Directory -Path (Split-Path $logPath) -Force | Out-Null } catch {}

	# The command the helper runs AFTER this instance exits. Prefer the .bat (the normal
	# launcher - same working dir + hidden window the user starts with) so the relaunched
	# app behaves exactly like a normal start; fall back to launching MainGUI.ps1 directly.
	if (Test-Path -LiteralPath $bat) {
		$relaunchCmd = "Start-Process -FilePath '$bat' -WorkingDirectory '$appRoot' -WindowStyle Hidden"
		$via = 'bat'
	} else {
		$relaunchCmd = "Start-Process -FilePath '$pwshExe' -WorkingDirectory '$appRoot' -ArgumentList @('-NoProfile','-WindowStyle','Hidden','-File','$mainPs1')"
		$via = 'ps1'
	}

	# The helper waits for THIS instance to exit (up to 30s; relaunches anyway after),
	# then starts the updated app. Passed as base64 -EncodedCommand so paths with spaces
	# / quotes can't break the command line. It logs the outcome so a failed relaunch is
	# visible in Logs\Restart-App.txt instead of silently doing nothing.
	$helperBody = @"
try { Wait-Process -Id $PID -Timeout 30 -ErrorAction SilentlyContinue } catch {}
Start-Sleep -Milliseconds 400
try { $relaunchCmd; 'relaunch: started ok' | Out-File -LiteralPath '$logPath' -Append }
catch { "relaunch: FAILED - `$_" | Out-File -LiteralPath '$logPath' -Append }
"@
	$encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($helperBody))
	try {
		Start-Process -FilePath $pwshExe -WindowStyle Hidden -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $encoded) | Out-Null
		"[$(Get-Date -Format o)] helper spawned (pid=$PID exe=$pwshExe via=$via appRoot=$appRoot)" | Out-File -LiteralPath $logPath -Append
	} catch {
		"[$(Get-Date -Format o)] helper spawn FAILED - $($_ | Out-String)" | Out-File -LiteralPath $logPath -Append
	}
}

# ---------------------------------------------------------------------------
function New-AclPermissionsDialog {
	param([string]$DomainName = '', [string[]]$UserGroupList = @())
	$win = New-StyledDialog -Title 'Set-ACLPermissions' -Icon '&#xEAA7;' -BodyXaml @'
<Grid Margin="16">
	<Grid.ColumnDefinitions>
		<ColumnDefinition Width="340"/><ColumnDefinition Width="12"/><ColumnDefinition Width="300"/>
	</Grid.ColumnDefinitions>
	<StackPanel Grid.Column="0">
		<Border Style="{DynamicResource Card}">
			<StackPanel>
				<TextBlock Text="File" Style="{DynamicResource H3}"/>
				<StackPanel Orientation="Horizontal" Margin="0,10,0,0">
					<RadioButton x:Name="SingleChip" Style="{DynamicResource Chip}" GroupName="AclFileMode" Content="Single" IsChecked="True"/>
					<RadioButton x:Name="MultipleChip" Style="{DynamicResource Chip}" GroupName="AclFileMode" Content="Multiple" Margin="8,0,0,0"/>
				</StackPanel>
				<Grid Margin="0,12,0,0">
					<Grid.ColumnDefinitions>
						<ColumnDefinition Width="60"/><ColumnDefinition Width="*"/>
					</Grid.ColumnDefinitions>
					<TextBlock Text="Path" Style="{DynamicResource Dim}" VerticalAlignment="Center"/>
					<TextBox x:Name="PathBox" Grid.Column="1"/>
				</Grid>
				<Button x:Name="OpenTemplateBtn" Style="{DynamicResource BtnSecondary}" Content="Open Template" Margin="0,10,0,0" IsEnabled="False"/>
			</StackPanel>
		</Border>
		<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
			<StackPanel>
				<TextBlock Text="Identity" Style="{DynamicResource H3}"/>
				<Grid Margin="0,12,0,0">
					<Grid.ColumnDefinitions>
						<ColumnDefinition Width="80"/><ColumnDefinition Width="*"/>
					</Grid.ColumnDefinitions>
					<Grid.RowDefinitions>
						<RowDefinition Height="Auto"/><RowDefinition Height="Auto"/>
					</Grid.RowDefinitions>
					<TextBlock Text="Domain" Style="{DynamicResource Dim}" VerticalAlignment="Center"/>
					<TextBox x:Name="DomainBox" Grid.Column="1"/>
					<TextBlock Text="User/Group" Style="{DynamicResource Dim}" Grid.Row="1" VerticalAlignment="Center" Margin="0,8,0,0"/>
					<ComboBox x:Name="UserGroupCombo" Grid.Row="1" Grid.Column="1" Margin="0,8,0,0" IsEditable="True" IsTextSearchEnabled="True"/>
				</Grid>
			</StackPanel>
		</Border>
		<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
			<StackPanel>
				<Grid>
					<TextBlock Text="Rights" Style="{DynamicResource H3}" VerticalAlignment="Center"/>
					<Button x:Name="RightsHelpBtn" Style="{DynamicResource BtnGhost}" Content="Help" Padding="8,3" HorizontalAlignment="Right"/>
				</Grid>
				<ScrollViewer Height="210" Margin="0,10,0,0" VerticalScrollBarVisibility="Auto">
					<StackPanel x:Name="RightsPanel"/>
				</ScrollViewer>
			</StackPanel>
		</Border>
	</StackPanel>
	<StackPanel Grid.Column="2">
		<Border Style="{DynamicResource Card}">
			<StackPanel>
				<TextBlock Text="Inheritance" Style="{DynamicResource H3}"/>
				<StackPanel x:Name="InheritancePanel" Margin="0,10,0,0"/>
			</StackPanel>
		</Border>
		<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
			<StackPanel>
				<TextBlock Text="Propagation" Style="{DynamicResource H3}"/>
				<StackPanel x:Name="PropagationPanel" Margin="0,10,0,0"/>
			</StackPanel>
		</Border>
		<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
			<StackPanel>
				<TextBlock Text="AccessControlType" Style="{DynamicResource H3}"/>
				<StackPanel Orientation="Horizontal" Margin="0,10,0,0">
					<RadioButton x:Name="AllowChip" Style="{DynamicResource Chip}" GroupName="AclAct" Content="Allow" IsChecked="True"/>
					<RadioButton x:Name="DenyChip" Style="{DynamicResource Chip}" GroupName="AclAct" Content="Deny" Margin="8,0,0,0"/>
				</StackPanel>
			</StackPanel>
		</Border>
		<ProgressBar x:Name="AclProgress" Height="6" Margin="0,16,0,0"/>
		<Button x:Name="SetPermissionsBtn" Style="{DynamicResource BtnPrimary}" Content="Add Permissions" Margin="0,14,0,0"/>
	</StackPanel>
</Grid>
'@
	$win.FindName('DomainBox').Text = $DomainName
	$combo = $win.FindName('UserGroupCombo')
	foreach ($u in $UserGroupList) { [void]$combo.Items.Add($u) }
	# checkbox lists (replace the old CheckedListBoxes)
	$rightsItems = @("AppendData","ChangePermissions","CreateDirectories","CreateFiles","Delete",
		"DeleteSubdirectoriesAndFiles","ExecuteFile","FullControl","ListDirectory","Modify","Read",
		"ReadAndExecute","ReadAttributes","ReadData","ReadExtendedAttributes","ReadPermissions",
		"Synchronize","TakeOwnership","Traverse","Write","WriteAttributes","WriteData","WriteExtendedAttributes")
	$rightsPanel = $win.FindName('RightsPanel')
	foreach ($r in $rightsItems) {
		$cb = [System.Windows.Controls.CheckBox]::new()
		$cb.Content = $r
		$cb.Margin = '0,0,0,6'
		[void]$rightsPanel.Children.Add($cb)
	}
	$inhPanel = $win.FindName('InheritancePanel')
	foreach ($i in @("ContainerInherit","None","ObjectInherit")) {
		$cb = [System.Windows.Controls.CheckBox]::new()
		$cb.Content = $i
		$cb.Margin = '0,0,0,6'
		if ($i -in @("ContainerInherit","ObjectInherit")) { $cb.IsChecked = $true }
		[void]$inhPanel.Children.Add($cb)
	}
	$propPanel = $win.FindName('PropagationPanel')
	foreach ($p in @("InheritOnly","None","NoPropagateInherit")) {
		$cb = [System.Windows.Controls.CheckBox]::new()
		$cb.Content = $p
		$cb.Margin = '0,0,0,6'
		if ($p -eq "None") { $cb.IsChecked = $true }
		[void]$propPanel.Children.Add($cb)
	}
	return $win
}

# Resolve an account name to a SID and its canonical NTAccount, LOOKUP ONLY (no decisions here).
# Returns @{ Sid; Name } or $null on any error. Set-ACLPermissions uses it so the account that is
# checked is the exact account the rule is built from.
function Resolve-AclAccount([string]$Name) {
	try {
		$nt = [System.Security.Principal.NTAccount]::new($Name)
		$sid = $nt.Translate([System.Security.Principal.SecurityIdentifier])
		$back = $sid.Translate([System.Security.Principal.NTAccount])
		return @{ Sid = $sid; Name = "$($back.Value)" }
	} catch { return $null }
}
function Set-ACLPermissions {
	Start-Transcript -IncludeInvocationHeader -Path ".\Logs\Set-ACLPermissions.txt"
	Write-Host "Running Set-ACLPermissions script..."
	$progressBar1.Value = 10
	function ToggleSingleMultiple {
		if ($singleRadioButton.IsChecked) {
			Write-Host "singleRadioButton is checked."
			$pathTextBox.IsEnabled = $true
			$openTemplateButton.IsEnabled = $false
		} elseif ($multipleRadioButton.IsChecked) {
			Write-Host "multipleRadioButton is checked."
			$pathTextBox.IsEnabled = $false
			$openTemplateButton.IsEnabled = $true
		} else {
			Write-Host "Error, both radio buttons unchecked."
		}
	}
	function OnOpenTemplateButtonClick {
		Write-Host "openTemplateButton clicked."
		$continuousProgressBar.Value = 10
		Invoke-Item ".\Templates\Set-ACLPermissions.txt"
		$continuousProgressBar.Value = 100
		CheckForErrors
		$continuousProgressBar.Value = 0
	}
	function OnRightsHelpButtonClick {
		Write-Host "rightsHelpButton clicked."
		$continuousProgressBar.Value = 10
		Start-Process "https://learn.microsoft.com/en-us/dotnet/api/system.security.accesscontrol.filesystemrights?view=net-7.0"
		$continuousProgressBar.Value = 100
		CheckForErrors
		$continuousProgressBar.Value = 0
	}
	function OnSetPermissionsButtonClick {
		Write-Host "setPermissionsButton clicked."
		$continuousProgressBar.Value = 10

		# Build the account from the Domain box + the typed name (use as-is if it already has \ or @),
		# resolve it ONCE, and decide here (not found / local account) BEFORE anything is read, locked or set.
		$typedName = "$($userGroupComboBox.Text)".Trim()
		if (-not $typedName) { Show-Notice "Couldn't find the account" "Nothing was changed. Type a user or group name." 'Warn'; $continuousProgressBar.Value = 0; return }
		$domBox = "$($domainTextBox.Text)".Trim()
		$identityText = if ($typedName -match '[\\@]') { $typedName } elseif ($domBox) { "$domBox\$typedName" } else { $typedName }
		$errN = $Error.Count
		$resolved = Resolve-AclAccount $identityText
		while ($Error.Count -gt $errN) { $Error.RemoveAt(0) }
		if (-not $resolved) { Show-Notice "Couldn't find $identityText" "Nothing was changed. Check the name and the Domain box." 'Warn'; $continuousProgressBar.Value = 0; return }
		$resolvedDomainPart = ($resolved.Name -split '\\', 2)[0]
		if (($typedName -notmatch '[\\@]') -and ($resolvedDomainPart -ieq $env:COMPUTERNAME)) {
			$local = "$env:COMPUTERNAME\$typedName"
			Show-Notice 'Local account' "$typedName is a local account on this computer ($local), not a domain account. Nothing was changed. To use this local account, type $local in the name box." 'Warn'
			$continuousProgressBar.Value = 0; return
		}
		$acctId = $resolved.Sid
		if ($actAllowRadioButton.IsChecked -eq $true) { $accessControlType = "Allow" }
		elseif ($actDenyRadioButton.IsChecked -eq $true) { $accessControlType = "Deny" }
		else { Show-Notice 'Missing info' 'Pick Allow or Deny.' 'Warn'; $continuousProgressBar.Value = 0; return }
		Write-Host "Setting permissions for $($resolved.Name)"

		if ($singleRadioButton.IsChecked) {
			$aclPath = $pathTextBox.Text
			$acl = Get-Acl $aclPath
			$continuousProgressBar.Value = 20

			$rights = ""
			foreach ($item in ($rightsCheckBoxes | Where-Object { $_.IsChecked })) {
				$rights += [string]$item.Content + ","
			}
			$rights = $rights.TrimEnd(',')
			$continuousProgressBar.Value = 30

			$inheritanceFlags = ""
			foreach ($item in ($inheritanceCheckBoxes | Where-Object { $_.IsChecked })) {
				$inheritanceFlags += [string]$item.Content + ","
			}
			$inheritanceFlags = $inheritanceFlags.TrimEnd(',')
			$continuousProgressBar.Value = 40

			$propagationFlags = ""
			foreach ($item in ($propagationCheckBoxes | Where-Object { $_.IsChecked })) {
				$propagationFlags += [string]$item.Content + ","
			}
			$propagationFlags = $propagationFlags.TrimEnd(',')
			$continuousProgressBar.Value = 50

			$continuousProgressBar.Value = 60

			$rule = New-Object System.Security.AccessControl.FileSystemAccessRule($acctId,"$rights","$inheritanceFlags","$propagationFlags","$accessControlType")
			$acl.AddAccessRule($rule)
			Set-Acl $aclPath $acl
			$continuousProgressBar.Value = 100
			$continuousProgressBar.Value = 0
		} elseif ($multipleRadioButton.IsChecked) {
			$continuousProgressBar.Value = 10

			$rights = ""
			foreach ($item in ($rightsCheckBoxes | Where-Object { $_.IsChecked })) {
				$rights += [string]$item.Content + ","
			}
			$rights = $rights.TrimEnd(',')
			$continuousProgressBar.Value = 20

			$inheritanceFlags = ""
			foreach ($item in ($inheritanceCheckBoxes | Where-Object { $_.IsChecked })) {
				$inheritanceFlags += [string]$item.Content + ","
			}
			$inheritanceFlags = $inheritanceFlags.TrimEnd(',')
			$continuousProgressBar.Value = 30

			$propagationFlags = ""
			foreach ($item in ($propagationCheckBoxes | Where-Object { $_.IsChecked })) {
				$propagationFlags += [string]$item.Content + ","
			}
			$propagationFlags = $propagationFlags.TrimEnd(',')
			$continuousProgressBar.Value = 40

			$continuousProgressBar.Value = 50
			Reset-Throughput
			$paths = @(Get-Content ".\Templates\Set-ACLPermissions.txt" | Where-Object { "$_".Trim() })
			$tot = $paths.Count; $i = 0
			Lock-ScriptWindow $setPermissionsForm
			try {
			$paths | ForEach-Object {
				$i++; Step-Progress "Setting permissions on $_..." $i $tot
				$continuousProgressBar.Value = 50 + [int](45 * $i / $tot)
				$aclPath = $_
				$acl = Get-Acl $aclPath
				Step-SubProgress 1 2   # read the folder's permissions done
				$rule = New-Object System.Security.AccessControl.FileSystemAccessRule($acctId,"$rights","$inheritanceFlags","$propagationFlags","$accessControlType")
				$acl.AddAccessRule($rule)
				Set-Acl $aclPath $acl
				Step-SubProgress 2 2   # permissions saved
			}
			$continuousProgressBar.Value = 100
			$continuousProgressBar.Value = 0
			} finally { Unlock-ScriptWindow }
		} else {
			Write-Host "Error, both radio buttons unchecked."
		}
		CheckForErrors
		OperationComplete
	}

	$domainName = (Get-ciminstance -Class Win32_UserAccount -Filter "Name='$env:USERNAME'").Domain

	$fullList = @()
	if (Test-ADModule) {
		$allUsers = Get-ADUser -Filter * -Properties SamAccountName | Sort-Object SamAccountName
		$allGroups = Get-ADGroup -Filter * -Properties Name | Sort-Object Name
		$fullList = $allUsers.SamAccountName + $allGroups.Name
	} else {
		Write-Host "Active Directory module not present - the name box won't autocomplete; type the full account (Domain\name)."
	}

	$setPermissionsForm = New-AclPermissionsDialog -DomainName $domainName -UserGroupList $fullList
	$singleRadioButton = $setPermissionsForm.FindName('SingleChip')
	$multipleRadioButton = $setPermissionsForm.FindName('MultipleChip')
	$pathTextBox = $setPermissionsForm.FindName('PathBox')
	$openTemplateButton = $setPermissionsForm.FindName('OpenTemplateBtn')
	$domainTextBox = $setPermissionsForm.FindName('DomainBox')
	$userGroupComboBox = $setPermissionsForm.FindName('UserGroupCombo')
	$actAllowRadioButton = $setPermissionsForm.FindName('AllowChip')
	$actDenyRadioButton = $setPermissionsForm.FindName('DenyChip')
	$continuousProgressBar = $setPermissionsForm.FindName('AclProgress')
	$rightsCheckBoxes = @($setPermissionsForm.FindName('RightsPanel').Children)
	$inheritanceCheckBoxes = @($setPermissionsForm.FindName('InheritancePanel').Children)
	$propagationCheckBoxes = @($setPermissionsForm.FindName('PropagationPanel').Children)

	$singleRadioButton.Add_Checked({ ToggleSingleMultiple })
	$multipleRadioButton.Add_Checked({ ToggleSingleMultiple })
	$setPermissionsForm.FindName('RightsHelpBtn').Add_Click({ OnRightsHelpButtonClick })
	$openTemplateButton.Add_Click({ OnOpenTemplateButtonClick })
	$setPermissionsForm.FindName('SetPermissionsBtn').Add_Click({ OnSetPermissionsButtonClick })

	Write-Host "Loaded setPermissionsForm."
	$progressBar1.Value = 0
	CheckForErrors

	[void]$setPermissionsForm.ShowDialog()

	Stop-Transcript
}


# ---------------------------------------------------------------------------
function New-SetNTPDialog {
	New-StyledDialog -Title 'Set-NTP' -Icon '&#xE508;' -BodyXaml @'
<StackPanel Margin="16" Width="340">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<Button x:Name="SetSourceBtn" Style="{DynamicResource BtnPrimary}" Content="Set time source to time.windows.com"/>
			<Button x:Name="CheckConfigBtn" Style="{DynamicResource BtnSecondary}" Content="Check current configuration" Margin="0,8,0,0"/>
			<Button x:Name="CheckSourceBtn" Style="{DynamicResource BtnSecondary}" Content="Check current time source" Margin="0,8,0,0"/>
			<Button x:Name="ForceResyncBtn" Style="{DynamicResource BtnSecondary}" Content="Force resync with time source" Margin="0,8,0,0"/>
			<TextBox x:Name="OutputBox" Style="{DynamicResource TextArea}" Height="180" Margin="0,12,0,0"
					 IsReadOnly="True" FontFamily="{DynamicResource MonoFont}" FontSize="12"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
}

function Set-NTP {
	Start-Transcript -IncludeInvocationHeader -Path ".\Logs\Set-NTP.txt"
	Write-Host "Running Set-NTP script..."
	$progressBar1.Value = 10
	function OnSetSourceButtonClick {
		Write-Host "setSourceButton clicked."
		$progressBar1.Value = 10
		w32tm /config /syncfromflags:manual /manualpeerlist:time.windows.com,0x8 /reliable:yes /update
		# With IP address:
		# w32tm /config /syncfromflags:manual /manualpeerlist:168.61.215.74,0x8 /reliable:yes /update
		$progressBar1.Value = 50
		w32tm /config /update
		$progressBar1.Value = 80
		CheckForErrors
		OperationComplete
	}
	function OnCheckConfigButtonClick {
		Write-Host "checkConfigButton clicked."
		$progressBar1.Value = 10
		$outputTextBox.Text = (w32tm /query /configuration) -join "`r`n"
		$progressBar1.Value = 50
		CheckForErrors
		OperationComplete
	}
	function OnCheckSourceButtonClick {
		Write-Host "checkSourceButton clicked."
		$progressBar1.Value = 10
		$outputTextBox.Text = (w32tm /query /source) -join "`r`n"
		$progressBar1.Value = 50
		CheckForErrors
		OperationComplete
	}
	function OnForceResyncButtonClick {
		$progressBar1.Value = 10
		$outputTextBox.Text = (w32tm /resync /force) -join "`r`n"
		$progressBar1.Value = 50
		CheckForErrors
		OperationComplete
	}

	$scriptForm12 = New-SetNTPDialog
	$outputTextBox = $scriptForm12.FindName('OutputBox')
	$scriptForm12.FindName('SetSourceBtn').Add_Click({ OnSetSourceButtonClick })
	$scriptForm12.FindName('CheckConfigBtn').Add_Click({ OnCheckConfigButtonClick })
	$scriptForm12.FindName('CheckSourceBtn').Add_Click({ OnCheckSourceButtonClick })
	$scriptForm12.FindName('ForceResyncBtn').Add_Click({ OnForceResyncButtonClick })

	Write-Host "Loaded ScriptForm12."
	$progressBar1.Value = 0
	CheckForErrors

	[void]$scriptForm12.ShowDialog()

	Stop-Transcript
}

# ---------------------------------------------------------------------------
function New-InformationDialog {
	$win = New-StyledDialog -Title 'Information' -Icon '&#xEA88;' -BodyXaml @'
<StackPanel Margin="16" Width="360">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<StackPanel Orientation="Horizontal">
				<Image x:Name="LogoImage" Width="46" Height="46"/>
				<StackPanel VerticalAlignment="Center" Margin="12,0,0,0">
					<TextBlock Text="Script-Package Studio" Style="{DynamicResource H2}"/>
					<TextBlock x:Name="InfoVersionText" Style="{DynamicResource Small}"/>
				</StackPanel>
			</StackPanel>
			<Border Style="{DynamicResource Divider}"/>
			<Button x:Name="OpenRepoBtn" Style="{DynamicResource BtnPrimary}" Content="Open GitHub Repository"/>
			<Button x:Name="OpenIssueBtn" Style="{DynamicResource BtnSecondary}" Content="Report an Issue or Make a Suggestion" Margin="0,8,0,0"/>
			<Button x:Name="ViewReleasesBtn" Style="{DynamicResource BtnSecondary}" Content="View All Releases" Margin="0,8,0,0"/>
			<Button x:Name="DownloadPortableBtn" Style="{DynamicResource BtnSecondary}" Content="Download Portable Version" Margin="0,8,0,0"/>
			<Button x:Name="ViewReadmeBtn" Style="{DynamicResource BtnSecondary}" Content="View README" Margin="0,8,0,0"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
	$win.FindName('InfoVersionText').Text = $version
	try {
		$logoPath = Join-Path (Get-Location).Path 'Images\logo.png'
		if (Test-Path -LiteralPath $logoPath) {
			$win.FindName('LogoImage').Source = New-ImageSource $logoPath
		}
	} catch {}
	return $win
}

function Show-Information {
	Start-Transcript -IncludeInvocationHeader -Path ".\Logs\Show-Information.txt"
	Write-Host "Running Show-Information script..."
	$progressBar1.Value = 10
	function OnOpenRepoButtonClick {
		Start-Process "https://github.com/Avromiep/Script-Package-Studio"
	}
	function OnOpenIssueButtonClick {
		Start-Process "https://github.com/Avromiep/Script-Package-Studio/issues"
	}
	function OnViewReleasesButtonClick {
		Start-Process "https://github.com/Avromiep/Script-Package-Studio/releases"
	}
	function  OnDownloadPortableButtonClick {
		Start-Process "https://github.com/Avromiep/Script-Package-Studio/releases/latest/download/Script-Package-Studio.zip"
	}
	function OnViewReadmeButtonClick {
		Start-Process "https://github.com/Avromiep/Script-Package-Studio/blob/main/README.md"
	}

	$infoForm = New-InformationDialog
	$infoForm.FindName('OpenRepoBtn').Add_Click({ OnOpenRepoButtonClick })
	$infoForm.FindName('OpenIssueBtn').Add_Click({ OnOpenIssueButtonClick })
	$infoForm.FindName('ViewReleasesBtn').Add_Click({ OnViewReleasesButtonClick })
	$infoForm.FindName('DownloadPortableBtn').Add_Click({ OnDownloadPortableButtonClick })
	$infoForm.FindName('ViewReadmeBtn').Add_Click({ OnViewReadmeButtonClick })

	Write-Host "Loaded infoForm."
	$progressBar1.Value = 0

	[void]$infoForm.ShowDialog()

	Stop-Transcript
}
