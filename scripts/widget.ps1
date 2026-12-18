# dsh-screen-answer — floating helper spawned by the Host plugin.
#
# One click (or one global hotkey) captures the target window with
# PrintWindow(PW_RENDERFULLCONTENT) and posts the PNG to the plugin's local
# round route; the plugin submits it as a real user prompt into the configured
# Session.
#
# The form is WS_EX_NOACTIVATE, so showing or clicking it never takes foreground
# focus away from the window the user is working in.
#
# Features:
#   - appearance: compact floating ball (no title bar) or the full panel
#   - configurable screenshot hotkey and boss key (hide/show the control)
#   - right-click menu: switch appearance, change hotkeys, hide, open settings, quit
#   - settings persist in $DSH_HOME/screen-answer/widget.json
param(
  [Parameter(Mandatory = $true)][string]$Url,
  [Parameter(Mandatory = $true)][string]$Token,
  [string]$SessionsUrl = '',
  [string]$Hotkey = 'Ctrl+Alt+S',
  [string]$BossKey = 'Ctrl+Alt+H',
  [string]$PromptText = '截图并回答该屏幕问题',
  [string]$TitlePattern = '在线考试|在线练习|答题',
  [ValidateSet('ball', 'panel', 'dot')][string]$Appearance = 'ball',
  [string]$OutDir = '',
  [string]$LogFile = '',
  [string]$SettingsFile = ''
)
$ErrorActionPreference = 'Stop'
# DSH 0.3+ 的启动环境可能带 PowerShell 7 的模块路径，Windows PowerShell 5.1 会因此加载错模块
# （Set-ExecutionPolicy 等 cmdlet 解析失败）。这里固定回 5.1 默认模块路径，并给执行策略设置兜底。
try { $env:PSModulePath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\Modules' } catch { }
try { Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force -ErrorAction Stop } catch { }
. (Join-Path $PSScriptRoot 'screen-lib.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic
[System.Windows.Forms.Application]::EnableVisualStyles()
Enable-DpiAware

if (-not ('ScreenAnswer.NoActivateForm' -as [type])) {
Add-Type -TypeDefinition @"
using System;
using System.Windows.Forms;
using System.Runtime.InteropServices;

namespace ScreenAnswer {
  public class NoActivateForm : Form {
    [DllImport("user32.dll")] private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll")] private static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    private const int WM_HOTKEY = 0x0312;
    private const uint MOD_ALT = 0x0001;
    private const uint MOD_CONTROL = 0x0002;
    private const uint MOD_SHIFT = 0x0004;
    private const uint MOD_NOREPEAT = 0x4000;
    private const int ID_SHOT = 0x51A7;
    private const int ID_BOSS = 0x51A8;

    public event EventHandler HotkeyPressed;
    public event EventHandler BossHotkeyPressed;
    public bool ShotHotkeyRegistered { get; private set; }
    public bool BossHotkeyRegistered { get; private set; }

    protected override bool ShowWithoutActivation { get { return true; } }

    protected override CreateParams CreateParams {
      get {
        CreateParams cp = base.CreateParams;
        cp.ExStyle |= 0x08000000; // WS_EX_NOACTIVATE
        return cp;
      }
    }

    public bool ApplyHotkeys(uint shotMods, uint shotKey, uint bossMods, uint bossKey) {
      if (ShotHotkeyRegistered) { UnregisterHotKey(Handle, ID_SHOT); ShotHotkeyRegistered = false; }
      if (BossHotkeyRegistered) { UnregisterHotKey(Handle, ID_BOSS); BossHotkeyRegistered = false; }
      ShotHotkeyRegistered = RegisterHotKey(Handle, ID_SHOT, shotMods, shotKey);
      BossHotkeyRegistered = RegisterHotKey(Handle, ID_BOSS, bossMods, bossKey);
      return ShotHotkeyRegistered && BossHotkeyRegistered;
    }

    protected override void OnHandleDestroyed(EventArgs e) {
      if (ShotHotkeyRegistered) { UnregisterHotKey(Handle, ID_SHOT); ShotHotkeyRegistered = false; }
      if (BossHotkeyRegistered) { UnregisterHotKey(Handle, ID_BOSS); BossHotkeyRegistered = false; }
      base.OnHandleDestroyed(e);
    }

    protected override void WndProc(ref Message m) {
      if (m.Msg == WM_HOTKEY) {
        int id = m.WParam.ToInt32();
        if (id == ID_SHOT) {
          EventHandler handler = HotkeyPressed;
          if (handler != null) handler(this, EventArgs.Empty);
        } else if (id == ID_BOSS) {
          EventHandler handler = BossHotkeyPressed;
          if (handler != null) handler(this, EventArgs.Empty);
        }
      }
      base.WndProc(ref m);
    }

    public static void ParseHotkey(string text, out uint modifiers, out uint key) {
      modifiers = MOD_NOREPEAT;
      key = 0;
      string[] parts = (text ?? string.Empty).ToUpperInvariant().Split('+');
      foreach (string raw in parts) {
        string part = raw.Trim();
        if (part == "") continue;
        if (part == "CTRL" || part == "CONTROL") modifiers |= MOD_CONTROL;
        else if (part == "ALT") modifiers |= MOD_ALT;
        else if (part == "SHIFT") modifiers |= MOD_SHIFT;
        else if (part.Length == 1 && part[0] >= 'A' && part[0] <= 'Z') key = (uint)part[0];
        else if (part.Length == 1 && part[0] >= '0' && part[0] <= '9') key = (uint)part[0];
        else if (part.StartsWith("F") && part.Length <= 3) {
          int n; if (int.TryParse(part.Substring(1), out n) && n >= 1 && n <= 24) key = (uint)(0x70 + n - 1);
        }
      }
    }
  }
}
"@ -ReferencedAssemblies System.Windows.Forms, System.Drawing
}

$script:Url = $Url
$script:Token = $Token
$script:SessionsUrl = $SessionsUrl
$script:ShotDir = if ($OutDir) { $OutDir } else { Join-Path $env:TEMP 'dsh-screen-answer-shots' }
$script:LogFile = $LogFile
$script:SettingsFile = $SettingsFile
$script:Round = 0
$script:Busy = $false
if (-not (Test-Path $script:ShotDir)) { New-Item -ItemType Directory -Force $script:ShotDir | Out-Null }
if ($script:LogFile) {
  $logDir = Split-Path -Parent $script:LogFile
  if ($logDir -and -not (Test-Path $logDir)) { New-Item -ItemType Directory -Force $logDir | Out-Null }
}

# ── settings ────────────────────────────────────────────────────────────────
$script:Settings = [ordered]@{
  appearance       = $Appearance
  screenshotHotkey = $Hotkey
  bossHotkey       = $BossKey
  promptText       = $PromptText
  targetSessionId  = ''
  opacity          = $null
  windowTitle      = ''
  windowRect       = $null
  windowProcess    = ''
  x                = -1
  y                = -1
}
if ($script:SettingsFile -and (Test-Path $script:SettingsFile)) {
  try {
    $loaded = Get-Content $script:SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($k in 'appearance', 'screenshotHotkey', 'bossHotkey', 'promptText', 'targetSessionId', 'opacity', 'windowTitle', 'windowRect', 'windowProcess', 'x', 'y') {
      if ($null -ne $loaded.$k) { $script:Settings[$k] = $loaded.$k }
    }
    if ($script:Settings.appearance -notin @('ball', 'panel', 'dot')) { $script:Settings.appearance = $Appearance }
  } catch { }
}
$script:ShotMods = [uint32]0; $script:ShotVk = [uint32]0
$script:BossMods = [uint32]0; $script:BossVk = [uint32]0
[ScreenAnswer.NoActivateForm]::ParseHotkey($script:Settings.screenshotHotkey, [ref]$script:ShotMods, [ref]$script:ShotVk)
[ScreenAnswer.NoActivateForm]::ParseHotkey($script:Settings.bossHotkey, [ref]$script:BossMods, [ref]$script:BossVk)

function Write-RoundLog([string]$line) {
  $stamp = (Get-Date).ToString('HH:mm:ss')
  if ($script:LogFile) {
    try { Add-Content -Path $script:LogFile -Value "[$stamp] $line" -Encoding UTF8 } catch { }
  }
}

function Save-Settings {
  if (-not $script:SettingsFile) { return }
  try {
    $json = $script:Settings | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText($script:SettingsFile, $json, (New-Object System.Text.UTF8Encoding($false)))
  } catch { }
}

# ── round trigger ───────────────────────────────────────────────────────────
function Send-Round([string]$file, [string]$name) {
  $b64 = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($file))
  $payload = ConvertTo-Json -Compress -Depth 5 @{ image = $b64; mediaType = 'image/png'; name = $name }
  $req = [System.Net.HttpWebRequest]::Create($script:Url)
  $req.Method = 'POST'
  $req.ContentType = 'application/json; charset=utf-8'
  $req.Accept = 'application/json'
  $req.Headers.Add('x-screen-answer-token', $script:Token)
  $req.Timeout = 30000
  $req.ReadWriteTimeout = 30000
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($payload)
  $req.ContentLength = $bytes.Length
  $stream = $req.GetRequestStream()
  $stream.Write($bytes, 0, $bytes.Length)
  $stream.Dispose()
  try {
    $res = $req.GetResponse()
    $reader = New-Object System.IO.StreamReader($res.GetResponseStream(), [System.Text.Encoding]::UTF8)
    $text = $reader.ReadToEnd(); $reader.Dispose(); $res.Dispose()
    return $text
  } catch [System.Net.WebException] {
    $errRes = $_.Exception.Response
    if ($errRes) {
      $reader = New-Object System.IO.StreamReader($errRes.GetResponseStream(), [System.Text.Encoding]::UTF8)
      $text = $reader.ReadToEnd(); $reader.Dispose()
      throw "HTTP $([int]$errRes.StatusCode): $text"
    }
    throw
  }
}

function Set-StateText([string]$text) {
  $script:StateText = $text
  if ($script:StatusLabel) { $script:StatusLabel.Text = $text }
  if ($script:ToolTip) { $script:ToolTip.SetToolTip($script:Label, $text) }
}

function Test-RectClose($snapshot, $win, [int]$tolerance = 8) {
  if (-not $snapshot) { return $false }
  try {
    return ([Math]::Abs([int]$snapshot.x - $win.Left) -le $tolerance) -and
           ([Math]::Abs([int]$snapshot.y - $win.Top) -le $tolerance) -and
           ([Math]::Abs([int]$snapshot.w - $win.Width) -le $tolerance) -and
           ([Math]::Abs([int]$snapshot.h - $win.Height) -le $tolerance)
  } catch { return $false }
}

function Find-CaptureTarget {
  $s = $script:Settings
  $wins = @(Get-VisibleWindows)
  if ($s.windowTitle) {
    $hit = $wins | Where-Object { $_.Title -match $s.windowTitle } | Select-Object -First 1
    if ($hit) { return $hit }
    if ($s.windowRect) {
      $hit = $wins | Where-Object {
        $procOk = $true
        if ($s.windowProcess) {
          try { $procOk = ((Get-Process -Id $_.Pid).ProcessName -eq $s.windowProcess) } catch { $procOk = $false }
        }
        $procOk -and (Test-RectClose $s.windowRect $_)
      } | Select-Object -First 1
      if ($hit) { return $hit }
    }
  }
  return Find-QuizWindow -TitlePattern $TitlePattern
}

function Capture-TargetShot {
  param([string]$OutDir, [string]$Label = 'round', [int]$MaxWidth = 1500)
  Enable-DpiAware
  if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force $OutDir | Out-Null }
  $win = Find-CaptureTarget
  if (-not $win) { throw 'capture window not found' }
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
  $file = Join-Path $OutDir "$Label-$stamp.png"
  $printed = Capture-WindowPrint -Hwnd $win.Hwnd -Width $win.Width -Height $win.Height -Path $file -MaxWidth $MaxWidth
  if (Test-IsBlankImage -Path $file) {
    Capture-Rect -Left $win.Left -Top $win.Top -Width $win.Width -Height $win.Height -Path $file -MaxWidth $MaxWidth | Out-Null
  }
  return [pscustomobject]@{
    path = $file
    width = $win.Width
    height = $win.Height
    windowTitle = $win.Title
    capturedAt = (Get-Date).ToString('o')
  }
}

