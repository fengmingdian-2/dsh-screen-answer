# dsh-screen-answer（截图答题控件）

一个给 **双窗口截图答题/看屏干活** 用的 DSH 插件：左边放着你要看的窗口（答题页、游戏、视频、任意窗口），右边是 DSH 聊天窗。
点一下常驻控件（或按全局热键），就会用 `PrintWindow` 截取目标窗口，把「截图 + 一句提示」作为**真实用户消息**投进你指定的会话，答案直接出现在另一边。

**控件全程不抢焦点**，所以你正在操作的窗口不会失焦（考试系统的 `blur` 检测不会触发）。

English: [README.md](README.md)

## 功能

- **两种外观**：无标签的悬浮圆球（默认，56×56），或完整面板；右键菜单一键切换。
- **可改热键**：截图热键、老板键都能在控件右键菜单里改，立即生效，不用重启 DSH。
- **老板键**：按一下控件**静默**隐藏，再按一下出现（不弹系统提示；默认 `Ctrl+Alt+E`）。
- **不抢焦点**：窗口带 `WS_EX_NOACTIVATE`，显示/点击/热键都不会改变前台窗口。
- **遮挡也能截**：`PrintWindow(PW_RENDERFULLCONTENT)` 截图，别的窗口盖住目标窗口也截得到；不移动鼠标。
- **一轮一消息**：每次触发 = 一条真实用户消息（`session/prompt`，`queue` 模式）；会话忙时自动排队，不打断当前回合。
- **外观可切换**：右键「外观」→ 小球 / **不起眼小点**（14px 半透明）/ 面板；右键「透明度」可调 10%~100%。
- **选择截图窗口**：右键「选择截图窗口…」直接指定截哪个窗口（记住标题+位置+进程，页面标题变了也能靠位置找回）；托盘图标里也有。
- 右键菜单第一项「关闭菜单」可用于收起菜单；**托盘右键显示与控件右键完全相同的菜单**（外观/透明度/选窗口/热键/目标会话/提示语/退出）。
- **输入框命令**：`/screen` = **调出/重新显示截图答题小球**（不直接发送）；`/shot` = 立即截取一轮并投递到**当前这个会话**。
- **提示语可自定义、可留空**：右键「修改提示语…」改随截图发送的那句话；**留空 = 只发截图不带文字**。也可以在 `config.json` 里改 `promptText`（控件自己的 `widget.json` 设置优先）。
- **无凭证**：插件在 DSH 进程内直接调用 `ctx.sessionController.prompt`，不读 `.credentials.yaml`、不签 cookie。

## 环境要求

- Windows 10 / 11
- DSH `0.2.2` 或更新，Web profile（`dsh web`）
- 一个用来接收消息的 DSH 会话（即"工作窗口"）

## 安装


或直接从 npm 安装（已发布到 npm registry）：

```powershell
dsh plugin --profile web add dsh-screen-answer@0.4.9
```

> 桌面版把 `--profile web` 换成 `--profile desktop`；桌面版还需在设置里开启「浏览器访问」。
**从 npm（如果已发布）：**

```powershell
dsh plugin --profile web add dsh-screen-answer
```

**从 Gitee（git 源，国内推荐）：**

```powershell
dsh plugin --profile web add "git+https://gitee.com/fengmingdian/dsh-screen-answer.git#<完整 commit SHA>"
```

**本地目录：** 在 DSH 图形界面 **插件 → 添加插件** 选包目录；或

```powershell
dsh plugin --profile web add "link:E:\path\to\dsh-screen-answer"
```

安装后如果插件页提示需要重启，重启 DSH 即可。

## 配置

插件读取 `$DSH_HOME/screen-answer/config.json`（一般是
`C:\Users\<你>\.dsh\screen-answer\config.json`），激活时读取一次：

```json
{
  "sessionId": "session-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx",
  "promptText": "截图并回答该屏幕问题",
  "hotkey": "Ctrl+Alt+S",
  "bossKey": "Ctrl+Alt+E",
  "appearance": "ball",
  "titlePattern": "在线考试|在线练习|答题"
}
```

| 字段 | 说明 |
|---|---|
| `sessionId` | 接收消息的会话 id，**必填**。会话 id 见会话 URL 或会话日志文件名。 |
| `promptText` | 和截图一起发出去的文字。 |
| `hotkey` | 截图热键，例如 `Ctrl+Alt+S`、`Ctrl+Alt+D`、`F9`。 |
| `bossKey` | 老板键，隐藏/显示控件，默认 `Ctrl+Alt+E`。 |
| `appearance` | `ball`（悬浮球）或 `panel`（面板）。 |
| `titlePattern` | 用 .NET 正则匹配可见窗口标题，取第一个匹配的窗口截图；匹配不到就取最左的非 DSH 浏览器窗口。 |

控件自己的运行时设置（外观、两个热键、位置）保存在
`$DSH_HOME/screen-answer/widget.json`，右键改完不用改插件配置，重启也保留。

## 使用

- **单击**圆球/面板：截取一轮。
- **按住左键拖动**：移动控件位置（不动就是单击）。
- **右键**：菜单
  - 切换 球 / 面板
  - 修改截图热键…
  - 修改老板键…
  - 选择目标会话…（列出最近会话，截图结果投递到选中的那个，适合多窗口/新会话）
  - 修改提示语…（留空 = 只发截图，不带文字）
  - 隐藏控件（老板键）
  - 打开设置文件
  - 退出控件
- 默认热键：截图 `Ctrl+Alt+S`，老板键 `Ctrl+Alt+E`。

