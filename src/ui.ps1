# Script-Package - shared UI framework (WPF, BatchAV Studio design system)

# Styles.xaml is copied unchanged from BatchAV Studio; this small dictionary adds
# the one control that project never used (DatePicker), themed to match. It gets
# merged into the style dictionary at startup.
$script:ExtraStylesXaml = @'
<ResourceDictionary
	xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
	xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">

	<!-- Multiline text areas: same look as the shared TextBox style, but the content
		 host stretches from the top instead of vertically centering -->
	<Style x:Key="TextArea" TargetType="TextBox">
		<Setter Property="Background" Value="{DynamicResource InputBrush}"/>
		<Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
		<Setter Property="BorderBrush" Value="{DynamicResource StrokeBrush}"/>
		<Setter Property="CaretBrush" Value="{DynamicResource AccentBrush}"/>
		<Setter Property="SelectionBrush" Value="{DynamicResource SelectionBrush}"/>
		<Setter Property="FontFamily" Value="{DynamicResource UiFont}"/>
		<Setter Property="FontSize" Value="13"/>
		<Setter Property="Padding" Value="9,6"/>
		<Setter Property="AcceptsReturn" Value="True"/>
		<Setter Property="TextWrapping" Value="Wrap"/>
		<Setter Property="VerticalScrollBarVisibility" Value="Auto"/>
		<Setter Property="Template">
			<Setter.Value>
				<ControlTemplate TargetType="TextBox">
					<Border x:Name="Bd" CornerRadius="8" Background="{TemplateBinding Background}"
							BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
						<ScrollViewer x:Name="PART_ContentHost" Focusable="False"
									  HorizontalScrollBarVisibility="Hidden"
									  VerticalScrollBarVisibility="{TemplateBinding VerticalScrollBarVisibility}"/>
					</Border>
					<ControlTemplate.Triggers>
						<Trigger Property="IsMouseOver" Value="True">
							<Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource TextFaintBrush}"/>
						</Trigger>
						<Trigger Property="IsKeyboardFocused" Value="True">
							<Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource AccentBrush}"/>
						</Trigger>
						<Trigger Property="IsEnabled" Value="False">
							<Setter Property="Opacity" Value="0.5"/>
						</Trigger>
					</ControlTemplate.Triggers>
				</ControlTemplate>
			</Setter.Value>
		</Setter>
	</Style>

	<Style TargetType="{x:Type DatePickerTextBox}">
		<Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
		<Setter Property="CaretBrush" Value="{DynamicResource TextBrush}"/>
		<Setter Property="Background" Value="Transparent"/>
		<Setter Property="FontFamily" Value="{DynamicResource UiFont}"/>
		<Setter Property="FontSize" Value="13"/>
		<Setter Property="Template">
			<Setter.Value>
				<ControlTemplate TargetType="{x:Type DatePickerTextBox}">
					<Grid Background="Transparent">
						<ContentControl x:Name="PART_Watermark" Focusable="False" IsHitTestVisible="False" Opacity="0"/>
						<ScrollViewer x:Name="PART_ContentHost" Background="Transparent" BorderThickness="0"
									  HorizontalScrollBarVisibility="Hidden" VerticalScrollBarVisibility="Hidden"
									  VerticalAlignment="Center"/>
					</Grid>
				</ControlTemplate>
			</Setter.Value>
		</Setter>
	</Style>

	<Style TargetType="{x:Type DatePicker}">
		<Setter Property="Foreground" Value="{DynamicResource TextBrush}"/>
		<Setter Property="MinHeight" Value="30"/>
		<Setter Property="Template">
			<Setter.Value>
				<ControlTemplate TargetType="{x:Type DatePicker}">
					<Border x:Name="Bd" Background="{DynamicResource InputBrush}"
							BorderBrush="{DynamicResource StrokeBrush}" BorderThickness="1" CornerRadius="8">
						<Grid x:Name="PART_Root">
							<Grid.ColumnDefinitions>
								<ColumnDefinition Width="*"/>
								<ColumnDefinition Width="Auto"/>
							</Grid.ColumnDefinitions>
							<DatePickerTextBox x:Name="PART_TextBox" Grid.Column="0" Margin="9,0,0,0"
											   VerticalAlignment="Center"/>
							<Button x:Name="PART_Button" Grid.Column="1" Focusable="False" Cursor="Hand">
								<Button.Template>
									<ControlTemplate TargetType="Button">
										<Border Background="Transparent" Padding="9,0,10,0">
											<TextBlock Text="&#xE35E;" FontFamily="{DynamicResource IconFont}" FontSize="13"
													   Foreground="{DynamicResource TextDimBrush}" VerticalAlignment="Center"/>
										</Border>
									</ControlTemplate>
								</Button.Template>
							</Button>
							<Popup x:Name="PART_Popup" AllowsTransparency="True" Placement="Bottom"
								   PlacementTarget="{Binding ElementName=PART_TextBox}" StaysOpen="False"/>
						</Grid>
					</Border>
					<ControlTemplate.Triggers>
						<Trigger Property="IsEnabled" Value="False">
							<Setter TargetName="Bd" Property="Opacity" Value="0.55"/>
						</Trigger>
					</ControlTemplate.Triggers>
				</ControlTemplate>
			</Setter.Value>
		</Setter>
	</Style>
</ResourceDictionary>
'@

function Read-XamlString([string]$Xaml) {
	$sr = [System.IO.StringReader]::new($Xaml)
	$xr = [System.Xml.XmlReader]::Create($sr)
	try { return [System.Windows.Markup.XamlReader]::Load($xr) } finally { $xr.Close() }
}

function Read-XamlFile([string]$Path) {
	$xml = [System.Xml.XmlReader]::Create($Path)
	try { return [System.Windows.Markup.XamlReader]::Load($xml) } finally { $xml.Close() }
}

# Load an image WITHOUT keeping the file open. A plain BitmapImage(uri) holds a
# lock on the file, which makes the installer's file-replace fail during an
# in-app update ("being used by another process"). OnLoad reads it fully into
# memory and releases the handle, so updates work while the app is running.
function New-ImageSource([string]$Path) {
	$bi = [System.Windows.Media.Imaging.BitmapImage]::new()
	$bi.BeginInit()
	$bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
	$bi.UriSource = [Uri]$Path
	$bi.EndInit()
	$bi.Freeze()
	return $bi
}

# Builds a styled dialog window: dark custom title bar + close button, the merged
# style dictionary in ITS OWN Resources (DynamicResource lookups fail otherwise),
# and the caller's body XAML as content. SizeToContent, non-resizable, modal-ready.
function New-StyledDialog {
	param(
		[string]$Title,
		[string]$BodyXaml,
		[string]$Icon = '&#xE54E;',
		[object]$Owner,
		[string]$HelpKey
	)
	# Which script's plain-language help the (i) button shows. Defaults to the (unescaped) title,
	# which for most script windows is the script name - so help wires up automatically.
	$hkey = if ($PSBoundParameters.ContainsKey('HelpKey')) { $HelpKey } else { [string]$Title }
	# The title is plain text dropped into XAML attributes - escape &, <, >, " so a title like
	# "Create AD & Email accounts" can't break the parse. ($Icon is a glyph entity - left as-is.)
	$Title = [System.Security.SecurityElement]::Escape([string]$Title)
	$xaml = @"
<Window
	xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
	xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
	Title="$Title" SizeToContent="WidthAndHeight" ResizeMode="NoResize"
	WindowStartupLocation="CenterOwner" Background="Transparent"
	WindowStyle="None" ShowInTaskbar="False"
	TextOptions.TextFormattingMode="Ideal" UseLayoutRounding="True">
	<WindowChrome.WindowChrome>
		<WindowChrome CaptionHeight="42" ResizeBorderThickness="4" CornerRadius="0"
					  GlassFrameThickness="1" UseAeroCaptionButtons="False"/>
	</WindowChrome.WindowChrome>
	<Border Background="{DynamicResource BgBrush}">
		<Grid>
			<Grid.RowDefinitions>
				<RowDefinition Height="42"/>
				<RowDefinition Height="Auto"/>
				<RowDefinition Height="Auto"/>
			</Grid.RowDefinitions>
			<Border Grid.Row="0" Background="{DynamicResource PanelBrush}"
					BorderBrush="{DynamicResource StrokeSoftBrush}" BorderThickness="0,0,0,1">
				<Grid>
					<StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="14,0,120,0">
						<Border Width="22" Height="22" CornerRadius="6" Background="{DynamicResource AccentBrush}">
							<TextBlock Text="$Icon" FontFamily="{DynamicResource IconFont}" FontSize="11"
									   Foreground="{DynamicResource OnAccentBrush}"
									   HorizontalAlignment="Center" VerticalAlignment="Center"/>
						</Border>
						<TextBlock x:Name="DlgTitleText" Text="$Title" Margin="9,0,0,0" VerticalAlignment="Center"
								   FontFamily="{DynamicResource UiFont}" FontSize="13" FontWeight="SemiBold"
								   Foreground="{DynamicResource TextBrush}"/>
					</StackPanel>
					<StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
						<Button x:Name="DlgHelpBtn" Style="{DynamicResource TitleBtn}" Content="&#xEA88;"
								Height="34" FontSize="17" Foreground="{DynamicResource AccentBrush}" Visibility="Collapsed" ToolTip="What this does / how to use it"
								WindowChrome.IsHitTestVisibleInChrome="True"/>
						<Button x:Name="DlgCloseBtn" Style="{DynamicResource TitleBtnClose}" Content="&#xE6D3;"
								Height="34" WindowChrome.IsHitTestVisibleInChrome="True"/>
					</StackPanel>
				</Grid>
			</Border>
			<Grid Grid.Row="2">
				<ScrollViewer x:Name="DlgBodyHost" Focusable="False" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
$BodyXaml
				</ScrollViewer>
			</Grid>
			<Border Grid.Row="1" x:Name="DlgSearchStatusPanel" Background="{DynamicResource PanelBrush}"
					BorderBrush="{DynamicResource StrokeSoftBrush}" BorderThickness="0,0,0,1" Padding="16,7" Visibility="Collapsed">
				<StackPanel Orientation="Horizontal" VerticalAlignment="Center">
					<TextBlock x:Name="DlgSearchStatusIcon" Text="&#xEFD7;" FontFamily="{DynamicResource IconFont}" FontSize="13"
							   Foreground="{DynamicResource TextFaintBrush}" VerticalAlignment="Center"/>
					<TextBlock x:Name="DlgSearchStatusLabel" Style="{DynamicResource Small}" Margin="5,0,0,0" VerticalAlignment="Center"/>
					<Border x:Name="DlgSearchStatusBar" Width="64" Height="3" Margin="9,1,0,0" CornerRadius="2" ClipToBounds="True"
							Background="{DynamicResource StrokeSoftBrush}" VerticalAlignment="Center" Visibility="Collapsed">
						<Border Width="26" Height="3" CornerRadius="2" HorizontalAlignment="Left" Background="{DynamicResource AccentBrush}">
							<Border.RenderTransform><TranslateTransform x:Name="DlgSearchStatusBarTT"/></Border.RenderTransform>
						</Border>
					</Border>
				</StackPanel>
			</Border>
		</Grid>
	</Border>
</Window>
"@
	$win = Read-XamlString $xaml
	[void]$win.Resources.MergedDictionaries.Add($script:StyleDict)
	$win.FindName('DlgCloseBtn').Add_Click({ param($s, $e) [System.Windows.Window]::GetWindow($s).Close() })
	if ($script:ScriptHelp -and $script:ScriptHelp.ContainsKey($hkey)) {
		$hb = $win.FindName('DlgHelpBtn'); $hb.Tag = $hkey; $hb.Visibility = 'Visible'
		$hb.Add_Click({ param($s, $e) Show-ScriptHelp ([string]$s.Tag) })
	}
	$ownerWin = if ($Owner) { $Owner } elseif ($script:Window -and $script:Window.IsVisible) { $script:Window } else { $null }
	if ($ownerWin) { $win.Owner = $ownerWin }
	# B3: one place that positions EVERY dialog this factory builds clear of the main window's progress
	# strip and caps its scroll height. SourceInitialized runs after the caller filled the body and before
	# it is drawn. Fails open (Set-SpsDialogPlacement swallows its own errors), so a dialog always shows.
	$win.Add_SourceInitialized({ Set-SpsDialogPlacement $win }.GetNewClosure())
	return $win
}

# ---- B3: keep every SPS dialog off the main window's progress strip ------------------------------
# PURE helpers (DIP numbers only; no WPF), so the tests drive them directly. Rects are hashtables
# @{ Left; Top; Width; Height }; OwnerCenter is @{ X; Y }.
function Convert-PxToDip([double]$Px, [double]$Scale) {
	if ($Scale -le 0) { return $Px }
	return $Px / $Scale
}
# Decide where a child dialog (W x H) should sit so it never covers the keep-out (the bar grown by Gap).
# Returns @{ Left; Top; Height (0 = natural) ; Scroll ; Reason }. Reason: Clear | Above | Below | NoRoom.
function Get-SpsDialogPlacement {
	param($Work, $Bar, $OwnerCenter, [double]$W, [double]$H, [double]$Gap = 8, [double]$MinBand = 240)
	$wl = [double]$Work.Left; $wt = [double]$Work.Top
	$wr = $wl + [double]$Work.Width; $wb = $wt + [double]$Work.Height
	# default: centre on the owner, clamped inside the work area
	$defLeft = [double]$OwnerCenter.X - $W / 2.0
	$defLeft = [Math]::Max($wl, [Math]::Min($defLeft, $wr - $W))
	$defTop = [double]$OwnerCenter.Y - $H / 2.0
	$defTop = [Math]::Max($wt, [Math]::Min($defTop, $wb - $H))
	$res = @{ Left = $defLeft; Top = $defTop; Height = 0.0; Scroll = $false; Reason = 'Clear' }
	if (-not $Bar) { return $res }
	$bl = [double]$Bar.Left; $bt = [double]$Bar.Top
	$br = $bl + [double]$Bar.Width; $bb = $bt + [double]$Bar.Height
	# keep-out = the bar grown by Gap, its bottom clamped into the work area
	$keepTop = $bt - $Gap
	$keepBottom = [Math]::Min($bb + $Gap, $wb)
	$keepLeft = $bl - $Gap
	$keepRight = $br + $Gap
	# only a child that overlaps the keep-out horizontally has to dodge it vertically
	$overlapH = ($defLeft -lt $keepRight) -and (($defLeft + $W) -gt $keepLeft)
	if (-not $overlapH) { return $res }
	$bandAbove = $keepTop - $wt
	$bandBelow = $wb - $keepBottom
	$useBelow = ($bandAbove -lt $MinBand) -and ($bandBelow -gt $bandAbove)
	$band = if ($useBelow) { $bandBelow } else { $bandAbove }
	if ($band -lt 120) { $res.Reason = 'NoRoom'; return $res }   # too small to usefully move - keep default
	if ($useBelow) {
		$regionTop = $keepBottom; $regionBottom = $wb; $res.Reason = 'Below'
	} else {
		$regionTop = $wt; $regionBottom = $keepTop; $res.Reason = 'Above'
	}
	$res.Left = $defLeft   # horizontal stays centred-on-owner (already clamped)
	if ($H -gt $band) {
		$res.Height = $band; $res.Scroll = $true; $res.Top = $regionTop
	} else {
		$top = [double]$OwnerCenter.Y - $H / 2.0
		$top = [Math]::Max($regionTop, [Math]::Min($top, $regionBottom - $H))
		$res.Top = $top
	}
	return $res
}
# Shrink + move the MAIN window into the work area, lowering MinW/MinH only as far as needed (MinH floored
# at 420). Returns @{ Left; Top; Width; Height; MinW; MinH }.
function Get-SpsMainFit {
	param([double]$Left, [double]$Top, [double]$W, [double]$H, [double]$MinW, [double]$MinH, $Work)
	$wl = [double]$Work.Left; $wt = [double]$Work.Top
	$ww = [double]$Work.Width; $wh = [double]$Work.Height
	$newW = [Math]::Min($W, $ww)
	$newH = [Math]::Min($H, $wh)
	$newMinW = [Math]::Min($MinW, $ww)
	$newMinH = [Math]::Max(420.0, [Math]::Min($MinH, $wh))
	$newLeft = [Math]::Max($wl, [Math]::Min($Left, $wl + $ww - $newW))
	$newTop = [Math]::Max($wt, [Math]::Min($Top, $wt + $wh - $newH))
	return @{ Left = $newLeft; Top = $newTop; Width = $newW; Height = $newH; MinW = $newMinW; MinH = $newMinH }
}
# The work area (DIP) of the monitor holding the main window's status strip; falls back to the primary
# work area. System.Windows.Forms is loaded lazily, only here and in Set-SpsDialogPlacement.
function Get-SpsWorkArea($Main) {
	try {
		Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
		$h = (New-Object System.Windows.Interop.WindowInteropHelper $Main).Handle
		$scr = [System.Windows.Forms.Screen]::FromHandle($h)
		$wa = $scr.WorkingArea
		$src = [System.Windows.PresentationSource]::FromVisual($Main)
		$m = if ($src) { $src.CompositionTarget.TransformFromDevice } else { $null }
		$sx = if ($m) { [double]$m.M11 } else { 1.0 }
		$sy = if ($m) { [double]$m.M22 } else { 1.0 }
		return @{ Left = ($wa.Left * $sx); Top = ($wa.Top * $sy); Width = ($wa.Width * $sx); Height = ($wa.Height * $sy) }
	} catch {
		$wa = [System.Windows.SystemParameters]::WorkArea
		return @{ Left = [double]$wa.Left; Top = [double]$wa.Top; Width = [double]$wa.Width; Height = [double]$wa.Height }
	}
}
# PURE: the body MaxHeight that keeps the window bottom at/above CapBottom. Floored at 80 so a tiny band
# still leaves a usable (scrolling) body. Tested directly.
function Get-SpsBodyCap([double]$CapBottom, [double]$Top, [double]$Chrome) {
	$m = $CapBottom - $Top - $Chrome
	if ($m -lt 80) { $m = 80.0 }
	return $m
}
# The window's non-body chrome height (title bar + the search line + margins). Once the window is laid out
# use the REAL measured value (window height - body height); before first layout fall back to 42 plus the
# search panel's height when it is already visible. Never throws (fails open to 42).
function Get-SpsDialogChrome($Win) {
	try {
		$bh = $Win.FindName('DlgBodyHost')
		$wh = [double]$Win.ActualHeight
		$bhh = if ($bh) { [double]$bh.ActualHeight } else { 0.0 }
		if ($wh -gt 0 -and $bhh -gt 0 -and $wh -gt $bhh) { return ($wh - $bhh) }
	} catch {}
	$c = 42.0
	try { $sp = $Win.FindName('DlgSearchStatusPanel'); if ($sp -and "$($sp.Visibility)" -eq 'Visible') { $c += [double]$sp.ActualHeight } } catch {}
	return $c
}
# WRAPPER: read the real window + monitor (or a test -Context), run the pure math, set Left/Top + the body
# scroll cap. Fails open: any throw is caught, logged once as a fixed line + the exception type (no title
# or body text), and the dialog still shows. With -Context it skips the live gates and uses the context.
function Set-SpsDialogPlacement($Win, [hashtable]$Context = $null) {
	$log = { param($m) try { Write-Host $m } catch {} }
	try {
		if ($Context) {
			if ($Context.Log) { $log = $Context.Log }
			$work = $Context.Work; $bar = $Context.Bar; $owner = $Context.OwnerCenter
		} else {
			if ($env:SP_SHOT -or $env:SP_TEST) { return }
			$main = $script:Window
			if (-not $main -or -not $main.IsVisible -or $main.WindowState -eq [System.Windows.WindowState]::Minimized) { return }
			$work = Get-SpsWorkArea $main
			$strip = $null; try { $strip = $script:UI.StatusStrip } catch {}
			if (-not $strip) { return }
			$tl = $strip.PointToScreen([System.Windows.Point]::new(0, 0))
			$src = [System.Windows.PresentationSource]::FromVisual($main)
			$mx = if ($src) { [double]$src.CompositionTarget.TransformFromDevice.M11 } else { 1.0 }
			$my = if ($src) { [double]$src.CompositionTarget.TransformFromDevice.M22 } else { 1.0 }
			$bar = @{ Left = ($tl.X * $mx); Top = ($tl.Y * $my); Width = ([double]$strip.ActualWidth); Height = ([double]$strip.ActualHeight) }
			$owner = @{ X = ([double]$main.Left + [double]$main.ActualWidth / 2.0); Y = ([double]$main.Top + [double]$main.ActualHeight / 2.0) }
		}
		# measure the dialog (or take W/H from the context)
		if ($Context -and $Context.ContainsKey('W') -and $Context.ContainsKey('H')) {
			$W = [double]$Context.W; $H = [double]$Context.H
		} else {
			$content = $Win.Content
			try { $content.Measure([System.Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity)) } catch {}
			$ds = $content.DesiredSize
			$W = [double]$ds.Width; $H = [double]$ds.Height
		}
		$p = Get-SpsDialogPlacement -Work $work -Bar $bar -OwnerCenter $owner -W $W -H $H
		$Win.WindowStartupLocation = 'Manual'   # WPF coerces the string; keeps this path free of WPF types so tests can drive it
		$Win.Left = $p.Left
		$Win.Top = $p.Top
		$keepTop = [double]$bar.Top - 8.0
		$workTop = [double]$work.Top
		$capBottom = if ($p.Reason -eq 'Below') { ([double]$work.Top + [double]$work.Height) } else { $keepTop }

		if ($p.Reason -eq 'NoRoom') {
			# Too small to keep the dialog clear of the strip: keep the default (centred) placement, set no
			# cap, attach no correction/re-apply. Say so once per session (a flag, kept in the Context when testing).
			$already = if ($Context) { [bool]$Context['NoRoomLogged'] } else { [bool]$script:SpsNoRoomLogged }
			if (-not $already) {
				& $log 'This screen is too small to keep this window clear of the progress bar.'
				if ($Context) { $Context['NoRoomLogged'] = $true } else { $script:SpsNoRoomLogged = $true }
			}
			return
		}

		# Cap the body from the REAL chrome so a dialog that grows after opening (e.g. a search line appears)
		# scrolls instead of covering the strip.
		$bodyHost = $Win.FindName('DlgBodyHost')
		if ($bodyHost) { $bodyHost.MaxHeight = Get-SpsBodyCap $capBottom $Win.Top (Get-SpsDialogChrome $Win) }

		# Re-apply the cap whenever the search line shows/hides (its height changes the chrome). Measures the
		# real chrome each time; nudges Top up by one clamped step only if the window would dip past the strip
		# (never when placed Below). Fails open.
		$reapply = {
			try {
				# IsVisibleChanged fires as soon as Visibility flips, BEFORE WPF lays the search line out, so the
				# measured heights would still be the old ones. Force a layout pass first so Win.ActualHeight and
				# the body height include the line. Its own try/catch: if UpdateLayout is missing (fake window) or
				# throws, carry on with whatever Get-SpsDialogChrome can read - never fall into the outer catch.
				try { $Win.UpdateLayout() } catch {}
				$bh = $Win.FindName('DlgBodyHost')
				if (-not $bh) { return }
				$chrome = Get-SpsDialogChrome $Win
				$cap = Get-SpsBodyCap $capBottom $Win.Top $chrome
				$bh.MaxHeight = $cap
				if ($p.Reason -ne 'Below') {
					$bottom = [double]$Win.Top + $chrome + $cap
					if ($bottom -gt $keepTop) { $Win.Top = [Math]::Max($workTop, $keepTop - $chrome - $cap) }
				}
			} catch { & $log ('Dialog placement skipped (' + $_.Exception.GetType().Name + ').') }
		}.GetNewClosure()

		if ($Context) {
			$Context['Reapply'] = $reapply   # the test drives the re-apply (no real IsVisibleChanged event fires)
		} else {
			# Attach exactly once per dialog (a second Set-SpsDialogPlacement call must not add a second handler).
			# Mark the window itself (a key in its Resources, like AcReg) rather than a script-level hash set
			# keyed by GetHashCode(), so a hash collision between two live windows can never skip one's handlers.
			$firstPlace = $false
			try { if (-not $Win.Resources.Contains('SpsPlaced')) { $Win.Resources['SpsPlaced'] = $true; $firstPlace = $true } } catch { $firstPlace = $true }
			if ($firstPlace) {
				try { $sp = $Win.FindName('DlgSearchStatusPanel'); if ($sp) { $sp.Add_IsVisibleChanged({ & $reapply }.GetNewClosure()) } } catch {}
				$Win.Add_ContentRendered({
					try {
						$chrome = Get-SpsDialogChrome $Win
						$bh = $Win.FindName('DlgBodyHost')
						if (($Win.Top + $Win.ActualHeight) -gt $capBottom) {
							if ($p.Reason -ne 'Below') {
								$newTop = [Math]::Max($workTop, $keepTop - $Win.ActualHeight)
								$Win.Top = $newTop
								if ($bh) { $bh.MaxHeight = Get-SpsBodyCap $keepTop $newTop $chrome }
							} elseif ($bh) {
								$bh.MaxHeight = Get-SpsBodyCap $capBottom $Win.Top $chrome
							}
						}
					} catch { & $log ('Dialog placement skipped (' + $_.Exception.GetType().Name + ').') }
				}.GetNewClosure())
			}
		}
	} catch {
		& $log ('Dialog placement skipped (' + $_.Exception.GetType().Name + ').')
	}
}