function Select-CaptureTarget {
  Enable-DpiAware
  $wins = @(Get-VisibleWindows | Where-Object { $_.Title -and $_.Width -gt 50 -and $_.Height -gt 50 } | Sort-Object Left)
  if ($wins.Count -eq 0) { return }
  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = '选择要截图的窗口'
  $dlg.TopMost = $true
  $dlg.StartPosition = 'CenterScreen'
  $dlg.ClientSize = New-Object System.Drawing.Size(620, 420)
  $lst = New-Object System.Windows.Forms.ListBox
  $lst.Bounds = New-Object System.Drawing.Rectangle(10, 10, 600, 350)
  $lst.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
  $items = @()
  foreach ($w in $wins) {
    $items += $w
    [void]$lst.Items.Add(("{0}  [{1}x{2}]" -f $w.Title, $w.Width, $w.Height))
  }
  $ok = New-Object System.Windows.Forms.Button
  $ok.Text = '确定'; $ok.Bounds = New-Object System.Drawing.Rectangle(420, 372, 80, 30)
  $cancel = New-Object System.Windows.Forms.Button
  $cancel.Text = '取消'; $cancel.Bounds = New-Object System.Drawing.Rectangle(510, 372, 80, 30)
  $dlg.Controls.AddRange(@($lst, $ok, $cancel))
  $dlg.AcceptButton = $ok
  $dlg.Tag = 'cancel'
  $ok.Add_Click({ $dlg.Tag = 'ok'; $dlg.Close() })
  $cancel.Add_Click({ $dlg.Close() })
  $lst.Add_DoubleClick({ $dlg.Tag = 'ok'; $dlg.Close() })
  [void]$dlg.ShowDialog()
  if ($dlg.Tag -ne 'ok' -or $lst.SelectedIndex -lt 0) { return }
  $chosen = $items[$lst.SelectedIndex]
  $script:Settings.windowTitle = [regex]::Escape($chosen.Title)
  $script:Settings.windowRect = [pscustomobject]@{ x = $chosen.Left; y = $chosen.Top; w = $chosen.Width; h = $chosen.Height }
  try { $script:Settings.windowProcess = (Get-Process -Id $chosen.Pid).ProcessName } catch { $script:Settings.windowProcess = '' }
  Save-Settings
  Write-RoundLog "capture window -> $($chosen.Title)"
  Set-StateText "截图窗口：$($chosen.Title)"
}
function Invoke-Round {
  if ($script:Busy) { return }
  $script:Busy = $true
  $script:Round++
  $n = $script:Round
  try {
    Set-StateText "第 $n 轮：截图中…"
    [System.Windows.Forms.Application]::DoEvents()
    $shot = Capture-TargetShot -OutDir $script:ShotDir -Label ("round-{0:D3}" -f $n)
    $resp = Send-Round -file $shot.path -name (Split-Path -Leaf $shot.path)
    Set-StateText "第 $n 轮已提交 · 答案在右侧"
    Write-RoundLog "round $n ok -> $($shot.path) $resp"
  } catch {
    $msg = ($_.Exception.Message -replace '\s+', ' ')
    if ($msg.Length -gt 110) { $msg = $msg.Substring(0, 110) }
    Set-StateText "失败：$msg"
    Write-RoundLog "round $n FAILED: $msg"
  } finally {
    $script:Busy = $false
  }
}

