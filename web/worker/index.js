// Static site plus one route: /download sends you to the newest DMG.
//
// Release DMGs carry their version (dev.mbtx `package`: Sendpoint-<version>-arm64.dmg,
// tagged v<version>), so there is no stable asset URL. GitHub's own
// /releases/latest redirect names the newest tag without the rate-limited
// API; the DMG URL is built from it, checked, and cached for ten minutes.
// Anything unexpected falls back to the releases page.

const REPO = "saiashirwad/sendpoint-mbt";
const RELEASES = `https://github.com/${REPO}/releases/latest`;
const CACHE_KEY = "https://sendpoint.app/__latest-dmg";

async function latestDmg(ctx) {
  const cache = caches.default;
  const hit = await cache.match(CACHE_KEY);
  if (hit) return hit.text();

  const latest = await fetch(RELEASES, { method: "HEAD", redirect: "manual" });
  const tag = latest.headers.get("location")?.match(/\/releases\/tag\/(v([^/?#]+))$/);
  if (!tag) return null;
  const dmg = `https://github.com/${REPO}/releases/download/${tag[1]}/Sendpoint-${tag[2]}-arm64.dmg`;
  const asset = await fetch(dmg, { method: "HEAD", redirect: "manual" });
  if (asset.status !== 302 && asset.status !== 200) return null;

  ctx.waitUntil(cache.put(CACHE_KEY, new Response(dmg, { headers: { "cache-control": "max-age=600" } })));
  return dmg;
}

export default {
  async fetch(request, env, ctx) {
    const { pathname } = new URL(request.url);
    if (pathname === "/download" || pathname === "/download/") {
      const dmg = await latestDmg(ctx).catch(() => null);
      return Response.redirect(dmg ?? RELEASES, 302);
    }
    return env.ASSETS.fetch(request);
  },
};