function Set-DialogTitle($Win, [string]$Text) {
	$Win.Title = $Text
	$t = $Win.FindName('DlgTitleText')
	if ($t) { $t.Text = $Text }
}

# Show the plain-language help for a script (from $script:ScriptHelp) in a small scrollable dialog:
# a short "what it does", numbered how-to steps, and an optional tip. Opened by the (i) button on the
# home tiles and in the script windows. Falls back to the catalog description when no help is written.
function Show-ScriptHelp([string]$Name) {
	$w = New-ScriptHelpDialog $Name
	[void]$w.ShowDialog()
}
function New-ScriptHelpDialog([string]$Name) {
	$h = $null
	if ($script:ScriptHelp) { $h = $script:ScriptHelp[$Name] }
	$meta = $null
	if ($script:ScriptCatalog) { $meta = $script:ScriptCatalog | Where-Object { $_.Name -eq $Name } | Select-Object -First 1 }
	$display = if ($meta -and $meta.Display) { $meta.Display } elseif ($meta) { $meta.Name } else { $Name }
	if (-not $h) { $h = @{ What = $(if ($meta) { $meta.Desc } else { 'No description available.' }); Steps = @(); Tip = '' } }

	$win = New-StyledDialog -Title "How to use $display" -Icon '&#xEA88;' -HelpKey '__none__' -BodyXaml @'
<ScrollViewer xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
              xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
              MaxHeight="470" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
  <StackPanel x:Name="HelpBody" Margin="18" Width="440"/>
</ScrollViewer>
'@
	$panel = $win.FindName('HelpBody')
	$uiFont = $script:StyleDict['UiFont']

	$addHeading = {
		param($text)
		$tb = New-Object System.Windows.Controls.TextBlock
		$tb.Text = $text; $tb.FontFamily = $uiFont; $tb.FontSize = 11; $tb.FontWeight = 'SemiBold'; $tb.Margin = '0,16,0,6'
		$tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextDimBrush')
		[void]$panel.Children.Add($tb)
	}
	$addPara = {
		param($text, $size = 13)
		$tb = New-Object System.Windows.Controls.TextBlock
		$tb.Text = $text; $tb.TextWrapping = 'Wrap'; $tb.FontFamily = $uiFont; $tb.FontSize = $size; $tb.LineHeight = 19
		$tb.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextBrush')
		[void]$panel.Children.Add($tb)
	}
	$addStep = {
		param($num, $text)
		$g = New-Object System.Windows.Controls.Grid; $g.Margin = '0,7,0,0'
		$c0 = New-Object System.Windows.Controls.ColumnDefinition; $c0.Width = [System.Windows.GridLength]::Auto
		$c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(1, 'Star')
		$g.ColumnDefinitions.Add($c0); $g.ColumnDefinitions.Add($c1)
		$n = New-Object System.Windows.Controls.TextBlock
		$n.Text = "$num."; $n.Margin = '0,0,9,0'; $n.FontSize = 12.5; $n.FontWeight = 'SemiBold'; $n.MinWidth = 15
		$n.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'AccentBrush')
		$t = New-Object System.Windows.Controls.TextBlock
		$t.Text = $text; $t.TextWrapping = 'Wrap'; $t.FontSize = 12.5; $t.LineHeight = 18; $t.FontFamily = $uiFont
		$t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextBrush')
		[System.Windows.Controls.Grid]::SetColumn($t, 1)
		[void]$g.Children.Add($n); [void]$g.Children.Add($t)
		[void]$panel.Children.Add($g)
	}

	& $addPara ([string]$h.What)
	$steps = @($h.Steps)
	if ($steps.Count) {
		& $addHeading 'How to use'
		for ($i = 0; $i -lt $steps.Count; $i++) { & $addStep ($i + 1) ([string]$steps[$i]) }
	}
	if ("$($h.Tip)".Trim()) {
		$b = New-Object System.Windows.Controls.Border
		$b.Margin = '0,16,0,0'; $b.Padding = '11,9'; $b.CornerRadius = '6'
		$b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'AccentSoftBrush')
		$t = New-Object System.Windows.Controls.TextBlock
		$t.Text = "Tip: $($h.Tip)"; $t.TextWrapping = 'Wrap'; $t.FontSize = 12; $t.LineHeight = 17; $t.FontFamily = $uiFont
		$t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextBrush')
		$b.Child = $t
		[void]$panel.Children.Add($b)
	}
	if ($meta -and $meta.SignIn) {
		$s = New-Object System.Windows.Controls.TextBlock
		$s.Text = 'Requires being signed in to a Microsoft tenant.'; $s.Margin = '0,14,0,0'; $s.TextWrapping = 'Wrap'
		$s.Style = $script:StyleDict['Small']
		[void]$panel.Children.Add($s)
	}
	return $win
}

# ---------------------------------------------------------------------------
# Recipient type-ahead: start typing a name in any email field and pick a match from the tenant.
# ---------------------------------------------------------------------------

# Short tag shown next to a suggestion. Empty for a normal user mailbox (so those just show
# name + email); a friendly label for anything else.
function Get-RecipientTypeLabel([string]$RecipientTypeDetails) {
	switch -Regex ($RecipientTypeDetails) {
		'SharedMailbox'                 { return 'shared mailbox' }
		'RoomMailbox'                   { return 'room' }
		'EquipmentMailbox'              { return 'equipment' }
		'SchedulingMailbox'             { return 'scheduling' }
		'GroupMailbox'                  { return 'Teams / Microsoft 365 group' }
		'DynamicDistributionGroup'      { return 'dynamic distribution list' }
		'MailUniversalSecurityGroup'    { return 'mail-enabled security group' }
		'RoomList'                      { return 'room list' }
		'MailUniversalDistributionGroup|MailNonUniversalGroup' { return 'distribution list' }
		'MailContact'                   { return 'contact' }
		'GuestMailUser'                 { return 'guest' }
		'MailUser'                      { return 'external / mail user' }
		'UserMailbox'                   { return '' }
		default                         { return '' }
	}
}
# Ranking bucket for a recipient type, used to float the field's relevant kind to the top.
function Get-RecipientBucket([string]$rtd) {
	if ($rtd -match 'GroupMailbox|Distribution|MailUniversal|MailNonUniversal|RoomList') { return 'Group' }
	if ($rtd -match 'Mailbox')  { return 'Mailbox' }
	return 'Other'
}

# Find recipients matching $Term for the type-ahead. Deliberately LIGHT so it never hangs the UI:
# no bulk preload - each lookup is a single, bounded, server-side query. Uses the fast REST cmdlet
# Get-EXORecipient (falls back to Get-Recipient -Anr). Needs >=2 characters. $Prefer
# ('User'/'Mailbox'/'Group'/'Any') only affects ordering - all types are still returned.
# Session cache so NARROWING a search (typing more letters, or backspacing within a prefix we
# already fetched) filters locally instead of calling Exchange again. The server filter is
# Name/Alias/PrimarySmtp -like 'term*', so every match for a longer term is a strict subset of
# the anchor term's matches - filtering the cached rows is exact, not an approximation. Only a
# COMPLETE result set (server returned fewer than the cap) becomes an anchor, so we never narrow
# from a truncated list and miss someone. Reset when the tenant changes.
$script:AcAnchorTerm = ''
$script:AcAnchorRows = @()
$script:AcAnchorTenant = ''

# Prefix-cache narrow: if $Term extends a previously-cached COMPLETE result for the same tenant,
# return those rows filtered locally (instant, no network). Otherwise $null (caller must fetch).
# Shared by the sync path and the background (async) path so both benefit from the cache.
function Get-AcCacheNarrow([string]$Term, [string]$Tid) {
	$ic = [System.StringComparison]::OrdinalIgnoreCase
	if ($script:AcAnchorTenant -eq $Tid -and $script:AcAnchorTerm -and $Term.StartsWith($script:AcAnchorTerm, $ic)) {
		return @($script:AcAnchorRows | Where-Object {
			$_.Name.StartsWith($Term, $ic) -or $_.Alias.StartsWith($Term, $ic) -or $_.Email.StartsWith($Term, $ic)
		})
	}
	return $null
}

# Project raw Get-EXORecipient/Get-Recipient objects into cache rows and update the prefix anchor
# (cache only a COMPLETE fetch - fewer rows than the cap - so later narrowing can't miss anyone).
function ConvertTo-AcRows($Raw, [string]$Term, [string]$Tid, [int]$Max) {
	$rows = @(foreach ($r in $Raw) {
		[pscustomobject]@{
			Name = "$($r.DisplayName)"; Email = "$($r.PrimarySmtpAddress)"; Alias = "$($r.Alias)"
			Rtd  = "$($r.RecipientTypeDetails)"; Label = Get-RecipientTypeLabel "$($r.RecipientTypeDetails)"
		}
	}) | Where-Object { $_.Email }
	$rows = @($rows)
	if (@($Raw).Count -lt $Max) { $script:AcAnchorTerm = $Term; $script:AcAnchorRows = $rows; $script:AcAnchorTenant = $Tid }
	else { $script:AcAnchorTerm = ''; $script:AcAnchorRows = @(); $script:AcAnchorTenant = '' }
	return $rows
}

# Rank (float the field's preferred kind up) + sort + trim cache rows into the final suggestion list.
function Format-AcMatches($Rows, [string]$Prefer, [int]$Max, [string]$Term = '') {
	$target = switch ($Prefer) { 'Group' { 'Group' } 'Mailbox' { 'Mailbox' } 'User' { 'Mailbox' } default { '' } }
	$ic = [System.StringComparison]::OrdinalIgnoreCase
	$out = foreach ($r in $Rows) {
		[pscustomobject]@{
			Name = $r.Name; Email = $r.Email; Label = $r.Label
			# A match on the NAME the user typed ranks above one that only matched by alias/email, so
			# the first result always starts with what was typed (not a stray alias/email match).
			NameRank = if ($Term -and "$($r.Name)".StartsWith($Term, $ic)) { 0 } else { 1 }
			Rank = if ($target -and (Get-RecipientBucket $r.Rtd) -eq $target) { 0 } else { 1 }
		}
	}
	return @($out | Sort-Object NameRank, Rank, Name | Select-Object -First $Max)
}

# The SYNCHRONOUS lookup (default path). Cache-narrow if possible, else one bounded server query
# on the UI thread. The background path (below) runs the same query on a worker runspace instead.
function Get-RecipientMatches([string]$Term, [string]$Prefer = 'Any', [int]$Max = 10) {
	$Term = "$Term".Trim()
	if ($Term.Length -lt 2) { return @() }
	# Never serve matches while a tenant switch is mid-flight or when we're not really signed in - a
	# leftover connection could otherwise return the PREVIOUS tenant's people. Return before any
	# Get-ConnectionInformation / cache read / Get-Recipient. (Test-SignedIn uses Get-MgContext, not EXO.)
	if ($script:TenantSwitching) { return @() }
	if (-not (Test-SignedIn)) { return @() }
	$conn = $null
	try { $conn = @(Get-ConnectionInformation -ErrorAction SilentlyContinue)[0] } catch { return @() }
	if (-not $conn) { return @() }   # no live EXO connection (empty live key) - refuse, same as a switch
	$tid = "$($conn.TenantId)"
	if (-not $tid) { return @() }
	$rows = Get-AcCacheNarrow $Term $tid
	if ($null -eq $rows) {
		$raw = @()
		try {
			if (Get-Command Get-EXORecipient -ErrorAction SilentlyContinue) {
				$safe = $Term -replace "'", "''"
				$filter = "Name -like '$safe*' -or Alias -like '$safe*' -or PrimarySmtpAddress -like '$safe*'"
				$raw = @(Get-EXORecipient -Filter $filter -Properties DisplayName, PrimarySmtpAddress, Alias, RecipientTypeDetails -ResultSize $Max -ErrorAction Stop)
			} else {
				$raw = @(Get-Recipient -Anr $Term -ResultSize $Max -ErrorAction Stop | Select-Object DisplayName, PrimarySmtpAddress, Alias, RecipientTypeDetails)
			}
		} catch { $raw = @() }
		$rows = ConvertTo-AcRows $raw $Term $tid $Max
	}
	return Format-AcMatches $rows $Prefer $Max $Term
}

# Would the NEXT lookup for $Term hit the network, or can it be served instantly from the prefix
# cache? Lets the dropdown skip the debounce for instant local narrowing, and only show the
# "Searching..." indicator when a real Exchange round-trip is coming. (Tenant isn't re-checked
# here - if it changed, Get-RecipientMatches re-fetches anyway; worst case we skip one indicator.)
# Defined as a top-level function so it reads the real $script: cache vars, not a closure's scope.
function Test-AcWouldQueryNetwork([string]$Term) {
	$Term = "$Term".Trim()
	if ($Term.Length -lt 2) { return $false }
	if (-not $script:AcAnchorTerm) { return $true }
	return -not $Term.StartsWith($script:AcAnchorTerm, [System.StringComparison]::OrdinalIgnoreCase)
}

# The field already holds a COMPLETE email address (e.g. the user pasted or finished typing one)?
# Then there's nothing to look up - suppress the dropdown so we don't pop it up just to show back
# the address that's already in the box (needs a dot in the domain, so "john@contoso" still searches).
function Test-AcIsCompleteEmail([string]$s) {
	return ("$s".Trim() -match '^[^@\s]+@[^@\s]+\.[^@\s]+$')
}

# One-time-per-tenant warm-up. The FIRST recipient lookup after signing in is slow (cold Exchange
# connection); a tiny priming query absorbs that cost once, so the user's first real search is
# fast. Tracked per tenant so it re-warms after a tenant switch. Top-level fns so they read the
# real $script scope (not a closure's).
$script:AcWarmedTenant = ''
function Test-AcNeedsWarmup {
	$conn = $null
	try { $conn = @(Get-ConnectionInformation -ErrorAction SilentlyContinue)[0] } catch { return $false }
	if (-not $conn) { return $false }
	return ("$($conn.TenantId)" -ne $script:AcWarmedTenant)
}
function Invoke-AcWarmup {
	$conn = $null
	try { $conn = @(Get-ConnectionInformation -ErrorAction SilentlyContinue)[0] } catch { return }
	if (-not $conn) { return }
	$tid = "$($conn.TenantId)"
	if ($script:AcWarmedTenant -eq $tid) { return }
	# Minimal query just to warm the connection - results are discarded, and we bypass the prefix
	# cache so it isn't polluted with this throwaway term.
	try {
		if (Get-Command Get-EXORecipient -ErrorAction SilentlyContinue) {
			[void](Get-EXORecipient -Filter "Name -like 'a*'" -Properties PrimarySmtpAddress -ResultSize 1 -ErrorAction Stop)
		} else {
			[void](Get-Recipient -Anr 'a' -ResultSize 1 -ErrorAction Stop)
		}
	} catch {}
	$script:AcWarmedTenant = $tid
}

