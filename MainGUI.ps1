$version = "v3.4.19"
# Script-Package GUI - WPF, styled with the BatchAV Studio design system.
# All script logic and cmdlet calls are unchanged; only the UI layer moved
# from WinForms to WPF (src/ui.ps1 + src/scripts*.ps1 + src/xaml/Styles.xaml).
#
# Needs Microsoft Graph and ExchangeOnlineManagement. On a working machine the app loads whatever is
# already installed, exactly as before. It only steps in when that's broken: if the newest Graph is
# 2.34+ (which forces a Windows account pop-up) it offers to install Graph 1.23.0 for browser sign-in,
# and it picks an Exchange version that loads on this PowerShell. See the PINNED MODULE VERSIONS block
# in src/modulepins.ps1 and the README. Nothing is ever removed; installs are per-user (no admin).

# Must run as administrator (runtime check instead of #Requires so automated
# UI tests can run un-elevated with SP_SHOT / SP_TEST set)
if (-not $env:SP_SHOT -and -not $env:SP_TEST) {
	$principal = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
	if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
		Add-Type -AssemblyName PresentationFramework
		[void][System.Windows.MessageBox]::Show(
			"Script-Package Studio must be run as administrator.`nRight-click Script-Package-Studio.bat and choose 'Run as administrator'.",
			"Script-Package Studio", 'OK', 'Error')
		exit 1
	}
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

# Give the process its own taskbar identity. Without this the window is grouped
# under pwsh.exe and the taskbar shows the PowerShell icon instead of the app's.
# Must run before the window is created.
try {
	$aumidSig = '[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string AppID);'
	$aumidType = Add-Type -MemberDefinition $aumidSig -Name 'AppUserModelId' -Namespace 'SPS' -PassThru -ErrorAction Stop
	[void]$aumidType::SetCurrentProcessExplicitAppUserModelID('Avromiep.ScriptPackageStudio')
} catch {}

$script:SrcDir = Join-Path $PSScriptRoot 'src'
$script:SettingsIniPath = Join-Path $PSScriptRoot 'settings.ini'

. (Join-Path $script:SrcDir 'ui.ps1')
. (Join-Path $script:SrcDir 'modulepins.ps1')

# ---- settings (persisted in settings.ini) -----------------------------------
$script:Settings = @{
	theme           = 'Dark'
	winWidth        = 560
	winHeight       = 760
	winMaximized    = $false
	logExpanded     = $false
	blurTenant      = $false
	recipientSearch = $true
	bgSearch        = $true
	rolledBackFrom  = ''   # if set, the version we rolled back FROM (so Check for updates can offer to return)
	badModuleVersions = @()   # "Name=Version" entries that failed to import; skipped by Resolve-ModulePlan next time
	graphRevertDeclined = ''   # RETIRED in v3.4.7 (kept empty for back-compat); Graph "Not now" is session-only now
	exoInstallDeclined = ''   # the Exchange version the user said "Not now" to (don't re-offer that version)
}
$script:ModuleRestartDeclined = $false   # session-only: user clicked "Not now" on Restart needed (don't nag each connect)
$script:GraphRevertSessionDeclined = $false   # this launch only: user dismissed the Graph browser-sign-in offer