## 工作原理

```
控件(PowerShell + WinForms)
  │  右键/热键/单击
  ├─ PrintWindow 截取目标窗口 → PNG
  ├─ POST /plugins/dsh-screen-answer/round（带 x-screen-answer-token）
  ▼
Host 插件（DSH 进程内）
  ├─ 校验 token / 拒绝带 Origin 的请求
  ├─ ctx.sessionController.prompt({ sessionId, mode:'queue', content:[文本, 图片] })
  ▼
目标会话：出现一条真实用户消息「截图并回答该屏幕问题」+ 截图 → 模型作答
```

没有监听、没有轮询：每次触发只是往会话里投一条消息，答完这一轮会话自然空闲，下一次点击再启动下一轮。

## 数据目录

`$DSH_HOME/screen-answer/`：

| 路径 | 内容 |
|---|---|
| `config.json` | 插件配置（上面的字段） |
| `token` | 控件访问本地路由的共享令牌（首次激活自动生成） |
| `widget.json` | 控件运行时设置（外观、热键、坐标） |
| `shots/` | 每轮截图 PNG |
| `rounds/log.txt` | 轮次日志（成功/失败都有） |

## 安全说明

- `round` 路由只绑定 DSH 的 loopback 监听；请求必须带 `token` 里的令牌；
- 带 `Origin` 头的请求（即浏览器页面发起的跨站请求）一律拒绝；
- 插件不读取任何 DSH 凭证，也不签发 cookie；
- 令牌等同于本机局部密码，别外传。

## 常见问题

- **热键没反应**：可能被别的软件占用。右键 → 修改热键换一个（例如 `Ctrl+Alt+D` / `F9`）。
- **截错窗口**：改 `titlePattern`（或 `config.json` 里的 `titlePattern`），让正则只匹配目标窗口标题；控件会自动排除 DSH 窗口本身。
- **点了没反应/提示 sessionId**：`config.json` 里没填 `sessionId`，或填的会话 id 不对。
- **答案延迟**：会话还在上一轮里，消息会排队，等当前回合结束后自动处理。
- **只能 Windows**：截图和热键依赖 Win32 API。

## 卸载

在 **插件** 里移除，或：

```powershell
dsh plugin --profile web remove dsh-screen-answer
```

插件卸载时会自动结束控件进程；`$DSH_HOME/screen-answer/` 里的配置和截图可手动删除。

## 版本 / 许可

MIT。当前版本见 [package.json](package.json)。


> **DSH 桌面版**：profile 是 `desktop`（Web/CLI 版是 `web`），安装时把 `--profile web` 换成 `--profile desktop`；
> 桌面版默认关闭「浏览器访问」，需在 **设置 → 浏览器访问** 打开，否则插件无法通过本机 HTTP 接口工作（403）。

## 没有安装 Git 的机器怎么装

用 Gitee Release 里的 tgz 文件安装（不需要 git）：

```powershell
Invoke-WebRequest -Uri "https://gitee.com/fengmingdian/dsh-screen-answer/releases/download/v0.4.4/dsh-screen-answer-0.4.4.tgz" -OutFile "$env:TEMP\sa.tgz"
dsh plugin --profile web add "file:$env:TEMP\sa.tgz"
```

更新时先 `dsh plugin --profile web remove dsh-screen-answer` 再按上面装一次，重启 DSH。

## 开发注意：.ps1 必须 UTF-8 with BOM

Windows PowerShell 5.1 读「无 BOM 的 UTF-8」会按系统 ANSI 解码，中文注释/字符串乱码，直接解析失败（如 `Unexpected token 'DSH'`）。
所以 `scripts/*.ps1` 必须是 **UTF-8 BOM**。

- 写文件：`[IO.File]::WriteAllText($p, $text, (New-Object Text.UTF8Encoding($true)))` 或 PS5.1 的 `Set-Content -Encoding UTF8`
- 校验：`node ensure-bom.mjs --check`（返回非 0 表示有文件缺 BOM）
- 修复：`node ensure-bom.mjs`
- `npm pack` 前会自动跑 `prepack` 检查并补 BOM；复制/编辑脚本时不要用会丢 BOM 的工具

## 收录 / Listing

本项目授权 [DSH Plugin](https://dsh-plugin.org/) 收录本仓库，并在该站展示插件信息。

- npm 一键安装：dsh plugin --profile web add dsh-screen-answer（桌面版把 --profile web 换成 --profile desktop）
- 仓库需托管在 GitHub 并添加 `dsh-plugin` topic 才会被市场扫描；本仓库同时在 Gitee 维护。
- 兼容与权限：DSH 0.2.2+；仅 Windows 10/11（Windows PowerShell 5.1）；只访问 DSH 本机 HTTP 接口，不访问外部网络。
- 提交 awesome 目录用的条目资料单独维护（不随仓库分发）。

> **Windows PowerShell 5.1 与 PSModulePath**：DSH 0.3+ 启动的子进程环境里可能带有 PowerShell 7 的 `PSModulePath`，会让 5.1 加载到不兼容模块（`Set-ExecutionPolicy` 等直接失败）。插件 spawn helper 时已清除 `PSModulePath`，两个 `.ps1` 开头也做了兜底；改动启动逻辑时请保留。

> **DSH 0.3+ 路由认证**：`webServer.register` 的路由默认 `auth: required`，本机 helper 调用会被 401；插件的本地路由已标 `auth: 'anonymous'`（仍保留插件自己的 token 校验 / 只读诊断）。以后新增路由需同样处理。
