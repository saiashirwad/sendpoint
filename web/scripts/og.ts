// Renders og/card.html to public/og.png (1200×630), drawn at 2× and scaled
// down so the type stays crisp.
//
//   bun run og
//
// Needs a Playwright Chromium (`bunx playwright-core install chromium-headless-shell`
// once on a new machine).

import { join } from "node:path";
import { chromium } from "playwright-core";

const root = join(import.meta.dir, "..");
const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 2 });
await page.goto(`file://${join(root, "og/card.html")}`);
await page.evaluate(() => document.fonts.ready);
const big = await page.screenshot({ type: "png" });
await browser.close();

// Scale the 2400×1260 shot to 1200×630 with ffmpeg's Lanczos filter.
const proc = Bun.spawn(
  ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", "pipe:0", "-vf", "scale=1200:630:flags=lanczos", join(root, "public/og.png")],
  { stdin: big, stderr: "pipe" },
);
if ((await proc.exited) !== 0) throw new Error(await new Response(proc.stderr).text());
console.error("wrote public/og.png");
