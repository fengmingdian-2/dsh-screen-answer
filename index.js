/**
 * dsh-screen-answer — Host half.
 *
 * An always-on-top floating control (spawned as a PowerShell helper) takes a
 * PrintWindow screenshot of a target window on one click or one global hotkey,
 * then posts the PNG to this plugin's local route. The plugin submits it as a
 * real user prompt into the configured DSH Session — no listener, no polling:
 * every trigger simply starts one new turn, exactly like typing in the composer.
 */

import { execFile, spawn } from 'node:child_process'
import { randomUUID } from 'node:crypto'
import { mkdirSync, readFileSync, writeFileSync, existsSync } from 'node:fs'
import { homedir } from 'node:os'
import { basename, dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

/** Cordis plugin name; also the browser-half module key. */
export const name = 'screen-answer'

/** No hard service dependency: routes and the helper are mounted only once
 * `webServer` and `sessionController` are ready (see ctx.inject below). */
export const inject = []

/** Local route the helper posts one captured PNG to. */
export const ROUND_ROUTE = '/plugins/dsh-screen-answer/round'
/** Read-only diagnostics for the installed control. */
export const STATUS_ROUTE = '/plugins/dsh-screen-answer/status'
/** Recent sessions, for the helper's target-session picker. */
export const SESSIONS_ROUTE = '/plugins/dsh-screen-answer/sessions'

/** Body cap: a 1500px-wide PNG base64 fits comfortably under this. */
const MAX_BODY_BYTES = 12 * 1024 * 1024

const PACKAGE_DIR = dirname(fileURLToPath(import.meta.url))
const WIDGET_SCRIPT = join(PACKAGE_DIR, 'scripts', 'widget.ps1')
const CAPTURE_SCRIPT = join(PACKAGE_DIR, 'scripts', 'capture.ps1')
const PACKAGE_VERSION = (() => { try { return JSON.parse(readFileSync(join(PACKAGE_DIR, 'package.json'), 'utf8')).version } catch { return 'unknown' } })()

/** Slash command that captures one round from the composer. */
export const COMMAND_NAME = 'screen'

const DEFAULTS = {
  /** Target Session id; required for a trigger to submit a prompt. */
  sessionId: '',
  /** Text sent together with the screenshot. */
  promptText: '截图并回答该屏幕问题',
  /** Global hotkey registered by the helper. */
  hotkey: 'Ctrl+Alt+S',
  /** Global boss key: hide/show the floating control. */
  bossKey: 'Ctrl+Alt+E',
  /** Initial control shape: compact floating ball or the full panel. */
  appearance: 'ball',
  /** Window-title regex of the window to capture. */
  titlePattern: '在线考试|在线练习|答题',
  /** Reserved for a future settings UI; the data directory is always used. */
  dataDir: '',
}

/** @returns {string} DSH home directory. */
function dshHome() {
  return process.env.DSH_HOME || join(homedir(), '.dsh')
}

/** @returns {string} This plugin's data directory (outside the package, so
 * plugin upgrades never clobber the user's configuration or logs). */
function resolveDataDir(config) {
  return config.dataDir || join(dshHome(), 'screen-answer')
}

/** Read the persisted local configuration file, if any. */
function readDataConfig(dir) {
  const file = join(dir, 'config.json')
  try {
    if (!existsSync(file)) return {}
    const text = readFileSync(file, 'utf8').replace(/^\uFEFF/, '')
    const parsed = JSON.parse(text)
    return parsed && typeof parsed === 'object' ? parsed : {}
  } catch {
    return {}
  }
}

/** Read or mint the shared secret that the helper must present on the route. */
function ensureToken(dir) {
  const file = join(dir, 'token')
  try {
    const existing = readFileSync(file, 'utf8').trim()
    if (existing.length >= 16) return existing
  } catch {
    /* fall through and create */
  }
  const token = randomUUID().replaceAll('-', '') + randomUUID().replaceAll('-', '')
  writeFileSync(file, `${token}\n`, { encoding: 'utf8', mode: 0o600 })
  return token
}

/** Read the helper's own persisted widget settings, if any. */
function readWidgetSettings(dir) {
  try {
    const file = join(dir, 'widget.json')
    if (!existsSync(file)) return {}
    const text = readFileSync(file, 'utf8').replace(/^\uFEFF/, '')
    const parsed = JSON.parse(text)
    return parsed && typeof parsed === 'object' ? parsed : {}
  } catch {
    return {}
  }
}

/** Resolve the text submitted with a screenshot: the helper's own setting wins
 * (an empty string means "screenshot only"), otherwise the profile config. */
function resolvePromptText(widget, config) {
  if (widget && typeof widget.promptText === 'string') return widget.promptText
  return typeof config.promptText === 'string' ? config.promptText : ''
}

/** Build the prompt content parts; whitespace-only text is dropped so the round
 * can be a pure screenshot submission. */
function buildPromptContent(promptText, image, mediaType, fileName) {
  const content = []
  if (typeof promptText === 'string' && promptText.trim().length > 0) {
    content.push({ type: 'text', text: promptText })
  }
  content.push({ type: 'image', mediaType, data: image, name: fileName })
  return content
}

/** Capture the configured window through the bundled PowerShell helper and
 * resolve to the saved PNG path. */
function captureScreen(titlePattern, outDir) {
  return new Promise((resolve, reject) => {
    execFile('powershell.exe', [
      '-NoProfile', '-ExecutionPolicy', 'Bypass',
      '-File', CAPTURE_SCRIPT,
      '-TitlePattern', titlePattern,
      '-OutDir', outDir,
    ], { windowsHide: true, timeout: 30000 }, (error, stdout, stderr) => {
      if (error) {
        const detail = String(stderr || error.message || '').trim().slice(0, 300)
        reject(new Error(detail || 'capture failed'))
        return
      }
      const lines = String(stdout).split(/\r?\n/u).map((line) => line.trim()).filter(Boolean)
      const file = lines[lines.length - 1]
      if (!file || !existsSync(file)) {
        reject(new Error('capture produced no file'))
        return
      }
      resolve(file)
    })
  })
}

/** Read one JSON request body with a hard size cap. */
function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = []
    let total = 0
    req.on('data', (chunk) => {
      total += chunk.length
      if (total > MAX_BODY_BYTES) {
        reject(new Error('request body too large'))
        req.destroy()
        return
      }
      chunks.push(chunk)
    })
    req.on('end', () => {
      try {
        resolve(JSON.parse(Buffer.concat(chunks).toString('utf8')))
      } catch {
        reject(new Error('body is not JSON'))
      }
    })
    req.on('error', reject)
  })
}

