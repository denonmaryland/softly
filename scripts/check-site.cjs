// Smoke test the deployed page or a local static server. Requires Playwright
// and Chromium. Usage: node scripts/check-site.cjs http://localhost:8000/
const { chromium } = require('playwright');
const assert = require('node:assert/strict');

async function check() {
  const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
  try {
    const page = await browser.newPage({ hasTouch: true });
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    // Reject a bitmap underlay even if glyphs also appear on top.
    await page.addInitScript(() => {
      for (const name of ['drawImage', 'fillText', 'fillRect', 'putImageData']) {
        const original = CanvasRenderingContext2D.prototype[name];
        CanvasRenderingContext2D.prototype[name] = function (...args) {
          if (this.canvas.classList.contains('ascii') && !this.canvas.dataset[name]) {
            this.canvas.dataset[name] = 'used';
          }
          return original.apply(this, args);
        };
      }
    });
    for (const [width, height] of [[320,568], [390,844], [667,375], [768,1024], [1280,720], [1440,900]]) {
      await page.setViewportSize({ width, height });
      const url = new URL(process.argv[2] || 'https://denonmaryland.github.io/softly/');
      await page.goto('about:blank'); // Force a fresh load instead of same-page hash navigation.
      await page.goto(url.href + '#pricing');
      assert.equal(await page.locator('dialog[open]').count(), 0);
      assert.equal(page.url(), url.href);
      await page.reload();
      assert.equal(await page.locator('dialog[open]').count(), 0);
      await page.evaluate(() => document.fonts.ready);
      await page.waitForSelector('.ascii[data-fill-text]');
      assert.equal(await page.getAttribute('#theme', 'aria-label'), 'Switch to day');
      const result = await page.evaluate(() => {
        const el = document.documentElement;
        return [el.scrollHeight, el.scrollWidth, getComputedStyle(document.querySelector('.scenery')).backgroundImage,
          Object.keys(document.querySelector('.ascii').dataset)];
      });
      assert.deepEqual(result, [height, width, 'none', ['fillText']]);
      for (const id of ['features', 'speed', 'pricing', 'faq']) {
        if (width <= 700) await page.tap('#menu');
        await page.tap('#sections a[href="#' + id + '"]');
        assert(await page.isVisible('#info[open] #' + id));
        await page.tap('#info form button');
      }
      await page.tap('[data-download]');
      assert(await page.isVisible('#downloads[open]'));
      await page.keyboard.press('Escape');
      console.log('Passed', width, height);
    }
    await page.tap('#theme');
    await page.reload();
    assert.equal(await page.getAttribute('#theme', 'aria-label'), 'Switch to night');
    assert.equal(await page.locator('html.night').count(), 0);
    await page.tap('#theme');
    assert.equal(await page.locator('html.night').count(), 1);
    assert.deepEqual(errors, []);
  } finally {
    await browser.close();
  }
}
check().catch(error => { console.error(error); process.exitCode = 1; });