# Faint placeholder text shown inside an empty field (e.g. "Name or email address") to make it
# clear you can type either. Overlays a non-clickable TextBlock in the field's Grid cell and
# hides it once you type. Only applies when the field lives in a Grid (which the recipient
# fields do); otherwise it's a harmless no-op.
function Set-FieldWatermark($TextBox, [string]$Text) {
	if (-not $TextBox) { return }
	$parent = $TextBox.Parent
	if (-not ($parent -is [System.Windows.Controls.Grid])) { return }
	try {
		# Replace any watermark already on THIS box - repeated calls must not STACK. Stacking showed as
		# two overlapping placeholders (e.g. "Name or email address" over "One or more, separated...").
		foreach ($o in @($parent.Children | Where-Object { $_ -is [System.Windows.Controls.TextBlock] -and ($_.Tag -is [System.Collections.Hashtable]) -and $_.Tag['wm'] -eq $TextBox })) { [void]$parent.Children.Remove($o) }
		$ph = New-Object System.Windows.Controls.TextBlock
		$ph.Tag = @{ wm = $TextBox }
		$ph.Text = $Text
		$ph.Foreground = $script:StyleDict['TextFaintBrush']
		$ph.IsHitTestVisible = $false
		$ph.VerticalAlignment = 'Center'
		$ph.FontSize = 13
		$ph.Margin = New-Object System.Windows.Thickness (11, 0, 6, 0)
		$ph.TextTrimming = 'CharacterEllipsis'
		[System.Windows.Controls.Grid]::SetColumn($ph, [System.Windows.Controls.Grid]::GetColumn($TextBox))
		[System.Windows.Controls.Grid]::SetRow($ph, [System.Windows.Controls.Grid]::GetRow($TextBox))
		[System.Windows.Controls.Grid]::SetColumnSpan($ph, [System.Windows.Controls.Grid]::GetColumnSpan($TextBox))
		[void]$parent.Children.Add($ph)
		$upd = { $ph.Visibility = if ("$($TextBox.Text)".Length -gt 0) { 'Collapsed' } else { 'Visible' } }.GetNewClosure()
		& $upd
		$TextBox.Add_TextChanged($upd)
	} catch {}
}

# Build one suggestion row: "Name" over "email" on the left, an optional type tag on the right.
function New-RecipientRow([string]$Name, [string]$Email, [string]$Label) {
	$g = New-Object System.Windows.Controls.Grid
	$c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength (1, ([System.Windows.GridUnitType]::Star))
	$c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
	$g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
	$sp = New-Object System.Windows.Controls.StackPanel
	$nm = New-Object System.Windows.Controls.TextBlock; $nm.Text = $Name; $nm.Foreground = $script:StyleDict['TextBrush']; $nm.FontSize = 13; $nm.TextTrimming = 'CharacterEllipsis'
	$em = New-Object System.Windows.Controls.TextBlock; $em.Text = $Email; $em.Foreground = $script:StyleDict['TextDimBrush']; $em.FontSize = 11
	[void]$sp.Children.Add($nm); [void]$sp.Children.Add($em)
	[System.Windows.Controls.Grid]::SetColumn($sp, 0); [void]$g.Children.Add($sp)
	if ($Label) {
		$lb = New-Object System.Windows.Controls.TextBlock; $lb.Text = $Label; $lb.Foreground = $script:StyleDict['TextDimBrush']; $lb.FontSize = 11; $lb.VerticalAlignment = 'Center'; $lb.Margin = '12,0,2,0'
		[System.Windows.Controls.Grid]::SetColumn($lb, 1); [void]$g.Children.Add($lb)
	}
	return $g
}

# ============================ Background (async) search engine ================================
# Runs Get-EXORecipient on a dedicated worker RUNSPACE so the UI thread stays free - the progress
# bar animates and the window never freezes. One worker per tenant, shared by every recipient
# field, connected silently (reuses the app's sign-in). Gated by $script:Settings.bgSearch, and
# EVERY failure path falls back to the synchronous Get-RecipientMatches, so search always works.
$script:AcWorker     = $null   # @{ RS; Key; ConnPS; ConnAsync; Ready; Started }
$script:AcQ          = $null   # in-flight query: @{ PS; Async; Gen; Render; Term; Prefer; Max }
$script:AcQGen       = 0
$script:AcWorkerFail = ''      # tenant key whose bg connect failed - fall back to sync, don't retry

# ITU E.164 country calling codes (1-3 digits). Used to split a "+CC national" number so we can
# format MFA phone numbers the way Microsoft Graph wants them: "+<cc> <national digits>".
$script:CallingCodes = [System.Collections.Generic.HashSet[string]]::new([string[]]@(
	'1','7',
	'20','27','30','31','32','33','34','36','39','40','41','43','44','45','46','47','48','49',
	'51','52','53','54','55','56','57','58','60','61','62','63','64','65','66',
	'81','82','84','86','90','91','92','93','94','95','98',
	'211','212','213','216','218','220','221','222','223','224','225','226','227','228','229',
	'230','231','232','233','234','235','236','237','238','239','240','241','242','243','244','245','246','247','248','249',
	'250','251','252','253','254','255','256','257','258','260','261','262','263','264','265','266','267','268','269',
	'290','291','297','298','299',
	'350','351','352','353','354','355','356','357','358','359',
	'370','371','372','373','374','375','376','377','378','379','380','381','382','383','385','386','387','389',
	'420','421','423','500','501','502','503','504','505','506','507','508','509',
	'590','591','592','593','594','595','596','597','598','599',
	'670','672','673','674','675','676','677','678','679','680','681','682','683','685','686','687','688','689','690','691','692',
	'800','808','850','852','853','855','856','870','878','880','881','882','883','886','888',
	'960','961','962','963','964','965','966','967','968','970','971','972','973','974','975','976','977','979',
	'992','993','994','995','996','998'
))
# Greedy longest-match (3 -> 2 -> 1 digits) of a valid calling code at the start of a digit string.
function Get-AcCallingCode([string]$Digits) {
	for ($n = [Math]::Min(3, $Digits.Length); $n -ge 1; $n--) {
		$c = $Digits.Substring(0, $n)
		if ($script:CallingCodes.Contains($c)) { return $c }
	}
	return ''
}
# Normalize a phone number to the format Microsoft Graph's MFA phone method expects: "+<cc> <number>"
# (country code, one space, then the national number with no separators). The user no longer has to
# type the "+1 " themselves. Rules:
#   * already-correct input ("+1 2224446666") round-trips unchanged (idempotent).
#   * a bare US/Canada number (10 digits, or 11 starting with 1) becomes "+1 <10 digits>".
#   * an international number is recognized when it carries its country code, entered as "+CC ..."
#     OR with the "00" international prefix (00CC...) - the "+" and spacing are then fixed for you.
#   * anything we can't confidently parse (odd length, unknown code) is returned untouched so a
#     hand-formatted value is never mangled and Graph can report its own error.
function Format-PhoneForMfa([string]$Raw, [string]$DefaultCc = '1') {
	if ([string]::IsNullOrWhiteSpace($Raw)) { return $Raw }
	$s = $Raw.Trim()
	$digits = ($s -replace '[^\d]', '')
	if (-not $digits) { return $Raw }
	$hasCc = $s.StartsWith('+')
	if (-not $hasCc -and $digits.StartsWith('00')) { $hasCc = $true; $digits = $digits.Substring(2) }  # 00 = intl prefix -> has a country code
	if ($hasCc) {
		$cc = Get-AcCallingCode $digits
		if (-not $cc) { return $Raw }                       # unknown code - don't guess/mangle
		$nat = $digits.Substring($cc.Length)
		if (-not $nat) { return $Raw }
		return "+$cc $nat"
	}
	# No country code given -> assume the default region (US/Canada by default).
	if ($DefaultCc -eq '1') {
		if ($digits.Length -eq 11 -and $digits[0] -eq '1') { return '+1 ' + $digits.Substring(1) }
		if ($digits.Length -eq 10) { return "+1 $digits" }
		return $Raw                                          # not a recognizable NANP number - leave as typed
	}
	return "+$DefaultCc $digits"
}
# Rewrite a phone TextBox to the normalized "+CC national" form so the user SEES the country code +
# space appear (and learns it). Reentrancy-guarded (setting .Text re-fires TextChanged). -OnlyWhenComplete
# is the live-typing mode: it only rewrites a BARE US/Canada number once it's complete (10 digits, or 11
# starting with 1), so it never fights you mid-typing or while you're editing a +CC number; on focus-out
# (no switch) it normalizes whatever it can. A value it can't confidently parse is left exactly as typed.
$script:PhoneFmtBusy = $false
function Set-AcPhoneFormatted($TextBox, [switch]$OnlyWhenComplete) {
	if ($script:PhoneFmtBusy -or -not $TextBox) { return }
	$raw = "$($TextBox.Text)"
	$formatted = Format-PhoneForMfa $raw
	if ($formatted -eq $raw) { return }
	if ($OnlyWhenComplete) {
		$digits = ($raw -replace '[^\d]', '')
		$bareComplete = ($raw.Trim() -notmatch '^\s*(\+|00)') -and ($digits.Length -eq 10 -or ($digits.Length -eq 11 -and $digits[0] -eq '1'))
		if (-not $bareComplete) { return }
	}
	$script:PhoneFmtBusy = $true
	try { $TextBox.Text = $formatted; $TextBox.CaretIndex = $formatted.Length } finally { $script:PhoneFmtBusy = $false }
}

# Calling code -> representative ISO 3166-1 alpha-2 country (for the little flag shown beside the
# 2FA phone box). One code can span several countries; we pick the main one. Bundled flag PNGs live
# in Flags\<iso>.png; a code with no bundled image falls back to a 2-letter chip.
$script:CcToIso = @{ '1'='us'; '7'='ru'; '20'='eg'; '27'='za'; '30'='gr'; '31'='nl'; '32'='be'; '33'='fr'; '34'='es'; '36'='hu'; '39'='it'; '40'='ro'; '41'='ch'; '43'='at'; '44'='gb'; '45'='dk'; '46'='se'; '47'='no'; '48'='pl'; '49'='de'; '51'='pe'; '52'='mx'; '53'='cu'; '54'='ar'; '55'='br'; '56'='cl'; '57'='co'; '58'='ve'; '60'='my'; '61'='au'; '62'='id'; '63'='ph'; '64'='nz'; '65'='sg'; '66'='th'; '81'='jp'; '82'='kr'; '84'='vn'; '86'='cn'; '90'='tr'; '91'='in'; '92'='pk'; '93'='af'; '94'='lk'; '95'='mm'; '98'='ir'; '211'='ss'; '212'='ma'; '213'='dz'; '216'='tn'; '218'='ly'; '220'='gm'; '221'='sn'; '222'='mr'; '223'='ml'; '224'='gn'; '225'='ci'; '226'='bf'; '227'='ne'; '228'='tg'; '229'='bj'; '230'='mu'; '231'='lr'; '232'='sl'; '233'='gh'; '234'='ng'; '235'='td'; '236'='cf'; '237'='cm'; '238'='cv'; '239'='st'; '240'='gq'; '241'='ga'; '242'='cg'; '243'='cd'; '244'='ao'; '245'='gw'; '246'='io'; '248'='sc'; '249'='sd'; '250'='rw'; '251'='et'; '252'='so'; '253'='dj'; '254'='ke'; '255'='tz'; '256'='ug'; '257'='bi'; '258'='mz'; '260'='zm'; '261'='mg'; '262'='re'; '263'='zw'; '264'='na'; '265'='mw'; '266'='ls'; '267'='bw'; '268'='sz'; '269'='km'; '290'='sh'; '291'='er'; '297'='aw'; '298'='fo'; '299'='gl'; '350'='gi'; '351'='pt'; '352'='lu'; '353'='ie'; '354'='is'; '355'='al'; '356'='mt'; '357'='cy'; '358'='fi'; '359'='bg'; '370'='lt'; '371'='lv'; '372'='ee'; '373'='md'; '374'='am'; '375'='by'; '376'='ad'; '377'='mc'; '378'='sm'; '379'='va'; '380'='ua'; '381'='rs'; '382'='me'; '383'='xk'; '385'='hr'; '386'='si'; '387'='ba'; '389'='mk'; '420'='cz'; '421'='sk'; '423'='li'; '500'='fk'; '501'='bz'; '502'='gt'; '503'='sv'; '504'='hn'; '505'='ni'; '506'='cr'; '507'='pa'; '508'='pm'; '509'='ht'; '590'='gp'; '591'='bo'; '592'='gy'; '593'='ec'; '594'='gf'; '595'='py'; '596'='mq'; '597'='sr'; '598'='uy'; '599'='cw'; '670'='tl'; '672'='nf'; '673'='bn'; '674'='nr'; '675'='pg'; '676'='to'; '677'='sb'; '678'='vu'; '679'='fj'; '680'='pw'; '681'='wf'; '682'='ck'; '683'='nu'; '685'='ws'; '686'='ki'; '687'='nc'; '688'='tv'; '689'='pf'; '690'='tk'; '691'='fm'; '692'='mh'; '850'='kp'; '852'='hk'; '853'='mo'; '855'='kh'; '856'='la'; '880'='bd'; '886'='tw'; '960'='mv'; '961'='lb'; '962'='jo'; '963'='sy'; '964'='iq'; '965'='kw'; '966'='sa'; '967'='ye'; '968'='om'; '970'='ps'; '971'='ae'; '972'='il'; '973'='bh'; '974'='qa'; '975'='bt'; '976'='mn'; '977'='np'; '992'='tj'; '993'='tm'; '994'='az'; '995'='ge'; '996'='kg'; '998'='uz' }
$script:FlagCache = @{}
# Make sure every country code we can show a flag for is also recognized by the number parser.
foreach ($k in @($script:CcToIso.Keys)) { [void]$script:CallingCodes.Add($k) }
# The country info for a typed phone number: @{ Cc; Iso; Chip }. Cc/Iso are '' when unknown; Chip is
# the 2-letter fallback text (ISO upper, or "+cc", or '') shown when there's no bundled flag image.
function Get-AcNumberCountry([string]$Raw) {
	$res = [pscustomobject]@{ Cc = ''; Iso = ''; Chip = '' }
	if ([string]::IsNullOrWhiteSpace($Raw)) { return $res }
	$s = "$Raw".Trim()
	$digits = ($s -replace '[^\d]', '')
	if (-not $digits) { return $res }
	$hasCc = $s.StartsWith('+')
	if (-not $hasCc -and $digits.StartsWith('00')) { $hasCc = $true; $digits = $digits.Substring(2) }
	if ($hasCc) {
		$cc = Get-AcCallingCode $digits
		if (-not $cc) { return $res }
	} elseif ($digits.Length -eq 10 -or ($digits.Length -eq 11 -and $digits[0] -eq '1')) {
		$cc = '1'                                   # bare NANP number -> assume US/Canada
	} else {
		return $res                                 # not enough to identify a country yet
	}
	$res.Cc = $cc
	$iso = [string]$script:CcToIso[$cc]
	$res.Iso = $iso
	$res.Chip = if ($iso) { $iso.ToUpper() } else { "+$cc" }
	return $res
}
# Load (and cache) a bundled flag image for an ISO code, or $null if none is bundled. OnLoad+Freeze
# so the file handle is released (same rule as the app icons) and the source is cross-thread safe.
function Get-AcFlagSource([string]$Iso) {
	if (-not $Iso) { return $null }
	$iso = $Iso.ToLower()
	if ($script:FlagCache.ContainsKey($iso)) { return $script:FlagCache[$iso] }
	$src = $null
	try {
		$dir = Join-Path (Split-Path $script:SrcDir -Parent) 'Flags'
		$path = Join-Path $dir "$iso.png"
		if (Test-Path -LiteralPath $path) { $src = New-ImageSource $path }
	} catch { $src = $null }
	$script:FlagCache[$iso] = $src
	return $src
}
# Update a flag host (built by New-FlagHost) to show the country for the given phone text: the flag
# image when one is bundled, else a small 2-letter code chip, else hidden.
function Update-AcFlagHost($FlagHost, [string]$Raw) {
	if (-not $FlagHost) { return }
	$img = $FlagHost.Img; $chip = $FlagHost.Chip; $panel = $FlagHost.Panel
	$info = Get-AcNumberCountry $Raw
	$flag = if ($info.Iso) { Get-AcFlagSource $info.Iso } else { $null }
	if ($flag) {
		$img.Source = $flag; $img.Visibility = 'Visible'; $chip.Visibility = 'Collapsed'
		$panel.Visibility = 'Visible'; $panel.ToolTip = $info.Iso.ToUpper()
	} elseif ($info.Chip) {
		$chip.Text = $info.Chip; $chip.Visibility = 'Visible'; $img.Visibility = 'Collapsed'
		$panel.Visibility = 'Visible'; $panel.ToolTip = $info.Chip
	} else {
		$panel.Visibility = 'Hidden'   # keep the slot's width so the box doesn't jump
	}
}
# Drives the 2FA phone field's country indicator, which lives OUTSIDE the text box, to the left:
# [flag] [+code]. $ctx = @{ Group; Img; Chip; Code }. The box itself holds only the NATIONAL number
# (first digit flush-left) - if the user types a country code (+.. or 00..), it is lifted OUT of the
# box into the +code label. A bare US/Canada number shows the US flag + "+1" once it's long enough.
function Update-AcPhoneField($ctx, $TextBox) {
	if (-not $ctx -or -not $TextBox -or $script:PhoneFmtBusy) { return }
	$raw = "$($TextBox.Text)"
	$info = Get-AcNumberCountry $raw
	if (-not $info.Cc) { $ctx.Group.Visibility = 'Collapsed'; return }   # no country yet - hide the indicator
	$flag = if ($info.Iso) { Get-AcFlagSource $info.Iso } else { $null }
	if ($flag) {
		$ctx.Img.Source = $flag; $ctx.Img.Visibility = 'Visible'; $ctx.Chip.Visibility = 'Collapsed'
	} else {
		$ctx.Chip.Text = if ($info.Iso) { $info.Iso.ToUpper() } else { "+$($info.Cc)" }
		$ctx.Chip.Visibility = 'Visible'; $ctx.Img.Visibility = 'Collapsed'
	}
	$ctx.Code.Text = "+$($info.Cc)"
	$ctx.Group.ToolTip = if ($info.Iso) { $info.Iso.ToUpper() } else { "+$($info.Cc)" }
	$ctx.Group.Visibility = 'Visible'
	# If a country code was typed INTO the box, move it out - leave just the national digits behind.
	$t = $raw.Trim()
	$allDigits = ($t -replace '[^\d]', '')
	if ($t.StartsWith('+') -or $allDigits.StartsWith('00')) {
		$d = if ($allDigits.StartsWith('00')) { $allDigits.Substring(2) } else { $allDigits }
		$national = if ($d.StartsWith($info.Cc)) { $d.Substring($info.Cc.Length) } else { $d }
		# Lift the code out only once a national number follows it - so typing "+1" then the digits
		# (e.g. "+1 8585555555") ends with 8585555555 in the box, no blanking flash while just "+1".
		if ($national -and $national -ne $allDigits) {
			$script:PhoneFmtBusy = $true
			try { $TextBox.Text = $national; $TextBox.CaretIndex = $national.Length } finally { $script:PhoneFmtBusy = $false }
		}
	}
}
# The full "+CC national" number a phone field currently represents (label code + box digits), for
# submitting to Graph. Falls back to Format-PhoneForMfa when no country indicator is showing.
function Get-AcPhoneValue($ctx, $TextBox) {
	$national = ("$($TextBox.Text)" -replace '[^\d]', '')
	if ($ctx -and $ctx.Group.Visibility -eq 'Visible') {
		$cc = "$($ctx.Code.Text)".TrimStart('+').Trim()
		if ($cc -and $national) { return "+$cc $national" }
	}
	return Format-PhoneForMfa "$($TextBox.Text)"
}
# Describe a Graph authentication method (from Get-MgUserAuthenticationMethod) for the "Show current"
# list: @{ Id; Kind (friendly type); Detail (number/email/device); Type (@odata.type); Removable }.
function Get-AuthMethodInfo($m) {
	$ap = $m.AdditionalProperties; if (-not $ap) { $ap = @{} }
	$type = "$($ap['@odata.type'])"
	$kind = ''; $detail = ''; $removable = $true
	switch -Wildcard ($type) {
		'*phoneAuthenticationMethod'                              { $kind = "Phone ($(Get-PhoneTypeLabel "$($ap['phoneType'])"))"; $detail = "$($ap['phoneNumber'])" }
		'*microsoftAuthenticatorAuthenticationMethod'            { $kind = 'Microsoft Authenticator app'; $detail = "$($ap['displayName'])" }
		'*passwordlessMicrosoftAuthenticatorAuthenticationMethod' { $kind = 'Passwordless sign-in (Authenticator)'; $detail = "$($ap['displayName'])" }
		'*softwareOathAuthenticationMethod'                      { $kind = 'Authenticator app (verification code)'; $detail = "$($ap['displayName'])" }
		'*fido2AuthenticationMethod'                             { $kind = 'Security key (FIDO2)'; $detail = "$($ap['model'])" }
		'*windowsHelloForBusinessAuthenticationMethod'           { $kind = 'Windows Hello for Business'; $detail = "$($ap['displayName'])" }
		'*emailAuthenticationMethod'                             { $kind = 'Email'; $detail = "$($ap['emailAddress'])" }
		'*temporaryAccessPassAuthenticationMethod'               { $kind = 'Temporary Access Pass'; $detail = '' }
		'*platformCredentialAuthenticationMethod'                { $kind = 'Platform credential'; $detail = "$($ap['displayName'])"; if (-not (Test-LoadedGraphCommand 'Remove-MgUserAuthenticationPlatformCredentialMethod')) { $removable = $false } }
		'*passwordAuthenticationMethod'                          { $kind = 'Password'; $removable = $false }
		default { $kind = (("$type" -replace '.*\.', '') -replace 'AuthenticationMethod$', ''); if (-not $kind) { $kind = 'Authentication method' } }
	}
	return [pscustomobject]@{ Id = "$($m.Id)"; Kind = $kind; Detail = $detail; Type = $type; Removable = $removable }
}
# Build one READ-ONLY row for the current-2FA-methods list: the method's kind + detail. Removing is
# done from a separate picker (New-RemoveMethodDialog), so these rows carry no buttons. Styles
# resolve via the merged dict. Pass -Selectable to render it as a ListBoxItem for the picker.
function New-AuthMethodRow($info) {
	$row = Read-XamlString @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Background="{DynamicResource PanelBrush}" BorderBrush="{DynamicResource StrokeSoftBrush}"
        BorderThickness="1" CornerRadius="6" Padding="11,7" Margin="0,0,0,6">
  <StackPanel VerticalAlignment="Center">
    <TextBlock x:Name="MKind" FontFamily="{DynamicResource UiFont}" FontSize="12.5" FontWeight="SemiBold"
               Foreground="{DynamicResource TextBrush}" TextTrimming="CharacterEllipsis"/>
    <TextBlock x:Name="MDetail" Style="{DynamicResource Small}" Margin="0,1,0,0" TextTrimming="CharacterEllipsis" Visibility="Collapsed"/>
  </StackPanel>
</Border>
'@
	[void]$row.Resources.MergedDictionaries.Add($script:StyleDict)
	$row.FindName('MKind').Text = "$($info.Kind)"
	$det = "$($info.Detail)".Trim()
	if ($det) { $d = $row.FindName('MDetail'); $d.Text = $det; $d.Visibility = 'Visible' }
	return [pscustomobject]@{ Element = $row }
}
# Friendly label for a Graph phone method type (mobile / alternateMobile / office).
function Get-PhoneTypeLabel([string]$Type) {
	switch ("$Type".ToLower()) {
		'mobile'          { 'Mobile' }
		'alternatemobile' { 'Alternate mobile' }
		'office'          { 'Office' }
		default           { if ($Type) { $Type } else { 'Mobile' } }
	}
}