/** Write one JSON response. */
function reply(res, code, payload) {
  const body = JSON.stringify(payload)
  res.writeHead(code, {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
    'content-length': Buffer.byteLength(body),
  })
  res.end(body)
}

/** Kill the helper on unload without leaving a stray floating window. */
function stopHelper(proc) {
  if (!proc || proc.exitCode !== null || proc.killed) return
  try {
    spawn('taskkill', ['/PID', String(proc.pid), '/T', '/F'], { windowsHide: true, stdio: 'ignore' })
  } catch {
    /* best effort */
  }
  try {
    proc.kill()
  } catch {
    /* best effort */
  }
}

/**
 * Plugin entry.
 * @param {object} ctx Cordis context.
 * @param {object} [rowConfig] Configuration from the profile row.
 */
export function apply(ctx, rowConfig) {
  const logger = (() => {
    try {
      return typeof ctx.logger === 'function' ? ctx.logger(name) : null
    } catch {
      return null
    }
  })()
  const log = (message) => {
    try {
      if (logger && typeof logger.info === 'function') logger.info(message)
      else if (logger && typeof logger.debug === 'function') logger.debug(message)
    } catch {
      /* logging must never break the plugin */
    }
  }

  const dataDir = resolveDataDir({ ...DEFAULTS, ...(rowConfig || {}) })
  mkdirSync(dataDir, { recursive: true })
  // Re-read on every request so editing config.json takes effect without a
  // plugin reload (the row config is the last, highest-priority layer).
  const effectiveConfig = () => ({ ...DEFAULTS, ...readDataConfig(dataDir), ...(rowConfig || {}) })
  const cfg = effectiveConfig()
  const token = ensureToken(dataDir)
  mkdirSync(join(dataDir, 'shots'), { recursive: true })
  mkdirSync(join(dataDir, 'rounds'), { recursive: true })

  ctx.inject(['webServer', 'sessionController', 'commands'], (child) => {
    const disposers = []
    const cleanups = []
    let helper = null

    const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

    /** Spawn the floating helper; returns the child process. */
    const startHelper = () => {
      const origin = child.webServer.getOrigin()
      // DSH 0.3+ 的启动环境带有 PowerShell 7 的 PSModulePath，Windows PowerShell 5.1
      // 会因此加载到不兼容模块（Set-ExecutionPolicy 等直接失败）；清掉让 5.1 重建默认路径。
      const helperEnv = { ...process.env }
      delete helperEnv.PSModulePath
      const proc = spawn('powershell.exe', [
        '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass',
        '-File', WIDGET_SCRIPT,
        '-Url', origin + ROUND_ROUTE,
        '-SessionsUrl', origin + SESSIONS_ROUTE,
        '-Token', token,
        '-Hotkey', cfg.hotkey,
        '-BossKey', cfg.bossKey,
        '-Appearance', cfg.appearance,
        '-PromptText', cfg.promptText,
        '-TitlePattern', cfg.titlePattern,
        '-OutDir', join(dataDir, 'shots'),
        '-LogFile', join(dataDir, 'rounds', 'log.txt'),
        '-SettingsFile', join(dataDir, 'widget.json'),
      ], { windowsHide: true, stdio: 'ignore', env: helperEnv })
      proc.on('error', (error) => log(`helper spawn failed: ${String((error && error.message) || error)}`))
      proc.on('exit', (code) => {
        log(`helper exited with ${code}`)
        if (helper === proc) helper = null
      })
      log(`helper started (pid ${proc.pid}) -> ${origin + ROUND_ROUTE}`)
      return proc
    }

    /** Kill the current helper and start a fresh one (this is how /screen
     * "summons" the floating control: a new helper always starts visible at its
     * saved position with the saved appearance). */
    const respawnHelper = async () => {
      if (process.platform !== 'win32') throw new Error('截图答题控件仅支持 Windows')
      if (helper) {
        stopHelper(helper)
        helper = null
        await sleep(250)
      }
      helper = startHelper()
      return helper
    }

    // ── /screen command: summon (show) the floating control. ─────────────────
    disposers.push(child.commands.register({
      name: COMMAND_NAME,
      description: '调出截图答题小球：显示/重新拉起悬浮控件（不直接发送）',
      handler: async () => {
        try {
          await respawnHelper()
          return { kind: 'success', text: '已调出截图答题小球，点小球或按 Ctrl+Alt+S 开始一轮' }
        } catch (error) {
          log(`/screen failed: ${String((error && error.message) || error)}`)
          return { kind: 'error', text: String((error && error.message) || error) }
        }
      },
    }))

    // ── /shot command: one immediate screenshot round. ──────────────────────
    disposers.push(child.commands.register({
      name: 'shot',
      description: '立即截图：截取目标窗口，把截图投递到当前会话并开始一轮',
      handler: async (invocation) => {
        try {
          const current = effectiveConfig()
          const widget = readWidgetSettings(dataDir)
          const sessionId = invocation && invocation.agent && invocation.agent.id
          if (!sessionId) return { kind: 'error', text: '/shot 无法确定当前会话' }
          const shot = await captureScreen(current.titlePattern, join(dataDir, 'shots'))
          const request = {
            requestId: randomUUID(),
            sessionId,
            mode: 'queue',
            content: buildPromptContent(resolvePromptText(widget, current), readFileSync(shot).toString('base64'), 'image/png', basename(shot)),
            clientTimeZone: 'Asia/Shanghai',
          }
          const signal = invocation && invocation.signal ? invocation.signal : new AbortController().signal
          await child.sessionController.prompt(request, signal)
          log(`/shot submitted to ${sessionId}`)
          return { kind: 'success', text: `已截图并投递到当前会话（${basename(shot)}）` }
        } catch (error) {
          log(`/shot failed: ${String((error && error.message) || error)}`)
          return { kind: 'error', text: String((error && error.message) || error) }
        }
      },
    }))

    // ── Round route: one captured PNG in, one real user prompt out. ──────────
    disposers.push(child.webServer.register({
      kind: 'exact',
      path: ROUND_ROUTE,
      // DSH 0.3+ 默认要求浏览器认证；本路由改用插件自己的 x-screen-answer-token 校验。
      auth: 'anonymous',
      handler: async (req, res) => {
        try {
          if (String(req.method || '').toUpperCase() !== 'POST') {
            reply(res, 405, { ok: false, error: 'POST only' })
            return
          }
          // Browsers always attach Origin on cross-site requests; the helper never does.
          if (typeof req.headers.origin === 'string' && req.headers.origin.length > 0) {
            reply(res, 403, { ok: false, error: 'cross-site request rejected' })
            return
          }
          const presented = req.headers['x-screen-answer-token']
          if (presented !== token) {
            reply(res, 403, { ok: false, error: 'invalid token' })
            return
          }
          const current = effectiveConfig()
          const widget = readWidgetSettings(dataDir)
          const target = typeof widget.targetSessionId === 'string' && widget.targetSessionId.length > 0
            ? widget.targetSessionId
            : current.sessionId
          if (!target) {
            reply(res, 400, { ok: false, error: 'sessionId is not configured' })
            return
          }
          const body = await readJsonBody(req)
          const image = body && typeof body.image === 'string' ? body.image : ''
          if (image.length === 0) {
            reply(res, 400, { ok: false, error: 'image is required' })
            return
          }
          const mediaType = typeof body.mediaType === 'string' ? body.mediaType : 'image/png'
          const fileName = typeof body.name === 'string' && body.name.length > 0 ? body.name : 'screen.png'
          const request = {
            requestId: randomUUID(),
            sessionId: target,
            mode: 'queue',
            content: buildPromptContent(resolvePromptText(widget, current), image, mediaType, fileName),
            clientTimeZone: 'Asia/Shanghai',
          }
          await child.sessionController.prompt(request, new AbortController().signal)
          log(`round submitted to ${target}`)
          reply(res, 200, { ok: true, accepted: true, sessionId: target })
        } catch (error) {
          log(`round failed: ${String((error && error.message) || error)}`)
          reply(res, 409, { ok: false, error: String((error && error.message) || error) })
        }
      },
    }))

    // ── Status route: what the installed control is doing. ───────────────────
    disposers.push(child.webServer.register({
      kind: 'exact',
      path: STATUS_ROUTE,
      auth: 'anonymous',
      handler: (req, res) => {
        if (typeof req.headers.origin === 'string' && req.headers.origin.length > 0) {
          reply(res, 403, { ok: false, error: 'cross-site request rejected' })
          return
        }
        const current = effectiveConfig()
        const widget = readWidgetSettings(dataDir)
        const target = typeof widget.targetSessionId === 'string' && widget.targetSessionId.length > 0
          ? widget.targetSessionId
          : current.sessionId
        reply(res, 200, {
          ok: true,
          sessionId: current.sessionId,
          targetSessionId: target,
          promptText: resolvePromptText(widget, current),
          hotkey: widget.screenshotHotkey || cfg.hotkey,
          bossKey: widget.bossHotkey || cfg.bossKey,
          version: PACKAGE_VERSION,
          appearance: widget.appearance || cfg.appearance,
          opacity: widget.opacity ?? cfg.opacity,
          titlePattern: cfg.titlePattern,
          dataDir,
          helperPid: helper ? helper.pid : null,
        })
      },
    }))

    // ── Recent sessions route: feeds the helper's target-session picker. ─────
    disposers.push(child.webServer.register({
      kind: 'exact',
      path: SESSIONS_ROUTE,
      auth: 'anonymous',
      handler: async (req, res) => {
        try {
          if (typeof req.headers.origin === 'string' && req.headers.origin.length > 0) {
            reply(res, 403, { ok: false, error: 'cross-site request rejected' })
            return
          }
          if (req.headers['x-screen-answer-token'] !== token) {
            reply(res, 403, { ok: false, error: 'invalid token' })
            return
          }
          const value = await child.sessionController.list({}, new AbortController().signal)
          const items = (value && Array.isArray(value.items) ? value.items : [])
            .filter((item) => item.origin !== 'subagent' && item.parentSessionId === undefined)
            .map((item) => ({
              sessionId: item.sessionId,
              title: (item.projections && item.projections.values && item.projections.values.title) || '',
              updatedAt: item.updatedAt || 0,
              running: item.running === true,
            }))
            .sort((a, b) => b.updatedAt - a.updatedAt)
            .slice(0, 15)
          reply(res, 200, { ok: true, items })
        } catch (error) {
          reply(res, 500, { ok: false, error: String((error && error.message) || error) })
        }
      },
    }))

    // ── Spawn the floating helper once the host is serving. ──────────────────
    if (process.platform === 'win32') {
      try {
        helper = startHelper()
        cleanups.push(() => stopHelper(helper))
      } catch (error) {
        log(`helper unavailable: ${String((error && error.message) || error)}`)
      }
    } else {
      log('helper is Windows-only; routes are registered but no control is shown')
    }
    mkdirSync(dataDir, { recursive: true })
    log(`data directory: ${dataDir}`)

    return () => {
      for (const cleanup of cleanups.reverse()) {
        try {
          cleanup()
        } catch {
          /* dispose must not throw */
        }
      }
      for (const dispose of disposers.reverse()) {
        try {
          dispose()
        } catch {
          /* dispose must not throw */
        }
      }
    }
  })
}