# ── appearance ──────────────────────────────────────────────────────────────
function Apply-Appearance([string]$mode) {
  $script:Settings.appearance = $mode
  if ($mode -eq 'ball') {
    $size = 56
    $form.Opacity = 1.0
    $form.ClientSize = New-Object System.Drawing.Size($size, $size)
    $script:Label.Visible = $true
    $script:Label.Text = '截'
    $script:Label.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 18, [System.Drawing.FontStyle]::Bold)
    $script:Label.Bounds = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
    $script:StatusLabel.Visible = $false
    $ballPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $ballPath.AddEllipse(0, 0, $size, $size)
    $form.Region = New-Object System.Drawing.Region($ballPath)
    $form.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
    $script:Label.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
  } elseif ($mode -eq 'dot') {
    # 不起眼小点：14px 半透明圆点，不显示文字，考试时不易被注意到
    $size = 14
    $form.Opacity = 0.45
    $form.ClientSize = New-Object System.Drawing.Size($size, $size)
    $script:Label.Visible = $true
    $script:Label.Text = ''
    $script:Label.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 1)
    $script:Label.Bounds = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
    $script:StatusLabel.Visible = $false
    $dotPath = New-Object System.Drawing.Drawing2D.GraphicsPath
    $dotPath.AddEllipse(0, 0, $size, $size)
    $form.Region = New-Object System.Drawing.Region($dotPath)
    $form.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
    $script:Label.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
  } else {
    $form.Opacity = 1.0
    $form.Region = $null
    $form.ClientSize = New-Object System.Drawing.Size(238, 104)
    $script:Label.Visible = $true
    $script:Label.Text = '截图并回答'
    $script:Label.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 12, [System.Drawing.FontStyle]::Bold)
    $script:Label.Bounds = New-Object System.Drawing.Rectangle(10, 6, 218, 46)
    $script:StatusLabel.Visible = $true
    $script:StatusLabel.Bounds = New-Object System.Drawing.Rectangle(10, 56, 218, 40)
    $form.BackColor = [System.Drawing.Color]::FromArgb(28, 28, 30)
    $script:Label.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
  }
  $op = $script:Settings.opacity
  if ($null -eq $op -or $op -eq '') { if ($mode -eq 'dot') { $op = 0.45 } else { $op = 1.0 } }
  try { $form.Opacity = [double]$op } catch { }
  Set-StateText $script:StateText
  Save-Settings
}