# Diagnostic log for the background worker (Activity log + Logs\bg-search.txt) so a failed silent
# connect is visible instead of silently falling back.
function Write-BgLog([string]$msg) {
	try { Write-Host "bg: $msg" } catch {}
	try { $p = Join-Path (Split-Path $script:SrcDir -Parent) 'Logs\bg-search.txt'; "[$([datetime]::Now.ToString('s'))] $msg" | Out-File -LiteralPath $p -Append -Encoding utf8 } catch {}
}
$script:AcOffMsg = ''
function Write-BgOnce([string]$m) { if ($script:AcOffMsg -ne $m) { $script:AcOffMsg = $m; Write-BgLog $m } }

# Closure-safe accessors. Event-handler closures are .GetNewClosure(), where $script:Foo reads as
# null - so the bg-enabled and in-flight-query checks MUST go through these top-level functions
# (they read the REAL $script scope). This is the trap that made bg search never run.
function Test-AcBgEnabled { return [bool]($script:Settings -and $script:Settings.bgSearch) }
function Test-AcBusy      { return [bool]$script:AcQ }
function Clear-AcQuery    { if ($script:AcQ) { try { $script:AcQ.PS.Stop() } catch {}; try { $script:AcQ.PS.Dispose() } catch {}; $script:AcQ = $null } }

# Identity string for the current connection - "tenantId|org|upn". Changing it means a switch.
function Get-AcTenantKey {
	try { $c = @(Get-ConnectionInformation -ErrorAction SilentlyContinue)[0]; if ($c) { return "$($c.TenantId)|$($c.Organization)|$($c.UserPrincipalName)" } } catch {}
	return ''
}
function Reset-AcWorker {
	if ($script:AcQ) { try { $script:AcQ.PS.Stop() } catch {}; try { $script:AcQ.PS.Dispose() } catch {}; $script:AcQ = $null }
	try { Clear-AcIndex } catch {}
	if ($script:AcWorker) {
		try { if ($script:AcWorker.ConnPS) { $script:AcWorker.ConnPS.Dispose() } } catch {}
		try { $script:AcWorker.RS.Close(); $script:AcWorker.RS.Dispose() } catch {}
	}
	$script:AcWorker = $null
	try { Update-AcStatus } catch {}
}
# Ensure a worker exists + is connecting/connected for the CURRENT tenant. Never blocks. Returns
# 'ready' | 'connecting' | 'off' (flag off / not connected / EXO cmdlet missing / setup failed).
function Step-AcWorker {
	# Mid-switch: never create, EndInvoke, or mark a worker ready - a leftover worker belongs to the OLD
	# tenant. 'wait' (not 'off') keeps the warm-up timer polling so the NEW tenant's worker starts once
	# the switch clears; the key-mismatch reset below then drops any worker that doesn't match the live key.
	if ($script:TenantSwitching) { return 'wait' }
	if ($env:SP_TEST -or $env:SP_SHOT) { return 'off' }   # never spin a real worker in test/shot runs
	if (-not ($script:Settings -and $script:Settings.bgSearch)) { return 'off' }
	# Gate on the MODULE being present (Connect-ExchangeOnline), NOT on Get-EXORecipient in THIS
	# runspace - that cmdlet may not be loaded in the app's main runspace even though the worker
	# (which imports its own module) has it. The worker query falls back to Get-Recipient anyway.
	if (-not (Get-Command Connect-ExchangeOnline -ErrorAction SilentlyContinue)) { Write-BgOnce 'ExchangeOnlineManagement not available - using classic search'; return 'off' }
	$key = Get-AcTenantKey
	if (-not $key) { Write-BgOnce 'not connected to a tenant yet - using classic search'; return 'off' }
	# Wait for the sign-in identity to fully populate before connecting the worker. Right after a
	# sign-in the UPN can be momentarily blank; connecting then, and reconnecting once it fills in,
	# wastes a runspace + a few seconds. The key is "tenantId|org|upn" - require the upn segment.
	# 'wait' keeps the warm-up polling but makes searches fall back to live (never a stuck queue).
	if (-not (($key -split '\|')[2])) { return 'wait' }
	if ($script:AcWorkerFail -and $script:AcWorkerFail -ne $key) { $script:AcWorkerFail = '' }  # new tenant, retry
	if ($script:AcWorkerFail -eq $key) { return 'off' }   # already failed this tenant - use sync, no thrash
	if ($script:AcWorker -and $script:AcWorker.Key -ne $key) { Reset-AcWorker }   # tenant switched
	if (-not $script:AcWorker) {
		try {
			$script:AcOffMsg = ''
			$rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
			$parts = $key -split '\|'; $org = $parts[1]; $upn = $parts[2]
			# Load the SAME Exchange version the app already loaded (so a second version can't come up in
			# this process). If none is loaded yet, import without -RequiredVersion, exactly as v3.4.2 did.
			$exoVer = ''; try { $exoVer = [string](Get-Module ExchangeOnlineManagement | Sort-Object Version -Descending | Select-Object -First 1).Version } catch {}
			try { Write-BgLog "worker Exchange version: $(if ($exoVer) { $exoVer } else { '(newest installed)' })" } catch {}
			$ps = [PowerShell]::Create(); $ps.Runspace = $rs
			[void]$ps.AddScript({
				param($org, $upn, $exoVer)
				if ($exoVer) { Import-Module ExchangeOnlineManagement -RequiredVersion $exoVer } else { Import-Module ExchangeOnlineManagement }
				$cp = @{ ShowBanner = $false; ErrorAction = 'Stop' }
				if ($org) { $cp.Organization = $org }; if ($upn) { $cp.UserPrincipalName = $upn }
				$k = (Get-Command Connect-ExchangeOnline).Parameters
				if ($k.ContainsKey('DisableWAM'))            { $cp.DisableWAM = $true }
				if ($k.ContainsKey('SkipLoadingCmdletHelp')) { $cp.SkipLoadingCmdletHelp = $true }
				Connect-ExchangeOnline @cp; 'ok'
			}).AddParameters(@{ org = $org; upn = $upn; exoVer = $exoVer }) | Out-Null
			$script:AcWorker = @{ RS = $rs; Key = $key; ConnPS = $ps; ConnAsync = $ps.BeginInvoke(); Ready = $false; Started = [datetime]::Now }
			Write-BgLog "connecting worker (upn=$upn org=$org module=$((Get-Module ExchangeOnlineManagement | Select-Object -First 1).Version))..."
		} catch { Write-BgLog "worker SETUP failed: $($_.Exception.Message)"; Reset-AcWorker; $script:AcWorkerFail = $key; return 'off' }
	}
	if ($script:AcWorker.Ready) { return 'ready' }
	if ($script:AcWorker.ConnAsync.IsCompleted) {
		try {
			[void]$script:AcWorker.ConnPS.EndInvoke($script:AcWorker.ConnAsync)
			$ms = [int]([datetime]::Now - $script:AcWorker.Started).TotalMilliseconds
			Write-BgLog "worker READY in ${ms}ms."
			try { $script:AcWorker.ConnPS.Dispose() } catch {}
			$script:AcWorker.ConnPS = $null; $script:AcWorker.ConnAsync = $null; $script:AcWorker.Ready = $true
			return 'ready'
		} catch {
			$err = "$($_.Exception.Message)"
			try { $se = @($script:AcWorker.ConnPS.Streams.Error | ForEach-Object { "$_" }); if ($se.Count) { $err += ' ;; ' + ($se -join ' ;; ') } } catch {}
			Write-BgLog "worker CONNECT FAILED: $err"
			Reset-AcWorker; $script:AcWorkerFail = $key; return 'off'
		}
	}
	return 'connecting'
}
# Start an async query on the worker (superseding any in-flight one). $Render is a UI scriptblock
# called by Step-AcSearch with the finished matches. No-op unless the worker is ready.
function Request-AcSearch([string]$Term, [string]$Prefer, [int]$Max, [scriptblock]$Render) {
	if (-not ($script:AcWorker -and $script:AcWorker.Ready)) { return }
	# Only query for the LIVE tenant. Refuse if the live key is empty, a switch is in progress, we're
	# not signed in, or the worker belongs to a different tenant than the live one. Stamp the live key
	# on the query so Step-AcSearch can drop a result whose tenant changed while it was in flight.
	$live = Get-AcTenantKey
	if ((-not $live) -or $script:TenantSwitching -or (-not (Test-SignedIn)) -or ($script:AcWorker.Key -ne $live)) { return }
	if ($script:AcQ) { try { $script:AcQ.PS.Stop() } catch {}; try { $script:AcQ.PS.Dispose() } catch {}; $script:AcQ = $null }
	$script:AcQGen++
	$safe = $Term -replace "'", "''"
	$filter = "Name -like '$safe*' -or Alias -like '$safe*' -or PrimarySmtpAddress -like '$safe*'"
	try {
		$ps = [PowerShell]::Create(); $ps.Runspace = $script:AcWorker.RS
		[void]$ps.AddScript({
			param($filter, $term, $max)
			$(if (Get-Command Get-EXORecipient -ErrorAction SilentlyContinue) { Get-EXORecipient -Filter $filter -Properties DisplayName, PrimarySmtpAddress, Alias, RecipientTypeDetails -ResultSize $max -ErrorAction Stop } else { Get-Recipient -Anr $term -ResultSize $max -ErrorAction Stop }) |
				Select-Object DisplayName, PrimarySmtpAddress, Alias, RecipientTypeDetails
		}).AddParameters(@{ filter = $filter; term = $Term; max = $Max }) | Out-Null
		$script:AcQ = @{ PS = $ps; Async = $ps.BeginInvoke(); Gen = $script:AcQGen; Render = $Render; Term = $Term; Prefer = $Prefer; Max = $Max; Stamp = $live }
	} catch { $script:AcQ = $null }
}
# Poll hook (called from a UI DispatcherTimer): if the in-flight query finished, project+cache its
# rows and invoke its Render on the UI thread. On a worker error, rebuild the worker and fall back
# to a one-off synchronous lookup so the user still gets results.
function Step-AcSearch {
	if (-not $script:AcQ) { return }
	if (-not $script:AcQ.Async.IsCompleted) { return }
	$q = $script:AcQ; $script:AcQ = $null
	$failed = $false; $raw = @()
	try { $raw = @($q.PS.EndInvoke($q.Async)) } catch { $failed = $true }
	try { $q.PS.Dispose() } catch {}
	# Drop a result whose tenant is no longer live (a switch finished/started, a sign-out, or the key
	# moved since this query was stamped): no prefix-cache write, no Render. A broken worker still gets
	# reset so the next tenant rebuilds cleanly.
	$live = ''
	try { $live = Get-AcTenantKey } catch {}
	if ($script:TenantSwitching -or (-not (Test-SignedIn)) -or (-not $live) -or ($live -ne $q.Stamp)) {
		if ($failed) { try { Reset-AcWorker } catch {} }
		return
	}
	if ($failed) {
		Reset-AcWorker
		$matches = @(Get-RecipientMatches $q.Term $q.Prefer $q.Max)   # sync fallback for this term (itself guarded)
	} else {
		$tid = ($live -split '\|')[0]   # tenantId segment, for the prefix cache
		$rows = ConvertTo-AcRows $raw $q.Term $tid $q.Max
		$matches = Format-AcMatches $rows $q.Prefer $q.Max $q.Term
	}
	try { & $q.Render $matches } catch {}
}

# ---- Background INDEX ---------------------------------------------------------------------------
# Load the tenant's recipients ONCE (in the worker) right after sign-in, so every search is then
# INSTANT (local filtering, no per-name network round-trip). Small/medium tenants only: a result at
# the cap means the tenant is bigger than we index, so we keep the live per-name search for it.
$script:AcIndex      = $null   # array of {Name;Email;Alias;Rtd;Label} or $null
$script:AcIndexKey   = ''      # tenant key the index (or in-flight load) belongs to
$script:AcIndexPS    = $null
$script:AcIndexAsync = $null
$script:AcIndexCap   = 5000

function Clear-AcIndex {
	if ($script:AcIndexPS) { try { $script:AcIndexPS.Stop() } catch {}; try { $script:AcIndexPS.Dispose() } catch {} }
	$script:AcIndexPS = $null; $script:AcIndexAsync = $null; $script:AcIndex = $null; $script:AcIndexKey = ''
	# The live-search prefix cache belongs to the same tenant as the index, so drop it here too (this
	# runs from Reset-AcWorker at a switch/sign-out). Otherwise it would survive and narrow the next
	# tenant's typing against the old tenant's rows.
	$script:AcAnchorTerm = ''; $script:AcAnchorRows = @(); $script:AcAnchorTenant = ''
}
function Test-AcIndexSettled { return [bool](-not $script:AcIndexAsync) }
# Kick off the background bulk load (once per tenant) on the connected worker.
function Start-AcIndex {
	if (-not ($script:AcWorker -and $script:AcWorker.Ready)) { return }
	$key = $script:AcWorker.Key
	if ($script:AcIndexKey -eq $key) { return }   # already loaded or loading for this tenant
	try {
		$ps = [PowerShell]::Create(); $ps.Runspace = $script:AcWorker.RS
		[void]$ps.AddScript({
			param($cap)
			if (Get-Command Get-EXORecipient -ErrorAction SilentlyContinue) {
				Get-EXORecipient -ResultSize $cap -Properties DisplayName, PrimarySmtpAddress, Alias, RecipientTypeDetails -ErrorAction Stop | Select-Object DisplayName, PrimarySmtpAddress, Alias, RecipientTypeDetails
			} else {
				Get-Recipient -ResultSize $cap -ErrorAction Stop | Select-Object DisplayName, PrimarySmtpAddress, Alias, RecipientTypeDetails
			}
		}).AddParameters(@{ cap = $script:AcIndexCap }) | Out-Null
		$script:AcIndexPS = $ps; $script:AcIndexAsync = $ps.BeginInvoke(); $script:AcIndexKey = $key
		Write-BgLog "indexing recipients in the background (up to $($script:AcIndexCap))..."
	} catch { Clear-AcIndex }
}
# Poll: finish the load and build the local index (only if COMPLETE - a result AT the cap means the
# tenant is bigger than we index, so stay on live search).
function Step-AcIndex {
	if (-not $script:AcIndexAsync) { return }
	if (-not $script:AcIndexAsync.IsCompleted) { return }
	$raw = @(); $ok = $true
	try { $raw = @($script:AcIndexPS.EndInvoke($script:AcIndexAsync)) } catch { $ok = $false }
	try { $script:AcIndexPS.Dispose() } catch {}
	$script:AcIndexPS = $null; $script:AcIndexAsync = $null
	# Drop a load that finished after a switch/sign-out: if we're switching, the live key is empty, or
	# it no longer matches the key this load was started for, throw the rows away (and the prefix cache)
	# rather than fill the index with the previous tenant's people.
	$liveKey = ''
	try { $liveKey = Get-AcTenantKey } catch {}
	if ($script:TenantSwitching -or (-not $liveKey) -or ($liveKey -ne $script:AcIndexKey)) {
		try { Clear-AcIndex } catch {}
		return
	}
	if ($ok -and $raw.Count -gt 0 -and $raw.Count -lt $script:AcIndexCap) {
		$rows = @(foreach ($r in $raw) {
			[pscustomobject]@{ Name = "$($r.DisplayName)"; Email = "$($r.PrimarySmtpAddress)"; Alias = "$($r.Alias)"; Rtd = "$($r.RecipientTypeDetails)"; Label = Get-RecipientTypeLabel "$($r.RecipientTypeDetails)" }
		}) | Where-Object { $_.Email }
		$script:AcIndex = @($rows)
		Write-BgLog "indexed $($script:AcIndex.Count) recipients - searches are now instant."
	} else {
		$script:AcIndex = $null
		Write-BgLog "not indexing (rows=$($raw.Count) ok=$ok) - staying on live search."
	}
}
# Is a usable recipient index loaded for the CURRENT tenant? When true, searches are instant and
# can start from a single character (no network cost); when false the live search needs >=2 chars.
function Test-AcHasIndex {
	# The index is usable ONLY for the live signed-in tenant. Refuse while switching, when not signed
	# in, or when the live key is empty or doesn't match the index's key (a leftover index from a
	# previous tenant must never be served).
	if ($script:TenantSwitching) { return $false }
	if (-not (Test-SignedIn)) { return $false }
	$live = Get-AcTenantKey
	if (-not $live) { return $false }
	return [bool]($script:AcIndex -and $script:AcWorker -and $script:AcWorker.Ready -and $script:AcIndexKey -eq $script:AcWorker.Key -and $script:AcIndexKey -eq $live)
}
# Still warming up (connecting or indexing) - NOT yet ready and NOT decided-as-live. Used to show
# the same "Preparing tenant search..." loading indicator inside a recipient dialog's dropdown, so
# the state is visible even when a script window covers the home-screen status.
function Test-AcPreparing {
	if (-not (Test-AcBgEnabled)) { return $false }
	if (-not $script:AcWorker) { return $false }
	if (Test-AcHasIndex) { return $false }
	if ($script:AcWorker.Ready -and $script:AcIndexKey -eq $script:AcWorker.Key -and (-not $script:AcIndexAsync) -and (-not $script:AcIndex)) { return $false }  # live (large tenant)
	return $true
}
# Instant local search over the index, or $null if there's no usable index for the current tenant.
function Get-AcIndexMatches([string]$Term, [string]$Prefer, [int]$Max) {
	if ("$Term".Length -lt 1) { return $null }
	if (-not (Test-AcHasIndex)) { return $null }
	$ic = [System.StringComparison]::OrdinalIgnoreCase
	$hits = @($script:AcIndex | Where-Object { $_.Name.StartsWith($Term, $ic) -or $_.Alias.StartsWith($Term, $ic) -or $_.Email.StartsWith($Term, $ic) })
	return Format-AcMatches $hits $Prefer $Max $Term
}
# The search state is shown as an identical status LIGHT (search icon + short label + sliding bar)
# in several places at once: the home screen AND every open recipient dialog. Each place registers
# a "target" (its set of elements); Update-AcStatus renders the current state to all of them so
# they stay perfectly in sync. Grey "Preparing tenant search..." while it loads, green "Tenant
# search ready" once instant, amber "Live tenant search" for a tenant too large to index.
$script:AcStatusTargets = [System.Collections.Generic.List[object]]::new()

