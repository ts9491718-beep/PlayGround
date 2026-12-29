#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
DIST_DIR="$PROJECT_DIR/dist"
DEPLOYMENT_FILE="/home/runner/work/_temp/omgithub-web/deployment-output.json"

# Install declared project dependencies only when this project actually has a package manifest.
if [[ -f package.json ]]; then
  if [[ -f package-lock.json ]]; then
    /usr/bin/time -p npm ci --no-audit --no-fund
  else
    /usr/bin/time -p npm install --no-audit --no-fund
  fi
fi

/usr/bin/time -p mkdir -p "$DIST_DIR" "$(dirname "$DEPLOYMENT_FILE")"
# This static project has no transpilation step; its build is the deployable dist/ copy.
for asset in index.html game.js; do
  [[ -f "$PROJECT_DIR/$asset" ]] || { echo "Missing required project asset: $asset" >&2; exit 1; }
  if ! /usr/bin/time -p cmp -s "$PROJECT_DIR/$asset" "$DIST_DIR/$asset"; then
    /usr/bin/time -p cp "$PROJECT_DIR/$asset" "$DIST_DIR/$asset"
  fi
done
/usr/bin/time -p node - "$PROJECT_DIR" "$DIST_DIR" "$DEPLOYMENT_FILE" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const [project, directory, output] = process.argv.slice(2);
fs.writeFileSync(output, JSON.stringify({ project: path.resolve(project), directory: path.resolve(directory) }));
NODE

# Built-in Node server keeps the static app in the foreground for the controller's tmux session.
/usr/bin/time -p node - "$DIST_DIR" "$PORT" <<'NODE'
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(process.argv[2]);
const port = Number(process.argv[3]);
const mime = { '.html':'text/html; charset=utf-8', '.js':'text/javascript; charset=utf-8', '.css':'text/css; charset=utf-8', '.json':'application/json' };
const server = http.createServer((req, res) => {
  let pathname;
  try { pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname); }
  catch { res.writeHead(400).end('Bad request'); return; }
  const file = path.resolve(root, `.${pathname === '/' ? '/index.html' : pathname}`);
  if (file !== root && !file.startsWith(root + path.sep)) { res.writeHead(403).end('Forbidden'); return; }
  fs.readFile(file, (error, data) => {
    if (error) { res.writeHead(error.code === 'ENOENT' ? 404 : 500).end('Not found'); return; }
    res.writeHead(200, { 'Content-Type': mime[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
    res.end(data);
  });
});
server.listen(port, '0.0.0.0', () => console.log(`Serving ${root} on 0.0.0.0:${port}`));
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)));
NODE
