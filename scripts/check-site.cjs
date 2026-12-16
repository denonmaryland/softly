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
      await page.goto(process.argv[2] || 'https://denonmaryland.github.io/softly/');
      await page.evaluate(() => document.fonts.ready);
      await page.waitForSelector('.ascii[data-fill-text]');
      const result = await page.evaluate(() => {
        const el = document.documentElement;
        return [el.scrollHeight, el.scrollWidth, getComputedStyle(document.querySelector('.scenery')).backgroundImage,
          Object.keys(document.querySelector('.ascii').dataset)];
      });
      assert.deepEqual(result.slice(1), [width, 'none', ['fillText']]);
      assert(result[0] > height);
      await page.addStyleTag({content:'html {scroll-behavior:auto}'});
      await page.evaluate(() => scrollTo(0, 0));
      for (const id of ['features', 'speed', 'pricing', 'faq']) {
        if (width <= 700) await page.tap('#menu');
        await page.tap('#sections a[href="#' + id + '"]');
        await page.waitForFunction(id => location.hash === '#' + id &&
          document.getElementById(id).getBoundingClientRect().top < innerHeight &&
          document.getElementById(id).getBoundingClientRect().bottom > 0, id);
        assert.equal(await page.locator('dialog[open]').count(), 0);
        await page.evaluate(() => scrollTo(0, 0));
      }
      await page.evaluate(() => scrollTo(0, document.documentElement.scrollHeight));
      const bottom = await page.evaluate(() => [
        document.documentElement.scrollHeight, Math.round(document.querySelector('footer').getBoundingClientRect().bottom)
      ]);
      assert.deepEqual(bottom, [result[0], height]);
      await page.tap('footer [data-download]');
      assert(await page.isVisible('#downloads[open]'));
      await page.keyboard.press('Escape');
      console.log('Passed', width, height);
    }
    assert.deepEqual(errors, []);
  } finally {
    await browser.close();
  }
}
check().catch(error => { console.error(error); process.exitCode = 1; });