# True if connected to a tenant. GUARDED: Get-MgContext is a Graph-module cmdlet that isn't imported
# until the first sign-in, so calling it unguarded throws "'Get-MgContext' is not recognized" - which
# is itself the not-signed-in case. No command (module not loaded) => not signed in.
function Test-SignedIn {
	# Require a CONFIRMED active tenant, not just any Graph context. After a failed tenant switch the old
	# tenant's Graph/Exchange session can linger (we keep cached tokens on purpose), but $script:ActiveTenant
	# is cleared - so without this, a script could silently run against the PREVIOUS tenant while the top bar
	# says "not signed in". ActiveTenant is set only after a successful connect, so this stays in sync.
	if (-not $script:ActiveTenant) { return $false }
	if (-not (Get-Command Get-MgContext -ErrorAction SilentlyContinue)) { return $false }
	try { return [bool](Get-MgContext -ErrorAction SilentlyContinue) } catch { return $false }
}
function Set-AcStatusTarget($t) {
	$panel = $t.Panel; $icon = $t.Icon; $label = $t.Label; $bar = $t.Bar
	if (-not ($panel -and $icon -and $label)) { return }
	# Not signed in to a tenant: show a quiet inline notice in this same status strip (non-modal -
	# nothing to close, doesn't block the fields) instead of hiding the panel. Recipient search and
	# the M365 scripts need a tenant anyway, so this is the natural place to let the user know.
	if (-not (Test-SignedIn)) {
		$icon.Text = [string][char]0xEA88
		$label.Text = 'Not signed in to a tenant'
		$panel.ToolTip = 'Connect to a tenant from the main window (top bar) to search recipients and run this.'
		$icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'WarnBrush')
		$label.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'WarnBrush')
		if ($bar) { $bar.Visibility = 'Collapsed' }
		$panel.Visibility = 'Visible'
		return
	}
	$icon.Text = [string][char]0xEFD7   # search glyph (reset in case we'd shown the not-signed-in notice)
	$preparing = $false
	if ((-not (Test-AcBgEnabled)) -or (-not $script:AcWorker)) { $panel.Visibility = 'Collapsed'; if ($bar) { $bar.Visibility = 'Collapsed' }; return }
	if (Test-AcHasIndex) {
		$label.Text = 'Tenant search ready'; $panel.ToolTip = "Tenant recipient search is ready - instant ($(@($script:AcIndex).Count) loaded)."
		$icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'SuccessBrush')
		$label.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'SuccessBrush')
	} elseif ($script:AcWorker.Ready -and $script:AcIndexKey -eq $script:AcWorker.Key -and (-not $script:AcIndexAsync) -and (-not $script:AcIndex)) {
		$label.Text = 'Live tenant search'; $panel.ToolTip = 'This tenant is too large to pre-load; recipient search runs live (slightly slower).'
		$icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'WarnBrush')
		$label.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextDimBrush')
	} else {
		$preparing = $true
		$label.Text = "Preparing tenant search$([char]0x2026)"; $panel.ToolTip = "Loading this tenant's recipients so name/email lookups are instant."
		$icon.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextFaintBrush')
		$label.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextDimBrush')
	}
	if ($bar) { $bar.Visibility = if ($preparing) { 'Visible' } else { 'Collapsed' } }
	$panel.Visibility = 'Visible'
}
function Update-AcStatus {
	foreach ($t in @($script:AcStatusTargets)) { try { Set-AcStatusTarget $t } catch {} }
}
# Register a place to show the status (home screen or a dialog). Starts its sliding-bar animation
# (Forever, on the render thread) and paints the current state. Returns the target to unregister.
function Register-AcStatusTarget($Panel, $Icon, $Label, $Bar, $BarTT) {
	if (-not ($Panel -and $Icon -and $Label)) { return $null }
	$t = [pscustomobject]@{ Panel = $Panel; Icon = $Icon; Label = $Label; Bar = $Bar; BarTT = $BarTT }
	if ($BarTT) {
		try {
			$anim = New-Object System.Windows.Media.Animation.DoubleAnimation
			$anim.From = -26; $anim.To = 64
			$anim.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromSeconds(0.95))
			$anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
			$BarTT.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $anim)
		} catch {}
	}
	[void]$script:AcStatusTargets.Add($t)
	Set-AcStatusTarget $t
	return $t
}
function Unregister-AcStatusTarget($t) { if ($t) { try { [void]$script:AcStatusTargets.Remove($t) } catch {} } }

# App-level driver: after sign-in, connect the worker + build the index in the background so later
# searches are instant - independent of any field. Idempotent per tenant.
$script:AcWarmupTimer = $null
function Start-AcWarmup {
	if (-not (Test-AcBgEnabled)) { return }
	if ($script:AcWarmupTimer) { try { $script:AcWarmupTimer.Stop() } catch {} }
	$t = New-Object System.Windows.Threading.DispatcherTimer
	$t.Interval = [TimeSpan]::FromMilliseconds(250)
	$t.Add_Tick({
		if (Test-ScriptRunBusy) { return }
		try {
			$st = Step-AcWorker
			if ($st -eq 'off') { Update-AcStatus; $t.Stop(); return }
			Update-AcStatus; if ($st -ne 'ready') { return }
			Start-AcIndex
			Step-AcIndex
			Update-AcStatus; if (Test-AcIndexSettled) { $t.Stop() }
		} catch { try { $t.Stop() } catch {} }
	}.GetNewClosure())
	$script:AcWarmupTimer = $t
	$t.Start()
}

# One non-selectable dropdown row shown WHILE a live lookup runs. INTERIM: plain text only - an
# animated progress bar can't actually animate here because the lookup blocks the UI thread (the
# animation clock ticks on that same thread), so a bar just freezes on one frame and looks broken.
# The real animated bar returns with the background/async search (which frees the UI thread).
# Must be a top-level function (not inlined in the runQuery closure) - inside a .GetNewClosure()
# $script:StyleDict reads as null, and indexing it threw "Cannot index into a null array".
function New-AcLoadingRow {
	$si = New-Object System.Windows.Controls.ListBoxItem
	$si.IsHitTestVisible = $false
	$tb = New-Object System.Windows.Controls.TextBlock
	$tb.Text = "Preparing to search$([char]0x2026)"
	$tb.Foreground = $script:StyleDict['TextDimBrush']; $tb.FontSize = 12; $tb.FontStyle = 'Italic'
	$si.Content = $tb
	return $si
}

# Animated "Preparing to search..." row shown ONCE while the background worker connects (the UI
# thread is free then, so it animates). A hand-rolled sliding accent segment - the app's themed
# ProgressBar template is determinate-only and won't animate an indeterminate bar. The Loaded
# closure is created inside this function, so it can drive the captured transform safely.
function New-AcConnectingRow {
	$si = New-Object System.Windows.Controls.ListBoxItem
	$si.IsHitTestVisible = $false
	# EXACTLY the home-screen status: search icon + "Preparing tenant search..." + a sliding bar,
	# laid out horizontally. Started inline so the segment animates (the UI thread is free while the
	# background index loads); the track clips the overflow.
	$row = New-Object System.Windows.Controls.StackPanel
	$row.Orientation = 'Horizontal'; $row.VerticalAlignment = 'Center'
	$icon = New-Object System.Windows.Controls.TextBlock
	$icon.Text = [string][char]0xEFD7; $icon.FontFamily = $script:StyleDict['IconFont']; $icon.FontSize = 13
	$icon.Foreground = $script:StyleDict['TextFaintBrush']; $icon.VerticalAlignment = 'Center'
	$label = New-Object System.Windows.Controls.TextBlock
	$label.Text = "Preparing tenant search$([char]0x2026)"; $label.Foreground = $script:StyleDict['TextDimBrush']
	$label.FontSize = 12; $label.FontStyle = 'Italic'; $label.VerticalAlignment = 'Center'
	$label.Margin = New-Object System.Windows.Thickness (5, 0, 0, 0)
	$track = New-Object System.Windows.Controls.Border
	$track.Width = 64; $track.Height = 3; $track.CornerRadius = New-Object System.Windows.CornerRadius 2
	$track.Background = $script:StyleDict['StrokeSoftBrush']; $track.ClipToBounds = $true; $track.VerticalAlignment = 'Center'
	$track.Margin = New-Object System.Windows.Thickness (9, 1, 0, 0)
	$seg = New-Object System.Windows.Controls.Border
	$seg.Height = 3; $seg.Width = 26; $seg.CornerRadius = New-Object System.Windows.CornerRadius 2
	$seg.Background = $script:StyleDict['AccentBrush']; $seg.HorizontalAlignment = 'Left'
	$tt = New-Object System.Windows.Media.TranslateTransform
	$seg.RenderTransform = $tt
	$track.Child = $seg
	[void]$row.Children.Add($icon); [void]$row.Children.Add($label); [void]$row.Children.Add($track)
	$si.Content = $row
	try {
		$anim = New-Object System.Windows.Media.Animation.DoubleAnimation
		$anim.From = -26; $anim.To = 64
		$anim.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromSeconds(0.95))
		$anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
		$tt.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $anim)
	} catch {}
	return $si
}

# Screenshot-only: a dialog showing a field with an open suggestion dropdown of sample rows.
function New-AcPreviewDialog([string]$Title, [string]$FieldLabel, [string]$Typed, $Rows) {
	$w = New-StyledDialog -Title $Title -Icon '&#xE721;' -BodyXaml @"
<StackPanel Margin="16" Width="380">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<TextBlock Text="$FieldLabel" Style="{DynamicResource Dim}"/>
			<TextBox x:Name="AcField" Margin="0,6,0,0" Text="$Typed"/>
			<Border Background="{DynamicResource CardBrush}" BorderBrush="{DynamicResource StrokeBrush}" BorderThickness="1" CornerRadius="8" Padding="3" Margin="0,4,0,0">
				<ListBox x:Name="AcList" Background="Transparent" BorderThickness="0"/>
			</Border>
		</StackPanel>
	</Border>
</StackPanel>
"@
	$list = $w.FindName('AcList')
	foreach ($r in $Rows) { $it = New-Object System.Windows.Controls.ListBoxItem; $it.Content = New-RecipientRow $r[0] $r[1] $r[2]; [void]$list.Items.Add($it) }
	return $w
}

# Attach name/email type-ahead to a TextBox. As the user types, a themed dropdown lists matching
# recipients (name + email, with a type tag for non-user mailboxes); picking one fills in the
# email. Free typing still works, and it stays silent when not connected to a tenant. $Prefer
# floats the field's relevant kind to the top. Never throws - on any error the box stays plain.
function Enable-RecipientAutocomplete($TextBox, [string]$Prefer = 'Any') {
	if (-not $TextBox) { return }
	if ($script:Settings -and $script:Settings.recipientSearch -eq $false) { return }   # disabled in Settings
	Set-FieldWatermark $TextBox 'Name or email address'
	# When this field's dialog is shown, mirror the home-screen search-status light onto it (once per
	# dialog) so the state is visible even though the dialog covers the home screen, and start the
	# warm-up so it updates live. Registered on Loaded (the window is in the tree by then).
	$TextBox.Add_Loaded({
		try {
			$w = [System.Windows.Window]::GetWindow($TextBox)
			if ($w -and -not $w.Resources.Contains('AcReg')) {
				$w.Resources['AcReg'] = $true
				$tgt = Register-AcStatusTarget $w.FindName('DlgSearchStatusPanel') $w.FindName('DlgSearchStatusIcon') $w.FindName('DlgSearchStatusLabel') $w.FindName('DlgSearchStatusBar') $w.FindName('DlgSearchStatusBarTT')
				if ($tgt) { $w.Add_Closed({ Unregister-AcStatusTarget $tgt }.GetNewClosure()) }
				Start-AcWarmup
			}
		} catch {}
	}.GetNewClosure())
	try {
		$borderXaml = @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Background="{DynamicResource CardBrush}" BorderBrush="{DynamicResource StrokeBrush}"
        BorderThickness="1" CornerRadius="8" Padding="3" MaxWidth="660">
  <ListBox x:Name="AcList" Background="Transparent" BorderThickness="0" MaxHeight="264"
           ScrollViewer.HorizontalScrollBarVisibility="Disabled">
    <ListBox.ItemContainerStyle>
      <Style TargetType="ListBoxItem">
        <Setter Property="Padding" Value="8,5"/>
        <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
        <Setter Property="Template">
          <Setter.Value>
            <ControlTemplate TargetType="ListBoxItem">
              <Border x:Name="ib" Background="Transparent" CornerRadius="5" Padding="{TemplateBinding Padding}">
                <ContentPresenter/>
              </Border>
              <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="ib" Property="Background" Value="{DynamicResource CardHoverBrush}"/></Trigger>
                <Trigger Property="IsSelected" Value="True"><Setter TargetName="ib" Property="Background" Value="{DynamicResource SelectionBrush}"/></Trigger>
              </ControlTemplate.Triggers>
            </ControlTemplate>
          </Setter.Value>
        </Setter>
      </Style>
    </ListBox.ItemContainerStyle>
  </ListBox>
</Border>
'@
		$border = Read-XamlString $borderXaml
		[void]$border.Resources.MergedDictionaries.Add($script:StyleDict)
		$list = $border.FindName('AcList')
		$popup = New-Object System.Windows.Controls.Primitives.Popup
		$popup.PlacementTarget = $TextBox
		$popup.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
		$popup.StaysOpen = $false
		$popup.AllowsTransparency = $true
		$popup.Child = $border

		$state = [pscustomobject]@{ Suppress = $false }
		$timer = New-Object System.Windows.Threading.DispatcherTimer
		# Short debounce - only applied before a NETWORK fetch. Local (cached) narrowing runs with
		# no delay at all, straight from TextChanged.
		$timer.Interval = [TimeSpan]::FromMilliseconds(120)

		$choose = {
			if ($list.SelectedItem) {
				$state.Suppress = $true
				$TextBox.Text = [string]$list.SelectedItem.Tag
				try { $TextBox.CaretIndex = $TextBox.Text.Length } catch {}
				$state.Suppress = $false
				$popup.IsOpen = $false
				$TextBox.Focus()
			}
		}.GetNewClosure()

		# Size the dropdown to at least the field width, but let it grow (up to MaxWidth) so long
		# email addresses show in full instead of being clipped.
		$sizePopup = { try { $border.MinWidth = [Math]::Max(260, $TextBox.ActualWidth) } catch {} }.GetNewClosure()

		# Fill the dropdown from a finished matches array (used by both the sync and background paths).
		$renderMatches = {
			param($matches)
			$list.Items.Clear()
			if (-not @($matches).Count) { $popup.IsOpen = $false; return }
			foreach ($m in $matches) {
				$it = New-Object System.Windows.Controls.ListBoxItem
				$it.Content = New-RecipientRow $m.Name $m.Email $m.Label
				$it.Tag = $m.Email
				$it.Add_MouseLeftButtonUp($choose)
				[void]$list.Items.Add($it)
			}
			& $sizePopup
			$popup.IsOpen = $true
		}.GetNewClosure()

		# $pending.Term = a live search queued while the worker is still connecting. An ~80ms poll
		# dispatches it once the worker is ready and renders finished queries, self-stopping when
		# idle. The "preparing" state shows on the dialog/home-screen status light, NOT the dropdown.
		$pending = [pscustomobject]@{ Term = '' }
		$poll = New-Object System.Windows.Threading.DispatcherTimer
		$poll.Interval = [TimeSpan]::FromMilliseconds(80)
		$poll.Add_Tick({
			if (Test-ScriptRunBusy $TextBox) { return }
			try {
				$st = Step-AcWorker
				if ($st -eq 'off') { $poll.Stop(); return }
				if ($st -eq 'connecting' -or $st -eq 'wait') { return }    # still connecting/waiting: keep polling
				# Worker connected - advance the index so the status light stays in sync.
				Start-AcIndex; Step-AcIndex; Update-AcStatus
				if ($pending.Term) { $t = $pending.Term; $pending.Term = ''; Request-AcSearch $t $Prefer 12 $renderMatches; return }
				Step-AcSearch                                              # renders a finished query (reads real $script:AcQ)
				if (Test-AcBusy) { return }                                # a query is still running - keep polling
				$poll.Stop()
			} catch { try { $poll.Stop() } catch {} }
		}.GetNewClosure())

		# Kick off a background lookup. If the worker is ready, dispatch quietly (results just
		# appear). If it's still doing its one-time connect, queue the term - the status light shows
		# "preparing" meanwhile. Returns $false if background search is off / not connected.
		$startAsync = {
			param($term)
			$st = Step-AcWorker
			if ($st -eq 'off' -or $st -eq 'wait') { return $false }   # fall back to live/sync search
			if ($st -eq 'ready') { Request-AcSearch $term $Prefer 12 $renderMatches }
			else { $pending.Term = $term }
			$poll.Start()
			return $true
		}.GetNewClosure()

		$runQuery = {
			if (Test-ScriptRunBusy $TextBox) { return }
			$timer.Stop()
			$term = "$($TextBox.Text)".Trim()
			if (Test-AcIsCompleteEmail $term) { $popup.IsOpen = $false; return }
			# INSTANT: if the tenant's recipients were indexed on sign-in, filter that locally - no
			# network, no wait. Works from ONE character (it's free). This is the common case.
			$idx = Get-AcIndexMatches $term $Prefer 12
			if ($null -ne $idx) { & $renderMatches (@($idx)); return }
			# No index -> live/network search needs at least 2 characters.
			if ($term.Length -lt 2) { $popup.IsOpen = $false; return }
			# Cache hit -> instant, no network round-trip (same in both modes).
			if (-not (Test-AcWouldQueryNetwork $term)) { & $renderMatches (@(Get-RecipientMatches $term $Prefer 12)); return }
			# Background mode: run the lookup off the UI thread (animated bar, no freeze). startAsync
			# self-gates (returns $false when bg is off / not connected), then we fall back to sync.
			if (& $startAsync $term) { return }
			# Synchronous fallback (original behavior): text hint, then a blocking lookup.
			$list.Items.Clear(); [void]$list.Items.Add((New-AcLoadingRow)); & $sizePopup; $popup.IsOpen = $true
			try { $border.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render) } catch {}
			& $renderMatches (@(Get-RecipientMatches $term $Prefer 12))
		}.GetNewClosure()

		$timer.Add_Tick($runQuery)
		# The first time a recipient field is focused for a given tenant, run a one-time warm-up so
		# the first real search isn't cold. Show the "Preparing to search..." hint during it, then
		# clear it (nothing typed yet). After that, focusing does nothing until the tenant changes.
		$TextBox.Add_GotKeyboardFocus({
			$t = "$($TextBox.Text)".Trim()
			if ($t.Length -ge 2 -or (Test-AcIsCompleteEmail $t)) { return }
			# Background mode: start the worker connecting NOW. While it connects (the one time per
			# tenant), show the animated indicator; once ready it disappears and stays quiet.
			if (Test-AcBgEnabled) {
				Start-AcWarmup
				return
			}
			if (-not (Test-AcNeedsWarmup)) { return }
			$list.Items.Clear(); [void]$list.Items.Add((New-AcLoadingRow)); & $sizePopup; $popup.IsOpen = $true
			try { $border.Dispatcher.Invoke([action] {}, [System.Windows.Threading.DispatcherPriority]::Render) } catch {}
			Invoke-AcWarmup
			$popup.IsOpen = $false
		}.GetNewClosure())
		# Local narrowing (cache hit) runs with no delay; a network fetch is debounced. The
		# "Preparing to search..." bar only shows during an actual live lookup (in runQuery) and is
		# replaced the moment results are ready.
		$TextBox.Add_TextChanged({
			if ($state.Suppress) { return }
			$timer.Stop()
			$t = "$($TextBox.Text)".Trim()
			# A complete pasted/typed address has nothing to look up - close it.
			if (Test-AcIsCompleteEmail $t) { $popup.IsOpen = $false; return }
			# Indexed tenant: search instantly from the FIRST character, no debounce.
				if ((Test-AcHasIndex) -and $t.Length -ge 1) { & $runQuery; return }
				# Live search needs >=2 chars; a network fetch is debounced, a cache narrow is instant.
				if ($t.Length -lt 2) { $popup.IsOpen = $false; return }
				if (Test-AcWouldQueryNetwork $t) { $timer.Start() } else { & $runQuery }
		}.GetNewClosure())
		$TextBox.Add_PreviewKeyDown({
			param($s, $e)
			if (-not $popup.IsOpen) { return }
			if ($e.Key -eq 'Down') {
				if ($list.Items.Count) { $list.SelectedIndex = 0; $c = $list.ItemContainerGenerator.ContainerFromIndex(0); if ($c) { [void]$c.Focus() } }
				$e.Handled = $true
			} elseif ($e.Key -eq 'Escape') { $popup.IsOpen = $false; $e.Handled = $true }
			elseif ($e.Key -eq 'Enter' -and $list.SelectedItem) { & $choose; $e.Handled = $true }
		}.GetNewClosure())
		$list.Add_PreviewKeyDown({
			param($s, $e)
			if ($e.Key -eq 'Enter') { & $choose; $e.Handled = $true }
			elseif ($e.Key -eq 'Escape') { $popup.IsOpen = $false; $TextBox.Focus(); $e.Handled = $true }
		}.GetNewClosure())
		$TextBox.Add_LostKeyboardFocus({
			# Leaving the field: stop this field's poll and drop any in-flight background query so a
			# late result can't re-open the dropdown after it's closed.
			$pending.Term = ''
			try { $poll.Stop() } catch {}
			Clear-AcQuery
			if ($popup.IsOpen -and -not $popup.IsKeyboardFocusWithin) { $popup.IsOpen = $false }
		}.GetNewClosure())
	} catch { }
}

