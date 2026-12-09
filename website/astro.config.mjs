// @ts-check
import { defineConfig } from 'astro/config';

// Static output only: no adapter, no server, no integrations.
export default defineConfig({
  site: 'https://semperine.app',
  output: 'static',
  devToolbar: { enabled: false },
  build: { inlineStylesheets: 'always' },
});