function Set-ControlOpacity([double]$value) {
  if ($value -lt 0.05) { $value = 0.05 }
  if ($value -gt 1.0) { $value = 1.0 }
  $script:Settings.opacity = $value
  try { $form.Opacity = $value } catch { }
  Save-Settings
  Write-RoundLog "opacity -> $value"
}

function Set-Appearance([string]$mode) {
  Apply-Appearance $mode
  Write-RoundLog "appearance -> $mode"
}

function Toggle-Appearance {
  if ($script:Settings.appearance -eq 'ball') { Apply-Appearance 'panel' } else { Apply-Appearance 'ball' }
  Write-RoundLog "appearance -> $($script:Settings.appearance)"
}

function Toggle-Visibility {
  # 静默切换：不弹系统气泡提示
  $form.Visible = -not $form.Visible
  Write-RoundLog "visible -> $($form.Visible)"
}

function Update-Hotkey([string]$kind) {
  $current = if ($kind -eq 'shot') { $script:Settings.screenshotHotkey } else { $script:Settings.bossHotkey }
  $title = if ($kind -eq 'shot') { '修改截图热键' } else { '修改老板键（隐藏/显示控件）' }
  $input = [Microsoft.VisualBasic.Interaction]::InputBox("输入热键，例如 Ctrl+Alt+S、Ctrl+Shift+Q 或 F9：", $title, $current)
  if ([string]::IsNullOrWhiteSpace($input)) { return }
  $mods = [uint32]0; $vk = [uint32]0
  [ScreenAnswer.NoActivateForm]::ParseHotkey($input.Trim(), [ref]$mods, [ref]$vk)
  if ($vk -eq 0) {
    [System.Windows.Forms.MessageBox]::Show("无法识别的热键：$input`n请用 Ctrl/Alt/Shift + 字母/数字，或 F1-F24。", $title, 'OK', 'Warning') | Out-Null
    return
  }
  $oldShotMods = $script:ShotMods; $oldShotVk = $script:ShotVk
  $oldBossMods = $script:BossMods; $oldBossVk = $script:BossVk
  if ($kind -eq 'shot') { $script:ShotMods = $mods; $script:ShotVk = $vk } else { $script:BossMods = $mods; $script:BossVk = $vk }
  $ok = $form.ApplyHotkeys($script:ShotMods, $script:ShotVk, $script:BossMods, $script:BossVk)
  if (-not $ok) {
    $script:ShotMods = $oldShotMods; $script:ShotVk = $oldShotVk
    $script:BossMods = $oldBossMods; $script:BossVk = $oldBossVk
    [void]$form.ApplyHotkeys($script:ShotMods, $script:ShotVk, $script:BossMods, $script:BossVk)
    [System.Windows.Forms.MessageBox]::Show("热键被占用或注册失败：$input", $title, 'OK', 'Warning') | Out-Null
    return
  }
  if ($kind -eq 'shot') { $script:Settings.screenshotHotkey = $input.Trim().ToUpperInvariant() } else { $script:Settings.bossHotkey = $input.Trim().ToUpperInvariant() }
  Save-Settings
  Set-StateText "截图热键 $($script:Settings.screenshotHotkey) · 老板键 $($script:Settings.bossHotkey)"
  Write-RoundLog "hotkey $kind -> $input"
}