# ============================ Active Directory user search ====================================
# Type-ahead for AD USERNAME fields (Block-User, Terminate) - type a full name OR a username and pick
# from a dropdown that shows both. Fills the field with the SamAccountName (what the AD cmdlets want).
# AD ANR (Ambiguous Name Resolution) is local + fast, so this is a plain debounced live query - no
# background worker, index, connect or "preparing" state (unlike the tenant/EXO search). Stays plain
# when the ActiveDirectory module isn't available (e.g. not on a domain controller).
function New-ADUserRow([string]$Name, [string]$Sam, [string]$Upn, [bool]$Enabled, [string]$Tag = '', [switch]$Dim) {
	$g = New-Object System.Windows.Controls.Grid
	$c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength (1, ([System.Windows.GridUnitType]::Star))
	$c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
	$g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
	$sp = New-Object System.Windows.Controls.StackPanel
	$nm = New-Object System.Windows.Controls.TextBlock; $nm.Text = $Name; $nm.Foreground = $script:StyleDict[$(if ($Dim) { 'TextDimBrush' } else { 'TextBrush' })]; $nm.FontSize = 13; $nm.TextTrimming = 'CharacterEllipsis'
	$sub = if ($Upn) { "$Sam  $([char]0x00B7)  $Upn" } else { "$Sam" }
	[void]$sp.Children.Add($nm)
	if ($sub) { $em = New-Object System.Windows.Controls.TextBlock; $em.Text = $sub; $em.Foreground = $script:StyleDict['TextDimBrush']; $em.FontSize = 11; $em.TextTrimming = 'CharacterEllipsis'; [void]$sp.Children.Add($em) }
	if ($Tag) { $tg = New-Object System.Windows.Controls.TextBlock; $tg.Text = $Tag; $tg.Foreground = $script:StyleDict['TextDimBrush']; $tg.FontSize = 11; $tg.TextWrapping = 'Wrap'; [void]$sp.Children.Add($tg) }
	[System.Windows.Controls.Grid]::SetColumn($sp, 0); [void]$g.Children.Add($sp)
	if (-not $Enabled) {
		$lb = New-Object System.Windows.Controls.TextBlock; $lb.Text = 'disabled'; $lb.Foreground = $script:StyleDict['WarnBrush']; $lb.FontSize = 11; $lb.VerticalAlignment = 'Center'; $lb.Margin = '12,0,2,0'
		[System.Windows.Controls.Grid]::SetColumn($lb, 1); [void]$g.Children.Add($lb)
	}
	return $g
}
# Look up AD users matching $Term by name OR username (ANR), newest-typing-first ranked. Returns
# @({Name;Sam;Upn;Enabled}) or @() (too short / no AD module / query error).
function Get-ADUserMatches([string]$Term, [int]$Max = 12) {
	$t = "$Term".Trim()
	if ($t.Length -lt 2) { return @() }
	if (-not (Get-Command Get-ADUser -ErrorAction SilentlyContinue)) { return @() }
	$esc = $t -replace '\\', '\5c' -replace '\*', '\2a' -replace '\(', '\28' -replace '\)', '\29' -replace '/', '\2f'
	$res = @()
	try { $res = @(Get-ADUser -LDAPFilter "(anr=$esc)" -ResultSetSize $Max -Properties DisplayName, SamAccountName, UserPrincipalName, mail, Enabled -ErrorAction Stop) } catch { return @() }
	$rows = foreach ($u in $res) {
		$nm = if ("$($u.DisplayName)".Trim()) { "$($u.DisplayName)" } else { "$($u.Name)" }
		$up = if ("$($u.UserPrincipalName)".Trim()) { "$($u.UserPrincipalName)" } elseif ("$($u.mail)".Trim()) { "$($u.mail)" } else { '' }
		[pscustomobject]@{ Name = $nm; Sam = "$($u.SamAccountName)"; Upn = $up; Enabled = [bool]$u.Enabled }
	}
	$ic = [System.StringComparison]::OrdinalIgnoreCase
	return @($rows | Sort-Object @{ Expression = { if ("$($_.Name)".StartsWith($t, $ic) -or "$($_.Sam)".StartsWith($t, $ic)) { 0 } else { 1 } } }, Name | Select-Object -First $Max)
}
# True if the Active Directory PowerShell module is usable here (cmdlets already loaded, or it can
# be imported). The AD scripts need it; on a machine without it (no RSAT tools / not a domain
# controller) Get-ADUser isn't recognized, so callers check this FIRST and show a clear message
# instead of a raw "'Get-ADUser' is not recognized" error. Note: a plain Import-Module of a missing
# module only WARNS and keeps going, so the old code failed later with that cryptic command error.
function Test-ADModule {
	if (Get-Command Get-ADUser -ErrorAction SilentlyContinue) { return $true }
	try { Import-Module ActiveDirectory -ErrorAction Stop } catch { return $false }
	return [bool](Get-Command Get-ADUser -ErrorAction SilentlyContinue)
}
# Shared, friendly message when the AD module is missing.
$script:ADMissingMsg = "This computer doesn't have the Active Directory module, so nothing was changed. Run this on the server (a domain controller), or on a machine with the RSAT ""Active Directory Domain Services"" tools installed (Windows: Settings > Optional features > Add a feature > ""RSAT: Active Directory Domain Services and Lightweight Directory Services Tools"")."
# Up-front gate for a script that needs Active Directory: if the module isn't here, pop the clear
# message IMMEDIATELY (so you know the moment you open it) and return $false so the caller can stop
# before opening its dialog - you just click OK and you're back on the script list.
function Confirm-ADAvailable {
	if (Test-ADModule) { return $true }
	Show-Notice 'Active Directory not available' $script:ADMissingMsg 'Warn'
	return $false
}

# ----- Set-UserAccountState (v3.4.19): the "Enable / Disable AD account" tool's read-only helpers -----
# Type-ahead finder for the dropdown: an ANR name/username search (same shape as Get-ADUserMatches) that
# returns PICKER rows (so Enable-ADUserAutocomplete -PassThru can show + pick them). Read-only: the ONLY
# cmdlet it calls is Get-ADUser. On a problem it returns ONE info row (greyed, not pickable), never a throw
# and never "not found" for an AD/connection error. No name, username or identifier is written to any log.
# Rows: @{ Name; Sam; Upn; Enabled; QueryText; IsInfo; Pickable; Reason; Tag }.
function Find-AdUsersForEnableDisable([string]$Text) {
	$t = "$Text".Trim()
	if ($t.Length -lt 2) { return @() }   # too short: no list, never "not found"
	function InfoRow([string]$Reason) { [pscustomobject]@{ Name = ''; Sam = ''; Upn = ''; Enabled = $true; QueryText = $t; IsInfo = $true; Pickable = $false; Reason = $Reason; Tag = '' } }
	if (-not (Test-ADModule)) { return @(InfoRow "Couldn't check AD: the Active Directory module isn't available.") }
	$esc = $t -replace '\\', '\5c' -replace '\*', '\2a' -replace '\(', '\28' -replace '\)', '\29' -replace '/', '\2f'
	$res = @()
	try { $res = @(Get-ADUser -LDAPFilter "(anr=$esc)" -ResultSetSize 12 -Properties DisplayName, SamAccountName, UserPrincipalName, mail, Enabled -ErrorAction Stop) }
	catch { return @(InfoRow "Couldn't check AD ($($_.Exception.GetType().Name)).") }
	if (-not $res.Count) { return @(InfoRow 'No AD user found for that') }
	$ic = [System.StringComparison]::OrdinalIgnoreCase
	$rows = foreach ($u in $res) {
		$nm = if ("$($u.DisplayName)".Trim()) { "$($u.DisplayName)" } else { "$($u.Name)" }
		$up = if ("$($u.UserPrincipalName)".Trim()) { "$($u.UserPrincipalName)" } elseif ("$($u.mail)".Trim()) { "$($u.mail)" } else { '' }
		[pscustomobject]@{ Name = $nm; Sam = "$($u.SamAccountName)"; Upn = $up; Enabled = [bool]$u.Enabled; QueryText = $t; IsInfo = $false; Pickable = $true; Reason = ''; Tag = '' }
	}
	return @($rows | Sort-Object @{ Expression = { if ("$($_.Name)".StartsWith($t, $ic) -or "$($_.Sam)".StartsWith($t, $ic)) { 0 } else { 1 } } }, Name | Select-Object -First 12)
}

# Read the current enabled / locked-out state of ONE account, EXACTLY by sAMAccountName. Read-only (one
# Get-ADUser, -ResultSetSize 1, exact -Filter with the single quote doubled - never -Identity, a wildcard
# or an LDAP filter built from raw text). Fails CLOSED: a thrown AD/connection error returns Found=$false
# with Error set (so the caller never treats "couldn't read" as a safe state and never changes anything).
# Returns @{ Found; Sam; Name; Enabled; LockedOut; Error }.
function Read-AdAccountStatus([string]$Sam) {
	$s = "$Sam".Trim()
	if (-not $s) { return @{ Found = $false; Sam = ''; Name = ''; Enabled = $false; LockedOut = $false; Error = 'no username' } }
	$q = $s.Replace("'", "''")
	try {
		$u = @(Get-ADUser -Filter "SamAccountName -eq '$q'" -ResultSetSize 1 -Properties DisplayName, Enabled, LockedOut -ErrorAction Stop)
		if (-not $u.Count) { return @{ Found = $false; Sam = ''; Name = ''; Enabled = $false; LockedOut = $false; Error = '' } }
		$nm = if ("$($u[0].DisplayName)".Trim()) { "$($u[0].DisplayName)" } else { "$($u[0].Name)" }
		return @{ Found = $true; Sam = "$($u[0].SamAccountName)"; Name = $nm; Enabled = [bool]$u[0].Enabled; LockedOut = [bool]$u[0].LockedOut; Error = '' }
	} catch { return @{ Found = $false; Sam = ''; Name = ''; Enabled = $false; LockedOut = $false; Error = "$($_.Exception.Message)" } }
}

# Read-only, EXACT Active Directory lookup for the Terminate dialog's "AD user" box (v3.4.13). Takes a
# typed username OR a pasted email address, proves it maps to exactly one real account, and returns a
# small result the dialog shows and that gates the disable. It NEVER changes anything: the only AD cmdlet
# it calls is Get-ADUser (always -ErrorAction Stop, -ResultSetSize 2, an EXACT -Filter on SamAccountName /
# UserPrincipalName / mail - never a wildcard, a fuzzy name search, an LDAP filter or -Identity). A
# username that matches a DIFFERENT person than the pasted email is a Mismatch (nothing is confirmed); an
# AD or connection error is Error ("Couldn't check AD"), never NotFound. Only the display name and
# sAMAccountName ever leave this function - no DN, SID, GUID, UPN or mail. It also writes ONE fixed
# transcript line per call ("AD lookup: found | not found | couldn't check"), with no identifier.
# Returns @{ State; Sam; DisplayName; ViaAddress; Message }, State one of
#   Found | NotFound | Ambiguous | Mismatch | Invalid | Unavailable | Error.
function Resolve-AdUserForTerminate([string]$Text) {
	$props = 'SamAccountName', 'DisplayName', 'UserPrincipalName', 'mail', 'proxyAddresses'
	# single exit, so there's exactly one fixed transcript line per call and no identifier is logged
	function Done($r) {
		$w = switch ("$($r.State)") { 'Found' { 'found' } 'Error' { "couldn't check" } 'Unavailable' { "couldn't check" } default { 'not found' } }
		Write-Host "AD lookup: $w"
		return $r
	}
	# a value that could be a sAMAccountName: 1-20 chars, no surrounding space, no control chars, none of the
	# illegal username characters, not a SID, not a GUID. NEVER trims a long value down to 20 - too long = not a name.
	function Test-UsableSam([string]$v) {
		if ($v.Length -lt 1 -or $v.Length -gt 20) { return $false }
		if ($v -ne $v.Trim()) { return $false }
		if ($v -match '[\x00-\x1f]') { return $false }
		if ($v -match '[ "/\\\[\]:;|=,+*?<>@]') { return $false }
		if ($v -match '^S-1-') { return $false }
		if ($v -match '^\{?[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}?$') { return $false }
		return $true
	}
	# one EXACT equals filter. Returns @{ Rows; Error }: Error is a thrown exception message (caller -> State=Error),
	# Rows is 0..2 accounts (capped by -ResultSetSize 2). The single quote in a value is doubled for the filter. A
	# scriptblock (not a nested function) so the only Get-ADUser call is attributed to Resolve-AdUserForTerminate.
	$exactFilter = {
		param([string]$Field, [string]$Value)
		$esc = $Value -replace "'", "''"
		try { return @{ Rows = @(Get-ADUser -Filter "$Field -eq '$esc'" -ResultSetSize 2 -Properties $props -ErrorAction Stop); Error = $null } }
		catch { return @{ Rows = @(); Error = "$($_.Exception.Message)" } }
	}
	function New-FoundResult($u, [bool]$via) {
		$nm = if ("$($u.DisplayName)".Trim()) { "$($u.DisplayName)" } else { "$($u.SamAccountName)" }
		$m = "Found: $nm ($($u.SamAccountName))" + $(if ($via) { ' - matched by email address' } else { '' })
		# Mail + ProxyAddresses travel on the Found result so Block's "Email doesn't match" check reads them from
		# this same (actually-performed) read - never logged; the one fixed transcript line above is unchanged.
		return @{ State = 'Found'; Sam = "$($u.SamAccountName)"; DisplayName = $nm; ViaAddress = $via; Message = $m; Mail = "$($u.mail)"; ProxyAddresses = @($u.proxyAddresses) }
	}

	$t = "$Text".Trim()
	if (-not $t) { return (Done @{ State = 'Invalid'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = 'Enter a name, username or email.' }) }
	if (-not (Test-ADModule)) { return (Done @{ State = 'Unavailable'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "Couldn't check AD: the Active Directory module isn't available on this computer." }) }

	# Is the text a usable email address? EXACTLY one "@", both sides non-empty, no whitespace, no "=", no
	# query-breaking characters, and not a distinguished name. Otherwise it must be a plain username.
	$isEmail = $false
	if ($t -match '@') {
		if (($t -match '^[^\s@=]+@[^\s@=]+$') -and ($t -notmatch '[*()\\\[\]<>;:,"|?]') -and ($t -notmatch '^(CN|OU|DC)=')) { $isEmail = $true }
		else { return (Done @{ State = 'Invalid'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "That isn't a valid email address." }) }
	}

	if (-not $isEmail) {
		if (-not (Test-UsableSam $t)) { return (Done @{ State = 'Invalid'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "That isn't a valid username." }) }
		$q = & $exactFilter 'SamAccountName' $t
		if ($q.Error) { return (Done @{ State = 'Error'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "Couldn't check AD: $($q.Error)" }) }
		if ($q.Rows.Count -eq 0) { return (Done @{ State = 'NotFound'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "No AD user with username $t" }) }
		if ($q.Rows.Count -ge 2) { return (Done @{ State = 'Ambiguous'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "More than one AD user matched $t. Type the exact username." }) }
		return (Done (New-FoundResult $q.Rows[0] $false))
	}

	# ---- email path ----
	$namePart = $t.Substring(0, $t.IndexOf('@'))
	$ranName = $false
	if (Test-UsableSam $namePart) {
		$ranName = $true
		$q = & $exactFilter 'SamAccountName' $namePart
		if ($q.Error) { return (Done @{ State = 'Error'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "Couldn't check AD: $($q.Error)" }) }
		if ($q.Rows.Count -ge 2) { return (Done @{ State = 'Ambiguous'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "More than one AD user matched $namePart. Type the exact username." }) }
		if ($q.Rows.Count -eq 1) {
			$u = $q.Rows[0]
			# the pasted address must equal THIS account's UPN, mail, or a proxyAddresses entry (case-insensitive;
			# a leading "smtp:" of any case is stripped first). The raw "SMTP:..." string is never compared.
			$addrs = [System.Collections.Generic.List[string]]::new()
			if ("$($u.UserPrincipalName)".Trim()) { [void]$addrs.Add("$($u.UserPrincipalName)") }
			if ("$($u.mail)".Trim()) { [void]$addrs.Add("$($u.mail)") }
			foreach ($p in @($u.proxyAddresses)) { $ps = "$p"; if ($ps -match '^smtp:') { [void]$addrs.Add($ps.Substring(5)) } }
			$match = $false
			foreach ($a in $addrs) { if ([string]::Equals($a, $t, [System.StringComparison]::OrdinalIgnoreCase)) { $match = $true; break } }
			if ($match) { return (Done (New-FoundResult $u $false)) }
			$nm = if ("$($u.DisplayName)".Trim()) { "$($u.DisplayName)" } else { "$($u.SamAccountName)" }
			return (Done @{ State = 'Mismatch'; Sam = ''; DisplayName = $nm; ViaAddress = $false; Message = "This username belongs to a different account: $nm ($($u.SamAccountName))" })
		}
		# 0 rows on the name -> fall through to the address lookups
	}
	foreach ($f in 'UserPrincipalName', 'mail') {
		$q = & $exactFilter $f $t
		if ($q.Error) { return (Done @{ State = 'Error'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = "Couldn't check AD: $($q.Error)" }) }
		if ($q.Rows.Count -ge 2) { return (Done @{ State = 'Ambiguous'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = 'More than one AD user has that email address.' }) }
		if ($q.Rows.Count -eq 1) { return (Done (New-FoundResult $q.Rows[0] $true)) }
	}
	$nf = if ($ranName) { "No AD user with username $namePart" } else { 'No AD user with that email address' }
	return (Done @{ State = 'NotFound'; Sam = ''; DisplayName = ''; ViaAddress = $false; Message = $nf })
}