function Read-AppSettings {
	if (-not (Test-Path -LiteralPath $script:SettingsIniPath)) { return }
	foreach ($line in (Get-Content -LiteralPath $script:SettingsIniPath -ErrorAction Ignore)) {
		if ($line -match '^\s*Theme\s*=\s*(Dark|Light)\s*$') { $script:Settings.theme = $Matches[1] }
		elseif ($line -match '^\s*WinWidth\s*=\s*(\d+)\s*$') { $script:Settings.winWidth = [Math]::Max(470, [int]$Matches[1]) }
		elseif ($line -match '^\s*WinHeight\s*=\s*(\d+)\s*$') { $script:Settings.winHeight = [Math]::Max(590, [int]$Matches[1]) }
		elseif ($line -match '^\s*WinMaximized\s*=\s*(0|1)\s*$') { $script:Settings.winMaximized = $Matches[1] -eq '1' }
		elseif ($line -match '^\s*LogExpanded\s*=\s*(0|1)\s*$') { $script:Settings.logExpanded = $Matches[1] -eq '1' }
		elseif ($line -match '^\s*BlurTenant\s*=\s*(0|1)\s*$') { $script:Settings.blurTenant = $Matches[1] -eq '1' }
		elseif ($line -match '^\s*RecipientSearch\s*=\s*(0|1)\s*$') { $script:Settings.recipientSearch = $Matches[1] -eq '1' }
		elseif ($line -match '^\s*BackgroundSearch\s*=\s*(0|1)\s*$') { $script:Settings.bgSearch = $Matches[1] -eq '1' }
		elseif ($line -match '^\s*RolledBackFrom\s*=\s*(.*)$') { $script:Settings.rolledBackFrom = $Matches[1].Trim() }
		elseif ($line -match '^\s*BadModuleVersions\s*=\s*(.*)$') { $script:Settings.badModuleVersions = @(($Matches[1] -split ',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
		elseif ($line -match '^\s*GraphRevertDeclined\s*=\s*(.*)$') { $script:Settings.graphRevertDeclined = $Matches[1].Trim() }
		elseif ($line -match '^\s*ExoInstallDeclined\s*=\s*(.*)$') { $script:Settings.exoInstallDeclined = $Matches[1].Trim() }
	}
}

function Save-AppSettings {
	try {
		$values = [ordered]@{
			Theme        = $script:Settings.theme
			WinWidth     = [string][int]$script:Settings.winWidth
			WinHeight    = [string][int]$script:Settings.winHeight
			WinMaximized = if ($script:Settings.winMaximized) { '1' } else { '0' }
			LogExpanded  = if ($script:Settings.logExpanded) { '1' } else { '0' }
			BlurTenant   = if ($script:Settings.blurTenant) { '1' } else { '0' }
			RecipientSearch = if ($script:Settings.recipientSearch) { '1' } else { '0' }
			BackgroundSearch = if ($script:Settings.bgSearch) { '1' } else { '0' }
			RolledBackFrom = [string]$script:Settings.rolledBackFrom
			BadModuleVersions = (@($script:Settings.badModuleVersions) -join ',')
			GraphRevertDeclined = [string]$script:Settings.graphRevertDeclined
			ExoInstallDeclined = [string]$script:Settings.exoInstallDeclined
		}
		$lines = @()
		if (Test-Path -LiteralPath $script:SettingsIniPath) { $lines = @(Get-Content -LiteralPath $script:SettingsIniPath) }
		else { $lines = @('[General]') }
		$pending = [System.Collections.Generic.HashSet[string]]::new([string[]]$values.Keys)
		$lines = @($lines | ForEach-Object {
			$out = $_
			foreach ($k in $values.Keys) {
				if ($_ -match "^\s*$k\s*=") { $out = "$k=$($values[$k])"; [void]$pending.Remove($k); break }
			}
			$out
		})
		foreach ($k in $values.Keys) { if ($pending.Contains($k)) { $lines += "$k=$($values[$k])" } }
		Set-Content -LiteralPath $script:SettingsIniPath -Value $lines -Encoding UTF8
	} catch {}
}

Read-AppSettings
# v3.4.7: the permanent Graph "Not now" flag is retired - clear any stale value so a stuck PC offers again
# (Exchange's ExoInstallDeclined stays). Log helpers aren't defined yet here, so clear silently.
if ("$($script:Settings.graphRevertDeclined)") { $script:Settings.graphRevertDeclined = ''; try { Save-AppSettings } catch {} }

# ---- styles + theme engine ---------------------------------------------------
$script:StyleDict = Read-XamlFile (Join-Path $script:SrcDir 'xaml\Styles.xaml')
[void]$script:StyleDict.MergedDictionaries.Add((Read-XamlString $script:ExtraStylesXaml))

# Use the icon font bundled with the app so glyphs render on EVERY Windows
# version. The Segoe Fluent Icons / Segoe MDL2 Assets fonts only ship with
# Windows 10/11 - on Windows Server 2012/2016 and older, they are missing and
# every icon shows as an empty box. Fluent System Icons (MIT) travels with us.
try {
	# Build the FontFamily via its TypeConverter, not New-Object: only a
	# converter-created FontFamily survives being applied through DynamicResource
	# (a New-Object one re-parses its source string and throws). The source is an
	# absolute, %20-encoded file URI so it holds even with spaces in the path.
	$iconFontRef = ([Uri]((Join-Path $PSScriptRoot 'Fonts') + '\')).AbsoluteUri + '#FluentSystemIcons-Resizable'
	$iconFontConv = [System.ComponentModel.TypeDescriptor]::GetConverter([System.Windows.Media.FontFamily])
	$script:StyleDict['IconFont'] = $iconFontConv.ConvertFromString($iconFontRef)
} catch {}

# ---- global TextBox behaviors (every TextBox in the app, dialogs included) --------
# Ctrl+Shift+V pastes (like Ctrl+V); double-clicking a text box selects all its text.
[System.Windows.EventManager]::RegisterClassHandler(
	[System.Windows.Controls.TextBox],
	[System.Windows.UIElement]::PreviewKeyDownEvent,
	[System.Windows.Input.KeyEventHandler] {
		param($s, $e)
		$mods = [System.Windows.Input.Keyboard]::Modifiers
		if ($e.Key -eq 'V' -and $mods -eq ([System.Windows.Input.ModifierKeys]::Control -bor [System.Windows.Input.ModifierKeys]::Shift)) {
			if ([System.Windows.Clipboard]::ContainsText()) { $s.Paste() }
			$e.Handled = $true
		}
	})
[System.Windows.EventManager]::RegisterClassHandler(
	[System.Windows.Controls.TextBox],
	[System.Windows.Controls.Control]::MouseDoubleClickEvent,
	[System.Windows.Input.MouseButtonEventHandler] {
		param($s, $e)
		$s.SelectAll()
	})

. (Join-Path $script:SrcDir 'theme.ps1')
. (Join-Path $script:SrcDir 'scripts1.ps1')
. (Join-Path $script:SrcDir 'scripts2.ps1')
. (Join-Path $script:SrcDir 'scripts3.ps1')
. (Join-Path $script:SrcDir 'vault.ps1')
. (Join-Path $script:SrcDir 'scripts4.ps1')

# ---- main window ---------------------------------------------------------------
$mainXaml = @"
<Window
	xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
	xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
	Title="Script-Package Studio $version" Width="560" Height="760" MinWidth="470" MinHeight="590"
	WindowStartupLocation="CenterScreen" Background="Transparent"
	WindowStyle="SingleBorderWindow"
	TextOptions.TextFormattingMode="Ideal" UseLayoutRounding="True">

	<WindowChrome.WindowChrome>
		<WindowChrome CaptionHeight="50" ResizeBorderThickness="6" CornerRadius="0"
					  GlassFrameThickness="1" UseAeroCaptionButtons="False"/>
	</WindowChrome.WindowChrome>

	<Border x:Name="RootBorder" Background="{DynamicResource BgBrush}">
		<Grid x:Name="Root">
			<Grid.RowDefinitions>
				<RowDefinition Height="50"/>
				<RowDefinition Height="*"/>
				<RowDefinition Height="Auto"/>
				<RowDefinition Height="76"/>
			</Grid.RowDefinitions>

			<!-- Title bar -->
			<Border Grid.Row="0" Background="{DynamicResource PanelBrush}"
					BorderBrush="{DynamicResource StrokeSoftBrush}" BorderThickness="0,0,0,1">
				<Grid>
					<StackPanel Orientation="Horizontal" Margin="16,0,0,0" VerticalAlignment="Center">
						<Image x:Name="TitleIcon" Width="28" Height="28" VerticalAlignment="Center"
							   RenderOptions.BitmapScalingMode="HighQuality"/>
						<TextBlock Text="Script-Package Studio" Margin="10,0,0,0" VerticalAlignment="Center"
								   FontFamily="{DynamicResource UiFont}" FontSize="13.5" FontWeight="SemiBold"
								   Foreground="{DynamicResource TextBrush}"/>
						<TextBlock Text="$version" Margin="8,1,0,0" VerticalAlignment="Center"
								   Style="{DynamicResource Small}"/>
					</StackPanel>
					<StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
						<Button x:Name="SettingsBtn" Style="{DynamicResource IconBtn}" Margin="0,7,6,0"
								ToolTip="Settings" WindowChrome.IsHitTestVisibleInChrome="True">
							<Path Width="15" Height="15" Stretch="Uniform" Fill="{DynamicResource TextBrush}"
								  Data="M19.14 12.94c.04-.3.06-.61.06-.94 0-.32-.02-.64-.07-.94l2.03-1.58c.18-.14.23-.41.12-.61l-1.92-3.32c-.12-.22-.37-.29-.59-.22l-2.39.96c-.5-.38-1.03-.7-1.62-.94L14.4 2.81c-.04-.24-.24-.41-.48-.41h-3.84c-.24 0-.43.17-.47.41L9.25 5.35C8.66 5.59 8.12 5.92 7.63 6.29L5.24 5.33c-.22-.08-.47 0-.59.22L2.74 8.87c-.12.21-.08.47.12.61l2.03 1.58c-.05.3-.07.63-.07.94s.02.64.07.94l-2.03 1.58c-.18.14-.23.41-.12.61l1.92 3.32c.12.22.37.29.59.22l2.39-.96c.5.38 1.03.7 1.62.94l.36 2.54c.05.24.24.41.48.41h3.84c.24 0 .44-.17.47-.41l.36-2.54c.59-.24 1.13-.56 1.62-.94l2.39.96c.22.08.47 0 .59-.22l1.92-3.32c.12-.22.07-.47-.12-.61l-2.01-1.58zM12 15.6c-1.98 0-3.6-1.62-3.6-3.6s1.62-3.6 3.6-3.6 3.6 1.62 3.6 3.6-1.62 3.6-3.6 3.6z"/>
						</Button>
						<Button x:Name="ThemeBtn" Style="{DynamicResource IconBtn}" Margin="0,7,6,0"
								ToolTip="Toggle dark / light theme" WindowChrome.IsHitTestVisibleInChrome="True">
							<TextBlock x:Name="ThemeIcon" Text="&#xF597;" FontFamily="{DynamicResource IconFont}" FontSize="14"/>
						</Button>
						<Button x:Name="MinBtn" Style="{DynamicResource TitleBtn}" Content="&#xF1A3;" Height="36"
								WindowChrome.IsHitTestVisibleInChrome="True"/>
						<Button x:Name="MaxBtn" Style="{DynamicResource TitleBtn}" Content="&#xEC2A;" Height="36"
								WindowChrome.IsHitTestVisibleInChrome="True"/>
						<Button x:Name="CloseBtn" Style="{DynamicResource TitleBtnClose}" Content="&#xE6D3;" Height="36"
								WindowChrome.IsHitTestVisibleInChrome="True"/>
					</StackPanel>
				</Grid>
			</Border>

			<!-- Content -->
			<Grid Grid.Row="1" Margin="16" ClipToBounds="True">
				<Grid.RowDefinitions>
					<RowDefinition Height="Auto"/>
					<RowDefinition Height="*"/>
				</Grid.RowDefinitions>

				<!-- Tenant card: pick which Microsoft tenant the scripts run against -->
				<Border Style="{DynamicResource Card}" Padding="16,14">
					<Grid>
						<Grid.RowDefinitions>
							<RowDefinition Height="Auto"/>
							<RowDefinition Height="Auto"/>
						</Grid.RowDefinitions>
						<Grid.ColumnDefinitions>
							<ColumnDefinition Width="Auto"/>
							<ColumnDefinition Width="*"/>
							<ColumnDefinition Width="Auto"/>
							<ColumnDefinition Width="Auto"/>
							<ColumnDefinition Width="Auto"/>
						</Grid.ColumnDefinitions>
						<Ellipse x:Name="SignDot" Width="9" Height="9" Fill="{DynamicResource WarnBrush}"
								 VerticalAlignment="Center" Margin="0,0,11,0"/>
						<ComboBox x:Name="TenantCombo" Grid.Column="1" VerticalAlignment="Center" MinHeight="32"
								  ToolTip="Choose which Microsoft tenant to use. Selecting a tenant connects to it."/>
						<Button x:Name="BlurTenantBtn" Grid.Column="2" Style="{DynamicResource IconBtn}"
								Margin="6,0,0,0" ToolTip="Hide the tenant / account for screenshots">
							<TextBlock x:Name="BlurIcon" Text="&#xE883;" FontFamily="{DynamicResource IconFont}" FontSize="14"/>
						</Button>
						<Button x:Name="ForgetTenantBtn" Grid.Column="3" Style="{DynamicResource IconBtn}"
								Content="&#xE66D;" Margin="2,0,0,0"
								ToolTip="Forget the selected tenant (removes it from this list)"/>
						<Grid Grid.Column="4" Margin="8,0,0,0" VerticalAlignment="Center">
							<Button x:Name="ConnectBtn" Style="{DynamicResource BtnPrimary}" Content="Sign In" MinWidth="96"/>
							<StackPanel x:Name="ConnectedGroup" Visibility="Collapsed">
								<TextBlock Text="Connected" Foreground="{DynamicResource SuccessBrush}" FontSize="11"
										   HorizontalAlignment="Center" Margin="0,0,0,3"/>
								<Button x:Name="DisconnectBtn" Style="{DynamicResource BtnSecondary}" Content="Disconnect" MinWidth="96"/>
							</StackPanel>
						</Grid>
						<TextBlock x:Name="SignStatusText" Grid.Row="1" Grid.Column="1" Grid.ColumnSpan="4"
								   Text="Currently not signed in." Style="{DynamicResource Small}" Margin="1,7,0,0"/>
					</Grid>
				</Border>

				<!-- Scripts card -->
				<Border Grid.Row="1" Style="{DynamicResource Card}" Margin="0,12,0,0" Padding="18,16">
					<Grid>
						<Grid.RowDefinitions>
							<RowDefinition Height="Auto"/>
							<RowDefinition Height="Auto"/>
							<RowDefinition Height="Auto"/>
							<RowDefinition Height="*"/>
							<RowDefinition Height="Auto"/>
						</Grid.RowDefinitions>
						<Grid Grid.Row="0">
							<StackPanel Orientation="Horizontal" VerticalAlignment="Center">
								<TextBlock Text="Scripts" Style="{DynamicResource H2}"/>
								<TextBlock x:Name="ScriptCountText" Style="{DynamicResource Small}"
										   Margin="10,4,0,0" VerticalAlignment="Center"/>
								<StackPanel x:Name="SearchStatusPanel" Orientation="Horizontal" VerticalAlignment="Center"
											Margin="16,2,0,0" Visibility="Collapsed" ToolTip="Status of name/email search - not a button">
									<TextBlock x:Name="SearchStatusIcon" Text="&#xEFD7;" FontFamily="{DynamicResource IconFont}" FontSize="13"
											   Foreground="{DynamicResource TextFaintBrush}" VerticalAlignment="Center"/>
									<TextBlock x:Name="SearchStatusLabel" Text="Preparing search" Style="{DynamicResource Small}"
											   Margin="5,0,0,0" VerticalAlignment="Center"/>
									<Border x:Name="SearchStatusBar" Width="64" Height="4" Margin="9,0,2,0" VerticalAlignment="Center"
											CornerRadius="2" ClipToBounds="True" Background="{DynamicResource StrokeSoftBrush}" Visibility="Collapsed">
										<Border x:Name="SearchStatusBarSeg" Width="26" Height="4" CornerRadius="2" HorizontalAlignment="Left"
												Background="{DynamicResource AccentBrush}">
											<Border.RenderTransform><TranslateTransform x:Name="SearchStatusBarTT"/></Border.RenderTransform>
										</Border>
									</Border>
								</StackPanel>
							</StackPanel>
						</Grid>
						<Grid Grid.Row="1" Margin="0,10,0,0">
							<TextBox x:Name="SearchBox" MinHeight="30" Padding="30,5,32,5"
									 ToolTip="Search scripts  (Ctrl+F)"/>
							<TextBlock Text="&#xEFD7;" FontFamily="{DynamicResource IconFont}" FontSize="13"
									   Foreground="{DynamicResource TextFaintBrush}" IsHitTestVisible="False"
									   Margin="10,0,0,0" VerticalAlignment="Center"/>
							<TextBlock x:Name="SearchHint" Text="Search scripts...   (Ctrl+F)" Style="{DynamicResource Small}"
									   Margin="32,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
							<Button x:Name="SearchClearBtn" Style="{DynamicResource IconBtn}" Width="24" Height="24"
									HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,3,0"
									Visibility="Collapsed" ToolTip="Clear search">
								<TextBlock Text="&#xE6D3;" FontFamily="{DynamicResource IconFont}" FontSize="12"/>
							</Button>
						</Grid>
						<StackPanel x:Name="CatChipRow" Grid.Row="2" Orientation="Horizontal" Margin="0,10,0,0"/>
						<Grid Grid.Row="3">
							<ListBox x:Name="ScriptList" Margin="0,10,0,0" Background="Transparent"
									 BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
							<StackPanel x:Name="EmptyState" VerticalAlignment="Center" HorizontalAlignment="Center"
										Visibility="Collapsed">
								<TextBlock Text="&#xEFD7;" FontFamily="{DynamicResource IconFont}" FontSize="22"
										   Foreground="{DynamicResource TextFaintBrush}" HorizontalAlignment="Center"/>
								<TextBlock Text="No scripts match your search." Style="{DynamicResource Dim}"
										   Margin="0,8,0,0" HorizontalAlignment="Center"/>
							</StackPanel>
						</Grid>
						<Grid Grid.Row="4" Margin="0,12,0,0">
							<TextBlock Text="Double-click a script, or press Enter, to run it."
									   Style="{DynamicResource Small}" VerticalAlignment="Center"/>
							<Button x:Name="RunBtn" Style="{DynamicResource BtnPrimary}" Content="Run"
									MinWidth="96" HorizontalAlignment="Right" IsDefault="True"/>
						</Grid>
					</Grid>
				</Border>
			</Grid>

			<!-- Activity log drawer: everything the scripts Write-Host lands here,
				 which used to be invisible (the launcher runs pwsh hidden) -->
			<Border Grid.Row="2" Background="{DynamicResource LogBgBrush}"
					BorderBrush="{DynamicResource StrokeSoftBrush}" BorderThickness="0,1,0,0">
				<Grid>
					<Grid.RowDefinitions>
						<RowDefinition Height="30"/>
						<RowDefinition Height="Auto"/>
					</Grid.RowDefinitions>
					<Grid Grid.Row="0" Margin="10,0,16,0">
						<StackPanel Orientation="Horizontal" VerticalAlignment="Center">
							<Button x:Name="LogToggleBtn" Style="{DynamicResource IconBtn}" Width="26" Height="22"
									ToolTip="Show / hide the activity log  (Ctrl+L)">
								<TextBlock x:Name="LogToggleIcon" Text="&#xE490;" FontFamily="{DynamicResource IconFont}" FontSize="10"/>
							</Button>
							<TextBlock Text="Activity" Style="{DynamicResource H3}" Margin="6,0,0,0" VerticalAlignment="Center"/>
							<TextBlock x:Name="LogCountText" Style="{DynamicResource Small}" Margin="10,1,0,0" VerticalAlignment="Center"/>
						</StackPanel>
						<StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
							<Button x:Name="LogCopyBtn" Style="{DynamicResource BtnGhost}" Content="Copy" Padding="8,2"
									ToolTip="Copy the log to the clipboard"/>
							<Button x:Name="LogClearBtn" Style="{DynamicResource BtnGhost}" Content="Clear" Padding="8,2"/>
						</StackPanel>
					</Grid>
					<RichTextBox x:Name="LogList" Grid.Row="1" Height="150" Margin="4,0,4,4" Background="Transparent"
					             BorderThickness="0" Visibility="Collapsed" IsReadOnly="True" IsReadOnlyCaretVisible="False"
					             VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled"
					             IsInactiveSelectionHighlightEnabled="True" FontSize="12"/>
				</Grid>
			</Border>

			<!-- Status bar -->
			<Border Grid.Row="3" x:Name="StatusStrip" Background="{DynamicResource PanelBrush}"
					BorderBrush="{DynamicResource StrokeSoftBrush}" BorderThickness="0,1,0,0">
				<!-- Progress bar spans the FULL WIDTH along the bottom, UNDERNEATH the status text, so it can
				     never overlap a long "<script> finished at ..." message no matter how long the text is.
				     Reserved rows (never resize during a run): status line, the "Currently working on" target
				     line, the per-person bar, then the overall bar. -->
				<Grid>
					<Grid.RowDefinitions>
						<RowDefinition Height="*"/>
						<RowDefinition Height="Auto"/>
						<RowDefinition Height="Auto"/>
						<RowDefinition Height="Auto"/>
					</Grid.RowDefinitions>
					<Grid Grid.Row="0" Margin="16,0" VerticalAlignment="Center">
						<Grid.ColumnDefinitions>
							<ColumnDefinition Width="Auto"/>
							<ColumnDefinition Width="*"/>
							<ColumnDefinition Width="Auto"/>
						</Grid.ColumnDefinitions>
						<!-- Status: a readable action line on the left (what's happening, to which email),
						     and a dim detail on the right (progress count / throughput). -->
						<Ellipse x:Name="StatusDot" Grid.Column="0" Width="9" Height="9" Fill="{DynamicResource SuccessBrush}"
								 VerticalAlignment="Center"/>
						<TextBlock x:Name="StatusText" Grid.Column="1" Text="Ready"
								   FontFamily="{DynamicResource UiFont}" FontSize="13.5" Foreground="{DynamicResource TextBrush}"
								   Margin="10,0,12,0" VerticalAlignment="Center" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis"/>
						<TextBlock x:Name="StatusDetail" Grid.Column="2" Text=""
								   FontFamily="{DynamicResource UiFont}" FontSize="12" Foreground="{DynamicResource TextDimBrush}"
								   VerticalAlignment="Center" TextWrapping="NoWrap"/>
					</Grid>
					<!-- Per-target line: which mailbox/list/group is being worked on now, and its step count.
					     Hidden (never Collapsed) so the reserved height never changes during a run. -->
					<Grid x:Name="TargetPanel" Grid.Row="1" Margin="16,0,16,2" Visibility="Hidden">
						<Grid.ColumnDefinitions>
							<ColumnDefinition Width="*"/>
							<ColumnDefinition Width="Auto"/>
						</Grid.ColumnDefinitions>
						<TextBlock x:Name="TargetLabel" Grid.Column="0" Text=""
								   FontFamily="{DynamicResource UiFont}" FontSize="12" Foreground="{DynamicResource TextDimBrush}"
								   VerticalAlignment="Center" TextWrapping="NoWrap" TextTrimming="CharacterEllipsis"/>
						<TextBlock x:Name="TargetDetail" Grid.Column="1" Text=""
								   FontFamily="{DynamicResource UiFont}" FontSize="12" Foreground="{DynamicResource TextDimBrush}"
								   Margin="10,0,0,0" VerticalAlignment="Center" TextWrapping="NoWrap"/>
					</Grid>
					<!-- Per-person progress bar: fills 0..100% for each person on the current target; same colours as the overall bar, no shimmer; hidden when idle. -->
					<ProgressBar x:Name="TargetProgress" Grid.Row="2" Height="4" Maximum="100"
							 Margin="14,0,14,4" HorizontalAlignment="Stretch" VerticalAlignment="Bottom"
							 Background="{DynamicResource StrokeSoftBrush}" Foreground="{DynamicResource AccentBrush}" BorderThickness="0" Visibility="Hidden">
						<ProgressBar.Template>
							<ControlTemplate TargetType="{x:Type ProgressBar}">
								<Grid>
									<Border CornerRadius="2" Background="{TemplateBinding Background}"/>
									<Border x:Name="PART_Track"/>
									<Border x:Name="PART_Indicator" HorizontalAlignment="Left" CornerRadius="2" Background="{TemplateBinding Foreground}"/>
								</Grid>
							</ControlTemplate>
						</ProgressBar.Template>
					</ProgressBar>
					<!-- Progress bar: determinate blue fill (real progress) with a soft shimmer that moves WITHIN
					     the filled portion (clipped to it, so it grows with the fill) - the common animated-
					     progress look. Custom template puts the shimmer inside PART_Indicator. -->
					<ProgressBar x:Name="MainProgress" Grid.Row="3" Height="4" Maximum="100"
							 Margin="14,0,14,6" HorizontalAlignment="Stretch" VerticalAlignment="Bottom"
							 Background="{DynamicResource StrokeSoftBrush}" Foreground="{DynamicResource AccentBrush}" BorderThickness="0">
						<ProgressBar.Template>
							<ControlTemplate TargetType="{x:Type ProgressBar}">
								<Grid>
									<Border CornerRadius="2" Background="{TemplateBinding Background}"/>
									<Border x:Name="PART_Track"/>
									<Border x:Name="PART_Indicator" HorizontalAlignment="Left" CornerRadius="2" ClipToBounds="True"
											Background="{TemplateBinding Foreground}">
										<Rectangle x:Name="ProgShine">
											<Rectangle.Fill>
												<LinearGradientBrush StartPoint="0,0" EndPoint="64,0" MappingMode="Absolute" SpreadMethod="Repeat">
													<GradientStop Color="#00FFFFFF" Offset="0"/>
													<GradientStop Color="#66FFFFFF" Offset="0.5"/>
													<GradientStop Color="#00FFFFFF" Offset="1"/>
													<LinearGradientBrush.Transform><TranslateTransform x:Name="ProgShineTT"/></LinearGradientBrush.Transform>
												</LinearGradientBrush>
											</Rectangle.Fill>
										</Rectangle>
									</Border>
								</Grid>
							</ControlTemplate>
						</ProgressBar.Template>
					</ProgressBar>
				</Grid>
			</Border>
		</Grid>
	</Border>
</Window>
"@

$script:Window = Read-XamlString $mainXaml
[void]$script:Window.Resources.MergedDictionaries.Add($script:StyleDict)

$script:UI = @{}
foreach ($n in @('RootBorder','Root','TitleIcon','SettingsBtn','ThemeBtn','ThemeIcon','MinBtn','MaxBtn','CloseBtn',
		'SignDot','SignStatusText','TenantCombo','BlurTenantBtn','BlurIcon','ForgetTenantBtn','ConnectBtn','ConnectedGroup','DisconnectBtn',
		'ScriptCountText','SearchBox','SearchHint','SearchClearBtn','CatChipRow','ScriptList','EmptyState','RunBtn',
		'LogToggleBtn','LogToggleIcon','LogCountText','LogCopyBtn','LogClearBtn','LogList',
		'StatusDot','StatusText','StatusDetail','SearchStatusPanel','SearchStatusIcon','SearchStatusLabel','SearchStatusBar','SearchStatusBarTT','MainProgress',
			'StatusStrip','TargetPanel','TargetLabel','TargetDetail','TargetProgress')) {
	$el = $script:Window.FindName($n)
	if (-not $el) { throw "XAML element '$n' not found" }
	$script:UI[$n] = $el
}

# Register the home-screen search-status light as a status target (starts its sliding-bar anim +
# paints the current state). Recipient dialogs register their own copy so all stay in sync.
try { [void](Register-AcStatusTarget $script:UI.SearchStatusPanel $script:UI.SearchStatusIcon $script:UI.SearchStatusLabel $script:UI.SearchStatusBar $script:UI.SearchStatusBarTT) } catch {}

# load the largest frame from the multi-size .ico so the taskbar / Alt-Tab icon
# is crisp (BitmapImage alone would grab the 16px frame and upscale it)
try {
	$icoDec = [System.Windows.Media.Imaging.BitmapDecoder]::Create(
		[Uri](Join-Path $PSScriptRoot 'Images\logo.ico'),
		[System.Windows.Media.Imaging.BitmapCreateOptions]::None,
		[System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
	$script:Window.Icon = ($icoDec.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1)
} catch {}

# same logo in the in-app title bar (top-left)
try {
	$script:UI.TitleIcon.Source = New-ImageSource (Join-Path $PSScriptRoot 'Images\logo.png')
} catch {}

# Global safety net: if any action throws an unhandled error mid-way (e.g. a
# cmdlet fails), show it instead of the action silently stopping with no
# feedback. Skipped in screenshot mode so automated runs never block on a modal.
if (-not $env:SP_SHOT) {
	$script:Window.Dispatcher.Add_UnhandledException({ param($s, $e)
		try { Unlock-ScriptWindow } catch {}   # a run that threw must never leave a dialog greyed out
		try { $progressBar1.Value = 0 } catch {}
		try {
			Write-Host "Error: $($e.Exception.Message)" -ForegroundColor Red
			[void](New-ErrorDialog (($e.Exception | Out-String).Trim())).ShowDialog()
		} catch {}
		$e.Handled = $true
	})
}

# A bright stripe slides across the progress bar while a script runs, for clearly-visible motion on
# top of the determinate fill. (Like any WPF animation its clock is driven by the UI thread, so it
# freezes during a single long blocking Exchange/Graph call - but it moves obviously between the
# per-item steps, which is where the "is it frozen?" worry comes from.)
$script:ProgPulsing = $false
function Get-ProgShineTT {
	$pb = $script:UI.MainProgress
	try { [void]$pb.ApplyTemplate() } catch {}
	try { return $pb.Template.FindName('ProgShineTT', $pb) } catch { return $null }
}
function Start-ProgressPulse {
	if ($script:ProgPulsing) { return }
	$tt = Get-ProgShineTT
	if (-not $tt) { return }
	try {
		$a = New-Object System.Windows.Media.Animation.DoubleAnimation
		$a.From = 0; $a.To = 64        # one gradient tile - loops seamlessly (SpreadMethod=Repeat)
		$a.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromSeconds(0.9))
		$a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
		$tt.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $a)
		$script:ProgPulsing = $true
	} catch {}
}
function Stop-ProgressPulse {
	if (-not $script:ProgPulsing) { return }
	$tt = Get-ProgShineTT
	try { if ($tt) { $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $null) } } catch {}
	$script:ProgPulsing = $false
}

# $progressBar1 keeps the WinForms-era contract every script uses
# ($progressBar1.Value = n) and pumps the dispatcher so updates paint during
# synchronous work, like the old WinForms progress bar did.
$progressBar1 = [pscustomobject]@{}
$progressBar1 | Add-Member -MemberType ScriptProperty -Name Value `
	-Value { $script:UI.MainProgress.Value } `
	-SecondValue {
		param($v)
		$pb = $script:UI.MainProgress
		$target = [double]$v
		# When the bar goes idle (0 or below) or finished (100 or above) the per-item sub-step memory ends
		# with the run: this one place covers every end helper, the global handler, Reset-RunProgress and
		# every direct "= 0" / "= 100". Step-SubProgress writes only 12..95 and Step-Progress only 12..95,
		# so nothing INSIDE a run is affected.
		if ($target -le 0 -or $target -ge 100) { $script:SpIndex = 0; $script:SpTotal = 0; $script:SpUnits = 0.0; $script:SpLast = -1 }
		# Progress must be honest: show a bit the instant a script starts and clearly reach 100% at the
		# end. Because scripts run on the UI thread, a glide can't animate through a blocking call - so
		# big steps snap (instant, never stuck mid-glide) and only small per-item loop steps glide.
		try {
			if ($target -le 0) {
				Stop-ProgressPulse                          # idle - stop the breathing pulse
				$script:ProgTarget = 0                      # reset the self-advancing loop ticker
				$script:TpStart = $null; $script:TpCount = 0  # reset the throughput clock
				try { $script:UI.StatusDetail.Text = '' } catch {}   # clear the right-side progress detail
				try { Clear-TargetProgress } catch {}                # hide the per-person bar when idle
				$pb.BeginAnimation([System.Windows.Controls.Primitives.RangeBase]::ValueProperty, $null)
				$pb.Value = 0
			} else {
				if ($target -gt 100) { $target = 100 }
				Start-ProgressPulse                         # a script is working - keep it visibly alive
				# SNAP straight to the value - no glide. Scripts run on the UI thread, so a glide can't
				# animate through the blocking Exchange/Graph call that follows a progress update - it just
				# freezes mid-glide and looks stuck (e.g. sitting at ~10% through a long 44-target run).
				# Snapping makes every step land immediately and accurately reflect where it is; the
				# shimmer (which rides on top) keeps the bar looking alive between steps.
				$pb.BeginAnimation([System.Windows.Controls.Primitives.RangeBase]::ValueProperty, $null)
				$pb.Value = $target
			}
		} catch { try { $pb.Value = $target } catch {} }
		try { $pb.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Render) } catch {}
	}

# Drive the progress bar smoothly across the items of a loop: call it after each item with how many
# are done out of the total, and it maps that to a value between $Lo and $Hi. Every set forces a
# repaint (via the proxy above), so the bar visibly climbs as a batch works through its items,
# instead of jumping only at the end. Start a script at $Lo and finish at 100 either side of this.
function Set-LoopProgress([int]$Done, [int]$Total, [int]$Lo = 12, [int]$Hi = 95) {
	if ($Total -le 0) { return }
	if (-not $script:TpStart) { $script:TpStart = [DateTime]::UtcNow; $script:TpCount = 0 }
	$v = $Lo + [int](($Hi - $Lo) * $Done / $Total)
	if ($v -gt $Hi) { $v = $Hi } elseif ($v -lt $Lo) { $v = $Lo }
	$progressBar1.Value = $v
}

# Self-advancing progress tick for loops where the item count isn't handy: call it once per item and
# it nudges the bar a fraction of the way toward ~93% (so it always moves forward, faster on fast
# items, and never quite finishes until the script sets 100). No total needed. It tracks its own
# target (not the mid-animation Value) so a fast loop keeps climbing; it resets when the bar goes idle.
$script:ProgTarget = 0
$script:TpStart  = $null   # start time of the current batch (for the throughput readout)
$script:TpCount  = 0      # items ticked so far in this batch
function Step-Progress([string]$Item = '', [int]$Index = 0, [int]$Total = 0) {
	if (-not $script:TpStart) { $script:TpStart = [DateTime]::UtcNow; $script:TpCount = 0 }
	$script:TpCount++
	# Set the item text now but DON'T pump yet, so text + bar + "N of M" all paint together below
	# (before the item's blocking work), instead of the bar and counter trailing one item behind.
	if ($Item) { Set-ItemStatusText $Item }
	if ($Total -gt 0) {
		# Known total (a counted loop): the bar shows items FINISHED so far (Index - 1), and
		# Step-SubProgress adds the finished share of the item now running, so the bar moves on real
		# work inside the item and reaches 100 only when the script's own end helper sets it.
		# Right side shows "N of M · ~Xs each · ~Ys left".
		Set-LoopProgress ([Math]::Max(0, $Index - 1)) $Total
		$script:SpIndex = $Index; $script:SpTotal = $Total
		$script:SpUnits = [double]([Math]::Max(0, $Index - 1))
		$script:SpLast  = [double]$progressBar1.Value   # the value just set, so the helper knows it owns the bar
		$tp = Get-ThroughputText ($Index - 1) $Total
		Set-StatusDetail ("$Index of $Total" + $(if ($tp) { " · $tp" } else { '' }))
		Update-UiNow        # known total: paint text, bar and counter together, before the work
	} else {
		# Unknown total: the self-advancing nudge toward ~93% + a "N done · ~Xs each" readout.
		$script:SpTotal = 0   # no per-item sub-steps on an unknown-total loop
		if ($script:ProgTarget -lt 8 -or $script:ProgTarget -ge 100) { $script:ProgTarget = 8 }
		$script:ProgTarget = $script:ProgTarget + [Math]::Max(1, [int]((93 - $script:ProgTarget) * 0.16))
		if ($script:ProgTarget -gt 93) { $script:ProgTarget = 93 }
		$done = $script:TpCount - 1
		$tp = Get-ThroughputText $done
		Set-StatusDetail $(if ($done -gt 0) { "$done done" + $(if ($tp) { " · $tp" } else { '' }) } else { '' })
		$progressBar1.Value = $script:ProgTarget
		Update-UiNow $true  # fast unknown-total loop: throttled repaint
	}
}

# Move the overall bar WITHIN the item a known-total Step-Progress is currently on, by real finished
# sub-steps (lookups, each add/remove, each member/group) - never time, never a fake animation. It
# only ever moves forward, never past the current item's own share, and never to 100 (the script's end
# helper does that). It turns itself off the moment the bar is idle, finished, or was moved by anything
# else since the last Step-Progress / Step-SubProgress (another script, Paste List, an end helper), so
# it can never scribble over a value it does not own. Silent (no host/log/transcript output, even in
# catch) and it leaves $Error exactly as it found it.
$script:SpIndex = 0; $script:SpTotal = 0; $script:SpUnits = 0.0; $script:SpLast = -1
function Step-SubProgress([double]$Units, [double]$UnitsTotal) {
	$errN = $Error.Count
	try {
		if ($script:SpTotal -le 0 -or $UnitsTotal -le 0) { return }
		$f = $Units / $UnitsTotal
		if ($f -gt 0.98) { $f = 0.98 }
		$u = [Math]::Max(0, $script:SpIndex - 1) + $f
		if ($u -le $script:SpUnits) { return }
		$v = 12 + [int](83 * $u / $script:SpTotal)
		if ($v -gt 95) { $v = 95 } elseif ($v -lt 12) { $v = 12 }
		$cur = [double]$progressBar1.Value
		if ($cur -ne $script:SpLast -or $cur -le 0 -or $cur -ge 100) { $script:SpTotal = 0; return }
		$script:SpUnits = $u
		$progressBar1.Value = $v
		$script:SpLast = [double]$progressBar1.Value
		Update-UiNow $true
	} catch {}
	finally { while ($Error.Count -gt $errN) { $Error.RemoveAt(0) } }
}

# Format a rough duration for the throughput readout / ETA.
function Format-TpDuration([double]$Secs) {
	if ($Secs -lt 1) { return '<1s' }
	if ($Secs -lt 90) { return ('{0}s' -f [int][Math]::Round($Secs)) }
	$m = [int][Math]::Floor($Secs / 60); $s = [int][Math]::Round($Secs - $m * 60)
	if ($s -ge 60) { $m++; $s = 0 }
	if ($m -lt 60) { return ('{0}m {1}s' -f $m, $s) }
	$h = [int][Math]::Floor($m / 60); $m = $m % 60
	return ('{0}h {1}m' -f $h, $m)
}
# Build the "~Xs each [· ~Ys left]" readout from the batch clock. $Done = items finished so far;
# pass $Total for an ETA. Returns '' until there's enough elapsed time to be meaningful.
function Get-ThroughputText([int]$Done, [int]$Total = 0) {
	if (-not $script:TpStart -or $Done -le 0) { return '' }
	$elapsed = ([DateTime]::UtcNow - $script:TpStart).TotalSeconds
	if ($elapsed -lt 0.5) { return '' }
	$per = $elapsed / $Done
	$txt = ('~{0:0.0}s each' -f $per)
	if ($Total -gt $Done) { $txt = $txt + ' · ~' + (Format-TpDuration ($per * ($Total - $Done))) + ' left' }
	return $txt
}
# Start a fresh throughput clock. Call this (a function, so it writes the real script scope) instead of
# assigning $script:TpStart directly from inside a .GetNewClosure() handler, where $script: is a dead
# dynamic-module scope and the write would go nowhere.
function Reset-Throughput { $script:TpStart = $null; $script:TpCount = 0; try { $script:UI.StatusDetail.Text = '' } catch {} }

# Force the UI to actually repaint NOW in the middle of a long, UI-thread-blocking loop (a WPF
# "DoEvents"). The progress proxy's Dispatcher.Invoke(..., Render) flushes the render queue, but when a
# MODAL dialog (e.g. Paste List) is open over the main window, the main window's status/progress don't
# visibly repaint until the handler returns - so a batch looks frozen ("1 of 10", bar stuck) until it
# finishes. Pushing a short dispatcher frame runs the message loop once, so the update paints mid-loop.
$script:UiClock = [System.Diagnostics.Stopwatch]::StartNew()   # 64-bit ms since load; never wraps. The old 32-bit environment tick counter went NEGATIVE ~24.9 days after boot, which froze every throttled pump.
$script:LastPumpTick = -1000000
# An optional injectable clock for deterministic tests ONLY. In production it stays $null, so Update-UiNow
# reads $script:UiClock.ElapsedMilliseconds exactly as before. A test sets it to a scriptblock returning ms.
$script:ProgressClock = $null
function Update-UiNow([bool]$Throttle = $false) {
	# $Throttle skips the pump if we painted very recently, so a fast loop that ticks every item doesn't
	# push a message frame hundreds of times a second. ~70ms = a smooth ~14 repaints/sec.
	if ($Throttle) {
		$now = if ($script:ProgressClock) { [long](& $script:ProgressClock) } else { $script:UiClock.ElapsedMilliseconds }
		if (($now - $script:LastPumpTick) -lt 70) { return }
	}
	$script:LastPumpTick = if ($script:ProgressClock) { [long](& $script:ProgressClock) } else { $script:UiClock.ElapsedMilliseconds }
	try {
		$frame = New-Object System.Windows.Threading.DispatcherFrame
		[System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
			[System.Windows.Threading.DispatcherPriority]::Background,
			[action] { $frame.Continue = $false }) | Out-Null
		[System.Windows.Threading.Dispatcher]::PushFrame($frame)
	} catch {}
}

# The two halves of the bottom status bar. Set-ItemStatus is the readable LEFT line (what's happening,
# to which email); it's a function so $script:UI resolves even from inside a .GetNewClosure() handler,
# and it repaints live (throttled) even when a modal script dialog sits over the main window.
# Set-StatusDetail is the dim RIGHT line (progress count / throughput).
# Set the LEFT status line WITHOUT pumping (lets a caller set text, bar and counter, then pump once).
function Set-ItemStatusText([string]$Text) {
	try { $script:UI.StatusText.Text = $Text } catch {}
}
function Set-ItemStatus([string]$Text) {
	Set-ItemStatusText $Text
	Update-UiNow        # always paint: every caller sets this right before a blocking Exchange/Graph/AD call
}
function Set-StatusDetail([string]$Text) {
	try { $script:UI.StatusDetail.Text = $Text } catch {}
}
# --- Per-target progress (B2) ---------------------------------------------------------------------
# A SECOND bar in the status strip showing how far the CURRENT target (mailbox / list / group) is
# through its people. Get-TargetProgress is pure math (tested directly); the setters are null-checked,
# wrapped in try/catch so they can never throw into a run, and NEVER log the target name.
#   People = people on this target; S = steps per person (mailbox 2 = Full Access + Send As, else 1);
#   PairsDone = people fully finished; StepsInPair = steps done within the person in progress.
function Get-StepsPerPerson([string]$Category) { if ($Category -eq 'Mailbox') { return 2 } else { return 1 } }
function Get-TargetProgress([int]$People, [int]$S, [int]$PairsDone, [int]$StepsInPair) {
	$total = $People * $S
	$inPair = if ($StepsInPair -gt $S) { $S } else { $StepsInPair }
	$done = ($PairsDone * $S) + $inPair
	if ($done -gt $total) { $done = $total }
	if ($done -lt 0) { $done = 0 }
	# Floor, NOT [int] rounding: 2 of 3 must read 66, not 67. 100 only when every step is done.
	$pct = if ($total -le 0) { 0 } else { [int][Math]::Floor(100.0 * $done / $total) }
	if ($pct -gt 100) { $pct = 100 }
	return @{ Done = $done; Total = $total; Percent = $pct }
}
# The second bar fills per PERSON on the CURRENT target: 0% when a person starts, rising as their steps
# finish (mailbox = 2 steps = Full Access + Send As, list/group = 1), 100% when that person is done; the
# next person resets it to 0. Reuses Get-TargetProgress with People = 1. Does NOT pump (the caller's
# Set-ItemStatus / Update-UiNow paints it). Null-checked, try/catch so it never throws into a run, and
# NEVER logs the target or person name.
function Set-ItemProgress([string]$Target, [string]$TypeName, [int]$S, [int]$StepsDone) {
	try {
		$p = Get-TargetProgress 1 $S 0 $StepsDone
		$tl = $script:UI.TargetLabel;    if ($tl) { $tl.Text = "Currently working on: $Target ($TypeName)" }
		$td = $script:UI.TargetDetail;   if ($td) { $td.Text = "$($p.Done) of $($p.Total) steps" }
		$tp = $script:UI.TargetProgress; if ($tp) { $tp.Value = $p.Percent; $tp.Visibility = 'Visible' }
		$pan = $script:UI.TargetPanel;   if ($pan) { $pan.Visibility = 'Visible' }
	} catch {}
}
# The current person is finished (added, failed, skipped or nothing-to-do): fill the second bar to 100%
# and force exactly ONE unthrottled repaint so 100% is actually seen, then return at once - no hold,
# sleep, wait or delay loop. The next person's Set-ItemProgress resets the bar to 0.
function Complete-ItemProgress([string]$Target, [string]$TypeName, [int]$S) {
	try {
		$tl = $script:UI.TargetLabel;    if ($tl) { $tl.Text = "Currently working on: $Target ($TypeName)" }
		$td = $script:UI.TargetDetail;   if ($td) { $td.Text = "$S of $S steps" }
		$tp = $script:UI.TargetProgress; if ($tp) { $tp.Value = 100; $tp.Visibility = 'Visible' }
		$pan = $script:UI.TargetPanel;   if ($pan) { $pan.Visibility = 'Visible' }
	} catch {}
	Update-UiNow
}
# An unknown-type target the run skips: show it on the second bar at 100% with a plain label (the text
# that used to be written inline in the Paste List closure). Null-checked, silent, never throws.
function Set-ItemSkipped([string]$Target) {
	try {
		$tl = $script:UI.TargetLabel;    if ($tl) { $tl.Text = "Skipped $Target (not a mailbox, list or group)" }
		$td = $script:UI.TargetDetail;   if ($td) { $td.Text = '' }
		$tp = $script:UI.TargetProgress; if ($tp) { $tp.Value = 100; $tp.Visibility = 'Visible' }
		$pan = $script:UI.TargetPanel;   if ($pan) { $pan.Visibility = 'Visible' }
	} catch {}
}
# Put the status strip back to a clean idle state after a run that started (locked) but did NOT finish:
# the swap "go back", or a throw. Setting the overall bar to 0 drives the $progressBar1 proxy's idle path
# (stop the pulse, clear the right-side detail, hide the per-person bar); the detail-clear and hide are
# repeated here so the idle state holds even where the proxy isn't the live one. NEVER sets 100%.
function Reset-RunProgress {
	try { $progressBar1.Value = 0 } catch {}
	try { Set-StatusDetail '' } catch {}
	try { Clear-TargetProgress } catch {}
}
function Clear-TargetProgress {
	try {
		$pan = $script:UI.TargetPanel;   if ($pan) { $pan.Visibility = 'Hidden' }
		$tp = $script:UI.TargetProgress; if ($tp) { $tp.Value = 0; $tp.Visibility = 'Hidden' }
		$tl = $script:UI.TargetLabel;    if ($tl) { $tl.Text = '' }
		$td = $script:UI.TargetDetail;   if ($td) { $td.Text = '' }
	} catch {}
}
# Show the FINISHED state (full bar + a plain-words summary) BEFORE a script opens its result popup, so
# the screen never still reads "Checking..." behind the dialog. Callers reset the bar to 0 after the popup.
function Complete-Progress([string]$Text) {
	Set-ItemStatusText $Text
	Set-StatusDetail ''
	try { $progressBar1.Value = 100 } catch {}
	Update-UiNow
}
# Build the one-line "Done: ..." summary a popup shows, ONLY from real result counts (never attempts).
# $Word is the popup's own past-tense word (added/removed/reset/updated/disabled/created/converted/processed).
function Format-DoneText {
	param([int]$Done = 0, [int]$Skipped = 0, [int]$Failed = 0, [string]$Word = 'processed',
		[int]$Already = 0, [string]$AlreadyWord = 'already there', [int]$TargetsSkipped = 0, [string]$FailWord = 'failed', [switch]$Preview)
	if ($Preview) {
		$parts = @()
		if ($Done -gt 0) { $parts += "$Done would be $Word" }
		$sf = $Skipped + $Failed
		if ($sf -gt 0) { $parts += "$sf would skip or fail" }
		if (-not $parts.Count) { return 'Preview: nothing to do' }
		return 'Preview: ' + ($parts -join ', ')
	}
	if ($Done -eq 0 -and $Already -eq 0 -and $Skipped -eq 0 -and $Failed -eq 0 -and $TargetsSkipped -eq 0) { return 'Done: nothing to do' }
	$parts = @()
	if ($Done -gt 0)    { $parts += "$Done $Word" }
	if ($Already -gt 0) { $parts += "$Already $AlreadyWord" }
	if ($Skipped -gt 0) { $parts += "$Skipped skipped" }
	$parts += "$Failed $FailWord"
	if ($TargetsSkipped -gt 0) { $parts += "$TargetsSkipped target(s) skipped" }
	return 'Done: ' + ($parts -join ', ')
}

# Lock a script dialog while a batch runs. Update-UiNow pumps the message loop in the middle of a loop,
# so without this a SECOND click on the same button (or closing the window) could start a second run
# inside the first. Disabling the whole window content makes those clicks no-ops; a Closing handler also
# refuses to close while locked. Always pair with Unlock-ScriptWindow in a finally. The reference is kept
# in $script:LockedWindow so the global error handler can release it if a run throws.
$script:LockedWindow = $null
$script:CloseGuarded = [System.Collections.Generic.HashSet[object]]::new()
function Lock-ScriptWindow($Window) {
	$script:LockedWindow = $Window
	if ($Window) {
		try { $Window.Content.IsEnabled = $false } catch {}
		try {
			# Add a Closing guard once per window (tracked in a set, so we never touch the window's Tag,
			# which some dialogs use for their result). It refuses to close while that window is locked.
			if (-not $script:CloseGuarded.Contains($Window)) {
				[void]$script:CloseGuarded.Add($Window)
				$Window.Add_Closing({ param($s, $e) if ($script:LockedWindow -eq $s) { $e.Cancel = $true } })
			}
		} catch {}
	}
}
function Unlock-ScriptWindow {
	$w = $script:LockedWindow; $script:LockedWindow = $null
	if ($w) { try { $w.Content.IsEnabled = $true } catch {} }
}
# True while a script run owns the UI (a window is locked). Scoped: with a $Box it's true only when that
# box lives inside the currently-locked window - so the recipient-search warm-up/poll/query timers pause
# for the window that's running a batch, but keep working in every other window (e.g. Terminate's own
# add-member search, which runs while Terminate's main window is locked). Empty lock -> $false, so the
# pause ends on unlock. A function (not a bare $script: read) so it works from a .GetNewClosure() handler.
function Test-ScriptRunBusy($Box = $null) {
	if (-not $script:LockedWindow) { return $false }
	if (-not $Box) { return $true }
	try { return ([System.Windows.Window]::GetWindow($Box) -eq $script:LockedWindow) } catch { return $true }
}

# ---- tenant profiles ------------------------------------------------------------
# Saved tenants live in tenants.json next to the app (portable, like settings.ini).
# Only names/accounts/tenant ids are stored - the actual credentials stay in the
# Graph and Exchange Online token caches, which persist on this machine, so
# switching to a known tenant normally reconnects without any prompt.
$script:TenantsPath = Join-Path $PSScriptRoot 'tenants.json'
$script:Tenants = [System.Collections.Generic.List[object]]::new()
$script:ActiveTenant = $null
$script:SuppressTenantEvents = $false
$script:TenantSwitching = $false
$script:GraphScopes = @("User.ReadWrite.All", "Directory.ReadWrite.All", "User.Invite.All", "Group.ReadWrite.All", "UserAuthenticationMethod.ReadWrite.All")

# ---- Microsoft module version handling (pure logic is in src/modulepins.ps1) -----------------
# On a working v3.4.2 machine (newest Graph < 2.34, Exchange not broken here) nothing below changes
# behaviour: the plan is 'asToday' for both, nothing is imported, and the old Get-Command autoload
# loads the same versions in the same order as v3.4.2. New behaviour only switches on when v3.4.2 is
# KNOWN broken (Graph 2.34+ forces the Windows pop-up, or the newest Exchange can't load here).

# Log to Logs\modules.txt (file + console only; never a dialog or the status bar).
function Write-ModuleLog([string]$Message) {
	try {
		$dir = Join-Path $PSScriptRoot 'Logs'
		if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
		$file = Join-Path $dir 'modules.txt'
		Add-Content -LiteralPath $file -Value ("{0}  {1}" -f (Get-Date -Format 'o'), $Message) -Encoding UTF8
		# keep only the last 500 lines so the log can't grow without bound
		$all = @(Get-Content -LiteralPath $file -ErrorAction Ignore)
		if ($all.Count -gt 500) { Set-Content -LiteralPath $file -Value (@($all | Select-Object -Last 500)) -Encoding UTF8 }
	} catch {}
	Write-Host $Message
}

# SILENT startup step - NO UI, NO prompts. Work out the plan, and only when a pin is needed import
# it (so the later Get-Command autoload finds the pinned version). asToday both = import nothing.
function Initialize-ModulePinsEarly {
	$errBefore = $Error.Count   # module lookups can add to $Error even when ignored; remove ONLY ours below
	try {
		$script:ModulePlan = Resolve-ModulePlan
		$fw = ''; try { $fw = [System.Runtime.InteropServices.RuntimeInformation]::FrameworkDescription } catch {}
		Write-ModuleLog ("Modules: pwsh {0} ({1}) -> Graph {2} ({3}) autoload {6} / Exchange {4} ({5}) autoload {7}" -f $script:ModulePlan.PwshRow, $fw, $script:ModulePlan.Graph, $script:ModulePlan.GraphMode, $script:ModulePlan.Exo, $script:ModulePlan.ExoMode, $script:ModulePlan.GraphAutoload, $script:ModulePlan.ExoAutoload)
		if ($script:ModulePlan.GraphMode -eq 'pin' -or $script:ModulePlan.ExoMode -eq 'pin') {
			$script:ModuleImport = Import-ModulePlan -Plan $script:ModulePlan -Log { param($m) Write-ModuleLog $m }
		}
	} catch { Write-ModuleLog "Initialize-ModulePinsEarly: $($_.Exception.Message)" }
	try { while ($Error.Count -gt $errBefore) { $Error.RemoveAt(0) } } catch {}   # so CheckForErrors doesn't pop them later
}

# Two-button styled dialog. Returns the clicked key, or '' if closed / in a test run.
function Show-ModuleChoiceDialog([string]$Title, [string]$Message, [string]$PrimaryText, [string]$PrimaryKey) {
	if ($env:SP_SHOT -or $env:SP_TEST) { return '' }
	$result = @{ Key = '' }
	$win = New-StyledDialog -Title $Title -Icon '&#xF561;' -BodyXaml @"
<StackPanel Margin="16" Width="400">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<ScrollViewer MaxHeight="360" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
				<TextBlock x:Name="MsgText" Style="{DynamicResource Body}" TextWrapping="Wrap"/>
			</ScrollViewer>
			<Border Style="{DynamicResource Divider}"/>
			<StackPanel>
				<Button x:Name="PrimaryBtn" Style="{DynamicResource BtnPrimary}" Content=""/>
				<Button x:Name="NotNowBtn" Style="{DynamicResource BtnGhost}" Content="Not now" Margin="0,8,0,0"/>
			</StackPanel>
		</StackPanel>
	</Border>
</StackPanel>
"@
	$win.FindName('MsgText').Text = $Message
	$win.FindName('PrimaryBtn').Content = $PrimaryText
	$win.FindName('PrimaryBtn').Add_Click({ $result.Key = $PrimaryKey; $win.Close() }.GetNewClosure())
	$win.FindName('NotNowBtn').Add_Click({ $win.Close() }.GetNewClosure())
	[void]$win.ShowDialog()
	return $result.Key
}

# Install the given {Name;Version} items with a status line + repaint. Returns $true (meaning "now
# restart") only when at least one module was actually installed and nothing failed. If everything
# was already present it returns $false (no restart). -ForceCurrentUser reinstalls to CurrentUser.
# v3.4.7: a front-and-center, HONEST progress window for a Graph install (NOT the Settings update bar).
# Shown non-modally and auto-owned by the main window (New-StyledDialog sets Owner); the install runs
# synchronously on the UI thread, so each Progress step calls Update-UiNow to paint. Closed in finally.
$script:ModInstallWin = $null
function Show-ModuleInstallProgress([string]$Title) {
	if ($env:SP_SHOT -or $env:SP_TEST) { return }
	try {
		$w = New-StyledDialog -Title $Title -Icon '&#xE896;' -BodyXaml @"
<StackPanel Margin="16" Width="420">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<TextBlock x:Name="PgStatus" Style="{DynamicResource Body}" TextWrapping="Wrap" Text="Preparing..."/>
			<ProgressBar x:Name="PgBar" Height="10" Minimum="0" Maximum="100" Value="0" Margin="0,14,0,0"/>
		</StackPanel>
	</Border>
</StackPanel>
"@
		try { $w.Topmost = $true } catch {}
		$script:ModInstallWin = $w
		$w.Show()
		try { Update-UiNow } catch {}
	} catch { $script:ModInstallWin = $null }
}
function Update-ModuleInstallProgress([int]$Percent, [string]$Status) {
	$w = $script:ModInstallWin
	if (-not $w) { return }
	try {
		if ($Status) { $w.FindName('PgStatus').Text = $Status }
		if ($Percent -ge 0) { $w.FindName('PgBar').Value = [Math]::Max(0, [Math]::Min(100, $Percent)) }
		Update-UiNow
	} catch {}
}
function Close-ModuleInstallProgress {
	$w = $script:ModInstallWin; $script:ModInstallWin = $null
	if ($w) { try { $w.Close() } catch {} }
}
function Invoke-ModuleInstall($Items, [string]$What, [switch]$ForceCurrentUser) {
	try { Set-ItemStatus "Installing $What... this can take a few minutes." } catch {}
	try { Update-UiNow } catch {}
	$isGraph = ("$What" -match 'Graph')
	if ($isGraph) { Show-ModuleInstallProgress 'Installing Microsoft Graph' }
	$prog = {
		param($p)
		$tot = [int]$p.Total; $dn = [int]$p.Done
		$pct = if ($tot -gt 0) { [Math]::Floor(100 * $dn / [Math]::Max(1, $tot)) } else { 0 }
		switch ("$($p.Phase)") {
			'start'    { Update-ModuleInstallProgress 0 'Preparing...' }
			'item'     { Update-ModuleInstallProgress $pct ("Installing $($p.Name) $($p.Version) ($($dn + 1) of $tot)...") }
			'itemDone' { Update-ModuleInstallProgress $pct ("Installed $($p.Name) ($dn of $tot)...") }
			'end'      { Update-ModuleInstallProgress 100 'Finishing...' }
		}
	}
	$res = $null
	try {
		$res = if ($ForceCurrentUser) { Install-PlanModules -Items $Items -ForceCurrentUser -Log { param($m) Write-ModuleLog $m } -Progress $prog } else { Install-PlanModules -Items $Items -Log { param($m) Write-ModuleLog $m } -Progress $prog }
	} finally {
		if ($isGraph) { Close-ModuleInstallProgress }
	}
	try { Set-ItemStatus 'Ready' } catch {}
	if (@($res.Failed).Count) {
		$body = "These couldn't be installed:`n  " + (@($res.Failed) -join "`n  ")
		if ($res.NetworkError) { $body += "`n`n" + (Get-GalleryHelpText) }
		Show-Notice 'Some modules did not install' $body 'Warn'
		return $false
	}
	if (@($res.Installed).Count -eq 0) { Write-ModuleLog "already installed - not restarting"; return $false }
	return $true
}

function Show-ModuleRestartPrompt {
	$imp = $script:ModuleImport
	$what = if ("$($imp.Error)" -match 'Exchange') { 'Exchange' } else { 'Microsoft Graph' }
	$ver = ''; try { if ($imp.Error -match '(\d+\.\d+\.\d+)') { $ver = " $($Matches[1])" } } catch {}
	$k = Show-ModuleChoiceDialog 'Restart needed' "$what$ver couldn't load in this window. Click Restart and the app will try the next version." 'Restart' 'restart'
	if ($k -ne 'restart') { $script:ModuleRestartDeclined = $true; Write-ModuleLog "Restart declined - the app will keep using what is loaded until it restarts." }
	if ($k -eq 'restart') { Restart-App; Complete-Relaunch }
}

function Show-GraphRevertPrompt {
	$plan = $script:ModulePlan
	$auto = "$($plan.GraphAutoload)"
	$msg = "This PC has Microsoft Graph $auto, which signs in with a Windows account pop-up. Script Package Studio can install Microsoft Graph $($script:GraphInstallDefault), which signs in with the browser like before.`n`nIt's installed only for the Windows account running this app (if Windows asked for a different admin account when the app started, it goes into that account). Nothing is removed and other users aren't affected. Then the app restarts."
	$k = Show-ModuleChoiceDialog 'Microsoft Graph sign-in' $msg 'Install the browser-sign-in version' 'install'
	if ($k -ne 'install') {
		Write-ModuleLog "Graph revert declined this launch - continuing with Microsoft Graph $auto (Windows account window). Will offer again next launch."
		$script:GraphRevertSessionDeclined = $true   # this launch only - NOT saved to settings.ini
		return
	}
	$items = @($plan.NeedsInstall | Where-Object { $_.Name -like 'Microsoft.Graph*' })
	if (Invoke-ModuleInstall $items 'Microsoft Graph') { Restart-App; Complete-Relaunch }
}

function Show-ExoInstallPrompt {
	$plan = $script:ModulePlan
	$items = @($plan.NeedsInstall | Where-Object { $_.Name -eq 'ExchangeOnlineManagement' })
	$ver = if ($items.Count) { "$($items[0].Version)" } else { '' }
	if (-not $ver) { Write-ModuleLog "Exchange needs-install but no row default - skipping prompt."; return }
	$msg = "The Exchange module on this PC can't be used with this PowerShell. Script Package Studio can install Exchange $ver for the Windows account running this app. Nothing is removed and other users aren't affected. Then the app restarts."
	$k = Show-ModuleChoiceDialog 'Exchange module' $msg "Install Exchange $ver" 'install'
	if ($k -ne 'install') { Write-ModuleLog "Exchange install declined."; try { $script:Settings.exoInstallDeclined = $ver; Save-AppSettings } catch {}; return }
	if (Invoke-ModuleInstall $items 'Exchange') { Restart-App; Complete-Relaunch }
}
function Test-ExoOfferDeclined($Plan) {
	try {
		$v = "$(@($Plan.NeedsInstall | Where-Object { $_.Name -eq 'ExchangeOnlineManagement' })[0].Version)"
		return ($v -and "$($script:Settings.exoInstallDeclined)" -eq $v)
	} catch { return $false }
}

# ContentRendered UI step: prompt ONLY when needed. Returns $true when it showed a dialog (so the
# caller can skip the old missing-modules dialog). asToday/pin/blocked = nothing to show.
function Initialize-ModulePins {
	$shown = $false
	try {
		if (-not $script:ModulePlan) { $script:ModulePlan = Resolve-ModulePlan }
		$plan = $script:ModulePlan; $imp = $script:ModuleImport
		if ($imp -and $imp.Step -eq 'restart') { Show-ModuleRestartPrompt; $shown = $true }
		elseif ((-not $script:GraphRevertSessionDeclined) -and (Test-ShouldOfferGraphRevert -Plan $plan -Declined '')) { Show-GraphRevertPrompt; $shown = $true }
		elseif ($plan.ExoMode -eq 'needsInstall') { if (Test-ExoOfferDeclined $plan) { Write-ModuleLog "Exchange install declined earlier for this version - not asking again." } else { Show-ExoInstallPrompt }; $shown = $true }
		# 'blocked' -> no offer (Settings shows the "Clear failed-version list" option); both 'missing' -> Confirm-ModulesAtStartup
	} catch { Write-ModuleLog "Initialize-ModulePins: $($_.Exception.Message)" }
	return [bool]$shown
}

# Before a connect: asToday / already-loaded -> return (v3.4.2 flow). pin-not-loaded -> import.
# needsRevert -> offer unless already declined for this version. No Jwt check.
function Confirm-GraphPinReady {
	try {
		if (-not $script:ModulePlan) { $script:ModulePlan = Resolve-ModulePlan }
		$plan = $script:ModulePlan
		if ($plan.GraphMode -eq 'asToday' -or $plan.GraphMode -eq 'missing' -or $plan.GraphMode -eq 'blocked') { return }
		if ($plan.GraphMode -eq 'pin') {
			$la = Get-Module -Name 'Microsoft.Graph.Authentication' | Where-Object { "$($_.Version)" -eq "$($plan.Graph)" } | Select-Object -First 1
			if (-not $la) { $script:ModuleImport = Import-ModulePlan -Plan $plan -Log { param($m) Write-ModuleLog $m }; if ($script:ModuleImport.Step -eq 'restart') { if ($script:ModuleRestartDeclined) { Write-ModuleLog "Restart still needed (declined earlier this session)." } else { Show-ModuleRestartPrompt } } }
			return
		}
		if ($plan.GraphMode -eq 'needsRevert') {
			if ($script:GraphRevertSessionDeclined) { Write-ModuleLog "Graph revert declined this launch - not re-opening the offer until next launch." }
			elseif (Test-ShouldOfferGraphRevert -Plan $plan -Declined '') { Show-GraphRevertPrompt }
			return
		}
	} catch { Write-ModuleLog "Confirm-GraphPinReady: $($_.Exception.Message)" }
}

function Load-Tenants {
	$script:Tenants.Clear()
	if (Test-Path -LiteralPath $script:TenantsPath) {
		try {
			foreach ($t in @(Get-Content -LiteralPath $script:TenantsPath -Raw | ConvertFrom-Json)) {
				if ($t.account -and $t.tenantId) { $script:Tenants.Add($t) }
			}
		} catch {}
	}
}

function Save-Tenants {
	try {
		ConvertTo-Json @($script:Tenants) -Depth 3 | Set-Content -LiteralPath $script:TenantsPath -Encoding UTF8
	} catch {}
}

function Get-MissingModules {
	$missing = @()
	if (-not (Get-Command Connect-MgGraph -ErrorAction Ignore)) { $missing += 'Microsoft.Graph' }
	if (-not (Get-Command Connect-ExchangeOnline -ErrorAction Ignore)) { $missing += 'ExchangeOnlineManagement' }
	return $missing
}

# Ensures the Microsoft modules are available before a sign-in attempt; offers
# to run Install-RequiredModules if they are not. Returns $true when ready.
function Confirm-RequiredModules {
	$missing = @(Get-MissingModules)
	if ($missing.Count -eq 0) { return $true }
	Write-Host "Missing PowerShell modules: $($missing -join ', ')" -ForegroundColor Yellow
	$choice = @{ Install = $false }
	$dlg = New-ModulesMissingDialog ($missing -join "`n")
	$dlg.FindName('InstallBtn').Add_Click({ $choice.Install = $true; $dlg.Close() })
	$dlg.FindName('NotNowBtn').Add_Click({ $dlg.Close() })
	[void]$dlg.ShowDialog()
	if (-not $choice.Install) { return $false }
	$script:UI.StatusText.Text = 'Installing modules... this can take several minutes.'
	Install-RequiredModules
	$script:UI.StatusText.Text = 'Ready'
	$missing = @(Get-MissingModules)
	if ($missing.Count -gt 0) {
		Write-Host "Modules still missing after install: $($missing -join ', ')" -ForegroundColor Red
		return $false
	}
	Write-Host "Modules installed." -ForegroundColor Green
	return $true
}

# On launch, if the required modules aren't installed yet, offer to install them.
# (PowerShell 7 itself is handled earlier by the launcher, so the user is prompted
# for PowerShell 7 first, then the modules here.)
function Confirm-ModulesAtStartup {
	$missing = @(Get-MissingModules)
	if ($missing.Count -eq 0) { return }
	Write-Host "Required modules not installed: $($missing -join ', ')" -ForegroundColor Yellow
	$choice = @{ Install = $false }
	$dlg = New-ModulesMissingDialog ($missing -join "`n") 'Script-Package Studio needs these PowerShell modules, which are not installed yet:'
	try { $dlg.Owner = $script:Window } catch {}
	$dlg.FindName('InstallBtn').Add_Click({ $choice.Install = $true; $dlg.Close() })
	$dlg.FindName('NotNowBtn').Add_Click({ $dlg.Close() })
	[void]$dlg.ShowDialog()
	if ($choice.Install) {
		$script:UI.StatusText.Text = 'Installing modules... this can take several minutes.'
		$script:Window.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render)
		Install-RequiredModules
		$script:UI.StatusText.Text = 'Ready'
	}
}

function Set-SignState([bool]$Connected, [string]$Text) {
	$brush = if ($Connected) { 'SuccessBrush' } else { 'WarnBrush' }
	$script:UI.SignDot.SetResourceReference([System.Windows.Shapes.Ellipse]::FillProperty, $brush)
	$script:UI.SignStatusText.Text = $Text
}

# Show an in-progress state on the Connect/Disconnect button while a sign-in runs, so
# it's clear the tenant isn't connected yet. Rendered before the (UI-thread-blocking)
# connect so the user actually sees it; Update-TenantCombo resets it (to 'Connected' /
# 'Connect') and re-enables the button when the sign-in finishes.
function Set-ConnectingButton {
	$script:UI.ConnectedGroup.Visibility = 'Collapsed'
	$script:UI.ConnectBtn.Visibility = 'Visible'
	$script:UI.ConnectBtn.Content = 'Connecting...'
	$script:UI.ConnectBtn.IsEnabled = $false
	$script:UI.ConnectBtn.ToolTip = $null
	$script:Window.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render)
}

function Update-TenantCombo {
	$script:SuppressTenantEvents = $true
	try {
		$combo = $script:UI.TenantCombo
		$combo.Items.Clear()
		foreach ($t in $script:Tenants) {
			$item = [System.Windows.Controls.ComboBoxItem]::new()
			$item.Content = "$($t.name)  -  $($t.account)"
			$item.Tag = $t
			[void]$combo.Items.Add($item)
		}
		$addItem = [System.Windows.Controls.ComboBoxItem]::new()
		$addItem.Content = '+  Add a tenant...'
		$addItem.Tag = 'add'
		$addItem.FontStyle = 'Italic'
		[void]$combo.Items.Add($addItem)

		# preselect the active tenant, else the most recently used one
		$target = $script:ActiveTenant
		if (-not $target -and $script:Tenants.Count -gt 0) {
			$target = $script:Tenants | Sort-Object { [string]$_.lastUsed } -Descending | Select-Object -First 1
		}
		$combo.SelectedIndex = if ($target) { $script:Tenants.IndexOf($target) } else { -1 }

		$script:UI.ForgetTenantBtn.IsEnabled = $script:Tenants.Count -gt 0
		$script:UI.ConnectBtn.IsEnabled = $true
		if ($script:ActiveTenant) {
			# Connected: hide the Connect button; show the small "Connected" label + Disconnect button.
			$script:UI.ConnectBtn.Visibility = 'Collapsed'
			$script:UI.ConnectedGroup.Visibility = 'Visible'
		} else {
			$script:UI.ConnectedGroup.Visibility = 'Collapsed'
			$script:UI.ConnectBtn.Visibility = 'Visible'
			$script:UI.ConnectBtn.Content = if ($script:Tenants.Count -gt 0) { 'Connect' } else { 'Sign In' }
			$script:UI.ConnectBtn.ToolTip = $null
		}
	} finally {
		$script:SuppressTenantEvents = $false
	}
}

function Get-SelectedTenant {
	$item = $script:UI.TenantCombo.SelectedItem
	if ($item -and $item.Tag -ne 'add') { return $item.Tag }
	return $null
}

# fix A for the "second interactive sign-in freezes" deadlock. Connect-MgGraph and
# Connect-ExchangeOnline block the UI thread while doing async MSAL token work. WPF
# installs a DispatcherSynchronizationContext on the UI thread, so those awaited
# continuations try to resume ON the (blocked) UI thread -> deadlock, which froze
# the 2nd sign-in in a session. Running the cmdlet with the context temporarily
# cleared lets the continuations resume on the thread pool instead, so the cmdlet
# can return. Restored in finally so the rest of the app keeps its dispatcher context.
function Invoke-WithoutDispatcherContext([scriptblock]$Script) {
	$old = [System.Threading.SynchronizationContext]::Current
	[System.Threading.SynchronizationContext]::SetSynchronizationContext($null)
	try { & $Script } finally { [System.Threading.SynchronizationContext]::SetSynchronizationContext($old) }
}

# Connect to Exchange Online. -SkipLoadingCmdletHelp only exists in newer
# ExchangeOnlineManagement versions, so pass it only when the installed module
# supports it (older versions on other machines threw a parameter error).
function Connect-Exo([string]$Upn) {
	$p = @{ ShowBanner = $false }
	if ($Upn) { $p.UserPrincipalName = $Upn }
	$cmd = Get-Command Connect-ExchangeOnline -ErrorAction SilentlyContinue
	if ($cmd -and $cmd.Parameters.ContainsKey('SkipLoadingCmdletHelp')) { $p.SkipLoadingCmdletHelp = $true }
	# THE tenant-switch freeze fix. Since ExchangeOnlineManagement v3.7.0, Web Account
	# Manager (WAM) is the default auth broker. WAM shows an IN-PROCESS dialog that
	# needs this thread's message pump - but Connect-ExchangeOnline runs synchronously
	# on the (now-blocked) WPF UI thread, so on a switch that needs interactive auth
	# the dialog can never pump and the app deadlocks forever (progress stuck ~50%).
	# -DisableWAM exists only in EXO 3.7.2+; it forces the browser flow, which completes without the
	# pump. Older versions have no WAM, so it's simply not passed. (modulepins never plans 3.7.0/3.7.1,
	# which force WAM on with no -DisableWAM.)
	if ($cmd -and $cmd.Parameters.ContainsKey('DisableWAM')) { $p.DisableWAM = $true }
	# Clear the WPF dispatcher sync context INLINE (fix A for the sign-in deadlock) - do
	# NOT route this through Invoke-WithoutDispatcherContext {...}.GetNewClosure(). A
	# closure runs in a throwaway dynamic MODULE scope, and Connect-ExchangeOnline IMPORTS
	# its cmdlets (Get-Mailbox, Get-MailboxAutoReplyConfiguration, Set-Mailbox, ...) into
	# the CALLING scope - so wrapped, every Exchange cmdlet vanished after connect
	# ("not recognized as a cmdlet"). Calling it directly here keeps the import in the
	# app's runspace scope so the scripts can use those cmdlets.
	$oldCtx = [System.Threading.SynchronizationContext]::Current
	[System.Threading.SynchronizationContext]::SetSynchronizationContext($null)
	try { Connect-ExchangeOnline @p }
	finally { [System.Threading.SynchronizationContext]::SetSynchronizationContext($oldCtx) }
}

# Connect Graph + Exchange Online to a saved tenant. With cached tokens this is
# silent; otherwise Microsoft's normal auth prompt appears (usually one click
# thanks to browser SSO).
function Connect-Tenant($Tenant) {
	# Clear the flag on the empty-tenant return too: a DEFERRED Connect-Tenant $null (from the combo's
	# saved-tenant branch, which sets the flag before deferring) would otherwise leave it stuck true
	# and refuse every script.
	if (-not $Tenant) { $script:TenantSwitching = $false; return }
	if (-not (Confirm-RequiredModules)) { Update-TenantCombo; $script:TenantSwitching = $false; return }
	try { Confirm-GraphPinReady } catch {}   # load the pinned (browser sign-in) Graph before connecting
	$script:TenantSwitching = $true
	try { Reset-AcWorker } catch {}   # drop the OLD tenant's search worker + index + prefix cache at switch start
	# Clear the active tenant up front: nothing counts as connected until the switch FULLY succeeds
	# (both Graph AND Exchange). So a failed or half-finished switch can't leave the PREVIOUS tenant
	# marked active - which, with Test-SignedIn tied to it, would let scripts run against the old
	# tenant. It's set again at the end only on success.
	$script:ActiveTenant = $null
	try {
		$script:UI.StatusText.Text = "Connecting to $($Tenant.name)..."
		Set-SignState $false "Connecting to $($Tenant.name) as $($Tenant.account)..."
		$script:UI.SignDot.SetResourceReference([System.Windows.Shapes.Ellipse]::FillProperty, 'AccentBrush')
		Write-Host "Connecting to tenant $($Tenant.name) ($($Tenant.tenantId)) as $($Tenant.account)..."
		$progressBar1.Value = 10
		Set-ConnectingButton
	
		# Silent switch: keep the previous session's cached tokens (do NOT Disconnect-MgGraph
		# first) and reconnect with -TenantId. With a cached token this is silent and instant
		# - no browser, no account picker. If the token isn't cached (new account, or the
		# cache was cleared/expired), Microsoft's normal browser sign-in appears - which no
		# longer freezes thanks to Invoke-WithoutDispatcherContext (the sync-context fix).
		Invoke-WithoutDispatcherContext { Connect-MgGraph -TenantId $Tenant.tenantId -Scopes $script:GraphScopes }
		$progressBar1.Value = 40
		CheckForErrors
		$currentMgContext = Get-MgContext
		if (-not $currentMgContext -or [string]$currentMgContext.TenantId -ne [string]$Tenant.tenantId) {
			Write-Host "Could not connect to $($Tenant.name)." -ForegroundColor Red
			$script:ActiveTenant = $null
			Set-SignState $false 'Currently not signed in.'
			Update-TenantCombo
			$script:UI.StatusText.Text = 'Ready'
			$progressBar1.Value = 0
			return
		}
		Write-Host "Connected to Graph"
		if ([string]$currentMgContext.Account -and [string]$currentMgContext.Account -ne [string]$Tenant.account) {
			Write-Host "Note: Graph connected as $($currentMgContext.Account) (this tenant was saved for $($Tenant.account))." -ForegroundColor Yellow
		}
	
		# Connect-Exo passes -DisableWAM so this uses the out-of-process browser instead
		# of the in-process WAM dialog that used to deadlock the UI thread on a switch.
		$script:UI.StatusText.Text = 'Finishing sign-in (Exchange Online)...'
		try { Disconnect-ExchangeOnline -Confirm:$false -ErrorAction Ignore } catch {}
		Connect-Exo $Tenant.account
		$progressBar1.Value = 80
		CheckForErrors
		Write-Host "Connected to Exchange"
		# Connect the background-search worker + build the recipient index NOW (non-blocking), so by the
		# time the user opens a search box the index is loaded and searches are instant.
		try { Start-AcWarmup } catch {}
	
		$script:ActiveTenant = $Tenant
		$Tenant.lastUsed = (Get-Date).ToString('o')
		Save-Tenants
		Update-TenantCombo
		Set-SignState $true "Connected to $($Tenant.name) as $($currentMgContext.Account)"
		$script:UI.StatusText.Text = 'Ready'
		$progressBar1.Value = 0
	} catch {
		# Any failure (e.g. Exchange connect throws after Graph succeeded) leaves NO active tenant,
		# rather than the previous one - so a half-finished switch can't be mistaken for connected.
		Write-Host "Couldn't finish switching to $($Tenant.name): $($_.Exception.Message)" -ForegroundColor Red
		$script:ActiveTenant = $null
		Set-SignState $false 'Currently not signed in.'
		try { Update-TenantCombo } catch {}
		$script:UI.StatusText.Text = 'Ready'
		$progressBar1.Value = 0
		$Error.Clear()   # we've reported it here; don't let it pop again in the next action's CheckForErrors
	} finally { $script:TenantSwitching = $false }
}

# Interactive sign-in to a new account/tenant; saves it as a profile
function Add-TenantSignIn {
	# Clear the flag on the modules-missing return: the combo's "+ Add a tenant" branch sets the flag
	# before deferring to here, so without this it would stay stuck true and refuse every script.
	if (-not (Confirm-RequiredModules)) { $script:TenantSwitching = $false; return }
	try { Confirm-GraphPinReady } catch {}   # load the pinned (browser sign-in) Graph before connecting
	$script:TenantSwitching = $true
	try { Reset-AcWorker } catch {}   # drop the OLD tenant's search worker + index + prefix cache at switch start
	# Clear the active tenant up front (same as Connect-Tenant): "+ Add a tenant" can be used while
	# connected, and if Exchange fails after Graph signs into the NEW account, the old tenant must not
	# stay marked active - that would let scripts run against the new tenant while the bar names the old.
	$script:ActiveTenant = $null
	try {
		Write-Host "Signing in to a new tenant..."
		$script:UI.SignDot.SetResourceReference([System.Windows.Shapes.Ellipse]::FillProperty, 'AccentBrush')
		Set-SignState $false 'Waiting for Microsoft sign-in...'
		$progressBar1.Value = 10
		Set-ConnectingButton
	
		# drop the current Graph context so the account picker appears instead of a
		# silent reconnect to the previous account
		try { Disconnect-MgGraph -ErrorAction Ignore | Out-Null } catch {}
		$Error.Clear()
	
		Invoke-WithoutDispatcherContext { Connect-MgGraph -Scopes $script:GraphScopes }
		$progressBar1.Value = 40
		CheckForErrors
		$currentMgContext = Get-MgContext
		if (-not $currentMgContext) {
			$script:ActiveTenant = $null
			Set-SignState $false 'Currently not signed in.'
			Update-TenantCombo
			$progressBar1.Value = 0
			return
		}
		Write-Host "Connected to Graph"
	
		$orgName = $null
		try { $orgName = [string](Get-MgOrganization -ErrorAction Ignore | Select-Object -First 1).DisplayName } catch {}
		if (-not $orgName) { $orgName = ([string]$currentMgContext.Account -split '@')[-1] }
		$Error.Clear()
	
		Set-SignState $false 'Finishing sign-in (Exchange Online)...'
		$script:Window.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render)
	
		# Drop any existing Exchange session first. Without this, adding a second
		# tenant while one is already connected hangs Connect-ExchangeOnline (the old
		# session is still active) and freezes the app before the tenant is saved.
		try { Disconnect-ExchangeOnline -Confirm:$false -ErrorAction Ignore } catch {}
		Connect-Exo $currentMgContext.Account
		$progressBar1.Value = 80
		CheckForErrors
		Write-Host "Connected to Exchange"
		try { Start-AcWarmup } catch {}   # connect the bg worker + build the recipient index early
	
		$tenantProfile = $script:Tenants | Where-Object {
			[string]$_.tenantId -eq [string]$currentMgContext.TenantId -and [string]$_.account -eq [string]$currentMgContext.Account
		} | Select-Object -First 1
		if ($tenantProfile) {
			$tenantProfile.name = $orgName
		} else {
			$tenantProfile = [pscustomobject]@{
				name     = $orgName
				account  = [string]$currentMgContext.Account
				tenantId = [string]$currentMgContext.TenantId
				lastUsed = ''
			}
			$script:Tenants.Add($tenantProfile)
		}
		$tenantProfile.lastUsed = (Get-Date).ToString('o')
		$script:ActiveTenant = $tenantProfile
		Save-Tenants
		Update-TenantCombo
		Set-SignState $true "Connected to $orgName as $($currentMgContext.Account)"
		Write-Host "Saved tenant '$orgName' ($($currentMgContext.Account))." -ForegroundColor Green
		$progressBar1.Value = 0
	} catch {
		Write-Host "Couldn't finish adding the tenant: $($_.Exception.Message)" -ForegroundColor Red
		$script:ActiveTenant = $null
		Set-SignState $false 'Currently not signed in.'
		try { Update-TenantCombo } catch {}
		$progressBar1.Value = 0
		$Error.Clear()
	} finally { $script:TenantSwitching = $false }
}

function Disconnect-Tenant {
	Write-Host "Disconnecting..."
	$progressBar1.Value = 10
	try { Disconnect-ExchangeOnline -Confirm:$false -ErrorAction Ignore } catch {}
	$progressBar1.Value = 50
	try { Disconnect-MgGraph -ErrorAction Ignore | Out-Null } catch {}
	$Error.Clear()
	Write-Host "Disconnected from Graph and Exchange"
	try { Reset-AcWorker } catch {}   # drop the background search worker + recipient index
	$script:ActiveTenant = $null
	Set-SignState $false 'Currently not signed in.'
	Update-TenantCombo
	$progressBar1.Value = 0
}

# ---- activity log --------------------------------------------------------------
# The launcher runs pwsh hidden, so console output was never visible. Shadowing
# Write-Host mirrors every message the scripts print into the log drawer (and
# still writes to the console for anyone running from a terminal).
$script:UI.LogList.FontFamily = $script:StyleDict['UiFont']
$script:UI.LogList.Document.PagePadding = New-Object System.Windows.Thickness 0

# Matches email addresses so the tenant/account email in a log line can be blurred
# on its own (keeping "Connected to <tenant>..." readable) when the blur toggle is on.
$script:LogEmailRegex = [regex]'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}'
function New-LogEmailBlur { $fx = New-Object System.Windows.Media.Effects.BlurEffect; $fx.Radius = 5; $fx }

# A log line renders as a single selectable Run. When the tenant/account blur is on, each email in
# the line is masked with same-length '*' in the DISPLAY - so selecting/copying (or the Copy button)
# yields stars, while the real text is kept on the paragraph's .Tag.Raw so un-blurring restores it.
function Get-LogDisplayText([string]$Raw) {
	if ($script:Settings.blurTenant) { return $script:LogEmailRegex.Replace($Raw, { param($m) '*' * $m.Value.Length }) }
	return $Raw
}
function New-LogParagraph([string]$FullText, [string]$BrushKey) {
	$p = New-Object System.Windows.Documents.Paragraph
	$p.Margin = New-Object System.Windows.Thickness 0
	$p.LineHeight = 15
	$p.Tag = [pscustomobject]@{ Raw = $FullText; Brush = $BrushKey }
	$run = New-Object System.Windows.Documents.Run (Get-LogDisplayText $FullText)
	$run.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, $BrushKey)
	[void]$p.Inlines.Add($run)
	return $p
}

