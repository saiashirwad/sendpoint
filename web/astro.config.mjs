import { defineConfig } from "astro/config";

// A static site: Cloudflare serves dist/ as assets, and worker/index.js
// handles the one dynamic route (/download).
export default defineConfig({
  site: "https://sendpoint.app",
  output: "static",
});
