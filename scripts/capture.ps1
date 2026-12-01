# One-shot capture used by the /screen slash command.
# Prints the saved PNG path on the last stdout line; exits non-zero on failure.
param(
  [string]$TitlePattern = '在线考试|在线练习|答题',
  [string]$OutDir = ''
)
$ErrorActionPreference = 'Stop'
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
. (Join-Path $PSScriptRoot 'screen-lib.ps1')
$dir = if ($OutDir) { $OutDir } else { Join-Path $env:TEMP 'dsh-screen-answer-shots' }
$result = Capture-QuizShot -OutDir $dir -TitlePattern $TitlePattern -Label 'cmd'
Write-Output $result.path
