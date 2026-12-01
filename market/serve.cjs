// Tiny local static server for the plugin market index (no redirects, localhost only).
// Usage: node serve.cjs [port]
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')

const root = __dirname
const port = Number(process.argv[2] || 8765)
const types = {
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.md': 'text/markdown; charset=utf-8',
}

http.createServer((req, res) => {
  const url = new URL(req.url ?? '/', 'http://localhost')
  let pathname = decodeURIComponent(url.pathname)
  if (pathname === '/') pathname = '/index.json'
  const file = path.join(root, pathname)
  if (!file.startsWith(root)) {
    res.writeHead(403)
    res.end('forbidden')
    return
  }
  fs.readFile(file, (error, buffer) => {
    if (error) {
      res.writeHead(404)
      res.end('not found')
      return
    }
    res.writeHead(200, {
      'content-type': types[path.extname(file)] || 'application/octet-stream',
      'cache-control': 'no-store',
      'content-length': buffer.length,
    })
    res.end(buffer)
  })
}).listen(port, '127.0.0.1', () => {
  console.log(`serving ${root} at http://127.0.0.1:${port}`)
})