function Set-BossHotkeyPreset([string]$text) {
  $mods = [uint32]0; $vk = [uint32]0
  [ScreenAnswer.NoActivateForm]::ParseHotkey($text, [ref]$mods, [ref]$vk)
  if ($vk -eq 0) { return }
  $oldBossMods = $script:BossMods; $oldBossVk = $script:BossVk
  $script:BossMods = $mods; $script:BossVk = $vk
  $ok = $form.ApplyHotkeys($script:ShotMods, $script:ShotVk, $script:BossMods, $script:BossVk)
  if (-not $ok) {
    $script:BossMods = $oldBossMods; $script:BossVk = $oldBossVk
    [void]$form.ApplyHotkeys($script:ShotMods, $script:ShotVk, $script:BossMods, $script:BossVk)
    [System.Windows.Forms.MessageBox]::Show("热键被占用或注册失败：$text", '修改老板键', 'OK', 'Warning') | Out-Null
    return
  }
  $script:Settings.bossHotkey = $text.ToUpperInvariant()
  Save-Settings
  Set-StateText "截图热键 $($script:Settings.screenshotHotkey) · 老板键 $($script:Settings.bossHotkey)"
  Write-RoundLog "hotkey boss -> $text"
}

function Get-RecentSessions {
  if (-not $script:SessionsUrl) { return @() }
  $req = [System.Net.HttpWebRequest]::Create($script:SessionsUrl)
  $req.Method = 'GET'
  $req.Accept = 'application/json'
  $req.Headers.Add('x-screen-answer-token', $script:Token)
  $req.Timeout = 15000
  $res = $req.GetResponse()
  $reader = New-Object System.IO.StreamReader($res.GetResponseStream(), [System.Text.Encoding]::UTF8)
  $text = $reader.ReadToEnd(); $reader.Dispose(); $res.Dispose()
  $json = $text | ConvertFrom-Json
  if ($json.ok) { return @($json.items) }
  return @()
}

