# Shared helpers for the two-window screen-answer control.
# Dot-source from other scripts:  . "$PSScriptRoot\screen-lib.ps1"
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

if (-not ('ScreenAnswer.Win32' -as [type])) {
Add-Type @"
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace ScreenAnswer {
  public class Win32 {
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT r);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr hdcBlt, uint nFlags);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

    public class WindowInfo {
      public long Hwnd;
      public uint Pid;
      public string Title;
      public int Left, Top, Right, Bottom;
      public int Width { get { return Right - Left; } }
      public int Height { get { return Bottom - Top; } }
      public override string ToString() { return Hwnd + "\t" + Pid + "\t" + Left + "," + Top + "," + Right + "," + Bottom + "\t" + Title; }
    }

    public static List<WindowInfo> ListWindows() {
      var list = new List<WindowInfo>();
      EnumWindows((h, l) => {
        if (!IsWindowVisible(h)) return true;
        var sb = new StringBuilder(512);
        int n = GetWindowText(h, sb, 512);
        if (n <= 0) return true;
        RECT r; GetWindowRect(h, out r);
        uint pid; GetWindowThreadProcessId(h, out pid);
        if (r.Right - r.Left <= 0 || r.Bottom - r.Top <= 0) return true;
        list.Add(new WindowInfo { Hwnd = (long)h, Pid = pid, Title = sb.ToString(), Left = r.Left, Top = r.Top, Right = r.Right, Bottom = r.Bottom });
        return true;
      }, IntPtr.Zero);
      return list;
    }
  }
}
"@
}

function Enable-DpiAware {
  [void][ScreenAnswer.Win32]::SetProcessDPIAware()
}

function Get-VisibleWindows {
  [ScreenAnswer.Win32]::ListWindows() | ForEach-Object {
    [pscustomobject]@{
      Hwnd   = $_.Hwnd
      Pid    = $_.Pid
      Title  = $_.Title
      Left   = $_.Left
      Top    = $_.Top
      Right  = $_.Right
      Bottom = $_.Bottom
      Width  = $_.Width
      Height = $_.Height
    }
  }
}

function Find-QuizWindow {
  param([string]$TitlePattern = '在线考试|在线练习|答题', [string]$Exclude = 'DeepSeek Harness')
  $wins = Get-VisibleWindows
  # Never consider the DSH work window itself: its title can contain words like
  # "答题" (this session's own title), which would otherwise match $TitlePattern.
  $edge = $wins | Where-Object {
    ($_.Title -match 'Edge' -or $_.Title -match '浏览器' -or $_.Title -match 'Chrome') -and
    ($_.Title -notmatch $Exclude)
  }
  $cand = $edge | Where-Object { $_.Title -match $TitlePattern }
  if (-not $cand) {
    # Fallback: the leftmost remaining browser window.
    $cand = $edge | Sort-Object Left | Select-Object -First 1
  } else {
    $cand = $cand | Sort-Object Left | Select-Object -First 1
  }
  return $cand
}

function Find-PreferredAnchor {
  param([string]$Pattern = 'DeepSeek Harness')
  Get-VisibleWindows | Where-Object { $_.Title -match $Pattern } | Select-Object -First 1
}

