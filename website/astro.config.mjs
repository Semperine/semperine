// @ts-check
import { defineConfig } from 'astro/config';

// Static output only: no adapter, no server, no integrations.
export default defineConfig({
  site: 'https://semperine.app',
  output: 'static',
  devToolbar: { enabled: false },
  // /download is served from download.html, so the address has no trailing slash and matches
  // each page's canonical link (Cloudflare Pages redirects a folder's index to a slash).
  trailingSlash: 'never',
  build: { inlineStylesheets: 'always', format: 'file' },
});