function Add-UiLog([string]$Text, [string]$Color = '') {
	if (-not $script:UI -or -not $script:UI.LogList) { return }
	if (-not $Text.Trim()) { return }
	$brushKey = switch ($Color) {
		'Red'      { 'ErrorBrush' }
		'Yellow'   { 'WarnBrush' }
		'Green'    { 'SuccessBrush' }
		'Cyan'     { 'InfoBrush' }
		default    { 'TextDimBrush' }
	}
	$full = '[{0:h:mm:ss tt}]  {1}' -f (Get-Date), $Text
	$doc = $script:UI.LogList.Document
	[void]$doc.Blocks.Add((New-LogParagraph $full $brushKey))
	while ($doc.Blocks.Count -gt 500) { $doc.Blocks.Remove($doc.Blocks.FirstBlock) }
	$script:UI.LogCountText.Text = "$($doc.Blocks.Count) entries"
	if ($script:UI.LogList.IsVisible) { $script:UI.LogList.ScrollToEnd() }
	# v3.4.19: mirror every on-screen line to the combined on-disk log so the regular Logs section shows
	# EVERYTHING across app restarts, not just this session. Email addresses are masked on the way to disk
	# (the no-addresses-to-disk rule) and the write never throws out into the UI. The seed-load suppresses it.
	if (-not $script:SuppressAllLog) { Write-SpsAllLog $full }
}