function Capture-Rect {
  param(
    [int]$Left, [int]$Top, [int]$Width, [int]$Height,
    [string]$Path,
    [int]$MaxWidth = 0
  )
  $bmp = New-Object System.Drawing.Bitmap($Width, $Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try {
    $g.CopyFromScreen($Left, $Top, 0, 0, (New-Object System.Drawing.Size($Width, $Height)), [System.Drawing.CopyPixelOperation]::SourceCopy)
  } finally {
    $g.Dispose()
  }
  if ($MaxWidth -gt 0 -and $Width -gt $MaxWidth) {
    $ratio = $MaxWidth / $Width
    $nw = $MaxWidth
    $nh = [int]([Math]::Round($Height * $ratio))
    $scaled = New-Object System.Drawing.Bitmap($nw, $nh, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $sg = [System.Drawing.Graphics]::FromImage($scaled)
    try {
      $sg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
      $sg.DrawImage($bmp, 0, 0, $nw, $nh)
    } finally {
      $sg.Dispose(); $bmp.Dispose()
    }
    $bmp = $scaled
  }
  $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bytes = (Get-Item $Path).Length
  $bmp.Dispose()
  return [pscustomobject]@{ Path = $Path; Bytes = $bytes }
}

# Capture one window's own content even when other windows cover it.
function Capture-WindowPrint {
  param(
    [long]$Hwnd,
    [int]$Width, [int]$Height,
    [string]$Path,
    [int]$MaxWidth = 0
  )
  $bmp = New-Object System.Drawing.Bitmap($Width, $Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  try {
    # PW_RENDERFULLCONTENT (2) is required for Chromium/Electron client areas.
    $ok = [ScreenAnswer.Win32]::PrintWindow([IntPtr]$Hwnd, $hdc, 2)
  } finally {
    $g.ReleaseHdc($hdc)
    $g.Dispose()
  }
  if ($MaxWidth -gt 0 -and $Width -gt $MaxWidth) {
    $ratio = $MaxWidth / $Width
    $nw = $MaxWidth
    $nh = [int]([Math]::Round($Height * $ratio))
    $scaled = New-Object System.Drawing.Bitmap($nw, $nh, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $sg = [System.Drawing.Graphics]::FromImage($scaled)
    try {
      $sg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
      $sg.DrawImage($bmp, 0, 0, $nw, $nh)
    } finally {
      $sg.Dispose(); $bmp.Dispose()
    }
    $bmp = $scaled
  }
  $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bytes = (Get-Item $Path).Length
  $bmp.Dispose()
  return [pscustomobject]@{ Path = $Path; Bytes = $bytes; Printed = $ok }
}

function Test-IsBlankImage {
  param([string]$Path)
  Add-Type -AssemblyName System.Drawing
  $img = [System.Drawing.Image]::FromFile($Path)
  try {
    $bmp = New-Object System.Drawing.Bitmap($img)
    $dark = 0; $total = 0
    $stepX = [Math]::Max(1, [int]($bmp.Width / 40))
    $stepY = [Math]::Max(1, [int]($bmp.Height / 40))
    for ($y = 0; $y -lt $bmp.Height; $y += $stepY) {
      for ($x = 0; $x -lt $bmp.Width; $x += $stepX) {
        $p = $bmp.GetPixel($x, $y)
        $total++
        if (($p.R + $p.G + $p.B) -lt 30) { $dark++ }
      }
    }
    $bmp.Dispose()
    return ($total -gt 0 -and ($dark / $total) -gt 0.97)
  } finally {
    $img.Dispose()
  }
}


function Capture-QuizShot {
  param(
    [string]$OutDir = 'E:\DSharnsee\screen-answer\shots',
    [string]$TitlePattern = '在线考试|在线练习|答题',
    [string]$Label = 'round',
    [int]$MaxWidth = 1500,
    [ValidateSet('auto', 'print', 'screen')][string]$Method = 'auto'
  )
  Enable-DpiAware
  if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Force $OutDir | Out-Null }
  $win = Find-QuizWindow -TitlePattern $TitlePattern
  if (-not $win) { throw 'quiz window not found' }
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
  $file = Join-Path $OutDir "$Label-$stamp.png"
  $used = 'screen'
  $shot = $null
  if ($Method -in @('auto', 'print')) {
    $printed = Capture-WindowPrint -Hwnd $win.Hwnd -Width $win.Width -Height $win.Height -Path $file -MaxWidth $MaxWidth
    if (-not (Test-IsBlankImage -Path $file)) {
      $shot = $printed
      $used = 'print'
    } elseif ($Method -eq 'screen') {
      $shot = $null
    }
  }
  if ($null -eq $shot) {
    $shot = Capture-Rect -Left $win.Left -Top $win.Top -Width $win.Width -Height $win.Height -Path $file -MaxWidth $MaxWidth
    $used = 'screen'
  }
  return [pscustomobject]@{
    path = $shot.Path
    bytes = $shot.Bytes
    width = $win.Width
    height = $win.Height
    method = $used
    windowTitle = $win.Title
    capturedAt = (Get-Date).ToString('o')
  }
}
