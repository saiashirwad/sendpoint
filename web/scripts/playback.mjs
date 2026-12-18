// With bun run dev running, use node scripts/playback.mjs [url].
// Run headlessly and silence the output *after* measuring the decoded audio.
import assert from "node:assert/strict";
import { chromium, webkit } from "playwright-core";

const url = process.argv[2] ?? "http://localhost:4321";
await Promise.all([chromium, webkit].map(async (engine) => {
  const browser = await engine.launch();
  try {
    const page = await browser.newPage({ reducedMotion: "no-preference" });
    const errors = [];
    page.on("pageerror", (e) => errors.push(e.message));
    await page.addInitScript(() => {
      const connect = AudioNode.prototype.connect;
      const start = AudioBufferSourceNode.prototype.start;
      window.voices = [];
      AudioNode.prototype.connect = function (dest, ...args) {
        if (dest !== this.context.destination) return connect.call(this, dest, ...args);
        const silence = this.context.createGain();
        silence.gain.value = 0;
        connect.call(silence, dest);
        return connect.call(this, silence);
      };
      AudioBufferSourceNode.prototype.start = function (when, offset, ...args) {
        if (this.buffer.duration > 2) {
          const voice = { offset, ended: false, audible: this.buffer.getChannelData(0).some((v) => Math.abs(v) > 0.01) };
          window.voices.push(voice);
          this.addEventListener("ended", () => { voice.ended = true; });
        }
        return start.call(this, when, offset, ...args);
      };
    });
    let release;
    const pending = new Promise((resolve) => { release = resolve; });
    await page.route("**/sync-interval.mp3", async (route) => {
      await pending;
      await route.continue();
    }, { times: 1 });
    await page.goto(url);
    const pause = page.locator("#pause");
    const sound = page.locator("#sound");
    const voices = () => page.evaluate(() => window.voices);
    await sound.click();
    await page.waitForSelector(".hl");
    await pause.click();
    const selection = page.locator(".hl").first();
    const width = (await selection.boundingBox()).width;
    await page.waitForTimeout(300);
    assert.equal((await selection.boundingBox()).width, width);
    await page.setViewportSize({ width: 360, height: 740 });
    await page.waitForFunction(() => document.querySelectorAll(".hl").length > 1);
    await pause.click();
    await page.waitForSelector(".vtab");
    assert.match(await page.locator("#keys").textContent(), /Tap right ⌥ · Start notes/);
    await pause.click();
    release();
    await page.waitForTimeout(350);
    assert.deepEqual(await voices(), []);
    await pause.click();
    await page.waitForFunction(() => window.voices.length === 1);
    await page.waitForSelector(".vtab .label", { state: "visible" });
    await page.setViewportSize({ width: 1200, height: 800 });
    await page.waitForFunction(() => document.querySelectorAll(".hl").length === 1);
    await page.waitForTimeout(500);
    const line = await page.locator('[data-line="1"]').boundingBox();
    const tab = await page.locator(".vtab").boundingBox();
    assert.ok(Math.abs(tab.y - line.y - line.height - 4) < 1);
    await pause.click();
    await page.waitForFunction(() => window.voices[0].ended);
    await page.evaluate(() => {
      dispatchEvent(new Event("pagehide"));
      dispatchEvent(new Event("pageshow"));
    });
    await page.waitForTimeout(250);
    assert.equal((await voices()).length, 1);
    await pause.click();
    await page.waitForFunction(() => window.voices.length === 2);
    await sound.click();
    await page.waitForFunction(() => window.voices[1].ended);
    await page.waitForTimeout(250);
    await sound.click();
    await page.waitForFunction(() => window.voices.length === 3);
    const [first, resumed, unmuted] = await voices();
    assert.equal(first.offset, 0);
    assert.ok(resumed.offset > 0.2 && unmuted.offset > resumed.offset);
    assert.ok((await voices()).every((v) => v.audible));
    await page.waitForSelector(".vtab.clear");
    assert.match(await page.locator("#keys").textContent(), /Click tab · Keep note/);
    assert.ok((await voices()).every((v) => v.ended));
    await page.route("**/sync-interval.mp3", (route) => route.abort(), { times: 1 });
    await page.reload();
    await sound.click();
    await page.waitForSelector('#sound[title="Retry sound"]');
    await sound.click();
    await page.waitForFunction(() => window.voices.length === 1);
    assert.ok((await voices())[0].audible);
    if (process.env.FULL_DEMO) {
      await page.waitForSelector(".note .typing");
      await pause.click();
      const typing = page.locator(".note .typing");
      const draft = await typing.textContent();
      await page.waitForTimeout(300);
      assert.equal(await typing.textContent(), draft);
      await pause.click();
      await page.waitForSelector(".slips.on", { timeout: 90000 });
      // Three notes saved so far. The fourth is still recording.
      assert.equal(await page.locator(".slip").count(), 3);
      assert.equal(await page.locator(".vtab.smoke").count(), 1);
      assert.match(await page.locator(".vtab .label").textContent(), /0:[01]\d/);
      assert.equal((await voices()).length, 3);
      assert.ok((await voices()).every((v) => v.ended && v.audible));
      await page.waitForSelector(".undo.on");
      assert.match(await page.locator("#keys").textContent(), /Tap right ⌥ · Paste notes/);
      assert.equal((await page.locator("#input").textContent()).split("---").length, 4);
      await page.waitForFunction(() => window.voices.length === 4, null, { timeout: 45000 });
    }
    assert.deepEqual(errors, []);
    console.log(engine.name(), "playback passed");
  } finally {
    await browser.close();
  }
}));