# v3.4.15: the Terminate "AD user" box is now a pick-from-list picker. These plain, read-only helpers do
# the logic the picker shows; the WPF lives in Enable-ADUserAutocomplete. They never change anything.

# True if $v could be a sAMAccountName (an EXACT copy of Resolve-AdUserForTerminate's nested Test-UsableSam
# rules; kept as its own function so a bad pick can never reach the re-verify). 1-20 chars, no surrounding
# space, no control chars, none of the illegal username characters, not a SID, not a GUID.
function Test-AdSamUsable([string]$v) {
	if ($v.Length -lt 1 -or $v.Length -gt 20) { return $false }
	if ($v -ne $v.Trim()) { return $false }
	if ($v -match '[\x00-\x1f]') { return $false }
	if ($v -match '[ "/\\\[\]:;|=,+*?<>@]') { return $false }
	if ($v -match '^S-1-') { return $false }
	if ($v -match '^\{?[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\}?$') { return $false }
	return $true
}

# Clean a pasted "address" into the bare email, so an Outlook "Name <addr>", a trailing ";"/"," or a
# "mailto:" still reaches the list. Order matters (see v3.4.15 spec). Any zero-width/control char left
# INSIDE the text still fails Test-PickAddress afterwards.
function ConvertTo-PlainAddress([string]$Text) {
	$s = "$Text".Trim().Trim([char]0x00A0)
	if ($s -match '^(?i)mailto:') { $s = $s.Substring(7) }
	$lt = $s.LastIndexOf('<')
	if ($lt -ge 0) { $gt = $s.IndexOf('>', $lt); if ($gt -gt $lt) { $s = $s.Substring($lt + 1, $gt - $lt - 1) } }
	$s = $s.Trim()
	if ($s.Length -ge 2 -and $s[0] -eq '"' -and $s[$s.Length - 1] -eq '"') { $s = $s.Substring(1, $s.Length - 2) }
	$s = $s.TrimEnd(';', ',').Trim()
	# LAST step before the allow-list: strip leading/trailing zero-width + non-breaking spaces.
	$s = $s.Trim([char]0x200B, [char]0x200C, [char]0x200D, [char]0x2060, [char]0xFEFF, [char]0x00A0)
	return $s
}

# True only if $Original holds exactly one "@", neither $Original nor $Addr carries a control or zero-width
# character, and $Addr is a plain local@domain of at most 254 chars. Never builds an AD filter from raw text.
function Test-PickAddress([string]$Addr, [string]$Original) {
	$o = "$Original"; $a = "$Addr"
	if (@([regex]::Matches($o, '@')).Count -ne 1) { return $false }
	$bad = '[\x00-\x1f\x7f-\x9f\u200B-\u200D\u2060\uFEFF]'
	if ($o -match $bad) { return $false }
	if ($a -match $bad) { return $false }
	if ($a.Length -gt 254) { return $false }
	if ($a -notmatch "^[A-Za-z0-9._%+'-]+@[A-Za-z0-9.-]+$") { return $false }
	return $true
}

# v3.4.18: should Block warn "Email doesn't match" for a picked account? Pure test, no logging, no AD/Exchange
# call, no domain logic and no sign-in/accepted-domain dependency. True ONLY when the account carries at least one
# of its OWN non-empty email addresses - its 'mail' and/or a proxyAddresses entry starting 'smtp:' (any case; the
# prefix is stripped) - and NONE of them equals $Email (trimmed, case-insensitive). UserPrincipalName is NOT an
# email here. An account with empty mail and no smtp proxy has "no email of its own" and never warns (even if its
# UPN differs). $Email is the address being terminated; $Mail/$ProxyAddresses come from Block's own re-verify read.
function Test-TermEmailWarn([string]$Email, [string]$Mail, $ProxyAddresses) {
	$cmp = "$Email".Trim()
	if ($cmp -eq '') { return $false }
	$own = [System.Collections.Generic.List[string]]::new()
	$m = "$Mail".Trim(); if ($m) { [void]$own.Add($m) }
	foreach ($p in @($ProxyAddresses)) { $ps = "$p"; if ($ps -match '^(?i)smtp:') { $v = $ps.Substring(5).Trim(); if ($v) { [void]$own.Add($v) } } }
	if ($own.Count -eq 0) { return $false }   # no email of its own -> never warn
	foreach ($a in $own) { if ([string]::Equals($a, $cmp, [System.StringComparison]::OrdinalIgnoreCase)) { return $false } }
	return $true
}

# Cached "the AD module isn't here" flag so the picker doesn't retry the import on every keystroke.
# Terminate clears it when the dialog opens.
$script:AdPickModuleFailed = $false

# Read-only finder for the Terminate "AD user" picker. Returns @({ Name; Sam; Upn; Enabled; How; QueryText;
# QueryAddress; IsInfo; Pickable; Reason; Tag }) - real accounts to pick, or a single info row. It ONLY calls
# Get-ADUser (one escaped anr query for a name/username, or exact -eq filters for an email), never a wildcard,
# -Identity, or an LDAP filter built from raw text. An AD error is an info row, never "not found", never a
# pick. Nothing it returns or logs carries the text, address, name or Sam.
function Find-AdUsersForTerminatePick([string]$Text) {
	$t = "$Text".Trim()
	$props = 'UserPrincipalName', 'mail', 'proxyAddresses', 'DisplayName', 'SamAccountName', 'Enabled'
	$info = {
		param([string]$msg)
		[pscustomobject]@{ Name = ''; Sam = ''; Upn = ''; Enabled = $true; How = ''; QueryText = $t; QueryAddress = ''; IsInfo = $true; Pickable = $false; Reason = $msg; Tag = ''; EmailMismatch = $false }
	}
	if ($t.Length -lt 2) { return @() }
	if ($script:AdPickModuleFailed) { return @((& $info "Couldn't check AD: the Active Directory module isn't available.")) }
	if (-not (Test-ADModule)) { $script:AdPickModuleFailed = $true; return @((& $info "Couldn't check AD: the Active Directory module isn't available.")) }

	$mkName = { param($u) if ("$($u.DisplayName)".Trim()) { "$($u.DisplayName)" } else { "$($u.Name)" } }
	$mkUpn = { param($u) if ("$($u.UserPrincipalName)".Trim()) { "$($u.UserPrincipalName)" } elseif ("$($u.mail)".Trim()) { "$($u.mail)" } else { '' } }
	$noPickReason = "That account name can't be used here."
	try {
		if ($t -notmatch '@') {
			# ---- name / username path: one escaped ANR query ----
			if ($t -match '[\x00-\x1f\x7f-\x9f]') { return @((& $info 'Type a name or username')) }
			$esc = $t -replace '\\', '\5c' -replace '\*', '\2a' -replace '\(', '\28' -replace '\)', '\29' -replace '/', '\2f'
			$res = @(Get-ADUser -LDAPFilter "(anr=$esc)" -ResultSetSize 12 -Properties $props -ErrorAction Stop)
			$rows = foreach ($u in $res) {
				$sam = "$($u.SamAccountName)"; $pick = Test-AdSamUsable $sam
				[pscustomobject]@{ Name = (& $mkName $u); Sam = $sam; Upn = (& $mkUpn $u); Enabled = [bool]$u.Enabled; How = 'username'; QueryText = $t; QueryAddress = ''; IsInfo = $false; Pickable = $pick; Reason = $(if (-not $pick) { $noPickReason } else { '' }); Tag = ''; EmailMismatch = $false }
			}
			$ic = [System.StringComparison]::OrdinalIgnoreCase
			$rows = @($rows | Sort-Object @{ Expression = { if ([string]::Equals("$($_.Sam)", $t, $ic)) { 0 } else { 1 } } }, Name | Select-Object -First 12)
			if (-not $rows.Count) { return @((& $info 'No AD user found for that')) }
			return @($rows)
		}

		# ---- email path ----
		$addr = ConvertTo-PlainAddress $t
		# the Original we check is $t with leading/trailing zero-width + NBSP stripped (matching the cleaner), so a
		# paste with a zero-width at either END still reaches the list; one left INSIDE the text still fails.
		$otrim = "$t".Trim([char]0x200B, [char]0x200C, [char]0x200D, [char]0x2060, [char]0xFEFF, [char]0x00A0)
		if (-not (Test-PickAddress $addr $otrim)) { return @((& $info 'Paste one email address')) }
		$exact = { param([string]$Field, [string]$Value) $esc = $Value -replace "'", "''"; @(Get-ADUser -Filter "$Field -eq '$esc'" -ResultSetSize 2 -Properties $props -ErrorAction Stop) }
		$addrMatches = {
			param($u)
			$c = [System.Collections.Generic.List[string]]::new()
			if ("$($u.UserPrincipalName)".Trim()) { [void]$c.Add("$($u.UserPrincipalName)") }
			if ("$($u.mail)".Trim()) { [void]$c.Add("$($u.mail)") }
			foreach ($p in @($u.proxyAddresses)) { $ps = "$p"; if ($ps -match '^(?i)smtp:') { [void]$c.Add($ps.Substring(5)) } }
			foreach ($x in $c) { if ([string]::Equals($x, $addr, [System.StringComparison]::OrdinalIgnoreCase)) { return $true } }
			return $false
		}
		$addrHits = [ordered]@{}
		foreach ($qf in @(@{ F = 'UserPrincipalName'; V = $addr }, @{ F = 'mail'; V = $addr }, @{ F = 'proxyAddresses'; V = ('smtp:' + $addr) }, @{ F = 'proxyAddresses'; V = ('SMTP:' + $addr) })) {
			if (-not (Test-PickAddress $addr $otrim)) { break }   # re-check before EACH exact query
			foreach ($u in (& $exact $qf.F $qf.V)) { $addrHits["$($u.SamAccountName)"] = $u }
		}
		$nameHits = [ordered]@{}
		$namePart = $addr.Substring(0, $addr.IndexOf('@'))
		if ((Test-AdSamUsable $namePart) -and (Test-PickAddress $addr $otrim)) {
			foreach ($u in (& $exact 'SamAccountName' $namePart)) { $nameHits["$($u.SamAccountName)"] = $u }
		}
		$sams = [System.Collections.Generic.List[string]]::new()
		foreach ($k in $addrHits.Keys) { if (-not $sams.Contains("$k")) { [void]$sams.Add("$k") } }
		foreach ($k in $nameHits.Keys) { if (-not $sams.Contains("$k")) { [void]$sams.Add("$k") } }
		$droppedUnverified = $false
		$rows = [System.Collections.Generic.List[object]]::new()
		foreach ($sam in $sams) {
			$u = if ($addrHits.Contains($sam)) { $addrHits[$sam] } else { $nameHits[$sam] }
			$verified = (& $addrMatches $u)
			$inName = $nameHits.Contains($sam)
			if ($verified) { $how = 'email' }
			elseif ($inName) { $how = 'username' }   # v3.4.18: no "username only" label; the Block-time check decides the warning
			else { $droppedUnverified = $true; continue }
			$s = "$($u.SamAccountName)"; $pick = Test-AdSamUsable $s
			# v3.4.18: the finder no longer decides the email warning (no domain lookup here). Block re-reads the picked
			# account and asks "Email doesn't match" only when the account has its own different email. Tag is always blank.
			$rows.Add([pscustomobject]@{ Name = (& $mkName $u); Sam = $s; Upn = (& $mkUpn $u); Enabled = [bool]$u.Enabled; How = $how; QueryText = $t; QueryAddress = $addr; IsInfo = $false; Pickable = $pick; Reason = $(if (-not $pick) { $noPickReason } else { '' }); Tag = ''; EmailMismatch = $false })
		}
		$rows = @($rows | Sort-Object @{ Expression = { if ($_.How -eq 'email') { 0 } else { 1 } } }, Name | Select-Object -First 12)
		if (-not $rows.Count) {
			if ($droppedUnverified) { return @((& $info "Couldn't verify that email against an AD account - type the username")) }
			return @((& $info 'No AD user found for that'))
		}
		return @($rows)
	} catch {
		return @((& $info "Couldn't check AD ($($_.Exception.GetType().Name))."))
	}
}

function Enable-ADUserAutocomplete($TextBox, [scriptblock]$OnPick = $null, [scriptblock]$Finder = $null, [switch]$AlwaysOn, [switch]$PassThru) {
	if (-not $TextBox) { return }
	$picker = [bool]($OnPick -or $Finder -or $AlwaysOn -or $PassThru)
	if (-not $AlwaysOn) {
		if ($script:Settings -and $script:Settings.recipientSearch -eq $false) { return }
		if (-not (Get-Command Get-ADUser -ErrorAction SilentlyContinue)) { return }   # no AD module - leave the field plain
	}
	Set-FieldWatermark $TextBox 'Name or username'
	try {
		$border = Read-XamlString @'
<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Background="{DynamicResource CardBrush}" BorderBrush="{DynamicResource StrokeBrush}"
        BorderThickness="1" CornerRadius="8" Padding="3" MaxWidth="660">
  <ListBox x:Name="AcList" Background="Transparent" BorderThickness="0" MaxHeight="264"
           ScrollViewer.HorizontalScrollBarVisibility="Disabled">
    <ListBox.ItemContainerStyle>
      <Style TargetType="ListBoxItem">
        <Setter Property="Padding" Value="8,5"/>
        <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
        <Setter Property="Template">
          <Setter.Value>
            <ControlTemplate TargetType="ListBoxItem">
              <Border x:Name="ib" Background="Transparent" CornerRadius="5" Padding="{TemplateBinding Padding}">
                <ContentPresenter/>
              </Border>
              <ControlTemplate.Triggers>
                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="ib" Property="Background" Value="{DynamicResource CardHoverBrush}"/></Trigger>
                <Trigger Property="IsSelected" Value="True"><Setter TargetName="ib" Property="Background" Value="{DynamicResource SelectionBrush}"/></Trigger>
              </ControlTemplate.Triggers>
            </ControlTemplate>
          </Setter.Value>
        </Setter>
      </Style>
    </ListBox.ItemContainerStyle>
  </ListBox>
</Border>
'@
		[void]$border.Resources.MergedDictionaries.Add($script:StyleDict)
		$list = $border.FindName('AcList')
		$popup = New-Object System.Windows.Controls.Primitives.Popup
		$popup.PlacementTarget = $TextBox
		$popup.Placement = [System.Windows.Controls.Primitives.PlacementMode]::Bottom
		$popup.StaysOpen = $false
		$popup.AllowsTransparency = $true
		$popup.Child = $border
		$state = [pscustomobject]@{ Suppress = $false }
		$timer = New-Object System.Windows.Threading.DispatcherTimer
		$timer.Interval = [TimeSpan]::FromMilliseconds(250)   # debounce a live AD query
		$choose = {
			if ($picker) {
				# v3.4.15 picker: take the row from DataContext. A row from a stale query (its QueryText no
				# longer equals the box) is NEVER picked - we close, re-run, and let the user pick again.
				$it = $list.SelectedItem
				if (-not $it) { return }
				$row = $it.DataContext
				if (-not $row -or $row.IsInfo -or -not $row.Pickable -or -not "$($row.Sam)".Trim()) { return }
				if ("$($row.QueryText)" -ne "$($TextBox.Text)".Trim()) { $popup.IsOpen = $false; $timer.Stop(); $timer.Start(); return }   # stale row: re-query, never pick
				$timer.Stop()
				$state.Suppress = $true
				$TextBox.Text = [string]$row.Sam
				try { $TextBox.CaretIndex = $TextBox.Text.Length } catch {}
				$state.Suppress = $false
				$popup.IsOpen = $false
				$TextBox.Focus()
				if ($OnPick) { & $OnPick $row }
				return
			}
			if ($list.SelectedItem) {
				$state.Suppress = $true
				$TextBox.Text = [string]$list.SelectedItem.Tag   # SamAccountName
				try { $TextBox.CaretIndex = $TextBox.Text.Length } catch {}
				$state.Suppress = $false
				$popup.IsOpen = $false
				$TextBox.Focus()
			}
		}.GetNewClosure()
		$sizePopup = { try { $border.MinWidth = [Math]::Max(260, $TextBox.ActualWidth) } catch {} }.GetNewClosure()
		# Programmatic open used by the Terminate Block button (and the live tick). $hint (optional) shows as a
		# dimmed header row. Info rows and non-pickable rows are greyed and disabled.
		$openList = {
			param($rows, $hint)
			$list.Items.Clear()
			$arr = @($rows)
			if ("$hint".Trim()) {
				$hi = New-Object System.Windows.Controls.ListBoxItem
				$hi.Content = New-ADUserRow "$hint" '' '' $true '' -Dim
				$hi.IsEnabled = $false
				[void]$list.Items.Add($hi)
			}
			foreach ($m in $arr) {
				$it = New-Object System.Windows.Controls.ListBoxItem
				if ($m.IsInfo) { $it.Content = New-ADUserRow "$($m.Reason)" '' '' $true '' -Dim; $it.IsEnabled = $false }
				elseif (-not $m.Pickable) { $it.Content = New-ADUserRow "$($m.Name)" "$($m.Sam)" "$($m.Upn)" ([bool]$m.Enabled) "$($m.Reason)" -Dim; $it.IsEnabled = $false }
				else { $it.Content = New-ADUserRow "$($m.Name)" "$($m.Sam)" "$($m.Upn)" ([bool]$m.Enabled) "$($m.Tag)" }
				$it.Tag = $m.Sam
				$it.DataContext = $m
				$it.Add_MouseLeftButtonUp($choose)
				[void]$list.Items.Add($it)
			}
			# preselect an exact single pickable match (never auto-pick)
			$cur = "$($TextBox.Text)".Trim()
			$pk = @($arr | Where-Object { $_.Pickable -and [string]::Equals("$($_.Sam)", $cur, [System.StringComparison]::OrdinalIgnoreCase) })
			if ($pk.Count -eq 1) { for ($i = 0; $i -lt $list.Items.Count; $i++) { if ($list.Items[$i].DataContext -eq $pk[0]) { $list.SelectedIndex = $i; break } } }
			& $sizePopup
			$popup.IsOpen = $true
		}.GetNewClosure()
		$renderMatches = {
			param($matches)
			if ($picker) { & $openList $matches ''; return }
			$list.Items.Clear()
			if (-not @($matches).Count) { $popup.IsOpen = $false; return }
			foreach ($m in $matches) {
				$it = New-Object System.Windows.Controls.ListBoxItem
				$it.Content = New-ADUserRow $m.Name $m.Sam $m.Upn $m.Enabled
				$it.Tag = $m.Sam
				$it.Add_MouseLeftButtonUp($choose)
				[void]$list.Items.Add($it)
			}
			& $sizePopup
			$popup.IsOpen = $true
		}.GetNewClosure()
		$runQuery = {
			if (Test-ScriptRunBusy $TextBox) { return }
			$timer.Stop()
			$t = "$($TextBox.Text)".Trim()
			if ($t.Length -lt 2) { $popup.IsOpen = $false; return }
			if ($picker) {
				$rows = if ($Finder) { @(& $Finder $t) } else { @(Get-ADUserMatches $t 12) }
				if ("$($TextBox.Text)".Trim() -ne $t) { return }   # box changed during the finder - drop
				& $renderMatches $rows
				return
			}
			& $renderMatches (@(Get-ADUserMatches $t 12))
		}.GetNewClosure()
		$timer.Add_Tick($runQuery)
		$TextBox.Add_TextChanged({
			if ($state.Suppress) { return }
			$timer.Stop()
			$t = "$($TextBox.Text)".Trim()
			if ($t.Length -lt 2) { $popup.IsOpen = $false; return }
			$timer.Start()
		}.GetNewClosure())
		$TextBox.Add_PreviewKeyDown({
			param($s, $e)
			if (-not $popup.IsOpen) { return }
			if ($e.Key -eq 'Down') {
				if ($list.Items.Count) { $list.SelectedIndex = 0; $c = $list.ItemContainerGenerator.ContainerFromIndex(0); if ($c) { [void]$c.Focus() } }
				$e.Handled = $true
			} elseif ($e.Key -eq 'Escape') { $popup.IsOpen = $false; $e.Handled = $true }
			elseif ($e.Key -eq 'Enter' -and $list.SelectedItem) { & $choose; $e.Handled = $true }
		}.GetNewClosure())
		$list.Add_PreviewKeyDown({
			param($s, $e)
			if ($e.Key -eq 'Enter') { & $choose; $e.Handled = $true }
			elseif ($e.Key -eq 'Escape') { $popup.IsOpen = $false; $TextBox.Focus(); $e.Handled = $true }
		}.GetNewClosure())
		$TextBox.Add_LostKeyboardFocus({
			if ($popup.IsOpen -and -not $popup.IsKeyboardFocusWithin) { $popup.IsOpen = $false }
		}.GetNewClosure())
		if ($PassThru) {
			# A small handle the caller drives. Open() defers through the Dispatcher at Input priority so the
			# Block button's own mouse-up doesn't immediately close a StaysOpen=false popup, then focuses the box.
			$handle = [pscustomobject]@{ Popup = $popup }
			$handle | Add-Member -MemberType ScriptMethod -Name Open -Value {
				param($rows, $hint)
				# Copy EVERY value the deferred block needs into locals, then close over THOSE. A GetNewClosure on a
				# block that still named $rows/$hint (Open's own params) would lose them when WPF runs it later -
				# the list would open with one blank row. $openList/$TextBox are script-scope-reachable but we pin
				# them too so the captured closure is self-contained.
				$ol = $openList; $tb = $TextBox; $r = $rows; $hh = $hint
				$cb = { & $ol $r $hh; try { [void]$tb.Focus() } catch {} }.GetNewClosure()
				try { $tb.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Input, [action]$cb) | Out-Null }
				catch { & $openList $rows $hint }
			}.GetNewClosure()
			$handle | Add-Member -MemberType ScriptMethod -Name Close -Value { $popup.IsOpen = $false }.GetNewClosure()
			return $handle
		}
	} catch { }
}