function Write-Host {
	[CmdletBinding()]
	param(
		[Parameter(Position = 0, ValueFromRemainingArguments = $true)]
		[Alias('Msg', 'Message')]
		[object]$Object,
		[switch]$NoNewline,
		[object]$Separator = ' ',
		[System.ConsoleColor]$ForegroundColor,
		[System.ConsoleColor]$BackgroundColor
	)
	$fwd = @{ Object = $Object; NoNewline = $NoNewline; Separator = $Separator }
	if ($PSBoundParameters.ContainsKey('ForegroundColor')) { $fwd.ForegroundColor = $ForegroundColor }
	if ($PSBoundParameters.ContainsKey('BackgroundColor')) { $fwd.BackgroundColor = $BackgroundColor }
	Microsoft.PowerShell.Utility\Write-Host @fwd
	$color = if ($PSBoundParameters.ContainsKey('ForegroundColor')) { [string]$ForegroundColor } else { '' }
	try { Add-UiLog ([string]"$Object") $color } catch {}
}

# ---- run history on disk (v3.4.19) ------------------------------------------------
# Logs used to OVERWRITE each run. Now each script's own Logs\<Script>.txt APPENDS (history builds up), a
# run header (time + Windows operator + tenant) is stamped at the top of every run, and EVERYTHING also goes
# to one combined Logs\_All.log so the on-screen Logs section shows every run across restarts. "By whom" is
# the Windows user on THIS machine (the tenant can't say which admin). Tenant = its name + id (not an email).
# No email ADDRESS is ever written to disk here: _All.log masks them, and the headers only carry user/tenant.
$script:SpsLogDir = Join-Path $PSScriptRoot 'Logs'
$script:SpsAllLogPath = Join-Path $script:SpsLogDir '_All.log'
$script:SpsLogCap = 1048576   # 1 MB per file; trimmed (oldest first) past this
$script:SuppressAllLog = $false

# Trim a log file to its most recent ~60% when it grows past $MaxBytes (keeps history bounded). Fails open.
function Limit-SpsLogFile([string]$Path, [int]$MaxBytes) {
	try {
		if (-not (Test-Path -LiteralPath $Path)) { return }
		$fi = Get-Item -LiteralPath $Path -ErrorAction Stop
		if ($fi.Length -le $MaxBytes) { return }
		$keep = [int]($MaxBytes * 0.6)
		$all = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
		if ($all.Length -gt $keep) { $all = $all.Substring($all.Length - $keep) }
		$nl = $all.IndexOf("`n"); if ($nl -ge 0 -and ($nl + 1) -lt $all.Length) { $all = $all.Substring($nl + 1) }
		Set-Content -LiteralPath $Path -Value ("--- (older entries trimmed) ---`r`n" + $all) -Encoding UTF8 -NoNewline
	} catch {}
}

# Append ONE already-formatted line to the combined log, with email addresses masked. Never throws out.
function Write-SpsAllLog([string]$Line) {
	try {
		if (-not $script:SpsLogDir) { return }
		if (-not (Test-Path -LiteralPath $script:SpsLogDir)) { New-Item -ItemType Directory -Path $script:SpsLogDir -Force -ErrorAction Stop | Out-Null }
		Limit-SpsLogFile $script:SpsAllLogPath $script:SpsLogCap
		$masked = $script:LogEmailRegex.Replace("$Line", '***')
		Add-Content -LiteralPath $script:SpsAllLogPath -Value $masked -Encoding UTF8 -ErrorAction Stop
	} catch {}
}

# The per-run header: who ran it (this machine's Windows user), when, and which tenant. No email address.
function Get-SpsRunStamp {
	$op = "$env:USERNAME@$env:COMPUTERNAME"
	$ten = if ($script:ActiveTenant) { "$($script:ActiveTenant.name) ($($script:ActiveTenant.tenantId))" } else { 'not signed in' }
	return ("===== {0:yyyy-MM-dd HH:mm:ss} | ran by {1} | tenant: {2} =====" -f (Get-Date), $op, $ten)
}

# Shadow Start-Transcript so EVERY script's log appends (keeps history) instead of overwriting, and so each
# run is stamped with the operator/tenant header. The real cmdlet is called with -Append forced; the header
# is Written after it starts, so it lands in the per-script transcript, the Logs drawer and _All.log alike.
function Start-Transcript {
	[CmdletBinding()]
	param(
		[Parameter(Position = 0)][string]$Path,
		[string]$LiteralPath,
		[string]$OutputDirectory,
		[switch]$Append,
		[switch]$Force,
		[switch]$NoClobber,
		[switch]$IncludeInvocationHeader,
		[switch]$UseMinimalHeader
	)
	$target = if ($Path) { $Path } elseif ($LiteralPath) { $LiteralPath } else { $null }
	try { if ($script:SpsLogDir -and -not (Test-Path -LiteralPath $script:SpsLogDir)) { New-Item -ItemType Directory -Path $script:SpsLogDir -Force -ErrorAction Stop | Out-Null } } catch {}
	if ($target) { try { Limit-SpsLogFile $target $script:SpsLogCap } catch {} }
	$fwd = @{}; foreach ($k in $PSBoundParameters.Keys) { $fwd[$k] = $PSBoundParameters[$k] }
	$fwd['Append'] = $true
	# Start-Transcript/Stop-Transcript live in Microsoft.PowerShell.Host (NOT .Utility - that qualifier
	# silently fails and kills all logging). Qualify it so our own shadow isn't re-entered.
	try { Microsoft.PowerShell.Host\Start-Transcript @fwd | Out-Null }
	catch { try { $fwd['Force'] = $true; Microsoft.PowerShell.Host\Start-Transcript @fwd | Out-Null } catch {} }
	try { Write-Host (Get-SpsRunStamp) } catch {}
}

# Seed the Logs drawer from the tail of _All.log at startup, so the on-screen Logs section shows earlier
# sessions too (not just this one). Suppresses the _All.log mirror so seeding doesn't re-write what it reads.
function Initialize-SpsLogDrawer {
	try {
		if (-not $script:UI -or -not $script:UI.LogList) { return }
		if (-not (Test-Path -LiteralPath $script:SpsAllLogPath)) { return }
		$tail = @(Get-Content -LiteralPath $script:SpsAllLogPath -Tail 200 -ErrorAction Stop)
		if (-not $tail.Count) { return }
		$script:SuppressAllLog = $true
		$doc = $script:UI.LogList.Document
		[void]$doc.Blocks.Add((New-LogParagraph '--- earlier sessions (from the combined log) ---' 'TextDimBrush'))
		foreach ($ln in $tail) { if ("$ln".Trim()) { [void]$doc.Blocks.Add((New-LogParagraph "$ln" 'TextDimBrush')) } }
		[void]$doc.Blocks.Add((New-LogParagraph '--- this session ---' 'TextDimBrush'))
		while ($doc.Blocks.Count -gt 500) { $doc.Blocks.Remove($doc.Blocks.FirstBlock) }
		$script:UI.LogCountText.Text = "$($doc.Blocks.Count) entries"
	} catch {} finally { $script:SuppressAllLog = $false }
}

function Set-LogExpanded([bool]$Expanded) {
	$script:Settings.logExpanded = $Expanded
	$script:UI.LogList.Visibility = if ($Expanded) { 'Visible' } else { 'Collapsed' }
	$script:UI.LogToggleIcon.Text = if ($Expanded) { [string][char]0xE488 } else { [string][char]0xE490 }
	if ($Expanded -and $script:UI.LogList.Document.Blocks.Count -gt 0) {
		$script:UI.LogList.ScrollToEnd()
	}
}

