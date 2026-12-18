// Response-header fingerprinting. Runs in the popup with headers captured by the
// service worker, since page scripts can't read their own response headers.

const RULES = [
  // hosting / platform
  { n: 'Vercel', cat: 'hosting', t: (h) => 'x-vercel-id' in h || /vercel/i.test(h.server || '') },
  { n: 'Netlify', cat: 'hosting', t: (h) => 'x-nf-request-id' in h || /netlify/i.test(h.server || '') },
  { n: 'Cloudflare Pages', cat: 'hosting', t: (h) => /cloudflare-pages/i.test(h.server || '') || 'cf-pages' in h },
  { n: 'GitHub Pages', cat: 'hosting', t: (h) => /github\.com/i.test(h.server || '') },
  { n: 'Framer', cat: 'hosting', t: (h) => /framer/i.test(h.server || '') || 'x-framer-cache' in h || 'x-framer-id' in h },
  { n: 'Webflow', cat: 'hosting', t: (h) => /webflow/i.test(h.server || '') || 'x-wf-cdn' in h || 'x-wf-page-id' in h },
  { n: 'Squarespace', cat: 'hosting', t: (h) => /squarespace/i.test(h.server || '') || 'x-contextid' in h },
  { n: 'Wix', cat: 'hosting', t: (h) => 'x-wix-request-id' in h || /pepyaka/i.test(h.server || '') },
  { n: 'Shopify', cat: 'hosting', t: (h) => 'x-shopid' in h || 'x-shopify-stage' in h || /shopify/i.test(h['powered-by'] || '') },
  { n: 'WP Engine', cat: 'hosting', t: (h) => Object.keys(h).some((k) => k.startsWith('x-wpe')) },
  { n: 'Kinsta', cat: 'hosting', t: (h) => 'x-kinsta-cache' in h || /kinsta/i.test(h['x-edge-location'] || '') },
  { n: 'Pantheon', cat: 'hosting', t: (h) => Object.keys(h).some((k) => k.startsWith('x-pantheon')) },
  { n: 'Render', cat: 'hosting', t: (h) => 'x-render-origin-server' in h || /render/i.test(h.server || '') },
  { n: 'Fly.io', cat: 'hosting', t: (h) => 'fly-request-id' in h },
  { n: 'Heroku', cat: 'hosting', t: (h) => 'via' in h && /vegur/i.test(h.via) },
  { n: 'Firebase Hosting', cat: 'hosting', t: (h) => /firebase/i.test(h['x-served-by'] || '') || (/google frontend/i.test(h.server || '') && 'x-cache' in h) },
  { n: 'Google Cloud', cat: 'hosting', t: (h) => /google frontend|gse/i.test(h.server || '') },
  { n: 'Amazon S3', cat: 'hosting', t: (h) => /amazons3/i.test(h.server || '') || 'x-amz-request-id' in h },
  { n: 'Nginx', cat: 'server', t: (h) => /nginx/i.test(h.server || '') },
  { n: 'Apache', cat: 'server', t: (h) => /apache/i.test(h.server || '') },
  { n: 'LiteSpeed', cat: 'server', t: (h) => /litespeed/i.test(h.server || '') },
  { n: 'Caddy', cat: 'server', t: (h) => /caddy/i.test(h.server || '') },
  { n: 'Microsoft IIS', cat: 'server', t: (h) => /iis/i.test(h.server || '') },
  { n: 'Express', cat: 'server', t: (h) => /express/i.test(h['x-powered-by'] || '') },
  { n: 'PHP', cat: 'server', t: (h) => /php/i.test(h['x-powered-by'] || '') },
  { n: 'ASP.NET', cat: 'server', t: (h) => /asp\.net/i.test(h['x-powered-by'] || '') || 'x-aspnet-version' in h },
  { n: 'Next.js', cat: 'server', t: (h) => 'x-nextjs-cache' in h || 'x-nextjs-prerender' in h || /next\.js/i.test(h['x-powered-by'] || '') },
  { n: 'Nuxt', cat: 'server', t: (h) => /nuxt/i.test(h['x-powered-by'] || '') },

  // CDN / edge
  { n: 'Cloudflare', cat: 'cdn', t: (h) => 'cf-ray' in h || /cloudflare/i.test(h.server || '') },
  { n: 'Fastly', cat: 'cdn', t: (h) => 'x-fastly-request-id' in h || /fastly/i.test(h['x-served-by'] || '') || /fastly/i.test(h.via || '') },
  { n: 'Amazon CloudFront', cat: 'cdn', t: (h) => 'x-amz-cf-id' in h || /cloudfront/i.test(h.via || '') },
  { n: 'Akamai', cat: 'cdn', t: (h) => 'x-akamai-transformed' in h || /akamai/i.test(h.server || '') },
  { n: 'Bunny CDN', cat: 'cdn', t: (h) => /bunnycdn/i.test(h.server || '') || 'cdn-pullzone' in h },
  { n: 'KeyCDN', cat: 'cdn', t: (h) => /keycdn/i.test(h.server || '') },
  { n: 'Sucuri', cat: 'cdn', t: (h) => 'x-sucuri-id' in h },
  { n: 'Imperva / Incapsula', cat: 'cdn', t: (h) => 'x-iinfo' in h },
  { n: 'Varnish', cat: 'cdn', t: (h) => /varnish/i.test(h.via || '') || 'x-varnish' in h }
];

function techFromHeaders(headers) {
  if (!headers) return [];
  const found = [];
  for (const r of RULES) {
    let ok = false;
    try { ok = !!r.t(headers); } catch (e) { ok = false; }
    if (ok) found.push({ name: r.n, cat: r.cat, version: null, fromHeaders: true });
  }
  return found;
}

// A short, human-readable list of the headers worth eyeballing.
const INTERESTING = [
  'server', 'x-powered-by', 'content-type', 'cache-control', 'age', 'x-cache',
  'content-encoding', 'strict-transport-security', 'content-security-policy',
  'x-frame-options', 'x-served-by', 'cf-cache-status', 'x-vercel-cache',
  'x-nextjs-cache', 'alt-svc'
];