# Reads a bounded integer out of a plain TextBox (replaces WinForms NumericUpDown)
function Get-NumericValue($TextBox, [int]$Max = 100) {
	$n = 0
	[void][int]::TryParse(([string]$TextBox.Text).Trim(), [ref]$n)
	return [Math]::Max(0, [Math]::Min($Max, $n))
}

# Wraps a TextBox so ported code can keep using .Value / .Enabled like the old NumericUpDown
function New-NumericProxy($TextBox, [int]$Max = 100) {
	$o = [pscustomobject]@{ Box = $TextBox; Max = $Max }
	$o | Add-Member -MemberType ScriptProperty -Name Value `
		-Value { Get-NumericValue $this.Box $this.Max } `
		-SecondValue { param($v) $this.Box.Text = [string][int]$v }
	$o | Add-Member -MemberType ScriptProperty -Name Enabled `
		-Value { $this.Box.IsEnabled } `
		-SecondValue { param($v) $this.Box.IsEnabled = [bool]$v }
	return $o
}

# ---------------------------------------------------------------------------
# Shared dialogs (Errors / Operation Complete / Warning / Update Complete)
# ---------------------------------------------------------------------------

# Redact email addresses in error text so an error screenshot can be shared without
# exposing them. Domain-only keeps the local part (admin@********); full hides all of it.
$script:EmailRx = [regex]'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}'
function Hide-EmailDomains([string]$Text) {
	$b = [string][char]0x2022
	([regex]'([A-Za-z0-9._%+\-]+)@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})').Replace($Text, { param($m) $m.Groups[1].Value + '@' + ($b * $m.Groups[2].Value.Length) }.GetNewClosure())
}
function Hide-EmailsFull([string]$Text) {
	$b = [string][char]0x2022
	$script:EmailRx.Replace($Text, { param($m) $b * $m.Value.Length }.GetNewClosure())
}

function New-ErrorDialog([string]$Text) {
	$win = New-StyledDialog -Title 'Errors' -Icon '&#xE877;' -BodyXaml @'
<StackPanel Margin="16" Width="440">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<Grid>
				<StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
					<TextBlock Text="&#xE877;" Style="{DynamicResource Icon}" Foreground="{DynamicResource ErrorBrush}"/>
					<TextBlock Text="One or more errors were reported" Style="{DynamicResource H3}" Margin="8,0,0,0" VerticalAlignment="Center"/>
				</StackPanel>
				<StackPanel x:Name="EmailBlurPanel" Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center" Visibility="Collapsed">
					<TextBlock x:Name="EmailBlurLabel" Text="Emails shown" Style="{DynamicResource Small}" VerticalAlignment="Center" Margin="0,0,6,0"/>
					<Button x:Name="EmailBlurBtn" Style="{DynamicResource IconBtn}" Width="26" Height="26"
							ToolTip="Hide email addresses for a screenshot (cycles: off / domain only / whole address)">
						<TextBlock x:Name="EmailBlurIcon" Text="&#xE883;" FontFamily="{DynamicResource IconFont}" FontSize="14"/>
					</Button>
				</StackPanel>
			</Grid>
			<TextBox x:Name="ErrorBox" Style="{DynamicResource TextArea}" Margin="0,12,0,0" Height="240"
					 IsReadOnly="True" FontFamily="{DynamicResource MonoFont}" FontSize="12"/>
			<Button x:Name="ErrorOkBtn" Style="{DynamicResource BtnSecondary}" Content="Close"
					HorizontalAlignment="Right" MinWidth="90" Margin="0,12,0,0" IsDefault="True"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
	$box = $win.FindName('ErrorBox')
	$box.Text = $Text
	$win.FindName('ErrorOkBtn').Add_Click({ param($s, $e) [System.Windows.Window]::GetWindow($s).Close() })

	# Only offer the blur control if there's actually an email address in the error.
	if ($script:EmailRx.IsMatch($Text)) {
		$win.FindName('EmailBlurPanel').Visibility = 'Visible'
		$label = $win.FindName('EmailBlurLabel')
		$icon  = $win.FindName('EmailBlurIcon')
		$raw   = $Text
		$state = [pscustomobject]@{ Mode = 0 }   # 0 = shown, 1 = domain hidden, 2 = whole email hidden
		$win.FindName('EmailBlurBtn').Add_Click({
			$state.Mode = ($state.Mode + 1) % 3
			switch ($state.Mode) {
				0 { $box.Text = $raw;                  $label.Text = 'Emails shown';  $icon.Text = [string][char]0xE883 }
				1 { $box.Text = Hide-EmailDomains $raw; $label.Text = 'Domain hidden'; $icon.Text = [string][char]0xE889 }
				2 { $box.Text = Hide-EmailsFull $raw;   $label.Text = 'Email hidden';  $icon.Text = [string][char]0xE889 }
			}
		}.GetNewClosure())
	}
	return $win
}

# Check for errors and show the error dialog if there are any (same contract as before)
function CheckForErrors {
	if ($Error) {
		$win = New-ErrorDialog (($Error | Out-String).Trim())
		[void]$win.ShowDialog()
		$Error.Clear()
	}
}

function New-OperationCompleteDialog {
	$win = New-StyledDialog -Title 'Operation Complete' -Icon '&#xE460;' -BodyXaml @'
<StackPanel Margin="16" Width="300">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<StackPanel Orientation="Horizontal" HorizontalAlignment="Center">
				<Border Width="34" Height="34" CornerRadius="17" Background="{DynamicResource SuccessSoftBrush}">
					<TextBlock Text="&#xE460;" FontFamily="{DynamicResource IconFont}" FontSize="15"
							   Foreground="{DynamicResource SuccessBrush}"
							   HorizontalAlignment="Center" VerticalAlignment="Center"/>
				</Border>
				<TextBlock Text="Operation complete." Style="{DynamicResource H3}" Margin="12,0,0,0" VerticalAlignment="Center"/>
			</StackPanel>
			<Button x:Name="OkBtn" Style="{DynamicResource BtnPrimary}" Content="OK!" Margin="0,16,0,0" IsDefault="True"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
	$win.FindName('OkBtn').Add_Click({ param($s, $e)
		$progressBar1.Value = 0
		[System.Windows.Window]::GetWindow($s).Close()
		Write-Host "Closed OperationComplete form."
	})
	return $win
}

# Show operation complete dialog (same contract as before)
function OperationComplete([switch]$KeepDone) {
	if (-not $KeepDone) { Complete-Progress 'Done.' }   # finished state before the popup (unless a summary set a richer Done)
	Write-Host "Operation complete."
	[void](New-OperationCompleteDialog).ShowDialog()
	$progressBar1.Value = 0
}

# Simple modal message popup with one OK button. $Kind = 'Info' | 'Warn' | 'Error'.
function New-NoticeDialog([string]$Title, [string]$Message, [string]$Kind = 'Info') {
	switch ($Kind) {
		'Warn'  { $glyph = '&#xF561;'; $brush = 'WarnBrush' }
		'Error' { $glyph = '&#xE877;'; $brush = 'ErrorBrush' }
		default { $glyph = '&#xEA88;'; $brush = 'AccentBrush' }
	}
	$win = New-StyledDialog -Title $Title -Icon $glyph -BodyXaml @"
<StackPanel Margin="16" Width="360">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<Grid>
				<Grid.ColumnDefinitions>
					<ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/>
				</Grid.ColumnDefinitions>
				<TextBlock Grid.Column="0" Text="$glyph" Style="{DynamicResource Icon}" Foreground="{DynamicResource $brush}" VerticalAlignment="Top" Margin="0,2,0,0"/>
				<ScrollViewer Grid.Column="1" MaxHeight="380" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Margin="10,0,0,0">
					<TextBlock x:Name="NoticeText" Style="{DynamicResource Body}" TextWrapping="Wrap"/>
				</ScrollViewer>
				<Button Grid.Column="2" x:Name="EmailBlurBtn" Style="{DynamicResource IconBtn}" Width="26" Height="26" VerticalAlignment="Top" Margin="8,0,0,0" Visibility="Collapsed"
						ToolTip="Hide email addresses for a screenshot (cycles: off / domain only / whole address)">
					<TextBlock x:Name="EmailBlurIcon" Text="&#xE883;" FontFamily="{DynamicResource IconFont}" FontSize="14"/>
				</Button>
			</Grid>
			<Button x:Name="NoticeOkBtn" Style="{DynamicResource BtnPrimary}" Content="OK" HorizontalAlignment="Right" MinWidth="90" Margin="0,16,0,0" IsDefault="True"/>
		</StackPanel>
	</Border>
</StackPanel>
"@
	$notice = $win.FindName('NoticeText')
	$notice.Text = $Message
	$win.FindName('NoticeOkBtn').Add_Click({ param($s, $e) [System.Windows.Window]::GetWindow($s).Close() })

	# Blur/redact emails for screenshots - same cycle as the Errors dialog. Only offered when the
	# message actually contains an address.
	if ($script:EmailRx.IsMatch($Message)) {
		$blurBtn = $win.FindName('EmailBlurBtn'); $blurBtn.Visibility = 'Visible'
		$icon = $win.FindName('EmailBlurIcon')
		$raw  = $Message
		$st   = [pscustomobject]@{ Mode = 0 }   # 0 = shown, 1 = domain hidden, 2 = whole email hidden
		$blurBtn.Add_Click({
			$st.Mode = ($st.Mode + 1) % 3
			switch ($st.Mode) {
				0 { $notice.Text = $raw;                   $icon.Text = [string][char]0xE883 }
				1 { $notice.Text = Hide-EmailDomains $raw;  $icon.Text = [string][char]0xE889 }
				2 { $notice.Text = Hide-EmailsFull $raw;    $icon.Text = [string][char]0xE889 }
			}
		}.GetNewClosure())
	}
	return $win
}
function Show-Notice([string]$Title, [string]$Message, [string]$Kind = 'Info') {
	if ($env:SP_SHOT -or $env:SP_TEST) { return }   # don't block automated runs
	[void](New-NoticeDialog $Title $Message $Kind).ShowDialog()
}

function New-WarningDialog([string]$WarningText) {
	$win = New-StyledDialog -Title 'Warning!' -Icon '&#xF561;' -BodyXaml @'
<StackPanel Margin="16" Width="380">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<StackPanel Orientation="Horizontal">
				<TextBlock Text="&#xF561;" Style="{DynamicResource Icon}" Foreground="{DynamicResource WarnBrush}" VerticalAlignment="Top" Margin="0,2,0,0"/>
				<TextBlock x:Name="WarningTextLabel" Style="{DynamicResource Body}" Margin="10,0,0,0" MaxWidth="310"/>
			</StackPanel>
			<Border Style="{DynamicResource Divider}"/>
			<CheckBox x:Name="ConfirmWarningCheck" Content="I know what I'm doing"/>
			<Button x:Name="ConfirmWarningBtn" Style="{DynamicResource BtnDanger}" Content="Confirm"
					Margin="0,14,0,0" IsEnabled="False"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
	$win.FindName('WarningTextLabel').Text = $WarningText
	return $win
}

# Show warning dialog with confirm gate; returns $true only if the user confirmed
function ShowWarningForm {
	param(
		[Parameter(Mandatory = $true)]
		[string]$warningText
	)
	Write-Host "Showing warning form..."
	$userClickedConfirm = New-Object PSObject -Property @{ Value = $false }
	Write-Host "userClickedConfirm is $($userClickedConfirm.Value)"
	$warningForm = New-WarningDialog $warningText
	$confirmWarningCheckBox = $warningForm.FindName('ConfirmWarningCheck')
	$confirmWarningButton = $warningForm.FindName('ConfirmWarningBtn')
	$onCheck = {
		if ($confirmWarningCheckBox.IsChecked) {
			Write-Host "confirmWarningCheckBox is checked."
			$confirmWarningButton.IsEnabled = $true
		} else {
			Write-Host "confirmWarningCheckBox is unchecked."
			$confirmWarningButton.IsEnabled = $false
		}
	}
	$confirmWarningCheckBox.Add_Checked($onCheck)
	$confirmWarningCheckBox.Add_Unchecked($onCheck)
	$confirmWarningButton.Add_Click({
		Write-Host "User clicked confirm."
		$userClickedConfirm.Value = $true
		Write-Host "userClickedConfirm is $($userClickedConfirm.Value)"
		$warningForm.Close()
	})
	[void]$warningForm.ShowDialog()
	Write-Host "Returning result... $($userClickedConfirm.Value)"
	return $userClickedConfirm.Value
}

function New-UpdateCompleteDialog([string]$Message) {
	$win = New-StyledDialog -Title 'Update-ScriptPackage' -Icon '&#xE171;' -BodyXaml @'
<StackPanel Margin="16" Width="300">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<TextBlock x:Name="UpdateMsgText" Style="{DynamicResource Body}" HorizontalAlignment="Center"/>
			<Button x:Name="CoolBtn" Style="{DynamicResource BtnPrimary}" Content="COOL!" Margin="0,16,0,0" IsDefault="True"/>
		</StackPanel>
	</Border>
</StackPanel>
'@
	$win.FindName('UpdateMsgText').Text = $Message
	$win.FindName('CoolBtn').Add_Click({ param($s, $e)
		$progressBar1.Value = 0
		[System.Windows.Window]::GetWindow($s).Close()
		Write-Host "Closed UpdateComplete form."
	})
	return $win
}

function New-ModulesMissingDialog([string]$MissingText, [string]$Intro = 'Signing in needs PowerShell modules that are not installed yet:') {
	$win = New-StyledDialog -Title 'PowerShell modules required' -Icon '&#xE0DD;' -BodyXaml @'
<StackPanel Margin="16" Width="400">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<StackPanel Orientation="Horizontal">
				<TextBlock Text="&#xF561;" Style="{DynamicResource Icon}" Foreground="{DynamicResource WarnBrush}" VerticalAlignment="Top" Margin="0,2,0,0"/>
				<TextBlock x:Name="ModulesText" Style="{DynamicResource Body}" Margin="10,0,0,0" MaxWidth="330"/>
			</StackPanel>
			<TextBlock Style="{DynamicResource Small}" Margin="26,8,0,0"
					   Text="Installation can take several minutes - the Microsoft.Graph module is large."/>
			<Border Style="{DynamicResource Divider}"/>
			<Grid>
				<Button x:Name="NotNowBtn" Style="{DynamicResource BtnGhost}" Content="Not Now"
						HorizontalAlignment="Left" MinWidth="90"/>
				<Button x:Name="InstallBtn" Style="{DynamicResource BtnPrimary}" Content="Install Modules"
						HorizontalAlignment="Right" MinWidth="130" IsDefault="True"/>
			</Grid>
		</StackPanel>
	</Border>
</StackPanel>
'@
	$win.FindName('ModulesText').Text = "$Intro`n$MissingText"
	return $win
}

# Builds (but does not show) a Yes/No confirmation dialog.
function New-ConfirmDialog([string]$Title, [string]$Message, [string]$Icon = '&#xF561;') {
	$win = New-StyledDialog -Title $Title -Icon $Icon -BodyXaml @"
<StackPanel Margin="16" Width="330">
	<Border Style="{DynamicResource Card}">
		<StackPanel>
			<StackPanel Orientation="Horizontal">
				<TextBlock Text="$Icon" Style="{DynamicResource Icon}" Foreground="{DynamicResource WarnBrush}" VerticalAlignment="Top" Margin="0,2,0,0"/>
				<ScrollViewer MaxHeight="340" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" Margin="10,0,0,0">
					<TextBlock x:Name="MsgText" Style="{DynamicResource Body}" MaxWidth="260" TextWrapping="Wrap"/>
				</ScrollViewer>
			</StackPanel>
			<Border Style="{DynamicResource Divider}"/>
			<Grid>
				<Button x:Name="NoBtn" Style="{DynamicResource BtnGhost}" Content="No" HorizontalAlignment="Left" MinWidth="82"/>
				<Button x:Name="YesBtn" Style="{DynamicResource BtnPrimary}" Content="Yes" HorizontalAlignment="Right" MinWidth="82" IsDefault="True"/>
			</Grid>
		</StackPanel>
	</Border>
</StackPanel>
"@
	$win.FindName('MsgText').Text = $Message
	return $win
}

# Shows a Yes/No confirmation dialog. Returns $true if the user chose Yes.
function Confirm-YesNo([string]$Title, [string]$Message, [string]$Icon = '&#xF561;', [switch]$DefaultNo) {
	# During automated runs (self-test / screenshots) a modal ShowDialog would BLOCK
	# the run and pop a window onto the screen that a human has to click to continue.
	# Auto-answer instead. $script:AutoConfirmAnswer lets a test force Yes/No; default Yes.
	if ($env:SP_TEST -or $env:SP_SHOT) {
		if ($null -ne $script:AutoConfirmAnswer) { return [bool]$script:AutoConfirmAnswer }
		if ($DefaultNo) { return $false }
		return $true
	}
	$result = New-Object PSObject -Property @{ Yes = $false }
	$win = New-ConfirmDialog $Title $Message $Icon
	$win.FindName('YesBtn').Add_Click({ $result.Yes = $true; [System.Windows.Window]::GetWindow($this).Close() }.GetNewClosure())
	$win.FindName('NoBtn').Add_Click({ [System.Windows.Window]::GetWindow($this).Close() })
	if ($DefaultNo) {
		# v3.4.15: make No the safe default - Enter/Space/Esc and the window X all mean No.
		$yb = $win.FindName('YesBtn'); $nb = $win.FindName('NoBtn')
		$yb.IsDefault = $false; $nb.IsDefault = $true; $nb.IsCancel = $true
		$win.Add_Loaded({ try { [void]$nb.Focus() } catch {} }.GetNewClosure())
	}
	[void]$win.ShowDialog()
	return $result.Yes
}

function UpdateProgressBar {
	param (
		$progressBarValue
	)
	$progressBar1.Value = $progressBarValue
}
