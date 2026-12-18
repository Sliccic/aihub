#!/usr/bin/env node
/**
 * Route parity check: every button in the native app vs. the live website.
 *
 *   node tools/verify-routes.mjs            # verify against https://aihub.dog
 *   node tools/verify-routes.mjs --offline  # only check the Swift table shape
 *
 * The app's `ConsoleSection.path` / `.routeName` table is parsed straight out of
 * AIHub/Models/ConsoleMenu.swift, then compared with the vue-router table that
 * the production bundle of aihub.dog actually ships. A mismatch exits non-zero,
 * so CI can never ship a button that points at the wrong screen.
 */
import { readFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { dirname, join } from 'node:path'

const SITE = 'https://aihub.dog'
const ROOT = dirname(dirname(fileURLToPath(import.meta.url)))
const SWIFT = join(ROOT, 'AIHub', 'Models', 'ConsoleMenu.swift')
const offline = process.argv.includes('--offline')

const c = {
  green: (s) => `\x1b[32m${s}\x1b[0m`,
  red: (s) => `\x1b[31m${s}\x1b[0m`,
  yellow: (s) => `\x1b[33m${s}\x1b[0m`,
  dim: (s) => `\x1b[2m${s}\x1b[0m`
}

function parseSwiftTable(source) {
  const pathStart = source.indexOf('var path: String {')
  const nameStart = source.indexOf('var routeName: String {')
  if (pathStart < 0 || nameStart < 0 || nameStart < pathStart) {
    throw new Error('无法在 ConsoleMenu.swift 中定位 path/routeName 路由表')
  }
  // `title` also exists on ConsoleTab earlier in the file — search after routeName.
  const titleStart = source.indexOf('var title: String {', nameStart)
  const pathBlock = source.slice(pathStart, nameStart)
  const nameBlock = source.slice(nameStart, titleStart > nameStart ? titleStart : source.length)

  const pick = (block, re) =>
    [...block.matchAll(re)].map((m) => ({ key: m[1], value: m[2] }))

  const paths = pick(pathBlock, /case\s+\.(\w+)\s*:\s*return\s*"([^"]+)"/g)
  const names = pick(nameBlock, /case\s+\.(\w+)\s*:\s*return\s*"([^"]+)"/g)
  const nameByKey = new Map(names.map((n) => [n.key, n.value]))

  return paths.map((p) => ({ key: p.key, path: p.value, routeName: nameByKey.get(p.key) ?? null }))
}

async function fetchText(url) {
  const res = await fetch(url, {
    headers: {
      'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1',
      'Accept-Language': 'zh-CN,zh;q=0.9'
    }
  })
  if (!res.ok) throw new Error(`GET ${url} -> ${res.status}`)
  return { text: await res.text(), status: res.status }
}

async function loadLiveRouter() {
  const home = await fetchText(SITE + '/')
  const bundleMatch = home.text.match(/\/assets\/index-[A-Za-z0-9_-]+\.js/)
  if (!bundleMatch) throw new Error('首页未找到主 bundle（/assets/index-*.js）')
  const bundleJS = (await fetchText(SITE + bundleMatch[0])).text

  const pairs = [...bundleJS.matchAll(/\{path:"([^"]{1,80})",name:"([^"]{1,60})"/g)].map((m) => ({
    path: m[1],
    name: m[2]
  }))
  const allPaths = new Set([...bundleJS.matchAll(/path:"([^"]{1,80})"/g)].map((m) => m[1]))
  const nameByPath = new Map(pairs.map((p) => [p.path, p.name]))

  return { bundle: bundleMatch[0], allPaths, nameByPath }
}

async function headStatus(path) {
  const res = await fetch(SITE + path, {
    headers: {
      'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1',
      Accept: 'text/html'
    },
    redirect: 'follow'
  })
  const body = await res.text()
  return { status: res.status, isSpaShell: body.includes('id="app"') }
}

const sections = parseSwiftTable(await readFile(SWIFT, 'utf8'))
console.log(`\nAIHub 路由对照 — ${sections.length} 个原生入口\n${c.dim('来源: AIHub/Models/ConsoleMenu.swift')}\n`)

if (offline) {
  for (const s of sections) {
    console.log(`  ${s.key.padEnd(20)} ${s.path.padEnd(22)} ${s.routeName ?? c.yellow('(缺 routeName)')}`)
  }
  console.log(c.yellow('\n离线模式：仅列出应用侧路由表。\n'))
  process.exit(0)
}

let live
try {
  live = await loadLiveRouter()
} catch (err) {
  console.error(c.red(`无法读取线上路由表: ${err.message}`))
  process.exit(2)
}
console.log(c.dim(`线上 bundle: ${live.bundle}\n`))

let failures = 0
const rows = []
for (const s of sections) {
  const problems = []
  if (!live.allPaths.has(s.path)) {
    problems.push(`站点路由表中不存在 ${s.path}`)
  }
  const siteName = live.nameByPath.get(s.path)
  if (siteName && s.routeName && siteName !== s.routeName) {
    problems.push(`route name 不一致（站点 ${siteName} / 应用 ${s.routeName}）`)
  }
  if (!s.routeName) problems.push('应用侧缺少 routeName')

  let http = null
  try {
    http = await headStatus(s.path)
    if (http.status !== 200) problems.push(`深链 HTTP ${http.status}`)
    if (!http.isSpaShell) problems.push('返回内容不是 SPA 外壳（深链不可直达）')
  } catch (err) {
    problems.push(`深链请求失败: ${err.message}`)
  }

  rows.push({ s, problems, http, siteName })
  if (problems.length) failures += 1
}

for (const row of rows) {
  const { s, problems, http, siteName } = row
  const status = problems.length ? c.red('FAIL') : c.green(' OK ')
  console.log(
    `  ${status}  ${s.key.padEnd(20)} ${s.path.padEnd(22)} ${(siteName ?? s.routeName ?? '-').padEnd(22)} http=${http ? http.status : '-'}`
  )
  for (const p of problems) console.log(`        ${c.red('↳ ' + p)}`)
}

console.log('')
if (failures === 0) {
  console.log(c.green(`全部 ${sections.length} 个入口与网站原始路由一一对应（路由名 + 深链 200 + SPA 外壳）。\n`))
  process.exit(0)
} else {
  console.log(c.red(`${failures} 个入口存在不一致，请修正后再发版。\n`))
  process.exit(1)
}