function Select-TargetSession {
  try { $items = @(Get-RecentSessions) } catch {
    [System.Windows.Forms.MessageBox]::Show("获取会话列表失败：$($_.Exception.Message)", '选择目标会话', 'OK', 'Warning') | Out-Null
    return
  }
  $dlg = New-Object System.Windows.Forms.Form
  $dlg.Text = '选择目标会话（截图结果投递到哪个会话）'
  $dlg.TopMost = $true
  $dlg.StartPosition = 'CenterScreen'
  $dlg.ClientSize = New-Object System.Drawing.Size(560, 350)
  $dlg.MinimizeBox = $false
  $dlg.MaximizeBox = $false

  $lb = New-Object System.Windows.Forms.ListBox
  $lb.Bounds = New-Object System.Drawing.Rectangle(10, 10, 540, 280)
  $lb.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
  [void]$lb.Items.Add('（默认）跟随 config.json 里的 sessionId')
  foreach ($it in $items) {
    $title = if ($it.title) { $it.title } else { '(无标题)' }
    [void]$lb.Items.Add("$title  |  $($it.sessionId)")
  }
  $lb.SelectedIndex = 0

  $ok = New-Object System.Windows.Forms.Button
  $ok.Text = '确定'; $ok.Bounds = New-Object System.Drawing.Rectangle(370, 300, 84, 32)
  $cancel = New-Object System.Windows.Forms.Button
  $cancel.Text = '取消'; $cancel.Bounds = New-Object System.Drawing.Rectangle(464, 300, 84, 32)
  $dlg.Controls.AddRange(@($lb, $ok, $cancel))
  $dlg.AcceptButton = $ok
  $dlg.CancelButton = $cancel
  $ok.Add_Click({ $dlg.Tag = 'ok'; $dlg.Close() })
  $cancel.Add_Click({ $dlg.Tag = 'cancel'; $dlg.Close() })
  [void]$dlg.ShowDialog()
  if ($dlg.Tag -ne 'ok') { return }
  $idx = $lb.SelectedIndex
  if ($idx -le 0) { $script:Settings.targetSessionId = '' }
  else { $script:Settings.targetSessionId = [string]$items[$idx - 1].sessionId }
  Save-Settings
  Write-RoundLog "target session -> $($script:Settings.targetSessionId)"
  $targetText = if ($script:Settings.targetSessionId) { $script:Settings.targetSessionId } else { '（config.json 默认）' }
  [System.Windows.Forms.MessageBox]::Show("目标会话已设为：`n$targetText", '选择目标会话', 'OK', 'Information') | Out-Null
}

function Show-TextPrompt([string]$title, [string]$default) {
  $script:TextDlg = New-Object System.Windows.Forms.Form
  $script:TextDlg.Text = $title
  $script:TextDlg.TopMost = $true
  $script:TextDlg.FormBorderStyle = 'FixedDialog'
  $script:TextDlg.StartPosition = 'CenterScreen'
  $script:TextDlg.ClientSize = New-Object System.Drawing.Size(520, 150)
  $script:TextDlg.MinimizeBox = $false
  $script:TextDlg.MaximizeBox = $false
  $script:TextDlg.Tag = 'cancel'

  $script:PromptBox = New-Object System.Windows.Forms.TextBox
  $script:PromptBox.Bounds = New-Object System.Drawing.Rectangle(10, 10, 500, 26)
  $script:PromptBox.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
  $script:PromptBox.Text = $default

  $hint = New-Object System.Windows.Forms.Label
  $hint.Text = '留空 = 只发送截图，不带任何文字'
  $hint.Bounds = New-Object System.Drawing.Rectangle(10, 44, 500, 20)
  $hint.ForeColor = [System.Drawing.Color]::Gray

  $ok = New-Object System.Windows.Forms.Button
  $ok.Text = '确定'
  $ok.Bounds = New-Object System.Drawing.Rectangle(340, 100, 80, 30)
  $cancel = New-Object System.Windows.Forms.Button
  $cancel.Text = '取消'
  $cancel.Bounds = New-Object System.Drawing.Rectangle(430, 100, 80, 30)
  $script:TextDlg.Controls.AddRange(@($script:PromptBox, $hint, $ok, $cancel))
  $script:TextDlg.AcceptButton = $ok
  $script:TextDlg.CancelButton = $cancel
  $ok.Add_Click({ $script:TextDlg.Tag = 'ok'; $script:TextDlg.Close() })
  $cancel.Add_Click({ $script:TextDlg.Tag = 'cancel'; $script:TextDlg.Close() })
  [void]$script:TextDlg.ShowDialog()
  if ($script:TextDlg.Tag -ne 'ok') { return $null }
  return [string]$script:PromptBox.Text
}

function Show-ContextMenu($sender, $e) {
  if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) {
    # Toggle: close an open menu; ignore the immediate click that just closed it.
    if ($script:Menu.Visible) { $script:Menu.Close(); return }
    if (([DateTime]::UtcNow - $script:MenuClosedAt).TotalMilliseconds -lt 350) { return }
    $script:Menu.Show([System.Windows.Forms.Cursor]::Position)
  }
}