# ---- script catalog ----------------------------------------------------------
$script:ScriptCatalog = @(
	@{ Name = 'Add-AuthenticationPhoneMethod'; Desc = 'Add a 2FA phone number to an account, single or bulk.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xEE2F }
	@{ Name = 'Add-AutoReply'; Desc = 'Set an automatic reply on a mailbox, optionally scheduled.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xEBBC }
	@{ Name = 'Add-Contacts'; Display = 'Add-Contacts & Guests'; Desc = 'Add external people as mail contacts, or invite them as guests - single or bulk.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xE249 }
	@{ Name = 'Add-DistributionListMember'; Desc = 'Add members to a distribution list.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED75 }
	@{ Name = 'Add-EmailAlias'; Desc = 'Add aliases to a mailbox and view existing ones.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xEBBC }
	@{ Name = 'Add-MailboxMember'; Desc = 'Grant FullAccess / SendAs / SendOnBehalf on a mailbox.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED93 }
	@{ Name = 'Add-TrustedSender'; Desc = 'Add a trusted sender or domain to every mailbox in the tenant.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xF039 }
	@{ Name = 'Add-UnifiedGroupMember'; Display = 'Add-TeamsGroupMember (UnifiedGroupMember)'; Desc = 'Add members to a Teams / Microsoft 365 group.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED75 }
	@{ Name = 'Block-User'; Desc = 'Disable a user in AD and Microsoft 365, convert their mailbox to shared.'; SignIn = $true; Cat = 'Active Directory'; Icon = 0xEEE3 }
	@{ Name = 'Clear-RecycleBin'; Desc = 'Empty all recycle bins on this computer.'; SignIn = $false; Cat = 'System'; Icon = 0xE66D }
	@{ Name = 'Convert-MailboxOrGroup'; Desc = 'Convert between Microsoft 365 groups, distribution lists and shared mailboxes.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xE16F }
	@{ Name = 'Terminate-Disable-ADAndEmailAccounts'; Desc = 'Terminate a user: disable AD, convert mailbox to shared, strip licenses/2FA, optional add-members + auto-reply.'; SignIn = $true; Cat = 'Active Directory'; Icon = 0xEEE3 }
	@{ Name = 'Set-UserAccountState'; Display = 'Enable / Disable AD account'; Desc = 'Search for an AD user, see if the account is disabled or locked out, and enable (unlock) or disable it.'; SignIn = $false; Cat = 'Active Directory'; Icon = 0xE785 }
	@{ Name = 'Recent-Terminations'; Display = 'Recently terminated users'; Desc = 'See and copy the usernames and emails of recently terminated users. The list is encrypted on this PC and needs a password to open.'; SignIn = $false; Cat = 'Active Directory'; Icon = 0xE81C }
	@{ Name = 'Enable-Archive'; Desc = 'Enable, jumpstart or auto-expand mailbox archiving.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xE085 }
	@{ Name = 'Get-UserMemberships'; Display = 'Get-UserMemberships (group & access report)'; Desc = 'List what people belong to - security groups, Teams/M365 groups, distribution lists and Send As mailboxes - side by side with counts and a copy button. Several people at once.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED75 }
	@{ Name = 'Install-RequiredModules'; Desc = 'Install the Microsoft.Graph and ExchangeOnlineManagement modules.'; SignIn = $false; Cat = 'App'; Icon = 0xE0DD }
	@{ Name = 'New-ADAccounts'; Desc = 'Create Active Directory accounts in bulk from a CSV.'; SignIn = $false; Cat = 'Active Directory'; Icon = 0xEDBB }
	@{ Name = 'New-ADAndEmailAccounts'; Desc = 'Create AD accounts plus licensed mailboxes in bulk.'; SignIn = $true; Cat = 'Active Directory'; Icon = 0xEDBB }
	@{ Name = 'New-EmailAccounts'; Desc = 'Create licensed Microsoft 365 accounts in bulk.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xEBBC }
	@{ Name = 'Remove-DistributionListMember'; Desc = 'Remove members from a distribution list.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED75 }
	@{ Name = 'Remove-EmailAlias'; Desc = 'Remove aliases from a mailbox.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xEBBC }
	@{ Name = 'Remove-MailboxMember'; Desc = 'Revoke FullAccess / SendAs / SendOnBehalf on a mailbox.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED93 }
	@{ Name = 'Remove-UnifiedGroupMember'; Desc = 'Remove members from a Microsoft 365 group.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED75 }
	@{ Name = 'Remove-UserFromAllGroups'; Desc = 'Remove a user from all (or selected) tenant groups - DLs, Teams/M365, security. Offboarding.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xED75 }
	@{ Name = 'Reset-MFA'; Desc = 'Clear a user''s MFA methods so they re-register, single or bulk.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xE72E }
	@{ Name = 'Set-License'; Desc = 'Assign, remove or swap Microsoft 365 licenses, single or bulk.'; SignIn = $true; Cat = 'Microsoft 365'; Icon = 0xE8FC }
	@{ Name = 'Set-ACLPermissions'; Desc = 'Add NTFS ACL permission rules to files and folders.'; SignIn = $false; Cat = 'System'; Icon = 0xEAA7 }
	@{ Name = 'Set-NTP'; Desc = 'Check or set the Windows time source.'; SignIn = $false; Cat = 'System'; Icon = 0xE508 }
	@{ Name = 'Show-Information'; Desc = 'Script-Package Studio info and links.'; SignIn = $false; Cat = 'App'; Icon = 0xEA88 }
)

# Plain-language help for each script, shown by the (i) info button on the home tiles and in the
# script windows. Keep it short and non-technical. Falls back to the catalog Desc when a script
# isn't listed here. What = one-paragraph summary; Steps = how-to bullets; Tip = optional note.
$script:ScriptHelp = @{
	'Add-AuthenticationPhoneMethod' = @{ What = 'Adds a phone number to someone''s account for two-step verification (2FA) - the code they get by text or call when signing in. You can also see and remove the 2FA methods they already have.'; Steps = @('Type the person''s email, then their phone number. For US/Canada just type the 10 digits - the +1 and flag fill in for you. For another country, type its code (like +44) and it hops up next to the flag. Either way, you can also type or paste the full number with the code, like +1 8585555555, and it works too.'; 'Pick Mobile (their main number) or Alternate mobile (a second one), then click Add Phone Number.'; 'When you enter their address, the 2FA methods they already have load automatically (an amber banner marks them as current); Show current re-lists them, and Remove a 2FA method lets you delete one - handy if they lost a phone or security key.'); Tip = 'To add many at once: click Open Template, fill in the spreadsheet, save it, then click Add Phone Numbers.' }
	'Add-AutoReply' = @{ What = 'Turns on an automatic ''out of office'' reply for a mailbox.'; Steps = @('Type the mailbox''s email address.'; 'Write the message. Internal is for coworkers, External is for outside senders - leave Match Replies ticked to use the same text for both.'; 'Optionally tick Use Start and End Date to schedule it, then click Confirm.'; 'The reply already on the mailbox loads automatically once you enter the address (an amber banner marks it as the current one); edit it to replace it, or use Clear preview to start fresh.'); Tip = '' }
	'Add-Contacts' = @{ What = 'Adds outside people to Microsoft 365 - either as an address-book contact, or as a guest you invite.'; Steps = @('Pick Add contact (an address-book entry only - emails no one, name optional) or Invite guest (emails them an invitation and creates a guest they can be given access with).'; 'Type the email (and a name if you like), then click the button - or Open Template to do many at once.'); Tip = 'Use Invite guest when the person needs ACCESS (Teams / Microsoft 365 group, SharePoint, an app); use Add contact when you only want them in the address book / on a distribution list.' }
	'Add-DistributionListMember' = @{ What = 'Adds people to a distribution list - one email address that forwards to a whole group of people.'; Steps = @('Type the list''s email, then the person to add (start typing a name and pick them from the list).'; 'Click Add Member. To add lots of people, click Paste List and paste their names or emails.'; 'If you already typed a person in the Member box, Paste List starts with them in step 1. In Add mode, if step 1 still holds only that person, "Load people from a mailbox or group..." adds the loaded people to them without asking whether to replace. While it runs, the bottom of the main window shows the overall progress for the whole run and a second bar that fills up for each person as it works through the current shared mailbox, list or group.'; 'In Paste List, "Load people from a mailbox or group..." loads the people of a shared mailbox, distribution list or Microsoft 365 group into the paste box so you can review them first. It only reads - nothing changes until you press Add All. For a shared mailbox the dropdown picks who to load (Full Access or Send As, both, only Full Access, only Send As). Add All gives everyone Full Access, Send As and Outlook auto-mapping on a shared mailbox target, or adds them as members of a list or group. Hover the (i) icons for details. To give someone the same access as one existing person, use Copy access from a user... on the Add Mailbox Member screen instead.'); Tip = '' }
	'Add-EmailAlias' = @{ What = 'Gives a mailbox extra email addresses (aliases). Mail sent to any of them lands in the same inbox.'; Steps = @('Type the mailbox, then the alias address you want to add, and click Add Alias.'; 'To make a batch of numbered aliases, tick Create Incremental Aliases and set how many.'); Tip = 'Numbered aliases start at 1. Example: alias ''sales'' with the number 60 creates sales1@..., sales2@... up to sales60@... - that is 60 addresses in total. So just type how many you want (60 gives 60).' }
	'Add-MailboxMember' = @{ What = 'Gives someone access to another person''s mailbox - Full Access (open and manage it), Send As (send as that mailbox), or Send on Behalf.'; Steps = @('Type the person getting access, then the mailbox. Click a permission button (Full Access, Send As, Send on Behalf), or Add Member for Full Access plus Send As together.'; 'Use Paste List to grant access to many people at once.'; 'Copy access from a user... gives one person the same access as another - shared mailboxes, distribution lists and Teams / Microsoft 365 groups. Preview shows what will be copied before you apply it.'; 'In Paste List, "Load people from a mailbox or group..." loads the people of a shared mailbox, distribution list or Microsoft 365 group into the paste box so you can review them first. It only reads - nothing changes until you press Add All. For a shared mailbox the dropdown picks who to load (Full Access or Send As, both, only Full Access, only Send As). Add All gives everyone Full Access, Send As and Outlook auto-mapping on a shared mailbox target, or adds them as members of a list or group. Hover the (i) icons for details. To give someone the same access as one existing person, use Copy access from a user... on the Add Mailbox Member screen instead.'; 'If you already typed a person in the Member box, Paste List starts with them in step 1. In Add mode, if step 1 still holds only that person, "Load people from a mailbox or group..." adds the loaded people to them without asking whether to replace. While it runs, the bottom of the main window shows the overall progress for the whole run and a second bar that fills up for each person as it works through the current shared mailbox, list or group.'); Tip = 'Copy access shows what a user has as a checklist you review before applying - personal mailboxes come unchecked so you never copy one by accident, while shared mailboxes, lists and groups are ticked by default.' }
	'Add-TrustedSender' = @{ What = 'Marks an email address or a whole domain as trusted for EVERY mailbox in the tenant, so their messages won''t land in junk.'; Steps = @('Type the address or domain - for example news@vendor.com, or just vendor.com for everything from them.'; 'Click Add. It updates every mailbox, so in a large tenant it can take a while.'); Tip = '' }
	'Add-UnifiedGroupMember' = @{ What = 'Adds people to a Teams / Microsoft 365 group.'; Steps = @('Type the group, then the person to add. Click Add Member, or Paste List to add many at once.'; 'If you already typed a person in the Member box, Paste List starts with them in step 1. In Add mode, if step 1 still holds only that person, "Load people from a mailbox or group..." adds the loaded people to them without asking whether to replace. While it runs, the bottom of the main window shows the overall progress for the whole run and a second bar that fills up for each person as it works through the current shared mailbox, list or group.'; 'In Paste List, "Load people from a mailbox or group..." loads the people of a shared mailbox, distribution list or Microsoft 365 group into the paste box so you can review them first. It only reads - nothing changes until you press Add All. For a shared mailbox the dropdown picks who to load (Full Access or Send As, both, only Full Access, only Send As). Add All gives everyone Full Access, Send As and Outlook auto-mapping on a shared mailbox target, or adds them as members of a list or group. Hover the (i) icons for details. To give someone the same access as one existing person, use Copy access from a user... on the Add Mailbox Member screen instead.'); Tip = '' }
	'Block-User' = @{ What = 'Quickly locks someone out: disables their Active Directory and Microsoft 365 sign-in, turns their mailbox into a shared one, resets the password to something random, removes their licenses and 2FA, and signs them out everywhere.'; Steps = @('Type their email and their AD username, and tick what to block (Email, AD).'; 'Optionally give other people access to the now-shared mailbox and set an auto-reply.'; 'Click Block.'); Tip = 'For a full offboarding of someone who has left, use Terminate-Disable-ADAndEmailAccounts instead. If Block AD is ticked, run it on the server. It stops before changing anything if this computer doesn''t have the Active Directory module.' }
	'Set-UserAccountState' = @{ What = 'Enable or disable one Active Directory account. "Disabled" is the tick on a user''s profile that blocks them from signing in; this screen flips it either way, and Enable also clears a lockout (the temporary lock after too many wrong password tries).'; Steps = @('Start typing a name or username and pick the person from the dropdown - the same search as the Terminate screen.'; 'Their status shows: Enabled or Disabled, and Locked out if they are. The buttons light up for whatever would change something.'; 'Click Disable to block sign-in, or Enable & unlock to let them back in (and clear any lockout). The status refreshes so you can see it took.'); Tip = 'You must pick the person from the list - that is the confirmation, and the account is re-checked the instant before it changes. Disable is reversible: Enable & unlock is right there. Run it on the server (a domain controller); it stops before doing anything if this computer doesn''t have the Active Directory module.' }
	'Clear-RecycleBin' = @{ What = 'Empties the Recycle Bin on this computer. On a shared or terminal server this empties everyone''s recycle bin.'; Steps = @('Run it. This cannot be undone, so be sure.'); Tip = '' }
	'Convert-MailboxOrGroup' = @{ What = 'Converts between a Microsoft 365 group, a distribution list and a shared mailbox - four directions in all. Nothing is deleted: the old item is renamed with ''-old'' on its address and hidden from the address book.'; Steps = @('Pick what you''re converting From and what you want it converted To. Only the sensible targets for your choice are offered.'; 'Read the one-line summary and the "what stays / what''s lost" notes, then type the address (or switch to Bulk and use Open template or Paste list).'; 'Tick "Give the new item this email address" to hand the address over - you can edit the name the old item is renamed to - or untick to leave the old one as it is and give the new one a "-New" address. Then click Convert and confirm the warning.'); Tip = 'Nothing is deleted. When you move the address, the old Microsoft 365 group, distribution list or shared mailbox is kept, just renamed (to the name in "Rename the old item to", ending in -old by default) and hidden from the address book, so you can check the new item first.' }
	'Recent-Terminations' = @{ What = 'A look back at the people you''ve recently terminated, so you can copy a username or email without digging. The list is kept encrypted on this PC only - it never leaves the machine - and it holds the most recent 50.'; Steps = @('The first time you open it, you set a password. After that you type that password each time to open the list (writing new names never asks for it, so offboarding is never interrupted).'; 'Each person is a card showing when they were terminated, their username and their email. Click the copy icon next to a username or email to copy it.'; 'Click the trash icon on a card to remove just that person from the list. Reset list wipes the whole list and its password (use it if you forget the password - you can''t undo it).'); Tip = 'People are added here automatically when you block them on the Terminate screen - there is nothing to turn on. If you forget the password the list can''t be read; Reset list starts a fresh one. Nothing here is ever uploaded.' }
	'Terminate-Disable-ADAndEmailAccounts' = @{ What = 'Full offboarding for someone who has left: disables their Active Directory and Microsoft 365 accounts, converts the mailbox to shared, removes licenses and 2FA, and can set an auto-reply and hand the mailbox to a manager.'; Steps = @('Tick what to do (AD, email) and choose the options (who gets the mailbox, an auto-reply).'; 'For the AD part, find the person in the AD user box: type a name or username, or paste their email. Pasting an email - into the Email box, or straight into the AD user box - puts the name part into the AD user box and opens the matching people. Pick the person from the list, always, even when there is only one match. Picking fills in their username and is the confirmation: when you click Block it runs for exactly the person you picked. Changing or clearing the Email box means you pick the person again. Block only asks ''Email doesn''t match'' when the person you picked has their own, different email address (their mailbox address or an alias); it never asks because of your company''s domains or whether you''re signed in. If you click Block without picking anyone, it just opens the list and changes nothing.'; 'Click Block.'); Tip = 'Picking from the list is what lets the AD account be disabled, so you always disable the person you actually chose - even one match needs a click. Block only asks "Email doesn''t match" when the picked account has its own, different email address (its mailbox address or an alias); it never asks because of your company''s domains or whether you''re signed in. If AD is ticked, run it on the server - it stops before changing anything if this computer doesn''t have the Active Directory module.' }
	'Enable-Archive' = @{ What = 'Turns on the online archive mailbox for someone - extra storage that automatically moves their older mail out of the main inbox. Can also jump-start it or switch on auto-expanding archive.'; Steps = @('Type the mailbox, pick the option, and run.'); Tip = '' }
	'Get-UserMemberships' = @{ What = 'Shows what a person belongs to and can act as: their security groups, Teams / Microsoft 365 groups, distribution lists, and the mailboxes they can Send As - laid out side by side, one column per type with a count on each. You can look up several people at once, and Copy gives you a tidy plain-text list to paste straight into an email.'; Steps = @('Type one or more email addresses (separate them with commas, semicolons or new lines).'; 'Click Look up - each person gets their own block with the five columns and a total.'; 'Click Copy to put a nicely formatted list on the clipboard, ready to paste into your reply.'); Tip = 'It stays fast by reading cloud groups only (Microsoft 365 / Graph) and the Send As reverse lookup - it does NOT scan every mailbox for Full Access. Dynamic (rule-based) and on-prem-synced groups are listed too, tagged, since they are still real memberships.' }
	'Install-RequiredModules' = @{ What = 'Installs the two PowerShell components this app needs (Microsoft Graph and Exchange Online). The app usually offers to do this for you on first run.'; Steps = @('Click to install. It needs an internet connection.'); Tip = '' }
	'New-ADAccounts' = @{ What = 'Creates many Active Directory user accounts at once from a spreadsheet.'; Steps = @('Click Open Template, fill in one row per person, and save.'; 'Run it. Tick Preview only first to check the list without creating anything.'); Tip = '' }
	'New-ADAndEmailAccounts' = @{ What = 'Creates Active Directory accounts AND their licensed Microsoft 365 mailboxes in bulk.'; Steps = @('Enter the email domain, pick a license, fill in the template, and run.'); Tip = 'Buy enough licenses first, or the new mailboxes won''t get one assigned.' }
	'New-EmailAccounts' = @{ What = 'Creates licensed Microsoft 365 accounts in bulk (mailboxes only, no Active Directory).'; Steps = @('Click Open Template, fill it in, pick a license, and run. Buy the licenses first.'); Tip = '' }
	'Remove-DistributionListMember' = @{ What = 'Removes people from a distribution list.'; Steps = @('Type the list and the person to remove, then click Remove Member. Paste List handles many at once.'; 'If you already typed a person in the Member box, Paste List starts with them in step 1. In Add mode, if step 1 still holds only that person, "Load people from a mailbox or group..." adds the loaded people to them without asking whether to replace. While it runs, the bottom of the main window shows the overall progress for the whole run and a second bar that fills up for each person as it works through the current shared mailbox, list or group.'); Tip = '' }
	'Remove-EmailAlias' = @{ What = 'Removes extra addresses (aliases) from a mailbox. The main address stays.'; Steps = @('Type the mailbox and the alias to remove, then click Remove. Bulk is available via the template.'; 'To remove a batch of numbered aliases, tick Remove Incremental Aliases and set how many - it deletes name1, name2, and so on up to that number.'); Tip = 'It also clears an old name0 if one exists (left over from before numbering started at 1), so nothing is left behind. Any alias that is not there is just skipped.' }
	'Remove-MailboxMember' = @{ What = 'Takes away someone''s access to another mailbox - Full Access, Send As, or Send on Behalf.'; Steps = @('Type the person and the mailbox, pick the permission to remove, and run. Paste List handles many at once.'; 'If you already typed a person in the Member box, Paste List starts with them in step 1. In Add mode, if step 1 still holds only that person, "Load people from a mailbox or group..." adds the loaded people to them without asking whether to replace. While it runs, the bottom of the main window shows the overall progress for the whole run and a second bar that fills up for each person as it works through the current shared mailbox, list or group.'); Tip = '' }
	'Remove-UnifiedGroupMember' = @{ What = 'Removes people from a Teams / Microsoft 365 group.'; Steps = @('Type the group and the person, then click Remove Member. Paste List handles many at once.'; 'If you already typed a person in the Member box, Paste List starts with them in step 1. In Add mode, if step 1 still holds only that person, "Load people from a mailbox or group..." adds the loaded people to them without asking whether to replace. While it runs, the bottom of the main window shows the overall progress for the whole run and a second bar that fills up for each person as it works through the current shared mailbox, list or group.'); Tip = '' }
	'Remove-UserFromAllGroups' = @{ What = 'Removes a person from all (or the ones you choose) of the tenant''s groups - distribution lists, Teams/M365 groups, and security groups. Handy when offboarding.'; Steps = @('Type the user, review the groups found, and remove them.'); Tip = '' }
	'Reset-MFA' = @{ What = 'Clears a user''s two-step verification (2FA) methods so they set them up fresh next sign-in - for example after they lost their phone.'; Steps = @('Type the user and run. Bulk is available via the template.'); Tip = 'To remove just ONE method instead of all of them, use Add-AuthenticationPhoneMethod and its ''Remove a 2FA method'' button.' }
	'Set-License' = @{ What = 'Assigns, removes, or swaps Microsoft 365 licenses for people.'; Steps = @('Type the user, pick the license and whether to add/remove/swap, and run. Bulk is available via the template.'); Tip = '' }
	'Set-ACLPermissions' = @{ What = 'Adds Windows file and folder permission rules - who is allowed to read or change a folder.'; Steps = @('Enter the folder, the user or group, and the access level, then run. Bulk is supported.'); Tip = '' }
	'Set-NTP' = @{ What = 'Checks or sets where this computer gets its clock time. It can point the computer at time.windows.com.'; Steps = @('Click to check the current setting; use the button to set it.'); Tip = '' }
	'Show-Information' = @{ What = 'About this app - the version you''re on and helpful links.'; Steps = @(); Tip = '' }
}

$script:Categories = @('All', 'Microsoft 365', 'Active Directory', 'System', 'App')
$script:CurrentCategory = 'All'

function New-ScriptListItem($Meta) {
	$item = [System.Windows.Controls.ListBoxItem]::new()
	$item.Style = $script:StyleDict['PaletteItemStyle']
	$item.Tag = $Meta.Name

	$grid = [System.Windows.Controls.Grid]::new()
	foreach ($w in @('Auto', '*', 'Auto')) {
		$c = [System.Windows.Controls.ColumnDefinition]::new()
		$c.Width = if ($w -eq '*') { [System.Windows.GridLength]::new(1, 'Star') } else { [System.Windows.GridLength]::Auto }
		[void]$grid.ColumnDefinitions.Add($c)
	}

	$tile = [System.Windows.Controls.Border]::new()
	$tile.Width = 30; $tile.Height = 30
	$tile.CornerRadius = '8'
	$tile.VerticalAlignment = 'Center'
	$tile.Margin = '0,0,11,0'
	$tile.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'AccentSoftBrush')
	$glyph = [System.Windows.Controls.TextBlock]::new()
	$glyph.Text = [string][char][int]$Meta.Icon
	$glyph.FontFamily = $script:StyleDict['IconFont']
	$glyph.FontSize = 14
	$glyph.HorizontalAlignment = 'Center'
	$glyph.VerticalAlignment = 'Center'
	$glyph.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush')
	$tile.Child = $glyph
	[void]$grid.Children.Add($tile)

	$sp = [System.Windows.Controls.StackPanel]::new()
	$sp.VerticalAlignment = 'Center'
	$name = [System.Windows.Controls.TextBlock]::new()
	$name.Text = if ($Meta.Display) { $Meta.Display } else { $Meta.Name }
	$name.FontFamily = $script:StyleDict['UiFont']
	$name.FontSize = 13
	$name.FontWeight = 'SemiBold'
	$name.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextBrush')
	$desc = [System.Windows.Controls.TextBlock]::new()
	$desc.Text = $Meta.Desc
	$desc.Style = $script:StyleDict['Small']
	$desc.Margin = '0,2,0,0'
	$desc.TextTrimming = 'CharacterEllipsis'
	$desc.TextWrapping = 'NoWrap'
	[void]$sp.Children.Add($name)
	[void]$sp.Children.Add($desc)
	[System.Windows.Controls.Grid]::SetColumn($sp, 1)
	[void]$grid.Children.Add($sp)

	if ($Meta.SignIn) {
		$item.ToolTip = 'Requires signing in to Microsoft Graph / Exchange Online first'
	}

	# (i) info button: opens a plain-language explanation of what the script does + how to use it.
	# Handled so clicking it doesn't also start the script.
	$info = [System.Windows.Controls.Button]::new()
	$info.Style = $script:StyleDict['IconBtn']
	$info.Width = 27; $info.Height = 27
	$info.VerticalAlignment = 'Center'; $info.Margin = '8,0,0,0'
	$info.Tag = $Meta.Name
	$info.ToolTip = 'What this does and how to use it'
	$ig = [System.Windows.Controls.TextBlock]::new()
	$ig.Text = [string][char]0xEA88
	$ig.FontFamily = $script:StyleDict['IconFont']
	$ig.FontSize = 15
	$ig.HorizontalAlignment = 'Center'; $ig.VerticalAlignment = 'Center'
	$ig.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextDimBrush')
	$info.Content = $ig
	$info.Add_Click({ param($s, $e) $e.Handled = $true; Show-ScriptHelp ([string]$s.Tag) })
	[System.Windows.Controls.Grid]::SetColumn($info, 2)
	[void]$grid.Children.Add($info)

	$item.Content = $grid
	$item.Add_MouseDoubleClick({ param($s, $e) Invoke-ScriptByName ([string]$s.Tag) })
	return $item
}

function Update-ScriptList {
	$filter = $script:UI.SearchBox.Text.Trim()
	$list = $script:UI.ScriptList
	$list.Items.Clear()
	foreach ($s in $script:ScriptCatalog) {
		if ($script:CurrentCategory -ne 'All' -and $s.Cat -ne $script:CurrentCategory) { continue }
		if ($filter) {
			$hay = "$($s.Name) $($s.Desc) $($s.Display)"
			if ($hay.IndexOf($filter, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
		}
		[void]$list.Items.Add((New-ScriptListItem $s))
	}
	$script:UI.ScriptCountText.Text = "$($list.Items.Count) of $($script:ScriptCatalog.Count)"
	$script:UI.EmptyState.Visibility = if ($list.Items.Count -eq 0) { 'Visible' } else { 'Collapsed' }
	if (($filter -or $script:CurrentCategory -ne 'All') -and $list.Items.Count -gt 0) { $list.SelectedIndex = 0 }
}

# category filter chips
foreach ($cat in $script:Categories) {
	$chip = [System.Windows.Controls.RadioButton]::new()
	$chip.Style = $script:StyleDict['Chip']
	$chip.GroupName = 'Category'
	$chip.Content = $cat
	$chip.Tag = $cat
	$chip.FontSize = 12
	$chip.Margin = '0,0,7,0'
	if ($cat -eq 'All') { $chip.IsChecked = $true }
	$chip.Add_Checked({ param($s, $e)
		$script:CurrentCategory = [string]$s.Tag
		Update-ScriptList
	})
	[void]$script:UI.CatChipRow.Children.Add($chip)
}

# ---- run / sign-in wiring (logic unchanged) -----------------------------------
function OnRunButtonClick {
	param([string]$selectedScript)

	# Perform actions based on the selected script
	switch ($selectedScript) {
		"Add-AuthenticationPhoneMethod" { Add-AuthenticationPhoneMethod }
		"Add-AutoReply" { Add-AutoReply }
		"Add-Contacts" { Add-Contacts }
		"Add-DistributionListMember" { Add-DistributionListMember }
		"Add-EmailAlias" { Add-EmailAlias }
		"Add-MailboxMember" { Add-MailboxMember }
		"Add-TrustedSender" { Add-TrustedSender }
		"Add-UnifiedGroupMember" { Add-UnifiedGroupMember }
		"Block-User" { Block-User }
		"Clear-RecycleBin" { Clear-RecycleBin }
		"Convert-MailboxOrGroup" { Convert-MailboxOrGroup }
		"Convert-UnifiedGroupToDistributionGroup" { Convert-UnifiedGroupToDistributionGroup }
		"Terminate-Disable-ADAndEmailAccounts" { Terminate-Disable-ADAndEmailAccounts }
		"Set-UserAccountState" { Set-UserAccountState }
		"Recent-Terminations" { Show-RecentTerminations }
		"Enable-Archive" { Enable-Archive }
		"Get-UserMemberships" { Get-UserMemberships }
		"Install-RequiredModules" { Install-RequiredModules }
		"New-ADAccounts" { New-ADAccounts }
		"New-ADAndEmailAccounts" { New-ADAndEmailAccounts }
		"New-EmailAccounts" { New-EmailAccounts }
		"Remove-DistributionListMember" { Remove-DistributionListMember }
		"Remove-EmailAlias" { Remove-EmailAlias }
		"Remove-MailboxMember" { Add-MailboxMember }
		"Remove-UnifiedGroupMember" { Remove-UnifiedGroupMember }
		"Remove-UserFromAllGroups" { Remove-UserFromAllGroups }
		"Reset-MFA" { Reset-MFA }
		"Set-License" { Set-License }
		"Set-ACLPermissions" { Set-ACLPermissions }
		"Set-NTP" { Set-NTP }
		"Show-Information" { Show-Information }
		default { Write-Host "No script selected." }
	}
}

function Invoke-ScriptByName([string]$Name) {
	# Ignore launches while a tenant switch / sign-in is mid-flight: the scripts stay enabled,
	# but a click does nothing, so we never run against the wrong / half-switched tenant.
	if ($script:TenantSwitching) { return }
	if (-not $Name) { Write-Host "No script selected."; return }
	$script:UI.StatusText.Text = "Running $Name..."
	$script:UI.StatusDot.SetResourceReference([System.Windows.Shapes.Ellipse]::FillProperty, 'AccentBrush')
	$known = $script:ScriptCatalog | Where-Object { $_.Name -eq $Name }
	try {
		OnRunButtonClick $Name
	} finally {
		$script:UI.StatusText.Text = if ($known) { "$Name finished at $(Get-Date -Format 'h:mm tt')" } else { 'Ready' }
		try { $script:UI.StatusDetail.Text = '' } catch {}   # clear the right-side progress detail
		$script:UI.StatusDot.SetResourceReference([System.Windows.Shapes.Ellipse]::FillProperty, 'SuccessBrush')
	}
}

function Invoke-RunSelected {
	$name = $null
	if ($script:UI.ScriptList.SelectedItem) { $name = [string]$script:UI.ScriptList.SelectedItem.Tag }
	elseif ($script:UI.SearchBox.Text.Trim()) { $name = $script:UI.SearchBox.Text.Trim() }
	Invoke-ScriptByName $name
}

$script:UI.RunBtn.Add_Click({ Invoke-RunSelected })

# ---- tenant card wiring -----------------------------------------------------------
# Run a (UI-thread-blocking) sign-in only AFTER the just-closed tenant dropdown popup
# is fully gone. The popup is a separate always-on-top window; if the blocking sign-in
# starts before it's destroyed, it freezes open on top of the auth browser. A short
# timer lets the (now un-animated) popup close render first. Under SP_TEST there's no
# real browser, so run synchronously to keep the self-test deterministic.
function Start-DeferredSignIn([scriptblock]$Action) {
	if ($env:SP_TEST) { & $Action; return }
	$timer = New-Object System.Windows.Threading.DispatcherTimer
	$timer.Interval = [TimeSpan]::FromMilliseconds(250)
	$timer.Add_Tick({ $timer.Stop(); & $Action }.GetNewClosure())
	$timer.Start()
}

$script:UI.TenantCombo.Add_SelectionChanged({ param($s, $e)
	if ($script:SuppressTenantEvents) { return }
	$item = $s.SelectedItem
	if (-not $item) { return }
	# Close the dropdown, then defer the sign-in until the popup window is actually gone
	# (see Start-DeferredSignIn + the PopupAnimation=None set on DropDownOpened).
	$s.IsDropDownOpen = $false
	if ($item.Tag -eq 'add') {
		# put the selection back before starting the interactive sign-in
		$script:SuppressTenantEvents = $true
		$s.SelectedIndex = if ($script:ActiveTenant) { $script:Tenants.IndexOf($script:ActiveTenant) } else { -1 }
		$script:SuppressTenantEvents = $false
		# Mark the switch started and drop the old tenant's search worker/index/cache BEFORE the 250ms
		# defer, same as the saved-tenant branch below. Add-TenantSignIn sets the flag again and clears
		# it in its finally (and clears it on the modules-missing return).
		$script:TenantSwitching = $true
		try { Reset-AcWorker } catch {}
		Start-DeferredSignIn { Add-TenantSignIn }
		return
	}
	if ($script:ActiveTenant -ne $item.Tag) {
		$tenant = $item.Tag
		# Immediately flip to a not-connected / switching state (and start ignoring script
		# launches) before the 250ms defer + the UI-thread-blocking connect, so the app never
		# looks connected to the OLD tenant while the switch runs. The scripts stay visible and
		# clickable, but a click does nothing (see $script:TenantSwitching, checked in
		# Invoke-ScriptByName); Connect-Tenant clears the flag in its finally and re-sets status.
		Set-SignState $false "Not connected - switching to $($tenant.name)..."
		Set-ConnectingButton
		$script:TenantSwitching = $true
		try { Reset-AcWorker } catch {}   # drop the OLD tenant's search worker + index + prefix cache before the deferred connect
		Start-DeferredSignIn ({ Connect-Tenant $tenant }.GetNewClosure())
	}
})

$script:UI.ConnectBtn.Add_Click({
	$sel = Get-SelectedTenant
	if ($sel) { Connect-Tenant $sel } else { Add-TenantSignIn }
})
$script:UI.DisconnectBtn.Add_Click({
	$who = if ($script:ActiveTenant) { " from `"$($script:ActiveTenant.name)`" ($($script:ActiveTenant.account))" } else { '' }
	if (-not (Confirm-YesNo 'Disconnect tenant' "Disconnect$who? You'll need to sign in again to run tenant scripts.")) { return }
	Disconnect-Tenant
})

$script:UI.ForgetTenantBtn.Add_Click({
	$sel = Get-SelectedTenant
	if (-not $sel) { return }
	if (-not (Confirm-YesNo 'Forget tenant' "Forget `"$($sel.name)`" ($($sel.account))? This removes it from the saved list.")) { return }
	if ($script:ActiveTenant -eq $sel) { Disconnect-Tenant }
	[void]$script:Tenants.Remove($sel)
	Save-Tenants
	Write-Host "Removed tenant '$($sel.name)' ($($sel.account)) from the list."
	Update-TenantCombo
})

# Blur/unblur the OPEN dropdown list. The Effect on the ComboBox element doesn't reach
# its popup (WPF renders the popup in a separate visual tree), so blur the popup's
# scroll content directly - which leaves the popup border + drop shadow crisp.
function Set-TenantPopupBlur([bool]$On) {
	try {
		$popup = $script:UI.TenantCombo.Template.FindName('PART_Popup', $script:UI.TenantCombo)
		if (-not $popup -or -not $popup.Child) { return }
		$content = $popup.Child.Child   # PART_Popup -> Border -> ScrollViewer (the items)
		if (-not $content) { return }
		$content.Effect = if ($On) { $fx = New-Object System.Windows.Media.Effects.BlurEffect; $fx.Radius = 8; $fx } else { $null }
	} catch {}
}
# On open: apply the current blur state to the popup content, AND force the popup's
# close animation OFF. WPF's dropdown fade-out gets frozen mid-fade by the blocking
# sign-in, which is what leaves the popup stuck (semi-transparent) on top of the auth
# browser. With no fade the popup closes instantly, so it's gone before sign-in starts.
$script:UI.TenantCombo.Add_DropDownOpened({
	Set-TenantPopupBlur ([bool]$script:Settings.blurTenant)
	try {
		$popup = $script:UI.TenantCombo.Template.FindName('PART_Popup', $script:UI.TenantCombo)
		if ($popup) { $popup.PopupAnimation = [System.Windows.Controls.Primitives.PopupAnimation]::None }
	} catch {}
})

# blur/unblur the tenant + account (for screenshots); remembered across launches
function Set-TenantBlur([bool]$On) {
	$script:Settings.blurTenant = $On
	if ($On) {
		$fx = New-Object System.Windows.Media.Effects.BlurEffect; $fx.Radius = 9
		$script:UI.TenantCombo.Effect = $fx
		$fx2 = New-Object System.Windows.Media.Effects.BlurEffect; $fx2.Radius = 6
		$script:UI.SignStatusText.Effect = $fx2
		$script:UI.BlurIcon.Text = [string][char]0xE889
		$script:UI.BlurTenantBtn.ToolTip = 'Show the tenant / account'
	} else {
		$script:UI.TenantCombo.Effect = $null
		$script:UI.SignStatusText.Effect = $null
		$script:UI.BlurIcon.Text = [string][char]0xE883
		$script:UI.BlurTenantBtn.ToolTip = 'Hide the tenant / account for screenshots'
	}
	Set-TenantPopupBlur $On
	# Blur/unblur the email address inside each activity-log line (the rest of the line
	# - "Connected to <tenant> as ..." - stays readable so the log is still useful).
	if ($script:UI.LogList -and $script:UI.LogList.Document) {
		foreach ($blk in @($script:UI.LogList.Document.Blocks)) {
			if ($blk -is [System.Windows.Documents.Paragraph] -and $blk.Tag) {
				$run = @($blk.Inlines)[0]
				if ($run -is [System.Windows.Documents.Run]) { $run.Text = Get-LogDisplayText ([string]$blk.Tag.Raw) }
			}
		}
	}
}
$script:UI.BlurTenantBtn.Add_Click({
	Set-TenantBlur (-not $script:Settings.blurTenant)
	Save-AppSettings
})
$script:UI.SearchBox.Add_TextChanged({
	$hasText = [bool]$script:UI.SearchBox.Text
	$script:UI.SearchHint.Visibility = if ($hasText) { 'Collapsed' } else { 'Visible' }
	$script:UI.SearchClearBtn.Visibility = if ($hasText) { 'Visible' } else { 'Collapsed' }
	Update-ScriptList
})
$script:UI.SearchClearBtn.Add_Click({ $script:UI.SearchBox.Clear(); $script:UI.SearchBox.Focus() })
$script:UI.ScriptList.Add_KeyDown({ param($s, $e)
	if ($e.Key -eq 'Return') { Invoke-RunSelected; $e.Handled = $true }
})

# ---- activity log wiring ---------------------------------------------------------
$script:UI.LogToggleBtn.Add_Click({ Set-LogExpanded (-not $script:Settings.logExpanded); Save-AppSettings })
$script:UI.LogClearBtn.Add_Click({
	$script:UI.LogList.Document.Blocks.Clear()
	$script:UI.LogCountText.Text = ''
})
$script:UI.LogCopyBtn.Add_Click({
	$text = (@($script:UI.LogList.Document.Blocks) | ForEach-Object { if ($_.Tag) { Get-LogDisplayText ([string]$_.Tag.Raw) } }) -join "`r`n"
	if ($text) { [System.Windows.Clipboard]::SetText($text) }
})

# ---- keyboard shortcuts ------------------------------------------------------------
$script:Window.Add_PreviewKeyDown({ param($s, $e)
	$ctrl = [System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Control
	if ($ctrl) {
		switch ($e.Key) {
			'F' { $script:UI.SearchBox.Focus() | Out-Null; $script:UI.SearchBox.SelectAll(); $e.Handled = $true }
			'L' { Set-LogExpanded (-not $script:Settings.logExpanded); Save-AppSettings; $e.Handled = $true }
		}
	} elseif ($e.Key -eq 'Escape' -and $script:UI.SearchBox.Text) {
		$script:UI.SearchBox.Text = ''
		$e.Handled = $true
	}
})

# ---- window chrome -------------------------------------------------------------
$script:UI.MinBtn.Add_Click({ $script:Window.WindowState = 'Minimized' })
$script:UI.MaxBtn.Add_Click({
	$script:Window.WindowState = if ($script:Window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }
})
$script:UI.CloseBtn.Add_Click({ $script:Window.Close() })
$script:Window.Add_StateChanged({
	if ($script:Window.WindowState -eq 'Maximized') {
		$script:UI.Root.Margin = '7'
		$script:UI.MaxBtn.Content = [char]0xF149
	} else {
		$script:UI.Root.Margin = '0'
		$script:UI.MaxBtn.Content = [char]0xEC2A
	}
})

# ---- theme toggle ---------------------------------------------------------------
$script:UI.ThemeBtn.Add_Click({
	$next = if ($script:Settings.theme -eq 'Dark') { 'Light' } else { 'Dark' }
	Apply-Theme $next
	Save-AppSettings
})

# ---- settings dialog (recipient type-ahead toggle + in-app updater) --------------
function New-SettingsDialog {
	New-StyledDialog -Title 'Settings' -Icon '&#xEA88;' -BodyXaml @'
<StackPanel Margin="16" Width="380">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<TextBlock Text="Recipient search" Style="{DynamicResource H3}"/>
			<CheckBox x:Name="RecipientSearchCheck" Content="Search recipients by name (type-ahead)" Margin="0,10,0,0"/>
			<TextBlock Text="Type a name in any email field to look up users, groups and mailboxes. If it ever causes trouble, turn this off and let us know so we can fix it." Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="24,4,0,0"/>
			<CheckBox x:Name="BgSearchCheck" Content="Search in the background (smoother, animated)" Margin="0,12,0,0"/>
			<TextBlock Text="Runs the lookup off the main thread so the window never freezes and results load with an animated indicator. If searches misbehave, turn this off to use the classic lookup." Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="24,4,0,0"/>
		</StackPanel>
	</Border>
	<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
		<StackPanel>
			<TextBlock Text="Updates" Style="{DynamicResource H3}"/>
			<TextBlock x:Name="UpdateStatus" Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="0,6,0,0"/>
			<ProgressBar x:Name="UpdateProg" Height="6" Maximum="100" Margin="0,10,0,0" Visibility="Collapsed"/>
			<Grid Margin="0,12,0,0">
				<Button x:Name="UpdateBtn" Style="{DynamicResource BtnPrimary}" Content="Check for updates" HorizontalAlignment="Left" MinWidth="150"/>
				<Button x:Name="RelaunchBtn" Style="{DynamicResource BtnPrimary}" Content="Relaunch now" HorizontalAlignment="Right" MinWidth="130" Visibility="Collapsed"/>
			</Grid>
			<Border Height="1" Background="{DynamicResource StrokeSoftBrush}" Margin="0,16,0,0"/>
			<TextBlock Text="Go back to an earlier version" FontWeight="SemiBold" Margin="0,14,0,0" Foreground="{DynamicResource TextBrush}"/>
			<TextBlock Text="If a recent update caused a problem, pick an earlier version and reinstall it. You can always return to the newest with Check for updates." Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="0,2,0,0"/>
			<Grid Margin="0,8,0,0">
				<Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
				<ComboBox x:Name="RollbackCombo" VerticalAlignment="Center" MinHeight="30"/>
				<Button x:Name="RollbackBtn" Grid.Column="1" Style="{DynamicResource BtnSecondary}" Content="Install" MinWidth="90" Margin="8,0,0,0" IsEnabled="False"/>
			</Grid>
		</StackPanel>
	</Border>
	<Border Style="{DynamicResource Card}" Margin="0,12,0,0">
		<StackPanel>
			<TextBlock Text="Microsoft modules" Style="{DynamicResource H3}"/>
			<TextBlock x:Name="ModInfo" Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="0,6,0,0"/>
			<StackPanel x:Name="ExoUpgradePanel" Visibility="Collapsed" Margin="0,8,0,0">
				<TextBlock x:Name="ExoUpgradeText" Style="{DynamicResource Small}" TextWrapping="Wrap"/>
				<Button x:Name="ExoUpgradeBtn" Style="{DynamicResource BtnSecondary}" Content="Install" HorizontalAlignment="Left" MinWidth="120" Margin="0,6,0,0"/>
			</StackPanel>
			<StackPanel x:Name="SwitchGraphPanel" Visibility="Collapsed" Margin="0,8,0,0">
				<TextBlock x:Name="SwitchGraphText" Style="{DynamicResource Small}" TextWrapping="Wrap"/>
				<Button x:Name="SwitchGraphBtn" Style="{DynamicResource BtnSecondary}" Content="Switch to browser sign-in (Graph 1.23.0)" HorizontalAlignment="Left" MinWidth="220" Margin="0,6,0,0"/>
			</StackPanel>
			<StackPanel x:Name="ModBlockedPanel" Visibility="Collapsed" Margin="0,8,0,0">
				<TextBlock x:Name="ModBlockedText" Style="{DynamicResource Small}" TextWrapping="Wrap"/>
				<Button x:Name="ClearBadBtn" Style="{DynamicResource BtnGhost}" Content="Clear failed-version list" HorizontalAlignment="Left" MinWidth="170" Margin="0,6,0,0"/>
			</StackPanel>
			<CheckBox x:Name="SimBareCheck" Content="Simulate a bare server (ignore modules installed for all users)" Margin="0,12,0,0"/>
			<Grid Margin="0,12,0,0">
				<Button x:Name="SelfTestBtn" Style="{DynamicResource BtnSecondary}" Content="Run self-test" HorizontalAlignment="Left" MinWidth="130"/>
				<Button x:Name="CopyDiagBtn" Style="{DynamicResource BtnGhost}" Content="Copy diagnostics" HorizontalAlignment="Right" MinWidth="140"/>
			</Grid>
			<TextBlock x:Name="SelfTestStatus" Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="0,8,0,0"/>
			<TextBlock x:Name="ModWarnText" Style="{DynamicResource Small}" TextWrapping="Wrap" Margin="0,10,0,0"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
}
# Finish a relaunch instantly: save window state + settings, then hard-exit so the helper that
# Restart-App spawned (it waits for THIS process to exit) starts the new copy right away. We
# force-exit instead of a graceful close because letting Exchange/Graph background threads wind
# down kept the process alive ~a minute, delaying the relaunch. Server sessions expire on their
# own and the fresh instance reconnects. Top-level fn so $script:Window/$script:Settings resolve.
function Complete-Relaunch {
	try {
		$script:Settings.winWidth = [int]$script:Window.Width
		$script:Settings.winHeight = [int]$script:Window.Height
		$script:Settings.winMaximized = $script:Window.WindowState -eq 'Maximized'
		Save-AppSettings
	} catch {}
	[System.Environment]::Exit(0)
}
# Fetch recent release version tags from GitHub, newest first (e.g. 'v3.3.8'). Returns @() on failure.
function Get-ReleaseTags {
	try {
		try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch {}
		$rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/Avromiep/Script-Package-Studio/releases?per_page=12' -Headers @{ 'User-Agent' = 'Script-Package-Studio'; 'Accept' = 'application/vnd.github+json' }
		return @($rel | ForEach-Object { "$($_.tag_name)".Trim() } | Where-Object { $_ })
	} catch { return @() }
}

# Download a specific version's installer and run it silently into $AppRoot. $Set is the status-setter
# scriptblock, $Prog the progress bar. Returns $true on success. Shared by Check-for-updates and rollback.
function Install-AppVersion([string]$Tag, $Set, $Prog, [string]$AppRoot) {
	& $Set "Downloading $Tag..."; try { $Prog.Value = 45 } catch {}
	$tmp = "$env:TEMP\Script-Package-Studio-Setup.exe"
	Remove-Item -Path $tmp -Force -ErrorAction Ignore
	$url = "https://github.com/Avromiep/Script-Package-Studio/releases/download/$Tag/Script-Package-Studio-Setup.exe"
	Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing
	if (-not (Test-Path $tmp)) { & $Set 'Download failed - opening the releases page.'; Start-Process "https://github.com/Avromiep/Script-Package-Studio/releases/tag/$Tag"; return $false }
	# Integrity guard: a real Windows installer starts with 'MZ' and is a sane size (not a truncated/HTML file).
	$looksOk = $false
	try { if ((Get-Item $tmp).Length -gt 500KB) { $fsx = [System.IO.File]::OpenRead($tmp); $hdr = New-Object byte[] 2; [void]$fsx.Read($hdr, 0, 2); $fsx.Close(); $looksOk = ($hdr[0] -eq 0x4D -and $hdr[1] -eq 0x5A) } } catch { $looksOk = $false }
	if (-not $looksOk) { & $Set "That download didn't look like a valid installer - opening the releases page instead."; Remove-Item $tmp -Force -ErrorAction Ignore; Start-Process "https://github.com/Avromiep/Script-Package-Studio/releases/tag/$Tag"; return $false }
	try { $Prog.Value = 75 } catch {}; & $Set "Installing $Tag..."
	Start-Process $tmp -ArgumentList '/SP-', '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$AppRoot`"" -Wait
	try { $Prog.Value = 100 } catch {}
	return $true
}

# Persist the "rolled back from" marker. A FUNCTION (not a bare $script: in the Settings click handlers,
# which are .GetNewClosure() scopes where $script:Settings reads as $null). Pass '' to clear it.
function Set-RolledBack([string]$FromVersion) { $script:Settings.rolledBackFrom = $FromVersion; Save-AppSettings }
function Clear-BadModuleVersions { $script:Settings.badModuleVersions = @(); Save-AppSettings }

function Show-Settings {
	$win = New-SettingsDialog
	$rc = $win.FindName('RecipientSearchCheck')
	$rc.IsChecked = [bool]$script:Settings.recipientSearch
	$rc.Add_Checked({ $script:Settings.recipientSearch = $true; Save-AppSettings })
	$rc.Add_Unchecked({ $script:Settings.recipientSearch = $false; Save-AppSettings })
	$bg = $win.FindName('BgSearchCheck')
	$bg.IsChecked = [bool]$script:Settings.bgSearch
	$bg.Add_Checked({ $script:Settings.bgSearch = $true; $script:AcWorkerFail = ''; try { Reset-AcWorker } catch {}; Save-AppSettings })
	$bg.Add_Unchecked({ $script:Settings.bgSearch = $false; try { Reset-AcWorker } catch {}; Save-AppSettings })

	$status = $win.FindName('UpdateStatus'); $prog = $win.FindName('UpdateProg')
	$updateBtn = $win.FindName('UpdateBtn'); $relaunchBtn = $win.FindName('RelaunchBtn')
	$rollCombo = $win.FindName('RollbackCombo'); $rollBtn = $win.FindName('RollbackBtn')
	# GetNewClosure() gives the click handler its own module scope, where $script:*
	# and inherited script vars read as $null. Snapshot them into locals first so the
	# closure captures real values (otherwise Split-Path $script:SrcDir got $null).
	$curVersion = $version
	$rolledBackFrom = [string]$script:Settings.rolledBackFrom
	$appRoot = Split-Path $script:SrcDir -Parent
	if (-not $appRoot) { $appRoot = $PSScriptRoot }
	$setStatus = { param($t) $status.Text = $t; try { $status.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render) } catch {} }.GetNewClosure()
	# If we rolled back earlier, make that obvious and nudge toward Check for updates.
	$status.Text = if ($rolledBackFrom -and $rolledBackFrom -ne $curVersion) { "You're on $curVersion - you went back from $rolledBackFrom. Click Check for updates to return to the newest." } else { "You're on $curVersion." }

	# Populate the rollback list after the dialog shows (one quick GitHub call), newest first, excluding
	# the version you're already on. Lazy so opening Settings doesn't wait on the network.
	$rollCombo.Items.Clear(); [void]$rollCombo.Items.Add('Loading recent versions...'); $rollCombo.SelectedIndex = 0
	$win.Add_ContentRendered({
		if ($rollCombo.Tag -eq 'loaded') { return }
		$rollCombo.Tag = 'loaded'
		$tags = @(@(Get-ReleaseTags) | Where-Object { $_ -and $_ -ne $curVersion } | Select-Object -First 6)
		$rollCombo.Items.Clear()
		if ($tags.Count) { foreach ($t in $tags) { [void]$rollCombo.Items.Add($t) }; $rollCombo.SelectedIndex = -1 }
		else { [void]$rollCombo.Items.Add("(couldn't load the version list)"); $rollCombo.SelectedIndex = 0 }
	}.GetNewClosure())
	$rollCombo.Add_SelectionChanged({ $rollBtn.IsEnabled = ("$($rollCombo.SelectedItem)" -match '^v\d') }.GetNewClosure())

	$rollBtn.Add_Click({
		$sel = "$($rollCombo.SelectedItem)".Trim()
		if ($sel -notmatch '^v\d') { return }
		if (-not (Confirm-YesNo 'Go back to an earlier version' "Reinstall $sel? This replaces the current version ($curVersion). You can return to the newest later with Check for updates.")) { return }
		$rollBtn.IsEnabled = $false; $updateBtn.IsEnabled = $false; $rollCombo.IsEnabled = $false
		$prog.Visibility = 'Visible'; $prog.Value = 10
		try {
			if (Install-AppVersion $sel $setStatus $prog $appRoot) {
				Set-RolledBack $curVersion   # remember what we came from, so Check for updates can offer to return
				& $setStatus "$sel installed. Click Relaunch now to finish."
				$updateBtn.Visibility = 'Collapsed'; $rollBtn.Visibility = 'Collapsed'; $relaunchBtn.Visibility = 'Visible'
			} else { $prog.Visibility = 'Collapsed'; $rollBtn.IsEnabled = $true; $updateBtn.IsEnabled = $true; $rollCombo.IsEnabled = $true }
		} catch { & $setStatus "Couldn't install $sel`: $($_.Exception.Message)"; $prog.Visibility = 'Collapsed'; $rollBtn.IsEnabled = $true; $updateBtn.IsEnabled = $true; $rollCombo.IsEnabled = $true }
	}.GetNewClosure())

	$updateBtn.Add_Click({
		$updateBtn.IsEnabled = $false
		$prog.Visibility = 'Visible'; $prog.Value = 10
		& $setStatus 'Checking for updates...'
		try {
			try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch {}
			$resp = Invoke-WebRequest -Uri 'https://github.com/Avromiep/Script-Package-Studio/releases/latest' -UseBasicParsing
			$tag = @($resp.Links.href | Where-Object { $_ -like '*/releases/tag/v*' }) | Select-Object -First 1
			$remote = if ($tag) { ($tag -split 'tag/')[1] } else { '' }
			$prog.Value = 30
			if (-not $remote) { & $setStatus "Couldn't check for updates - try again later."; $prog.Visibility = 'Collapsed'; $updateBtn.IsEnabled = $true; return }
			if ($remote -eq $curVersion) { Set-RolledBack ''; & $setStatus "You're on the latest version ($curVersion)."; $prog.Visibility = 'Collapsed'; $updateBtn.IsEnabled = $true; $updateBtn.Content = 'Check for updates'; return }
			# If we got here after a rollback, confirm before jumping back to the newest (that's the whole
			# point of rolling back - don't silently undo it).
			if ($rolledBackFrom) {
				$prog.Visibility = 'Collapsed'
				if (-not (Confirm-YesNo 'Update available' "You went back from $rolledBackFrom earlier. Update to the newest version ($remote) now?")) { & $setStatus "Staying on $curVersion. Use Check for updates whenever you're ready."; $updateBtn.IsEnabled = $true; return }
				$prog.Visibility = 'Visible'
			}
			& $setStatus "Downloading $remote..."; $prog.Value = 50
			$tmp = "$env:TEMP\Script-Package-Studio-Setup.exe"
			Remove-Item -Path $tmp -Force -ErrorAction Ignore
			Invoke-WebRequest -Uri 'https://github.com/Avromiep/Script-Package-Studio/releases/latest/download/Script-Package-Studio-Setup.exe' -OutFile $tmp -UseBasicParsing
			if (-not (Test-Path $tmp)) { & $setStatus 'Download failed - opening the releases page.'; Start-Process 'https://github.com/Avromiep/Script-Package-Studio/releases/latest'; $prog.Visibility = 'Collapsed'; $updateBtn.IsEnabled = $true; return }
			# Integrity guard: make sure we actually downloaded a real Windows installer (valid PE 'MZ'
			# header, sane size) and not a truncated file or an HTML error page, before running it silently.
			$looksOk = $false
			try { if ((Get-Item $tmp).Length -gt 500KB) { $fsx = [System.IO.File]::OpenRead($tmp); $hdr = New-Object byte[] 2; [void]$fsx.Read($hdr, 0, 2); $fsx.Close(); $looksOk = ($hdr[0] -eq 0x4D -and $hdr[1] -eq 0x5A) } } catch { $looksOk = $false }
			if (-not $looksOk) { & $setStatus "That download didn't look like a valid installer - opening the releases page instead."; Remove-Item $tmp -Force -ErrorAction Ignore; Start-Process 'https://github.com/Avromiep/Script-Package-Studio/releases/latest'; $prog.Visibility = 'Collapsed'; $updateBtn.IsEnabled = $true; return }
			$prog.Value = 70; & $setStatus "Installing $remote..."
			# /VERYSILENT (not /SILENT) so the installer's own progress window never pops up - the
			# in-app progress + status is the only thing shown. /SUPPRESSMSGBOXES + /NORESTART keep it
			# from prompting or restarting Windows while we handle the relaunch ourselves.
			Start-Process $tmp -ArgumentList '/SP-', '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/DIR=`"$appRoot`"" -Wait
			$prog.Value = 100
			Set-RolledBack ''   # back on the newest - clear the rollback marker
			& $setStatus "Update to $remote installed. Click Relaunch now to finish."
			$updateBtn.Visibility = 'Collapsed'; $relaunchBtn.Visibility = 'Visible'
		} catch { & $setStatus "Update failed: $($_.Exception.Message)"; $prog.Visibility = 'Collapsed'; $updateBtn.IsEnabled = $true }
	}.GetNewClosure())

	$relaunchBtn.Add_Click({
		if (-not $relaunchBtn.IsEnabled) { return }   # ignore repeat clicks - one relaunch only
		$relaunchBtn.IsEnabled = $false; $relaunchBtn.Content = "Relaunching$([char]0x2026)"
		Restart-App          # spawn the helper that waits for us to exit, then starts the new copy
		Complete-Relaunch    # save + hard-exit now so the relaunch happens immediately
	}.GetNewClosure())

	# ---- Microsoft modules card ----
	$errN = $Error.Count
	try {
	$mplan = $script:ModulePlan; if (-not $mplan) { try { $mplan = Resolve-ModulePlan } catch {} }
	$loadedGraph = ''; try { $loadedGraph = "$((Get-Module Microsoft.Graph.Authentication | Sort-Object Version -Descending | Select-Object -First 1).Version)" } catch {}
	$loadedExo   = ''; try { $loadedExo   = "$((Get-Module ExchangeOnlineManagement | Sort-Object Version -Descending | Select-Object -First 1).Version)" } catch {}
	$gTxt = if ($loadedGraph) { $loadedGraph } elseif ($mplan -and $mplan.Graph) { "$($mplan.Graph)" } elseif ($mplan -and $mplan.GraphAutoload) { "$($mplan.GraphAutoload)" } else { '(none)' }
	$eTxt = if ($loadedExo)   { $loadedExo   } elseif ($mplan -and $mplan.Exo)   { "$($mplan.Exo)" }   elseif ($mplan -and $mplan.ExoAutoload) { "$($mplan.ExoAutoload)" } else { '(none)' }
	$rowTxt = if ($mplan) { $mplan.PwshRow } else { Get-PwshRowKey }
	$win.FindName('ModInfo').Text = "Graph $gTxt / Exchange $eTxt on PowerShell $rowTxt"
	# "Install 3.10.1" - only when the Exchange version AUTOLOAD would load is below 3.10.1 (not the newest
	# installed), and 3.10.1 isn't on the failed list. Forces a CurrentUser install so it wins over a copy elsewhere.
	$exoAuto = $null; try { $aa = Get-AutoloadVersion 'ExchangeOnlineManagement'; if ($aa) { $exoAuto = $aa.Version } } catch {}
	} finally { while ($Error.Count -gt $errN) { $Error.RemoveAt(0) } }
	$exo310Bad = ('ExchangeOnlineManagement=3.10.1' -in @($script:Settings.badModuleVersions))
	if ($PSVersionTable.PSVersion -ge [version]'7.6' -and $exoAuto -and $exoAuto -lt [version]'3.10.1' -and -not $exo310Bad) {
		$win.FindName('ExoUpgradeText').Text = "Exchange $exoAuto is the version PowerShell loads; 3.10.1 is recommended before Mar 31 2027."
		$win.FindName('ExoUpgradeBtn').Content = 'Install 3.10.1'
		$win.FindName('ExoUpgradePanel').Visibility = 'Visible'
		$win.FindName('ExoUpgradeBtn').Add_Click({
			if (Invoke-ModuleInstall @([pscustomobject]@{ Name = 'ExchangeOnlineManagement'; Version = '3.10.1' }) 'Exchange 3.10.1' -ForceCurrentUser) { Restart-App; Complete-Relaunch }
		}.GetNewClosure())
	}
	elseif ($mplan -and $mplan.ExoMode -eq 'needsInstall') {
		$exoItems = @($mplan.NeedsInstall | Where-Object { $_.Name -eq 'ExchangeOnlineManagement' })
		if ($exoItems.Count) {
			$exoPlanVer = "$($exoItems[0].Version)"
			$win.FindName('ExoUpgradeText').Text = "The Exchange module on this PC can't be used with this PowerShell. Install Exchange $exoPlanVer for your Windows account (nothing is removed; the app restarts)."
			$win.FindName('ExoUpgradeBtn').Content = "Install Exchange $exoPlanVer"
			$win.FindName('ExoUpgradePanel').Visibility = 'Visible'
			$win.FindName('ExoUpgradeBtn').Add_Click({
				if (Invoke-ModuleInstall $exoItems "Exchange $exoPlanVer") { Restart-App; Complete-Relaunch }
			}.GetNewClosure())
		}
	}
	# "Switch to browser sign-in" - shown whenever Graph needs a revert, even after a "Not now".
	if ($mplan -and $mplan.GraphMode -eq 'needsRevert') {
		$win.FindName('SwitchGraphText').Text = "Microsoft Graph $($mplan.GraphAutoload) loads here, which uses a Windows account pop-up. Switch to Microsoft Graph $($script:GraphInstallDefault) for browser sign-in (installed for your Windows account; nothing removed). The app restarts."
		$win.FindName('SwitchGraphPanel').Visibility = 'Visible'
		$win.FindName('SwitchGraphBtn').Add_Click({
			$items = @($mplan.NeedsInstall | Where-Object { $_.Name -like 'Microsoft.Graph*' })
			if ($items.Count -and (Invoke-ModuleInstall $items 'Microsoft Graph')) { Restart-App; Complete-Relaunch }
		}.GetNewClosure())
	}
	# Blocked: a version failed earlier, so no offer. Let the user clear the failed-version list to retry.
	if ($mplan -and ($mplan.GraphMode -eq 'blocked' -or $mplan.ExoMode -eq 'blocked')) {
		$which = if ($mplan.GraphMode -eq 'blocked') { 'Microsoft Graph' } else { 'Exchange' }
		$win.FindName('ModBlockedText').Text = "$which couldn't load on this PC earlier, so it won't be offered again. Click 'Clear failed-version list' to try it again."
		$win.FindName('ModBlockedPanel').Visibility = 'Visible'
	}
	$clrStatus = $win.FindName('SelfTestStatus'); $clrBlockedPanel = $win.FindName('ModBlockedPanel')
	$win.FindName('ClearBadBtn').Add_Click({
		try { Clear-BadModuleVersions; $clrStatus.Text = 'Cleared. Restart the app to try again.'; $clrBlockedPanel.Visibility = 'Collapsed' }
		catch { $clrStatus.Text = "Couldn't clear the list: $($_.Exception.Message)" }
	}.GetNewClosure())
	$modWarn = "Heads-up: Microsoft says Exchange module versions older than 3.10.1 may stop signing in from about 31 March 2027 (notice MC1483974). This PC uses Exchange $eTxt. On PowerShell 7.6 or newer the app can use 3.10.1 (above). On Windows Server 2012/2012 R2 (PowerShell 7.2) that isn't possible, so after that date use Script-Package Studio from Windows Server 2016+ or Windows 10/11 for Exchange tasks."
	if ($PSVersionTable.PSVersion -lt [version]'7.4') { $modWarn = "PowerShell $($PSVersionTable.PSVersion) is out of Microsoft support; it can only use Exchange 3.0-3.4.`n`n" + $modWarn }
	$win.FindName('ModWarnText').Text = $modWarn
	$selfTestStatus = $win.FindName('SelfTestStatus'); $simBare = $win.FindName('SimBareCheck'); $selfTestBtn = $win.FindName('SelfTestBtn')
	$stRoot = $appRoot
	$diagBox = @{ Text = '' }   # closures can't share a $script: write (GetNewClosure module scope); use a hashtable
	$capPlan = $mplan           # capture the plan before the closures
	$selfTestBtn.Add_Click({
		$selfTestBtn.IsEnabled = $false; $selfTestStatus.Text = 'Running self-test (this can take a minute)...'
		$outFile = Join-Path $env:TEMP ("SPS-selftest-{0}.txt" -f (Get-Date -Format yyyyMMdd-HHmmss))
		$exe = (Get-Process -Id $PID).Path
		$stArgs = @('-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $stRoot 'src\SelfTest-Modules.ps1') + '"'), '-OutFile', ('"' + $outFile + '"'))
		if ($simBare.IsChecked -eq $true) { $stArgs += '-ExcludeAllUsers' }
		$proc = $null
		try { $proc = Start-Process $exe -ArgumentList $stArgs -PassThru -WindowStyle Hidden } catch { $selfTestStatus.Text = "Couldn't start the self-test: $($_.Exception.Message)"; $selfTestBtn.IsEnabled = $true; return }
		$tBtn = $selfTestBtn; $tStatus = $selfTestStatus; $tBox = $diagBox; $tStart = Get-Date   # TRUE locals so the tick's GetNewClosure captures them (not the parent-closure copies, which come back $null)
		$timer = New-Object System.Windows.Threading.DispatcherTimer
		$timer.Interval = [TimeSpan]::FromMilliseconds(500)
		$timer.Add_Tick({
			if (-not $proc.HasExited) {
				if (((Get-Date) - $tStart).TotalMinutes -gt 12) {
					$timer.Stop(); try { $proc.Kill($true) } catch {}; $tBtn.IsEnabled = $true
					$tStatus.Text = 'Self-test timed out after 12 minutes (no changes were made to this PC).'
				}
				return
			}
			$timer.Stop(); $tBtn.IsEnabled = $true
			$lines = @(); try { $lines = @(Get-Content -LiteralPath $outFile -TotalCount 25 -ErrorAction Stop) } catch {}
			$head = if ($proc.ExitCode -eq 0) { 'Self-test passed.' } else { 'Self-test found a problem.' }
			$tStatus.Text = $head + "`n" + ($lines -join "`n")
			$tBox.Text = ''; try { $tBox.Text = (Get-Content -LiteralPath $outFile -Raw) } catch {}
			if ($tBox.Text) {
				try {   # delete the report only AFTER we captured it, and only a %TEMP% file with the expected name
					$full = [IO.Path]::GetFullPath($outFile); $tmp = [IO.Path]::GetFullPath($env:TEMP); $leaf = Split-Path $outFile -Leaf
					if ($full.StartsWith($tmp, [System.StringComparison]::OrdinalIgnoreCase) -and ($leaf -match '^SPS-selftest-\d{8}-\d{6}\.txt$')) { Remove-Item -LiteralPath $outFile -Force -ErrorAction SilentlyContinue }
				} catch {}
			} else {
				$tStatus.Text = $tStatus.Text + "`nReport kept at: $outFile"
			}
		}.GetNewClosure())
		$timer.Start()
	}.GetNewClosure())
	$win.FindName('CopyDiagBtn').Add_Click({
		$text = ''
		if ($diagBox.Text) { $text = $diagBox.Text } else { try { $text = Get-ModuleDiagnostics -Plan $capPlan } catch { $text = "Couldn't build diagnostics: $($_.Exception.Message)" } }
		try { Set-Clipboard -Value $text; $selfTestStatus.Text = 'Diagnostics copied to the clipboard.' } catch { $selfTestStatus.Text = "Couldn't copy: $($_.Exception.Message)" }
	}.GetNewClosure())

	[void]$win.ShowDialog()
}
$script:UI.SettingsBtn.Add_Click({ Show-Settings })

# ---- shutdown (same disconnect behavior as before, guarded so a missing
# ---- module can't block the window from closing) ---------------------------------
$script:Relaunching = $false
$script:Window.Add_Closing({ param($s, $e)
	if ($env:SP_SHOT) { return }
	$script:Settings.winWidth = [int]$script:Window.Width
	$script:Settings.winHeight = [int]$script:Window.Height
	$script:Settings.winMaximized = $script:Window.WindowState -eq 'Maximized'
	Save-AppSettings
	try { Reset-AcWorker } catch {}   # dispose the background-search runspace + its connection
	# On a relaunch, skip the slow disconnect so the window closes instantly and the updated app
	# starts right away (the dying process's sessions expire on their own).
	if (-not $script:Relaunching) {
		try { Disconnect-ExchangeOnline -Confirm:$false } catch {}
		try { Disconnect-Graph } catch {}
	}
})

# ---- startup ----------------------------------------------------------------------
# the scripts write transcripts to .\Logs, which is gitignored (transcripts
# contain usernames/machine names) - make sure it exists on fresh clones
if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Logs'))) {
	New-Item -ItemType Directory -Path (Join-Path $PSScriptRoot 'Logs') -Force | Out-Null
}

$script:Window.Width = [double]$script:Settings.winWidth
$script:Window.Height = [double]$script:Settings.winHeight
if ($script:Settings.winMaximized) { $script:Window.WindowState = 'Maximized' }
# B3: on a small screen (e.g. 1366x768, where the default 560x760 would push the bottom bar under the
# taskbar) shrink + move the main window into the work area and lower the minimums to fit. Never when
# maximized; skipped in screenshot/test runs so they stay deterministic.
$script:Window.Add_SourceInitialized({
	try {
		if ($env:SP_SHOT -or $env:SP_TEST) { return }
		if ($script:Window.WindowState -eq [System.Windows.WindowState]::Maximized) { return }
		$wa = Get-SpsWorkArea $script:Window
		$cl = [double]$script:Window.Left; if ([double]::IsNaN($cl)) { $cl = [double]$wa.Left + ([double]$wa.Width - [double]$script:Window.Width) / 2.0 }
		$ct = [double]$script:Window.Top;  if ([double]::IsNaN($ct)) { $ct = [double]$wa.Top + ([double]$wa.Height - [double]$script:Window.Height) / 2.0 }
		$fit = Get-SpsMainFit -Left $cl -Top $ct -W ([double]$script:Window.Width) -H ([double]$script:Window.Height) -MinW ([double]$script:Window.MinWidth) -MinH ([double]$script:Window.MinHeight) -Work $wa
		$script:Window.MinWidth = $fit.MinW; $script:Window.MinHeight = $fit.MinH
		$script:Window.Width = $fit.Width;   $script:Window.Height = $fit.Height
		$script:Window.Left = $fit.Left;     $script:Window.Top = $fit.Top
	} catch {}
})
Set-LogExpanded ([bool]$script:Settings.logExpanded)
Set-TenantBlur ([bool]$script:Settings.blurTenant)
Apply-Theme $script:Settings.theme
Load-Tenants
Update-TenantCombo
if ($script:Tenants.Count -gt 0) {
	Set-SignState $false 'Not connected - pick a tenant above, or click Connect.'
}
try { Initialize-ModulePinsEarly } catch {}   # SILENT: loads the pinned Graph/Exchange only when needed; no UI
$missingModules = @(Get-MissingModules)
if ($missingModules.Count -gt 0) {
	Set-SignState $false "Missing modules: $($missingModules -join ', ') - you will be offered an install on sign-in."
}
Update-ScriptList

Write-Host "Loaded MainGUI."
if (-not $env:SP_SHOT) { CheckForErrors }

# ---- automated screenshot hook (set SP_SHOT to an output dir): renders the main
# ---- window and every dialog in both themes, then exits -----------------------------
if ($env:SP_SHOT) {
	function Save-VisualShot($Visual, [string]$Path) {
		$w = [int][Math]::Ceiling($Visual.ActualWidth)
		$h = [int][Math]::Ceiling($Visual.ActualHeight)
		if ($w -le 0 -or $h -le 0) { return }
		$rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new($w, $h, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
		$rtb.Render($Visual)
		$enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
		$enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
		$fs = [System.IO.FileStream]::new($Path, 'Create')
		$enc.Save($fs)
		$fs.Close()
	}

	# Sample 2FA methods for the Show-current / Remove-method screenshots (password excluded - it isn't 2FA).
	$script:SampleAuthMethods = @(
		[pscustomobject]@{ Id='p1'; Type='#microsoft.graph.phoneAuthenticationMethod'; Kind='Phone (Mobile)'; Detail='+1 2125550192'; Removable=$true },
		[pscustomobject]@{ Id='p2'; Type='#microsoft.graph.phoneAuthenticationMethod'; Kind='Phone (Alternate mobile)'; Detail='+972 541234567'; Removable=$true },
		[pscustomobject]@{ Id='a1'; Type='#microsoft.graph.microsoftAuthenticatorAuthenticationMethod'; Kind='Microsoft Authenticator app'; Detail="Sara's iPhone"; Removable=$true },
		[pscustomobject]@{ Id='o1'; Type='#microsoft.graph.softwareOathAuthenticationMethod'; Kind='Authenticator app (verification code)'; Detail='Authy'; Removable=$true },
		[pscustomobject]@{ Id='f1'; Type='#microsoft.graph.fido2AuthenticationMethod'; Kind='Security key (FIDO2)'; Detail='YubiKey 5C'; Removable=$true },
		[pscustomobject]@{ Id='e1'; Type='#microsoft.graph.emailAuthenticationMethod'; Kind='Email'; Detail='sara.personal@gmail.com'; Removable=$true }
	)
	# Populate a copy-access dialog's checklist for screenshots. $Rows = @(@{Header=..} | @{Text=..;Checked=..}).
	function Add-ShotCopyRows($w, $Rows, [string]$Status) {
		$panel = $w.FindName('ItemsHost')
		foreach ($r in $Rows) {
			if ($r.Header) {
				$h = New-Object System.Windows.Controls.TextBlock; $h.Text = $r.Header; $h.FontSize = 11; $h.Margin = '0,8,0,2'
				$h.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextDimBrush'); [void]$panel.Children.Add($h)
			} else {
				$cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $r.Text; $cb.IsChecked = [bool]$r.Checked; $cb.Margin = '2,2,0,0'; [void]$panel.Children.Add($cb)
			}
		}
		if ($Status) { $w.FindName('ResultStatus').Text = $Status }
		$w.FindName('CopyBtn').IsEnabled = $true   # shots simulate the loaded state, so Copy is unlocked
	}
	$script:ShotBuilders = [ordered]@{
		'dlg-add-2fa'            = {
			$w = New-AuthenticationPhoneDialog
			$b = $w.FindName('PhoneBanner'); $t = $w.FindName('PhoneBannerText')
			$t.Text = 'CURRENT 2FA numbers for user@contoso.com:' + [char]10 + '  Mobile: +1 2224446666' + [char]10 + '  Alternate mobile: +44 2079460958' + [char]10 + [char]10 + 'Type another number below to add it (pick Mobile or Alternate mobile).'
			$b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'WarnBrush')
			$t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'WarnBrush')
			$w.FindName('ShowCurrentBtn').Content = 'Clear'
			$pc = [pscustomobject]@{ Group=$w.FindName('PhoneCcGroup'); Img=$w.FindName('FlagImg'); Chip=$w.FindName('FlagChip'); Code=$w.FindName('PhoneCcText') }
			$w.FindName('PhoneInput').Text = '+44 20 7946 0958'
			try { Update-AcPhoneField $pc $w.FindName('PhoneInput') } catch {}
			$w
		}
		'dlg-2fa-methods'        = {
			# Add-2FA "Show current" showing the read-only list of a user's registered 2FA methods.
			$w = New-AuthenticationPhoneDialog
			$b = $w.FindName('PhoneBanner'); $t = $w.FindName('PhoneBannerText')
			$t.Text = 'CURRENT 2FA methods for user@contoso.com. Use "Remove a 2FA method" to remove one, or add a new phone number below.'
			$b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'WarnBrush')
			$t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'WarnBrush')
			$panel = $w.FindName('MethodsPanel')
			foreach ($info in $script:SampleAuthMethods) { [void]$panel.Children.Add((New-AuthMethodRow $info).Element) }
			$w.FindName('MethodsScroller').Visibility = 'Visible'
			$w.FindName('MethodsScroller').MaxHeight = 320
			$w
		}
		'dlg-remove-2fa'         = {
			# The "Remove a 2FA method" picker, populated with sample removable methods.
			$w = New-RemoveMethodDialog
			$list = $w.FindName('PickList')
			foreach ($info in $script:SampleAuthMethods) {
				$it = New-Object System.Windows.Controls.ListBoxItem
				$it.Content = (New-AuthMethodRow $info).Element; $it.Tag = $info; $it.Padding = '0'
				[void]$list.Items.Add($it)
			}
			$list.SelectedIndex = 1
			$w
		}
		'dlg-copy-access'        = {
			# Scenario 1: a normal Preview - shared mailboxes / lists / groups checked; a personal Send As unchecked.
			$w = New-CopyAccessDialog
			$w.FindName('SourceInput').Text = 'jane.doe@contoso.com'
			$w.FindName('TargetInput').Text = 'new.hire@contoso.com'
			Add-ShotCopyRows $w @(
				@{ Header = 'Full Access (mailboxes)' },
				@{ Text = 'Sales Shared   [shared mailbox]   <sales-mbx@contoso.com>'; Checked = $true },
				@{ Text = 'Support Team   [shared mailbox]   <support@contoso.com>';   Checked = $true },
				@{ Header = 'Send As (mailboxes)' },
				@{ Text = 'sales-mbx@contoso.com   [shared mailbox]'; Checked = $true },
				@{ Text = 'jane.doe@contoso.com   [user''s mailbox]'; Checked = $false },
				@{ Header = 'Distribution lists' },
				@{ Text = 'Sales DL   [distribution list]   <sales@contoso.com>'; Checked = $true },
				@{ Header = 'Teams / Microsoft 365 groups' },
				@{ Text = 'Marketing Team   [Teams / Microsoft 365 group]   <marketing@contoso.com>'; Checked = $true }
			) "Found 6 item(s) for jane.doe@contoso.com. Ticked items will be copied to new.hire@contoso.com.  1 personal mailbox is unchecked - tick it only if it's really shared."
			$w
		}
		'dlg-copy-access-scan'   = {
			# Scenario 2: "scan user mailboxes" on - personal mailboxes appear labelled + UNCHECKED among the shared ones,
			# so you can tick a personal mailbox that's actually used as a shared one (Karen Lee below).
			$w = New-CopyAccessDialog
			$w.FindName('SourceInput').Text = 'bob.smith@contoso.com'
			$w.FindName('TargetInput').Text = 'temp.cover@contoso.com'
			$w.FindName('ChkUserMbx').IsChecked = $true
			Add-ShotCopyRows $w @(
				@{ Header = 'Full Access (mailboxes)' },
				@{ Text = 'Reception   [shared mailbox]   <reception@contoso.com>'; Checked = $true },
				@{ Text = 'Info Desk   [shared mailbox]   <info@contoso.com>';       Checked = $true },
				@{ Text = 'Karen Lee   [user''s mailbox]   <karen.lee@contoso.com>'; Checked = $false },
				@{ Header = 'Send As (mailboxes)' },
				@{ Text = 'reception@contoso.com   [shared mailbox]'; Checked = $true },
				@{ Text = 'karen.lee@contoso.com   [user''s mailbox]'; Checked = $false },
				@{ Header = 'Distribution lists' },
				@{ Text = 'Front Office   [distribution list]   <frontoffice@contoso.com>'; Checked = $true }
			) "Found 6 item(s) for bob.smith@contoso.com.  2 personal mailboxes are unchecked - Karen Lee is used as a shared inbox, so tick it; leave the rest."
			$w
		}
		'dlg-add-member'         = {
			# The focused add-member prompt (Terminate / Block-User): one clean watermark (no gibberish),
			# a hint, and a "Done / Skip" button so you never have to click the X.
			$w = New-BlockAddMemberDialog
			try { Set-FieldWatermark ($w.FindName('AddMemberBox')) 'Email address' } catch {}
			$w
		}
		'dlg-not-signed-in'      = {
			# When not signed in, a script window shows this quiet inline notice (no pop-up to close).
			$w = New-MailboxMemberDialog
			try { [void](Register-AcStatusTarget $w.FindName('DlgSearchStatusPanel') $w.FindName('DlgSearchStatusIcon') $w.FindName('DlgSearchStatusLabel') $w.FindName('DlgSearchStatusBar') $w.FindName('DlgSearchStatusBarTT')) } catch {}
			$w
		}
		'dlg-memberships'        = {
			# Get-UserMemberships with two example people so the columns + copy button show populated.
			$w = New-UserMembershipsDialog
			$rh = $w.FindName('ResultsHost')
			$inv1 = [ordered]@{ Full = @(); SendAs = @(
					@{ Kind = 'SendAs'; Name = 'Info Desk'; Id = 'info@contoso.com'; Personal = $false }
					@{ Kind = 'SendAs'; Name = 'Sales'; Id = 'sales@contoso.com'; Personal = $false }
					@{ Kind = 'SendAs'; Name = 'Jane Doe'; Id = 'jane.doe@contoso.com'; Personal = $true }
				); Dl = @(
					@{ Kind = 'Dl'; Name = 'All Staff'; Id = 'allstaff@contoso.com'; SecurityEnabled = $false; Note = '' }
					@{ Kind = 'Dl'; Name = 'Front Office'; Id = 'frontoffice@contoso.com'; SecurityEnabled = $false; Note = '' }
					@{ Kind = 'Dl'; Name = 'VPN Users'; Id = 'vpn@contoso.com'; SecurityEnabled = $true; Note = '' }
					@{ Kind = 'Dl'; Name = 'Finance Secure'; Id = 'finsec@contoso.com'; SecurityEnabled = $true; Note = '' }
				); Unified = @(
					@{ Kind = 'Unified'; Name = 'Marketing'; Id = 'marketing@contoso.com'; Note = '' }
					@{ Kind = 'Unified'; Name = 'Project Falcon'; Id = 'falcon@contoso.com'; Note = '' }
					@{ Kind = 'Unified'; Name = 'Leadership'; Id = 'leadership@contoso.com'; Note = 'synced from on-prem' }
				); Security = @(); Skipped = @() }
			[void](Add-MembershipPersonCard $rh 'bob.smith@contoso.com' $inv1)
			$inv2 = [ordered]@{ Full = @(); SendAs = @(@{ Kind = 'SendAs'; Name = 'Help Desk'; Id = 'helpdesk@contoso.com'; Personal = $false });
				Dl = @(@{ Kind = 'Dl'; Name = 'IT Team'; Id = 'it@contoso.com'; SecurityEnabled = $false; Note = '' });
				Unified = @(@{ Kind = 'Unified'; Name = 'IT Ops'; Id = 'itops@contoso.com'; Note = '' }); Security = @(); Skipped = @() }
			[void](Add-MembershipPersonCard $rh 'karen.lee@contoso.com' $inv2)
			$w.FindName('CopyBtn').IsEnabled = $true
			$w.FindName('TotalText').Text = '12 total across 2 people'
			$w.FindName('ResultStatus').Text = 'Done - looked up 2 people.'
			$w
		}
		'dlg-help-alias'         = { New-ScriptHelpDialog 'Add-EmailAlias' }
		'dlg-help-removealias'   = { New-ScriptHelpDialog 'Remove-EmailAlias' }
		'dlg-help-2fa'           = { New-ScriptHelpDialog 'Add-AuthenticationPhoneMethod' }
		'dlg-add-autoreply'      = {
			$w = New-AutoReplyDialog
			$msg = "I'm out of the office until Monday. For anything urgent, contact sales@contoso.com."
			$w.FindName('InternalReplyBox').Text = $msg; $w.FindName('ExternalReplyBox').Text = $msg
			$t = $w.FindName('ReplyBannerText'); $b = $w.FindName('ReplyBanner')
			$t.Text = 'NEW auto-reply - this is what will be set on the mailbox when you click Confirm.'
			$b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'AccentBrush')
			$t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush')
			$w
		}
		'dlg-autoreply-current'  = {
			$w = New-AutoReplyDialog
			$msg = "Thank you for your message. I have left the company; please contact hr@contoso.com."
			$w.FindName('InternalReplyBox').Text = $msg; $w.FindName('ExternalReplyBox').Text = $msg
			$t = $w.FindName('ReplyBannerText'); $b = $w.FindName('ReplyBanner')
			$t.Text = 'PREVIEW - this is the auto-reply CURRENTLY on the mailbox. Edit it to compose a new one.'
			$b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'WarnBrush')
			$t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'WarnBrush')
			$w.FindName('ShowCurrentBtn').Content = 'Clear preview'
			$w
		}
		'dlg-add-contacts'       = {
			$w = New-AddContactsDialog
			$w.FindName('GuestInviteChip').IsChecked = $true
			$w.FindName('NameLabel').Text = 'Name (optional)'
			$w.FindName('EmailInput').Text = 'dana@vendor.com'
			$w.FindName('ModeHint').Text = 'Invites the person as a guest - they GET an invitation email and can be given access to Teams / Microsoft 365 groups, SharePoint and apps. You can enter just the email; the name is optional.'
			$w.FindName('AddContactBtn').Content = 'Send guest invite'
			$w.FindName('BulkContactsBtn').Content = 'Send invites'
			$w
		}
		'dlg-add-distlistmember' = { New-MemberGroupDialog -Title 'Add-DistributionListMember' -ActionText 'Add Member' -BulkText 'Add Members' -WithPaste }
		'dlg-remove-distlistmember' = { New-MemberGroupDialog -Title 'Remove-DistributionListMember' -ActionText 'Remove Member' -BulkText 'Remove Members' -WithPaste }
		'dlg-paste-remove'          = { New-PasteMembersDialog -TargetPrefill 'dl@contoso.com' -Action 'remove' }
		'dlg-add-emailalias'     = { New-EmailAliasDialog -WithPrimary }
		'dlg-add-mailboxmember'  = { New-MailboxMemberDialog }
		'dlg-add-trustedsender'  = { New-TrustedSenderDialog }
		'dlg-block-user'         = { New-BlockUserDialog }
		'dlg-block-addmember'    = { New-BlockAddMemberDialog }
		'dlg-block-autoreply'    = { New-BlockAutoReplyDialog }
		'dlg-clear-recyclebin'   = { New-ClearRecycleBinDialog }
		'dlg-convert'            = { New-ConvertMailboxOrGroupDialog }
		'dlg-enable-archive'     = { New-EnableArchiveDialog }
		'dlg-new-adaccounts'     = { New-ADAccountsDialog -ForestName 'contoso.local' }
		'dlg-new-ademail'        = { New-ADAndEmailAccountsDialog -ForestName 'contoso.local' }
		'dlg-new-emailaccounts'  = { New-EmailAccountsDialog }
		'dlg-set-acl'            = { New-AclPermissionsDialog -DomainName 'CONTOSO' -UserGroupList @('Administrator', 'Domain Admins', 'Domain Users') }
		'dlg-remove-emailalias'  = { New-EmailAliasDialog -Title 'Remove-EmailAlias' -ActionText 'Remove Alias' -BulkText 'Remove Aliases' -CheckText 'Remove Incremental Aliases' }
		'dlg-set-ntp'            = { New-SetNTPDialog }
		'dlg-reset-mfa'          = { New-ResetMfaDialog }
		'dlg-disable-accounts'   = { $w = New-DisableAccountsDialog; $w.FindName('AdUserInput').Text = 'jsmith'; $st = $w.FindName('AdUserStatus'); if ($st) { $st.Text = 'Found: Jane Smith (jsmith)'; try { $st.Foreground = $script:StyleDict['SuccessBrush'] } catch {}; $st.Visibility = 'Visible' }; $w }
		'dlg-remove-groups'      = { New-RemoveGroupsDialog }
		'dlg-term-autoreply'     = { New-TermAutoReplyDialog 'user@contoso.com' }
		'dlg-set-license'        = { New-SetLicenseDialog }
		'dlg-settings'           = { $w = New-SettingsDialog; $w.FindName('RecipientSearchCheck').IsChecked = $true; $w.FindName('BgSearchCheck').IsChecked = $true; $w.FindName('UpdateStatus').Text = "You're on $version."; $rc = $w.FindName('RollbackCombo'); foreach ($t in @('v3.3.8','v3.3.7','v3.3.6','v3.3.5','v3.3.4','v3.3.3')) { [void]$rc.Items.Add($t) }; $rc.SelectedIndex = 0; $w.FindName('RollbackBtn').IsEnabled = $true; $w }
		'dlg-notice-blur'        = { New-NoticeDialog 'Add complete' "allstaff@contoso.com (distribution list):`n  added (2): john@contoso.com, jane@contoso.com`n  already there (1): bob@contoso.com" 'Info' }
		'dlg-ac-empty'           = {
			$w = New-StyledDialog -Title 'Type a name OR an email' -Icon '&#xE721;' -BodyXaml @'
<StackPanel Margin="16" Width="380">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<TextBlock Text="Add-DistributionListMember" Style="{DynamicResource H3}"/>
			<Grid Margin="0,12,0,0">
				<Grid.ColumnDefinitions><ColumnDefinition Width="70"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
				<Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
				<TextBlock Text="Member" Style="{DynamicResource Dim}" VerticalAlignment="Center"/>
				<TextBox x:Name="Mem" Grid.Column="1"/>
				<TextBlock Text="Group" Style="{DynamicResource Dim}" Grid.Row="1" VerticalAlignment="Center" Margin="0,8,0,0"/>
				<TextBox x:Name="Grp" Grid.Row="1" Grid.Column="1" Margin="0,8,0,0"/>
			</Grid>
		</StackPanel>
	</Border>
</StackPanel>
'@
			Set-FieldWatermark $w.FindName('Mem') 'Name or email address'
			Set-FieldWatermark $w.FindName('Grp') 'Name or email address'
			$w
		}
		'dlg-ac-mixed'           = { New-AcPreviewDialog 'Type-ahead - mixed results' 'Mailbox / user (start typing a name)' 'sa' @(
			@('Sara Adler', 'sara.adler.longname@contoso-corporation.com', ''),
			@('Sales', 'sales@contoso.com', 'shared mailbox'),
			@('All Staff', 'allstaff@contoso.com', 'distribution list'),
			@('Marketing Team', 'marketing@contoso.com', 'Teams / Microsoft 365 group'),
			@('Reception Room', 'reception@contoso.com', 'room')) }
		'dlg-ac-member'          = { New-AcPreviewDialog 'Type-ahead - a member field' 'Member (person to add)' 'jo' @(
			@('John Doe', 'jdoe@contoso.com', ''),
			@('Joanna Klein', 'jklein@contoso.com', ''),
			@('Jordan Prima', 'jprima@contoso.com', ''),
			@('Johnson, Alex', 'ajohnson@contoso.com', ''),
			@('Job Applicants', 'jobs@contoso.com', 'shared mailbox')) }
		'dlg-ac-group'           = { New-AcPreviewDialog 'Type-ahead - a group field' 'Group (distribution list / Teams group)' 'sal' @(
			@('Sales Team', 'salesteam@contoso.com', 'Teams / Microsoft 365 group'),
			@('Sales', 'sales@contoso.com', 'distribution list'),
			@('Sales Managers', 'salesmgrs@contoso.com', 'mail-enabled security group'),
			@('Sally Ann Reyes', 'sreyes@contoso.com', '')) }
		'dlg-ac-aduser'          = {
			# AD username type-ahead: type a name OR a username; the dropdown shows both.
			$w = New-StyledDialog -Title 'Type-ahead - an AD user field' -Icon '&#xE721;' -BodyXaml @"
<StackPanel Margin="16" Width="380">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<TextBlock Text="AD user (name or username)" Style="{DynamicResource Dim}"/>
			<TextBox x:Name="AcField" Margin="0,6,0,0" Text="jsm"/>
			<Border Background="{DynamicResource CardBrush}" BorderBrush="{DynamicResource StrokeBrush}" BorderThickness="1" CornerRadius="8" Padding="3" Margin="0,4,0,0">
				<ListBox x:Name="AcList" Background="Transparent" BorderThickness="0"/>
			</Border>
		</StackPanel>
	</Border>
</StackPanel>
"@
			$list = $w.FindName('AcList')
			$sample = @(
				@('John Smith', 'jsmith', 'john.smith@contoso.com', $true),
				@('Jasmine Cole', 'jcole', 'jasmine.cole@contoso.com', $true),
				@('Joseph Smithson', 'jsmithson', 'joseph.smithson@contoso.com', $false),
				@('Jane Smart', 'jsmart', 'jane.smart@contoso.com', $true)
			)
			foreach ($r in $sample) { $it = New-Object System.Windows.Controls.ListBoxItem; $it.Content = New-ADUserRow $r[0] $r[1] $r[2] $r[3]; [void]$list.Items.Add($it) }
			$w
		}
		'dlg-show-information'   = { New-InformationDialog }
		'dlg-error'              = { New-ErrorDialog "Add-MailboxPermission: mailbox admin@contoso.com`nwas not found on the server." }
		'dlg-opcomplete'         = { New-OperationCompleteDialog }
		'dlg-warning'            = { New-WarningDialog "Turning on AutoExpandingArchive is irreversible - are you sure you'd like to continue?" }
		'dlg-updatecomplete'     = { New-UpdateCompleteDialog "Latest version already installed." }
		'dlg-modules'            = { New-ModulesMissingDialog "Microsoft.Graph`nExchangeOnlineManagement" }
		'dlg-notice-info'        = { New-NoticeDialog 'Already added' 'admin@contoso.com is already added to "Contoso Ltd".' 'Info' }
		'dlg-added-clean'        = { New-NoticeDialog 'Added' 'rklor@contoso.com was added to the shared mailbox "utilities@contoso.com".' 'Info' }
		'dlg-added-mismatch'     = { New-NoticeDialog 'Added' "jane@contoso.com was added to the Teams / Microsoft 365 group `"team@contoso.com`".`n`nHeads up: you used the distribution list script, but `"team@contoso.com`" is actually a Teams / Microsoft 365 group - jane@contoso.com was still added to it." 'Info' }
		'dlg-notice-warn'        = { New-NoticeDialog 'Wrong script for this target' "'sales@contoso.com' is a distribution list, not a mailbox.`n`nUse the 'Add-DistributionListMember' script for it instead." 'Warn' }
		'dlg-notice-summary'     = { New-NoticeDialog 'Add complete' "sales@contoso.com (shared mailbox): 5 added, 1 already there`nContoso Team (Teams / Microsoft 365 group): 5 added`ndl@contoso.com (distribution list): 4 added, 1 failed" 'Warn' }
		'dlg-paste'              = {
			$d = New-PasteMembersDialog -TargetPrefill "sales@contoso.com`nContoso Team"
			# Fake a "Load people from a mailbox or group..." result so the row + review note + rights warning are visible
			# in the screenshot. No tenant is contacted - this just fills the text controls.
			try {
				$ci = $d.FindName('CopyFromInput'); if ($ci) { $ci.Text = 'helpdesk@contoso.com' }
				$pi = $d.FindName('PasteInput'); if ($pi) { $pi.Text = "amy@contoso.com    (Full Access + Send As)`r`nben@contoso.com    (Full Access)`r`ncara@contoso.com    (Send As)" }
				$cn = $d.FindName('CopyFromNote'); if ($cn) { $cn.Text = 'Loaded 3 of 5 people from the shared mailbox "helpdesk@contoso.com". 2 not loaded (1 outside your tenant''s domains; 1 sign-in is disabled). Nothing has been changed yet - review the list, then press Add All.'; $cn.Visibility = 'Visible' }
				$ex = $d.FindName('CopyNotLoaded'); $eb = $d.FindName('CopyNotLoadedBody')
				if ($ex -and $eb) { $eb.Text = "outside your tenant's domains (1): ivan@partner.co`r`nsign-in is disabled (1): olduser@contoso.com"; $ex.Header = 'Not loaded (2)'; $ex.Visibility = 'Visible' }
				$rw = $d.FindName('RightsWarning')
				if ($rw) { $rw.Text = 'Add All gives EVERYONE in this list Full Access + Send As + Outlook auto-mapping on each shared mailbox target, even people who had only one of these at the source (see each line). Distribution lists and Microsoft 365 groups just get them as members. 2 of these people had only one of these at the source and will get both.'; $rw.Visibility = 'Visible' }
			} catch {}
			$d
		}
		'dlg-confirm'            = { New-ConfirmDialog 'Forget tenant' 'Forget "Contoso Ltd" (admin@contoso.com)? This removes it from the saved list.' }
		'dlg-confirm-external'   = { New-ConfirmDialog 'External addresses found' "3 addresses aren't in your tenant's domains:`n`n  amy@gmail.com`n  ben@outlook.com`n  cara@partner.co`n`nBring them in so they can be added? Distribution lists get a mail contact; Teams / Microsoft 365 groups get a guest invite; shared mailboxes can't take external addresses, so those are skipped.`n`nYes = bring them in & add.  No = skip the external ones." '&#xEA88;' }
	}

	$script:Window.Add_ContentRendered({
		try {
			$outDir = $env:SP_SHOT
			New-Item -ItemType Directory -Path $outDir -Force | Out-Null
			Write-Host "Example activity entry" -ForegroundColor Cyan
			Write-Host "Example warning entry" -ForegroundColor Red
			# sample tenants so the switcher renders populated
			$script:Tenants.Clear()
			$script:Tenants.Add([pscustomobject]@{ name = 'Contoso Ltd'; account = 'admin@contoso.com'; tenantId = '00000000-0000-0000-0000-000000000001'; lastUsed = (Get-Date).ToString('o') })
			$script:Tenants.Add([pscustomobject]@{ name = 'Fabrikam Inc'; account = 'admin@fabrikam.com'; tenantId = '00000000-0000-0000-0000-000000000002'; lastUsed = '' })
			$script:ActiveTenant = $script:Tenants[0]
			Update-TenantCombo
			Set-SignState $true 'Connected to Contoso Ltd as admin@contoso.com'
			foreach ($themeName in @('Dark', 'Light')) {
				Apply-Theme $themeName
				$script:Window.UpdateLayout()
				$script:Window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
				Save-VisualShot $script:UI.RootBorder (Join-Path $outDir "main-$themeName.png")
				Set-LogExpanded $true
				$script:Window.UpdateLayout()
				$script:Window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
				Save-VisualShot $script:UI.RootBorder (Join-Path $outDir "main-log-$themeName.png")
				Set-LogExpanded $false
				foreach ($key in $script:ShotBuilders.Keys) {
					$dlg = & $script:ShotBuilders[$key]
					$dlg.WindowStartupLocation = 'Manual'
					$dlg.Left = 40; $dlg.Top = 40
					$dlg.ShowActivated = $false
					$dlg.Show()
					$dlg.UpdateLayout()
					$dlg.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
					Save-VisualShot $dlg.Content (Join-Path $outDir "$key-$themeName.png")
					$dlg.Close()
				}
			}
			Apply-Theme 'Dark'
		} catch {
			Set-Content -Path (Join-Path $env:SP_SHOT 'error.txt') -Value ($_ | Out-String)
		}
		$script:Window.Close()
	})
}

# ---- automation hook (dot-sources a script into app scope; used by self-tests) ------
if ($env:SP_TEST -and (Test-Path -LiteralPath $env:SP_TEST)) {
	. $env:SP_TEST
}

# On first launch, prompt to install the required modules if they're missing (after
# the window is visible). Guarded off during screenshot/self-test runs.
if (-not $env:SP_SHOT -and -not $env:SP_TEST) {
	$script:ModulesCheckedAtStartup = $false
	$script:Window.Add_ContentRendered({
		if ($script:ModulesCheckedAtStartup) { return }
		$script:ModulesCheckedAtStartup = $true
		$modDlgShown = $false
		try { $modDlgShown = [bool](Initialize-ModulePins) } catch {}   # offer switch/install if needed; $true if it showed a dialog
		if (-not $modDlgShown) { try { Confirm-ModulesAtStartup } catch {} }   # skip the old missing-modules dialog if we already showed one
	})
}

# Seed the Logs drawer with the tail of the combined log so it shows earlier sessions too (v3.4.19).
if (-not $env:SP_SHOT -and -not $env:SP_TEST) { try { Initialize-SpsLogDrawer } catch {} }

# Show MainWindow
[void]$script:Window.ShowDialog()
