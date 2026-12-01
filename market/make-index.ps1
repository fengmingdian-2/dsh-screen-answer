param(
  [Parameter(Mandatory = $true)][string]$GiteeUrl,   # e.g. https://gitee.com/fengmingdian/dsh-screen-answer
  [Parameter(Mandatory = $true)][string]$Commit,     # 40-hex commit that contains the plugin package
  [string]$Version = '0.1.0',
  [string]$Out = ''
)
$ErrorActionPreference = 'Stop'
if (-not $Out) { $Out = Join-Path $PSScriptRoot 'index.json' }
if ($Commit -notmatch '^[0-9a-f]{40}$') { throw 'Commit must be a full 40-hex git SHA' }
if ($GiteeUrl -notmatch '^https://') { throw 'GiteeUrl must be an https URL' }

$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$index = [ordered]@{
  format = 1
  title  = [ordered]@{ en = 'Screen answer control'; zh = '截图答题控件' }
  plugins = @(
    [ordered]@{
      name        = 'dsh-screen-answer'
      title       = [ordered]@{ en = 'Screen answer control'; zh = '截图答题控件' }
      description = [ordered]@{
        en = 'A focus-free on-screen control that screenshots a window and submits it as a real user prompt into a DSH Session. Windows only.'
        zh = '常驻悬浮控件：点一次或按全局热键，用 PrintWindow 截取指定窗口，把截图和一句提示作为真实用户消息投进你指定的会话。仅 Windows。'
      }
      icon       = 'icons/screen-answer.svg'
      author     = 'accellwind'
      homepage   = $GiteeUrl
      repository = [ordered]@{ url = $GiteeUrl }
      versions   = @(
        [ordered]@{
          version          = $Version
          publishTimestamp = $now
          source           = [ordered]@{ type = 'git'; url = $GiteeUrl; commit = $Commit }
        }
      )
    }
  )
}
$json = $index | ConvertTo-Json -Depth 12
[System.IO.File]::WriteAllText($Out, $json, (New-Object System.Text.UTF8Encoding($false)))
"wrote $Out"