# ── position ────────────────────────────────────────────────────────────────
$X = [int]$script:Settings.x
$Y = [int]$script:Settings.y
if ($X -lt 0 -or $Y -lt 0) {
  $anchor = Find-PreferredAnchor
  if ($anchor) {
    $X = $anchor.Left + $anchor.Width - 120
    $Y = $anchor.Top + $anchor.Height - 130
  } else {
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $X = $b.Right - 120
    $Y = $b.Bottom - 130
  }
}
$script:Settings.x = $X
$script:Settings.y = $Y

# ── form ────────────────────────────────────────────────────────────────────
$form = New-Object ScreenAnswer.NoActivateForm
$form.Text = 'DSH 截图答题'
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::None
$form.TopMost = $true
$form.ShowInTaskbar = $false
$form.StartPosition = 'Manual'
$form.Location = New-Object System.Drawing.Point($X, $Y)
$form.ClientSize = New-Object System.Drawing.Size(56, 56)
$form.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
$form.ForeColor = [System.Drawing.Color]::White

$script:Label = New-Object System.Windows.Forms.Label
$script:Label.Text = '截'
$script:Label.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$script:Label.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 18, [System.Drawing.FontStyle]::Bold)
$script:Label.ForeColor = [System.Drawing.Color]::White
$script:Label.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
$script:Label.Bounds = New-Object System.Drawing.Rectangle(0, 0, 56, 56)
$script:Label.Cursor = [System.Windows.Forms.Cursors]::Hand

$script:StatusLabel = New-Object System.Windows.Forms.Label
$script:StatusLabel.Text = ''
$script:StatusLabel.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$script:StatusLabel.Size = New-Object System.Drawing.Size(218, 40)
$script:StatusLabel.Location = New-Object System.Drawing.Point(10, 56)
$script:StatusLabel.ForeColor = [System.Drawing.Color]::FromArgb(180, 200, 220)
$script:StatusLabel.Visible = $false

$script:ToolTip = New-Object System.Windows.Forms.ToolTip
$script:StateText = "待命 · 截图 $($script:Settings.screenshotHotkey) · 老板键 $($script:Settings.bossHotkey)"

# context menu
$script:Menu = New-Object System.Windows.Forms.ContextMenuStrip
$itemAppearance = New-Object System.Windows.Forms.ToolStripMenuItem '外观'
foreach ($itemInfo in @(@{ t = '小球'; v = 'ball' }, @{ t = '不起眼小点'; v = 'dot' }, @{ t = '面板'; v = 'panel' })) {
  $item = New-Object System.Windows.Forms.ToolStripMenuItem $itemInfo.t
  $item.Tag = $itemInfo.v
  $item.Add_Click({ param($s, $e) Set-Appearance ([string]$s.Tag) })
  [void]$itemAppearance.DropDownItems.Add($item)
}
$itemOpacity = New-Object System.Windows.Forms.ToolStripMenuItem '透明度'
foreach ($o in @(0.10, 0.20, 0.30, 0.45, 0.60, 0.75, 0.90, 1.0)) {
  $it = New-Object System.Windows.Forms.ToolStripMenuItem ("{0}%" -f [int]($o * 100))
  $it.Tag = $o
  $it.Add_Click({ param($s, $e) Set-ControlOpacity ([double]$s.Tag) })
  [void]$itemOpacity.DropDownItems.Add($it)
}
$itemCloseMenu = New-Object System.Windows.Forms.ToolStripMenuItem '关闭菜单'
$itemCloseMenu.Add_Click({ $script:Menu.Close() })
$itemCaptureWin = New-Object System.Windows.Forms.ToolStripMenuItem '选择截图窗口…'
$itemCaptureWin.Add_Click({ Select-CaptureTarget })
$itemShot = New-Object System.Windows.Forms.ToolStripMenuItem '修改截图热键…'
$itemShot.Add_Click({ Update-Hotkey 'shot' })
$itemBoss = New-Object System.Windows.Forms.ToolStripMenuItem '修改老板键…'
$itemBoss.Add_Click({ Update-Hotkey 'boss' })
$bossMenu = New-Object System.Windows.Forms.ToolStripMenuItem '老板键'
foreach ($k in @('Q','W','E','R','A','S','D','F','Z','X','C','V')) {
  $it = New-Object System.Windows.Forms.ToolStripMenuItem ("Ctrl+Alt+$k")
  $it.Tag = $k
  $it.Add_Click({ param($s, $e) Set-BossHotkeyPreset ('Ctrl+Alt+' + [string]$s.Tag) })
  [void]$bossMenu.DropDownItems.Add($it)
}
$itemTarget = New-Object System.Windows.Forms.ToolStripMenuItem '选择目标会话…'
$itemTarget.Add_Click({ Select-TargetSession })
$itemPrompt = New-Object System.Windows.Forms.ToolStripMenuItem '修改提示语…'
$itemPrompt.Add_Click({
  $newText = Show-TextPrompt '修改提示语（留空 = 只发截图）' $script:Settings.promptText
  if ($null -eq $newText) { return }
  $script:Settings.promptText = $newText
  Save-Settings
  Write-RoundLog "promptText -> [$newText]"
  if ($newText.Trim().Length -gt 0) { Set-StateText "提示语：$newText" } else { Set-StateText '提示语：无（仅截图）' }
})
$itemHide = New-Object System.Windows.Forms.ToolStripMenuItem '隐藏控件（按老板键恢复）'
$itemHide.Add_Click({ Toggle-Visibility })
$itemSettings = New-Object System.Windows.Forms.ToolStripMenuItem '打开设置文件'
$itemSettings.Add_Click({ if ($script:SettingsFile) { Start-Process notepad.exe $script:SettingsFile } })
$itemQuit = New-Object System.Windows.Forms.ToolStripMenuItem '退出控件'
$itemQuit.Add_Click({ $form.Close() })
foreach ($i in @($itemCloseMenu, $itemAppearance, $itemOpacity, $itemCaptureWin, $itemShot, $itemBoss, $bossMenu, $itemTarget, $itemPrompt, $itemHide, $itemSettings)) { [void]$script:Menu.Items.Add($i) }
[void]$script:Menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
[void]$script:Menu.Items.Add($itemQuit)

