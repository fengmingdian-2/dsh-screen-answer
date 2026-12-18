# dsh-screen-answer

**简体中文** ｜ [English](#english)

> **DSH 截图控件**：桌面上的悬浮小球（也可以是小点或面板），点一下或按全局热键，就把指定窗口的截图直接投递进 DSH 会话——不激活窗口、不抢焦点。仅 Windows。

## 功能

- **三种外观**：小球 / 不起眼小点（14px 半透明）/ 面板，右键一键切换
- **热键可改**：截图热键默认 `Ctrl+Alt+S`，老板键默认 `Ctrl+Alt+E`（静默隐藏/显示，不弹系统提示），右键菜单里都能改
- **选择截图窗口**：右键「选择截图窗口…」指定截哪个窗口；记住标题+位置+进程，标题变了也能找回
- **选择目标会话**：右键「选择目标会话…」列出最近会话，截图投递到选中的会话
- **不抢焦点**：窗口带 `WS_EX_NOACTIVATE`，点击/热键/截图都不会改变前台窗口，也不会移动鼠标
- **遮挡也能截**：`PrintWindow(PW_RENDERFULLCONTENT)`，目标窗口被别的窗口盖住也能截到
- **一轮一条消息**：每次触发 = 一条真实用户消息（`session/prompt`，`queue` 模式）；会话忙时自动排队
- **提示语可改可留空**：右键「修改提示语…」，留空 = 只发截图
- **托盘菜单**：右键托盘图标 = 与控件右键完全相同的菜单
- **斜杠命令**：`/screen` 调出/重新显示小球；`/shot` 立即截取一轮并投递到**当前会话**
- **从 0.5.0 起不再随 DSH 自动启动**：DSH 启动后桌面上不会自动出现小球，需要时在输入框输入 `/screen` 手动调出

## 环境要求

- Windows 10 / 11（使用系统自带的 Windows PowerShell 5.1）
- DSH 0.2.2 或更新（已验证兼容 DSH 0.3.x）
- 一个接收消息的 DSH 会话（Web 版或桌面版均可）
- **DSH 桌面版**：需在 **设置 → 浏览器访问** 中打开（插件依赖本机 HTTP 接口）

## 安装

从 npm（推荐）：

```powershell
dsh plugin --profile web add dsh-screen-answer@0.5.0
```

> 桌面版把 `--profile web` 换成 `--profile desktop`。

从 Gitee 源码（git 源，国内推荐）：

```powershell
dsh plugin --profile web add "git+https://gitee.com/fengmingdian/dsh-screen-answer.git"
```

本地目录（DSH 图形界面 **插件 → 添加插件** 选包目录，或）：

```powershell
dsh plugin --profile web add "link:E:\path\to\dsh-screen-answer"
```

装完重启 DSH。

## 使用

1. 在 DSH 输入框输入 **`/screen`** 回车 → 桌面出现小球（「已调出截图答题小球」）
2. 把要截的窗口放好，**点一下小球**（或按 `Ctrl+Alt+S`）→ 截取目标窗口并投递进目标会话
3. 右键小球 →「**选择目标会话…**」可切换投递到哪个会话
4. 有人靠近：按 `Ctrl+Alt+E` 静默隐藏小点，再按一次恢复
5. 关机/重启后再用：再输入一次 `/screen`；或在任意会话输入 `/shot` 直接截一轮

右键菜单：外观 / 透明度（10%~100%）/ 选择截图窗口… / 修改截图热键… / 修改老板键… / 老板键 / 选择目标会话… / 修改提示语… / 隐藏控件 / 打开设置文件 / 退出控件。

## 配置

`%USERPROFILE%\.dsh\screen-answer\config.json`（一般不用手动改，菜单里都能改）：

| 字段 | 说明 |
| --- | --- |
| `sessionId` | 默认目标会话 id |
| `promptText` | 随截图发送的文字；留空 = 只发截图 |
| `hotkey` | 截图热键，默认 `Ctrl+Alt+S` |
| `bossKey` | 老板键，默认 `Ctrl+Alt+E` |
| `appearance` | `ball` / `dot` / `panel` |
| `titlePattern` | 匹配窗口标题的 .NET 正则；匹配不到取最左的非 DSH 浏览器窗口 |

控件自己的运行时设置（位置、外观、热键、目标窗口、提示语、透明度、目标会话）保存在同目录的 `widget.json`，优先级更高。

## 数据位置

`%USERPROFILE%\.dsh\screen-answer\`

- `config.json` / `widget.json`：配置
- `token`：本地路由校验用的随机 token
- `shots\`：截图输出
- `rounds\log.txt`：运行日志（排查时看这里）

## 兼容与权限

- 仅 Windows 10/11；Windows PowerShell 5.1
- 只访问 DSH 本机 HTTP 接口，**不访问外部网络**
- 插件本地路由（`round`/`status`/`sessions`）在 DSH 0.3+ 标注为匿名路由，`round`/`sessions` 由插件自己的 `x-screen-answer-token` 校验 + 拒绝带 `Origin` 的浏览器请求
- DSH 0.3 兼容修复：子进程 `PSModulePath` 清理、路由 `auth: 'anonymous'`

## 收录 / Listing

本项目授权 [DSH Plugin](https://dsh-plugin.org/) 收录本仓库，并在该站展示插件信息。

- awesome-dsh-plugin：已收录（`fengmingdian-2/dsh-screen-answer`）
- npm：`dsh-screen-answer@0.5.0`

## License

MIT

---

## English

**dsh-screen-answer** — a focus-free on-screen control for DSH on Windows: click the floating ball (or press a global hotkey) and the target window is captured with `PrintWindow` and submitted as a real user prompt into a DSH Session, without activating the window or stealing focus.

- Windows 10/11 only, uses the built-in Windows PowerShell 5.1
- DSH 0.2.2+ (works with DSH 0.3.x); web profile uses `--profile web`, desktop app uses `--profile desktop` and needs **Settings → Browser access** enabled
- **Since v0.5.0 the control does not start with DSH automatically**: type `/screen` in the composer to summon it (or `/shot` to capture one round into the current session)
- Appearance: ball / subtle dot / panel; opacity 10%–100%
- Hotkeys: screenshot `Ctrl+Alt+S`, boss key `Ctrl+Alt+E` (configurable in the right-click menu)
- Right-click menu: choose capture window, choose target session, edit prompt text, hide, open config, quit
- Tray icon right-click shows the same menu
- Config: `%USERPROFILE%\.dsh\screen-answer\config.json`; runtime settings in `widget.json` beside it
- No external network access; the plugin's local routes are marked anonymous for DSH 0.3+ and `round`/`sessions` still require the plugin token header

### Install

```powershell
dsh plugin --profile web add dsh-screen-answer@0.5.0
```

### Listing

This project authorizes [DSH Plugin](https://dsh-plugin.org/) to list this repository and show its plugin information on that site.

### License

MIT
