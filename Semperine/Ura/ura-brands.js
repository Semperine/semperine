// Brand chip for the platform headline. Every platform Ura can headline has a
// real logo bundled in icons/brands/ — see tools/fetch-brand-icons.py to add
// one. Anything unmapped falls back to a lettermark in its brand colour.
//
// Injected as a classic script alongside panel.js, so it's wrapped and
// re-injection is a no-op.

(() => {
if (globalThis.uraBrandChip) return;

// Safari exposes the promise-based `browser` namespace; Chrome only has
// `chrome`. One alias keeps every call site identical on both.
const api = globalThis.browser ?? globalThis.chrome;
// An unreadable logo URL is survivable: panel.js drops the <img> and the
// lettermark underneath shows through.
const assetUrl = (path) => { try { return api.runtime.getURL(path); } catch (e) { return ''; } };

const SLUGS = {
  'ASP.NET': 'asp-net',
  'Adobe Experience Manager': 'adobe-experience-manager',
  'Akamai': 'akamai',
  'Alpine.js': 'alpine-js',
  'Amazon CloudFront': 'amazon-cloudfront',
  'Amazon S3': 'amazon-s3',
  'Angular': 'angular',
  'Apache': 'apache',
  'Astro': 'astro',
  'Big Cartel': 'big-cartel',
  'BigCommerce': 'bigcommerce',
  'Bubble': 'bubble',
  'Builder.io': 'builder-io',
  'Cargo': 'cargo',
  'Carrd': 'carrd',
  'Circle': 'circle',
  'Cloudflare': 'cloudflare',
  'Cloudflare Pages': 'cloudflare-pages',
  'Contentful': 'contentful',
  'Craft CMS': 'craft-cms',
  'Directus': 'directus',
  'Django': 'django',
  'Drupal': 'drupal',
  'Duda': 'duda',
  'Editor X': 'editor-x',
  'Ember.js': 'ember-js',
  'Fastly': 'fastly',
  'Firebase Hosting': 'firebase-hosting',
  'Fly.io': 'fly-io',
  'Framer': 'framer',
  'Gatsby': 'gatsby',
  'Ghost': 'ghost',
  'GitHub Pages': 'github-pages',
  'GoDaddy Website Builder': 'godaddy-website-builder',
  'Google Cloud': 'google-cloud',
  'Heroku': 'heroku',
  'Hotwire / Turbo': 'hotwire-turbo',
  'HubSpot CMS': 'hubspot-cms',
  'Jimdo': 'jimdo',
  'Joomla': 'joomla',
  'Kajabi': 'kajabi',
  'Kinsta': 'kinsta',
  'Laravel': 'laravel',
  'Lit': 'lit',
  'Magento': 'magento',
  'Medium': 'medium',
  'Netlify': 'netlify',
  'Next.js': 'next-js',
  'Nginx': 'nginx',
  'Nuxt': 'nuxt',
  'PHP': 'php',
  'Pantheon': 'pantheon',
  'Payload CMS': 'payload-cms',
  'Plasmic': 'plasmic',
  'Podia': 'podia',
  'Preact': 'preact',
  'PrestaShop': 'prestashop',
  'Prismic': 'prismic',
  'Qwik': 'qwik',
  'React': 'react',
  'Readymag': 'readymag',
  'Remix': 'remix',
  'Render': 'render',
  'Ruby on Rails': 'ruby-on-rails',
  'Salesforce Commerce Cloud': 'salesforce-commerce-cloud',
  'Sanity': 'sanity',
  'Semplice': 'semplice',
  'Shopify': 'shopify',
  'Shopware': 'shopware',
  'Shorthand': 'shorthand',
  'Sitecore': 'sitecore',
  'Softr': 'softr',
  'SolidJS': 'solidjs',
  'Squarespace': 'squarespace',
  'Stimulus': 'stimulus',
  'Storyblok': 'storyblok',
  'Strapi': 'strapi',
  'Strikingly': 'strikingly',
  'Substack': 'substack',
  'Super.so (Notion)': 'super-so-notion',
  'Svelte': 'svelte',
  'SvelteKit': 'sveltekit',
  'Teachable': 'teachable',
  'Tilda': 'tilda',
  'Typedream': 'typedream',
  'Umso': 'umso',
  'Vercel': 'vercel',
  'Vite': 'vite',
  'Vue': 'vue',
  'WP Engine': 'wp-engine',
  'Webflow': 'webflow',
  'Webstudio': 'webstudio',
  'Weebly': 'weebly',
  'Wix': 'wix',
  'WooCommerce': 'woocommerce',
  'WordPress': 'wordpress',
  'beehiiv': 'beehiiv',
  'htmx': 'htmx',
  'jQuery': 'jquery'
};

// Only consulted when a name has no bundled logo.
const COLORS = {
  'Wix': '#0C6EFC', 'Shopware': '#189EFF', 'Joomla': '#5091CD', 'Sitecore': '#EB1F23',
  'Typedream': '#111111', 'Umso': '#111111', 'Webstudio': '#1F1F1F'
};
const FALLBACK = '#6E6E7A';

globalThis.uraBrandChip = function brandChip(name, size) {
  const px = size || 22;
  const radius = Math.round(px * 0.26);
  const letter = (String(name || '?').trim().charAt(0) || '?').toUpperCase();
  const slug = SLUGS[name];
  const color = COLORS[name] || FALLBACK;
  const box = `style="--brand:${color};width:${px}px;height:${px}px;border-radius:${radius}px"`;
  const ltr = `<span class="ltr" style="font-size:${Math.round(px * 0.52)}px">${letter}</span>`;
  if (!slug) return `<span class="brand" ${box}>${ltr}</span>`;
  // The <img> covers the lettermark; panel.js drops it if the file won't load.
  return `<span class="brand" ${box}>${ltr}` +
    `<img src="${assetUrl('icons/brands/' + slug + '.png')}" alt="">` +
    '</span>';
};
})();