$form.Controls.AddRange(@($script:Label, $script:StatusLabel))

# Tray icon: the boss key can hide the ball; this is the always-findable way back.
$script:Tray = New-Object System.Windows.Forms.NotifyIcon
$script:Tray.Icon = [System.Drawing.SystemIcons]::Application
$script:Tray.Text = 'DSH 截图答题（双击显示控件）'
# 托盘右键使用与控件右键完全相同的菜单（同一份菜单对象）
$script:Tray.ContextMenuStrip = $script:Menu
$script:Tray.Add_DoubleClick({ $form.Visible = $true })
$script:Tray.Visible = $true

# click vs drag
$script:DragStart = $null
$script:DragOrigin = $null
$script:DragMoved = $false
$script:MenuWasOpen = $false
$script:MenuClosedAt = [DateTime]::MinValue
$script:Menu.Add_Closed({ $script:MenuClosedAt = [DateTime]::UtcNow })
$script:Label.Add_MouseDown({
  param($s, $e)
  if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
    $script:MenuWasOpen = $script:Menu.Visible
    if ($script:Menu.Visible) { $script:Menu.Close() }
    $script:DragStart = [System.Windows.Forms.Cursor]::Position
    $script:DragOrigin = $form.Location
    $script:DragMoved = $false
  }
})
$script:Label.Add_MouseMove({
  param($s, $e)
  if ($null -ne $script:DragStart -and $e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
    $cur = [System.Windows.Forms.Cursor]::Position
    $dx = $cur.X - $script:DragStart.X
    $dy = $cur.Y - $script:DragStart.Y
    if ([Math]::Abs($dx) -gt 3 -or [Math]::Abs($dy) -gt 3) { $script:DragMoved = $true }
    if ($script:DragMoved) {
      $form.Location = New-Object System.Drawing.Point(($script:DragOrigin.X + $dx), ($script:DragOrigin.Y + $dy))
    }
  }
})
$script:Label.Add_MouseUp({
  param($s, $e)
  if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Right) { Show-ContextMenu $s $e; return }
  if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
    $moved = $script:DragMoved
    $menuWasOpen = $script:MenuWasOpen
    $justClosedMenu = ([DateTime]::UtcNow - $script:MenuClosedAt).TotalMilliseconds -lt 350
    $script:DragStart = $null
    $script:MenuWasOpen = $false
    # A click that dismissed the menu must not start a round.
    if ($menuWasOpen -or $justClosedMenu) { return }
    if (-not $moved) { Invoke-Round }
    else {
      $script:Settings.x = $form.Location.X
      $script:Settings.y = $form.Location.Y
      Save-Settings
    }
  }
})

$form.add_HotkeyPressed({ Invoke-Round })
$form.add_BossHotkeyPressed({ Toggle-Visibility })

$form.Add_Shown({
  $ok = $form.ApplyHotkeys($script:ShotMods, $script:ShotVk, $script:BossMods, $script:BossVk)
  Apply-Appearance $script:Settings.appearance
  Write-RoundLog "helper started (shot=$($script:Settings.screenshotHotkey), boss=$($script:Settings.bossHotkey), appearance=$($script:Settings.appearance), hotkeys=$ok, noactivate=true)"
  if (-not $ok) {
    Set-StateText '热键注册失败：可能被占用'
  }
})
$form.Add_FormClosed({
  $script:Settings.x = $form.Location.X
  $script:Settings.y = $form.Location.Y
  Save-Settings
  try { $script:Tray.Visible = $false; $script:Tray.Dispose() } catch { }
  Write-RoundLog 'helper closed'
})

[System.Windows.Forms.Application]::Run($form)
