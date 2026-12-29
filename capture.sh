#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to an evidence directory}"
[[ "$CAPTURE_DIR" = /* ]] || { echo 'CAPTURE_DIR must be an absolute path.' >&2; exit 1; }
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const { pathToFileURL } = require('node:url');
const started = Date.now();
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
const playwrightRequire = createRequire(path.join(runtime, 'package.json'));
const { chromium } = playwrightRequire('playwright');
const config = JSON.parse(fs.readFileSync(path.join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'));
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + fs.readFileSync(path.join(runtime, 'display'), 'utf8').trim();
const url = process.env.CAPTURE_URL;
const output = process.env.CAPTURE_DIR;
const elapsed = (label, begin) => console.log(`${label}: ${((Date.now() - begin) / 1000).toFixed(2)}s`);
const transient = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 });
let browser;
(async () => {
  let mark = Date.now();
  try { browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }); }
  catch (error) { throw transient(error); }
  elapsed('Browser launch', mark);
  const origin = new URL(url).origin;
  for (const [name, width, height] of [['desktop', 1280, 800], ['mobile', 390, 844]]) {
    mark = Date.now();
    let page;
    try { page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 }); }
    catch (error) { throw transient(error); }
    const pageErrors = [];
    page.on('pageerror', error => pageErrors.push(error.message));
    page.on('response', response => {
      if (new URL(response.url()).origin === origin && response.status() >= 400) pageErrors.push(`HTTP ${response.status()} ${response.url()}`);
    });
    let response;
    try { response = await page.goto(url, { waitUntil: 'domcontentloaded', timeout: 45000 }); }
    catch (error) { await page.close().catch(() => {}); throw transient(error); }
    if (!response || response.status() >= 500 || response.status() === 408 || response.status() === 429) {
      await page.close().catch(() => {});
      throw transient(new Error(`Preview navigation returned HTTP ${response?.status() ?? 'no response'}`));
    }
    if (!response.ok()) {
      await page.close().catch(() => {});
      throw new Error(`Preview navigation returned HTTP ${response.status()}`);
    }
    try {
      await page.locator('body').waitFor({ state: 'visible', timeout: 15000 });
      await page.waitForFunction(() => document.body && document.body.innerText.trim().length > 0, { timeout: 15000 });
      await page.evaluate(() => document.fonts?.ready);
      await page.waitForTimeout(1100);
      const rendered = await page.evaluate(() => ({
        title: document.title,
        text: document.body.innerText.trim(),
        viewport: { width: innerWidth, height: innerHeight },
        canvas: [...document.querySelectorAll('canvas')].some(c => c.width > 0 && c.height > 0)
      }));
      if (!rendered.title || !rendered.text) throw new Error('Page rendered no visible app content.');
      if (pageErrors.length) throw new Error(`Page/render errors: ${pageErrors.join('; ')}`);
      await page.screenshot({ path: path.join(output, `final-${name}.png`), fullPage: false, timeout: 30000 });
      console.log(`Captured ${name}: ${rendered.title}, ${width}x${height}${rendered.canvas ? ', canvas rendered' : ''}`);
    } catch (error) {
      await page.close().catch(() => {});
      if (error.name === 'TimeoutError' || error.name === 'TargetClosedError' || !browser.isConnected()) throw transient(error);
      throw error;
    }
    await page.close();
    elapsed(`Render and capture ${name}`, mark);
  }
})().catch(error => {
  console.error(error);
  process.exitCode = error.exitCode || 1;
}).finally(async () => {
  if (browser) {
    const mark = Date.now();
    try { await browser.close(); elapsed('Browser close', mark); }
    catch (error) { console.error(error); process.exitCode ||= 75; }
  }
  elapsed('Total capture', started);
});
NODE
