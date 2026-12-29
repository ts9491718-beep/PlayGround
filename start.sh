#!/usr/bin/env bash
set -Eeuo pipefail
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
[[ "$PORT" =~ ^[0-9]+$ ]] || { echo 'PORT must be numeric.' >&2; exit 1; }
run() { /usr/bin/time -p "$@"; }

if [[ -f package.json ]]; then
  if [[ -f package-lock.json ]]; then run npm ci --no-audit --no-fund; else run npm install --no-audit --no-fund; fi
  if node -e "const p=require('./package.json');process.exit(p.dependencies?.vite||p.devDependencies?.vite?0:1)"; then
    run npm run build
    STATIC_DIR="$PROJECT_DIR/dist"
  elif [[ -f index.html ]]; then
    STATIC_DIR="$PROJECT_DIR/dist"
    run mkdir -p "$STATIC_DIR"
    run cp index.html "$STATIC_DIR/index.html"
  else
    echo 'Unsupported package project: expected Vite or a root index.html.' >&2
    exit 1
  fi
elif [[ -f index.html ]]; then
  STATIC_DIR="$PROJECT_DIR/dist"
  run mkdir -p "$STATIC_DIR"
  run cp index.html "$STATIC_DIR/index.html"
else
  # Keep a simple generated static readiness page in the build directory when
  # this setup-only project has no application source or generated entry point.
  STATIC_DIR="$PROJECT_DIR/dist"
  run mkdir -p "$STATIC_DIR"
  run cat > "$STATIC_DIR/index.html" <<'HTML'
<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>PlayGround Preview</title><style>html{color-scheme:dark;font:16px system-ui;background:#101719;color:#f2f2ed}body{min-height:100vh;display:grid;place-items:center;margin:0}main{max-width:38rem;padding:2rem}h1{font-size:clamp(2rem,8vw,4rem);font-weight:500;letter-spacing:-.06em;margin:.4rem 0}p{color:#bbc5c0;line-height:1.7}.label{font-size:.7rem;letter-spacing:.2em;text-transform:uppercase;color:#a7c7b4}</style></head><body><main><div class="label">PlayGround · Preview</div><h1>Preview is ready.</h1><p>The static server is running. Add an application entry point or build output to replace this setup fallback.</p></main></body></html>
HTML
fi

[[ -f "$STATIC_DIR/index.html" ]] || { echo "Build output has no index.html: $STATIC_DIR" >&2; exit 1; }
STATIC_DIR="$(cd "$STATIC_DIR" && pwd)"
export STATIC_DIR PORT
WEB_META_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
run mkdir -p "$WEB_META_DIR"
run node -e 'require("node:fs").writeFileSync(process.argv[1],JSON.stringify({project:process.argv[2],directory:process.argv[3]}))' "$WEB_META_DIR/deployment-output.json" "$PROJECT_DIR" "$STATIC_DIR"

# Foreground static HTTP server; the controller owns its tmux lifecycle.
run node <<'NODE'
const http=require('node:http'),fs=require('node:fs'),path=require('node:path');
const root=path.resolve(process.env.STATIC_DIR),mime={'.html':'text/html; charset=utf-8','.js':'application/javascript; charset=utf-8','.css':'text/css; charset=utf-8','.json':'application/json','.svg':'image/svg+xml','.png':'image/png','.jpg':'image/jpeg','.webp':'image/webp'};
const server=http.createServer((req,res)=>{let pathname;try{pathname=decodeURIComponent(new URL(req.url,'http://localhost').pathname)}catch{res.writeHead(400).end('Bad request');return}let file=path.resolve(root,'.'+pathname);if(file!==root&&!file.startsWith(root+path.sep)){res.writeHead(403).end('Forbidden');return}try{if(fs.statSync(file).isDirectory())file=path.join(file,'index.html')}catch{if(path.extname(file)){res.writeHead(404).end('Not found');return}file=path.join(root,'index.html')}fs.readFile(file,(err,data)=>{if(err){res.writeHead(404).end('Not found');return}res.writeHead(200,{'Content-Type':mime[path.extname(file)]||'application/octet-stream','Cache-Control':'no-store'});res.end(data)})});
server.listen(Number(process.env.PORT),'0.0.0.0',()=>console.log(`Serving ${root} on port ${process.env.PORT}`));for(const signal of ['SIGTERM','SIGINT'])process.on(signal,()=>server.close(()=>process.exit(0)));
NODE
