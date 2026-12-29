#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL to capture.}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to an output directory outside the project.}"
CAPTURE_DIR="$(realpath -m "$CAPTURE_DIR")"
case "$CAPTURE_DIR/" in
  "$PROJECT_DIR/"*) echo 'CAPTURE_DIR must be outside the project source.' >&2; exit 1 ;;
esac
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"

# Playwright is a worker prerequisite installed by the runner; this script owns and closes its browser.
/usr/bin/time -p node - "$PROJECT_DIR" "$CAPTURE_DIR" "$CAPTURE_URL" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const project = path.resolve(process.argv[2]);
const output = path.resolve(process.argv[3]);
const target = process.argv[4];
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
const playwrightRequire = createRequire(path.join(runtime, 'package.json'));
let chromium;
let browser;
let exitCode = 0;
const temporary = error => Object.assign(error instanceof Error ? error : new Error(String(error)), { exitCode: 75 });

(async () => {
  try {
    let config;
    try {
      ({ chromium } = playwrightRequire('playwright'));
      config = JSON.parse(fs.readFileSync(path.join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'));
    } catch (error) {
      throw temporary(error);
    }
    if (process.platform === 'linux') {
      try { process.env.DISPLAY ||= ':' + fs.readFileSync(path.join(runtime, 'display'), 'utf8').trim(); }
      catch (error) { throw temporary(error); }
    }
    try { browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 }); }
    catch (error) { throw temporary(error); }

    for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
      let page;
      try { page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1, isMobile: name === 'mobile', hasTouch: name === 'mobile' }); }
      catch (error) { throw temporary(error); }
      const pageErrors = [];
      const badResponses = [];
      page.on('pageerror', error => pageErrors.push(error.message));
      page.on('response', response => {
        if (response.status() >= 400 && new URL(response.url()).origin === new URL(target).origin) badResponses.push(`${response.status()} ${response.url()}`);
      });
      let response;
      try { response = await page.goto(target, { waitUntil: 'load', timeout: 45000 }); }
      catch (error) { await page.close().catch(() => {}); throw temporary(error); }
      if (!response || !response.ok()) {
        await page.close().catch(() => {});
        const status = response?.status();
        throw Object.assign(new Error(`Preview returned HTTP ${status ?? 'no response'} for ${target}`), { exitCode: !status || [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1 });
      }

      try {
        // The app uses fixed-position canvas/HUD layers; its body box can be zero-sized while those render visibly.
        await page.locator('#game').waitFor({ state: 'visible', timeout: 15000 });
        await page.waitForFunction(() => {
          const canvas = document.querySelector('#game');
          if (!canvas || canvas.width < 2 || canvas.height < 2 || !document.querySelector('.brand')?.textContent.includes('NIGHT')) return false;
          const gl = canvas.getContext('2d');
          if (!gl) return false;
          const pixels = gl.getImageData(Math.floor(canvas.width * .5), Math.floor(canvas.height * .5), 1, 1).data;
          return pixels[3] > 0;
        }, undefined, { timeout: 15000 });
        await page.evaluate(() => document.fonts.ready);
        await page.waitForTimeout(3600);
        if (pageErrors.length) throw new Error(`JavaScript error on ${name}: ${pageErrors.join('; ')}`);
        if (badResponses.length) throw new Error(`Failed app asset on ${name}: ${badResponses.join('; ')}`);
        const title = await page.title();
        if (!title.includes('APEX NIGHT//RUSH')) throw new Error(`Unexpected page title on ${name}: ${title}`);
        await page.screenshot({ path: path.join(output, `final-${name}.png`), timeout: 30000 });
        console.log(`Captured ${name} ${width}x${height}: ${target}`);
      } catch (error) {
        await page.close().catch(() => {});
        throw error;
      }
      await page.close();
    }
  } catch (error) {
    console.error(error);
    exitCode = error.exitCode || 1;
  } finally {
    if (browser) {
      try { await browser.close(); }
      catch (error) { console.error(error); exitCode ||= 75; }
    }
  }
  process.exitCode = exitCode;
})();
NODE
