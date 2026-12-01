# dsh-screen-answer

A focus-free on-screen control for a **two-window screenshot-and-answer workflow**:
keep your work window (a quiz page, a game, a video, anything) in front, click the
floating control or press a global hotkey, and the current screen of the target
window is submitted to a DSH Session as a real user prompt — screenshot attached —
so the answer appears in the other window.

## Requirements

- Windows 10/11
- DSH `0.2.2` or newer, Web profile (`dsh web`). The plugin is host-only; it
  registers routes on the local Web server and spawns a PowerShell helper.
- A DSH Session to receive the rounds (the "work window").

## Install

From npm (once published):

```powershell
dsh plugin --profile web add dsh-screen-answer
```

From a local directory, either use **Plugins → Add plugin** in the DSH GUI and
pick the package directory, or:

```powershell
dsh plugin --profile web add "link:<absolute path to this directory>"
```

Restart DSH if the Plugins page reports that the change is not live.

## Configure

The plugin reads `$DSH_HOME/screen-answer/config.json` (usually
`C:\Users\<you>\.dsh\screen-answer\config.json`) on activation. Create it with:

```json
{
  "sessionId": "session-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
  "promptText": "截图并回答该屏幕问题",
  "hotkey": "Ctrl+Alt+S",
  "titlePattern": "在线考试|在线练习|答题"
}
```

| Field | Meaning |
|---|---|
| `sessionId` | Target DSH Session id. Required. The session id is shown in the session URL / session log file name. |
| `promptText` | Text submitted together with the screenshot. |
| `hotkey` | Global hotkey, e.g. `Ctrl+Alt+S`, `Ctrl+Alt+D`, `F9`. |
| `titlePattern` | .NET regex matched against visible window titles; the first match is captured. If nothing matches, the leftmost non-DSH Edge window is used. |

The shared token is created on first activation in
`$DSH_HOME/screen-answer/token`; screenshots and the round log live beside it in
`shots/` and `rounds/log.txt`.

## Behaviour

- The floating form is created with `WS_EX_NOACTIVATE` and
  `ShowWithoutActivation` — showing or clicking it does **not** take foreground
  focus, so the window you are working in never receives a `blur`.
- The global hotkey is registered with `RegisterHotKey`, which is dispatched to
  the helper without changing the foreground window.
- Screenshots use `PrintWindow(PW_RENDERFULLCONTENT)`: the window is captured
  even when another window covers it, and the mouse and focus are untouched.
- One trigger = one round: the plugin calls `ctx.sessionController.prompt` with
  mode `queue`, so a busy Session queues the round instead of interrupting it.
- No credentials are read and no browser cookie is minted.

## Security

The round route is an unauthenticated-until-token local HTTP route bound to the
DSH Web server's loopback listener. The helper must present the token stored in
`$DSH_HOME/screen-answer/token`; requests carrying an `Origin` header (i.e. from
a browser page) are rejected. Treat the token like a local password.

## Uninstall

Remove the plugin from **Plugins**, or:

```powershell
dsh plugin --profile web remove dsh-screen-answer
```

The helper process is terminated when the plugin unloads.
