# dsh-screen-answer — floating helper spawned by the Host plugin.
#
# One click (or one global hotkey) captures the target window with
# PrintWindow(PW_RENDERFULLCONTENT) and posts the PNG to the plugin's local
# round route; the plugin submits it as a real user prompt into the configured
# Session. The form is WS_EX_NOACTIVATE, so showing or clicking it never takes
# foreground focus away from the window the user is working in.
param(
  [Parameter(Mandatory = $true)][string]$Url,
  [Parameter(Mandatory = $true)][string]$Token,
  [string]$Hotkey = 'Ctrl+Alt+S',
  [string]$TitlePattern = '在线考试|在线练习|答题',
  [string]$OutDir = '',
  [string]$LogFile = ''
)
$ErrorActionPreference = 'Stop'
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
. (Join-Path $PSScriptRoot 'screen-lib.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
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

    public event EventHandler HotkeyPressed;
    private readonly int hotkeyId = 0x51A7;
    public bool HotkeyRegistered { get; private set; }
    public uint HotkeyModifiers = MOD_CONTROL | MOD_ALT | MOD_NOREPEAT;
    public uint HotkeyKey = 0x53; // S

    protected override bool ShowWithoutActivation { get { return true; } }

    protected override CreateParams CreateParams {
      get {
        CreateParams cp = base.CreateParams;
        cp.ExStyle |= 0x08000000; // WS_EX_NOACTIVATE: never becomes foreground
        return cp;
      }
    }

    protected override void OnHandleCreated(EventArgs e) {
      base.OnHandleCreated(e);
      HotkeyRegistered = RegisterHotKey(Handle, hotkeyId, HotkeyModifiers, HotkeyKey);
    }

    protected override void OnHandleDestroyed(EventArgs e) {
      if (HotkeyRegistered) { UnregisterHotKey(Handle, hotkeyId); HotkeyRegistered = false; }
      base.OnHandleDestroyed(e);
    }

    protected override void WndProc(ref Message m) {
      if (m.Msg == WM_HOTKEY && m.WParam.ToInt32() == hotkeyId) {
        EventHandler handler = HotkeyPressed;
        if (handler != null) handler(this, EventArgs.Empty);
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
        else if (part.Length == 1) key = (uint)part[0];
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
$script:ShotDir = if ($OutDir) { $OutDir } else { Join-Path $env:TEMP 'dsh-screen-answer-shots' }
$script:LogFile = $LogFile
$script:Round = 0
$script:Busy = $false
if (-not (Test-Path $script:ShotDir)) { New-Item -ItemType Directory -Force $script:ShotDir | Out-Null }
if ($script:LogFile) {
  $logDir = Split-Path -Parent $script:LogFile
  if ($logDir -and -not (Test-Path $logDir)) { New-Item -ItemType Directory -Force $logDir | Out-Null }
}

function Write-RoundLog([string]$line) {
  $stamp = (Get-Date).ToString('HH:mm:ss')
  if ($script:LogFile) {
    try { Add-Content -Path $script:LogFile -Value "[$stamp] $line" -Encoding UTF8 } catch { }
  }
}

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

function Invoke-Round {
  if ($script:Busy) { return }
  $script:Busy = $true
  $script:Round++
  $n = $script:Round
  try {
    $button.Enabled = $false
    $status.Text = "第 $n 轮：正在截图并提交…"
    $status.Refresh(); $button.Refresh()
    [System.Windows.Forms.Application]::DoEvents()
    $shot = Capture-QuizShot -OutDir $script:ShotDir -TitlePattern $TitlePattern -Label ("round-{0:D3}" -f $n)
    $resp = Send-Round -file $shot.path -name (Split-Path -Leaf $shot.path)
    $status.Text = "第 $n 轮已提交 · 答案在右侧"
    Write-RoundLog "round $n ok -> $($shot.path) $resp"
  } catch {
    $msg = ($_.Exception.Message -replace '\s+', ' ')
    if ($msg.Length -gt 110) { $msg = $msg.Substring(0, 110) }
    $status.Text = "失败：$msg"
    Write-RoundLog "round $n FAILED: $msg"
  } finally {
    $button.Enabled = $true
    $script:Busy = $false
  }
}

# Default position: bottom-right of the work (DSH) window, so the control never
# covers the window that gets captured.
$X = -1; $Y = -1
$anchor = Find-PreferredAnchor
if ($anchor) {
  $X = $anchor.Left + $anchor.Width - 250
  $Y = $anchor.Top + $anchor.Height - 112
} else {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $X = $b.Right - 250
  $Y = $b.Bottom - 112
}

$mods = [uint32]0; $vk = [uint32]0
[ScreenAnswer.NoActivateForm]::ParseHotkey($Hotkey, [ref]$mods, [ref]$vk)
if ($vk -eq 0) { throw "unsupported hotkey: $Hotkey" }

$form = New-Object ScreenAnswer.NoActivateForm
$form.Text = 'DSH 截图答题'
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedToolWindow
$form.TopMost = $true
$form.ShowInTaskbar = $false
$form.StartPosition = 'Manual'
$form.Location = New-Object System.Drawing.Point($X, $Y)
$form.ClientSize = New-Object System.Drawing.Size(238, 104)
$form.BackColor = [System.Drawing.Color]::FromArgb(28, 28, 30)
$form.ForeColor = [System.Drawing.Color]::White
$form.HotkeyModifiers = $mods
$form.HotkeyKey = $vk

$button = New-Object System.Windows.Forms.Button
$button.Text = '截图并回答'
$button.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 12, [System.Drawing.FontStyle]::Bold)
$button.Size = New-Object System.Drawing.Size(218, 46)
$button.Location = New-Object System.Drawing.Point(10, 6)
$button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$button.BackColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
$button.ForeColor = [System.Drawing.Color]::White
$button.FlatAppearance.BorderSize = 0
$button.Cursor = [System.Windows.Forms.Cursors]::Hand

$status = New-Object System.Windows.Forms.Label
$status.Text = "待命 · 热键 $Hotkey 或点按钮"
$status.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 9)
$status.Size = New-Object System.Drawing.Size(218, 40)
$status.Location = New-Object System.Drawing.Point(10, 56)
$status.ForeColor = [System.Drawing.Color]::FromArgb(180, 200, 220)

$form.Controls.AddRange(@($button, $status))
$button.Add_Click({ Invoke-Round })
$form.add_HotkeyPressed({ Invoke-Round })

$form.Add_Shown({
  Write-RoundLog "helper started (hotkey=$Hotkey, hotkeyRegistered=$($form.HotkeyRegistered), noactivate=true)"
  if (-not $form.HotkeyRegistered) { $status.Text = "热键 $Hotkey 注册失败 · 用按钮" }
})
$form.Add_FormClosed({ Write-RoundLog 'helper closed' })

[System.Windows.Forms.Application]::Run($form)
