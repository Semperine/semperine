// The page probe.
//
// uraCollect() is stringified by scripting.executeScript and evaluated in
// the page's MAIN world, so it MUST be completely self-contained: no imports, no
// module-scope helpers, no closure variables. Everything it needs lives inside.
// Return value must be JSON-serializable.

function uraCollect() {
  const out = {
    ok: true,
    url: location.href,
    host: location.hostname,
    title: (document.title || '').trim()
  };

  /* ------------------------------------------------------------------ */
  /* evidence                                                            */
  /* ------------------------------------------------------------------ */

  const scriptSrc = [];
  const inlineJs = [];
  for (const s of document.getElementsByTagName('script')) {
    if (s.src) scriptSrc.push(s.src);
    else if (inlineJs.length < 80 && s.textContent) inlineJs.push(s.textContent.slice(0, 6000));
  }

  const sheetHref = [];
  for (const l of document.querySelectorAll('link[href]')) if (l.href) sheetHref.push(l.href);
  for (const s of document.styleSheets) if (s.href) sheetHref.push(s.href);

  const imgSrc = [];
  for (const im of document.images) {
    if (imgSrc.length >= 60) break;
    if (im.currentSrc) imgSrc.push(im.currentSrc);
  }

  const meta = {};
  for (const m of document.querySelectorAll('meta[name],meta[property],meta[http-equiv]')) {
    const k = (m.getAttribute('name') || m.getAttribute('property') || m.getAttribute('http-equiv') || '').toLowerCase();
    if (k && !(k in meta)) meta[k] = (m.getAttribute('content') || '').trim();
  }

  let rawHtml = '';
  try { rawHtml = document.documentElement.outerHTML; } catch (e) { /* detached */ }

  const HTML = rawHtml.slice(0, 500000).toLowerCase();
  const URLS = (scriptSrc.join(' ') + ' ' + sheetHref.join(' ') + ' ' + imgSrc.join(' ')).toLowerCase();
  const JS = inlineJs.join('\n').toLowerCase();
  const GEN = (meta.generator || '').toLowerCase();
  const COOKIES = (document.cookie || '').toLowerCase();

  const h = (s) => HTML.indexOf(s) !== -1;
  const u = (s) => URLS.indexOf(s) !== -1;
  const j = (s) => JS.indexOf(s) !== -1;
  const c = (s) => COOKIES.indexOf(s) !== -1;
  const w = (k) => { try { return typeof window[k] !== 'undefined' && window[k] !== null; } catch (e) { return false; } };
  const g = (k) => { try { return window[k]; } catch (e) { return undefined; } };
  const q = (sel) => { try { return !!document.querySelector(sel); } catch (e) { return false; } };
  const at = (sel, a) => { try { const el = document.querySelector(sel); return el ? el.getAttribute(a) : null; } catch (e) { return null; } };
  const cssVar = (name) => {
    try { return getComputedStyle(document.body || document.documentElement).getPropertyValue(name).trim(); }
    catch (e) { return ''; }
  };

  // Cheap class-name census — used by utility-CSS heuristics.
  let classCensus = '';
  try {
    const nodes = document.body ? document.body.getElementsByTagName('*') : [];
    const cap = Math.min(nodes.length, 1500);
    const bits = [];
    for (let i = 0; i < cap; i++) {
      const cn = nodes[i].getAttribute && nodes[i].getAttribute('class');
      if (cn) bits.push(cn);
    }
    classCensus = bits.join(' ').toLowerCase();
  } catch (e) { /* ignore */ }
  const cls = (re) => { try { return (classCensus.match(re) || []).length; } catch (e) { return 0; } };

  /* ------------------------------------------------------------------ */
  /* signatures                                                          */
  /* ------------------------------------------------------------------ */
  // cat: platform | framework | ui | language | ecommerce | cms | analytics | library | infra
  // Order matters within a category: the first `platform` hit becomes the headline.

  const RULES = [
    /* ---- site builders / design tools ---- */
    { n: 'Framer', cat: 'platform', t: () => GEN.includes('framer') || u('framerusercontent.com') || u('framer.com/m/') || q('[data-framer-name]') || q('#__framer-badge-container') || w('__framer_events') || h('data-framer-page') },
    { n: 'Webflow', cat: 'platform', t: () => GEN.includes('webflow') || q('html[data-wf-page]') || q('[data-wf-site]') || u('website-files.com') || u('webflow.com/js') || w('Webflow') },
    { n: 'Squarespace', cat: 'platform', t: () => GEN.includes('squarespace') || u('squarespace-cdn.com') || u('static1.squarespace.com') || h('squarespace_context') || j('squarespace') && h('sqs-') },
    { n: 'Wix', cat: 'platform', t: () => GEN.includes('wix.com') || u('wixstatic.com') || u('parastorage.com') || w('wixBiSession') || w('wixEmbedsAPI') },
    { n: 'Cargo', cat: 'platform', t: () => u('cargo.site') || u('static.cargo.site') || h('cargo_module') },
    { n: 'Readymag', cat: 'platform', t: () => u('readymag.com') || h('rm-') && h('readymag') },
    { n: 'Semplice', cat: 'platform', t: () => h('semplice') && h('wp-content') },
    { n: 'Editor X', cat: 'platform', t: () => h('editorx') && u('parastorage.com') },
    { n: 'Duda', cat: 'platform', t: () => w('dmAPI') || u('/_dm/s/rt/') || h('duda_website_builder') },
    { n: 'Tilda', cat: 'platform', t: () => u('tildacdn') || (h('t-body') && h('tilda')) },
    { n: 'Carrd', cat: 'platform', t: () => u('carrd.co') || h('carrd.co') },
    { n: 'Bubble', cat: 'platform', t: () => w('bubble_page_load_id') || h('bubble_page_load_id') || u('bubble.io/') },
    { n: 'Softr', cat: 'platform', t: () => u('softr.io') || h('softr-') },
    { n: 'Typedream', cat: 'platform', t: () => u('typedream') },
    { n: 'Umso', cat: 'platform', t: () => u('umso.co') || GEN.includes('umso') },
    { n: 'Super.so (Notion)', cat: 'platform', t: () => u('super.so') || h('super-embed') },
    { n: 'Weebly', cat: 'platform', t: () => u('editmysite.com') || h('weebly') },
    { n: 'GoDaddy Website Builder', cat: 'platform', t: () => u('img1.wsimg.com') || h('data-sitename') && u('wsimg.com') },
    { n: 'Strikingly', cat: 'platform', t: () => u('strikinglycdn.com') },
    { n: 'Jimdo', cat: 'platform', t: () => u('jimstatic.com') },
    { n: 'Webstudio', cat: 'platform', t: () => GEN.includes('webstudio') || h('data-ws-component') },
    { n: 'Plasmic', cat: 'platform', t: () => h('plasmic-') || u('plasmic.app') },
    { n: 'Builder.io', cat: 'platform', t: () => h('builder-component') || u('cdn.builder.io') },
    { n: 'Shorthand', cat: 'platform', t: () => u('shorthand.com') || h('shorthand-') },

    /* ---- CMS ---- */
    { n: 'WordPress', cat: 'platform', t: () => GEN.includes('wordpress') || u('/wp-content/') || u('/wp-includes/') || h('/wp-json/') || h('wp-block-'), v: () => { const m = /wordpress\s*([\d.]+)/.exec(GEN); return m ? m[1] : null; } },
    { n: 'Ghost', cat: 'platform', t: () => GEN.includes('ghost') || h('ghost-portal') || u('/ghost/') || w('ghost'), v: () => { const m = /ghost\s*([\d.]+)/.exec(GEN); return m ? m[1] : null; } },
    { n: 'Drupal', cat: 'platform', t: () => GEN.includes('drupal') || h('drupal-settings-json') || w('Drupal') || u('/sites/default/files/') },
    { n: 'Joomla', cat: 'platform', t: () => GEN.includes('joomla') || u('/media/jui/') || h('/components/com_') },
    { n: 'Craft CMS', cat: 'platform', t: () => h('/cpresources/') || GEN.includes('craft cms') },
    { n: 'HubSpot CMS', cat: 'platform', t: () => u('hubspotusercontent') || h('hs_cos_wrapper') },
    { n: 'Adobe Experience Manager', cat: 'platform', t: () => h('/etc.clientlibs/') || h('cq:pagemodel') || h('data-cmp-') },
    { n: 'Sitecore', cat: 'platform', t: () => h('/sitecore/') || h('sc_site') },
    { n: 'Contentful', cat: 'cms', t: () => u('images.ctfassets.net') || u('cdn.contentful.com') },
    { n: 'Sanity', cat: 'cms', t: () => u('cdn.sanity.io') },
    { n: 'Storyblok', cat: 'cms', t: () => u('a.storyblok.com') },
    { n: 'Prismic', cat: 'cms', t: () => u('images.prismic.io') || u('prismic.io/api') },
    { n: 'Strapi', cat: 'cms', t: () => u('/uploads/') && h('strapi') },
    { n: 'Payload CMS', cat: 'cms', t: () => h('payload-admin') || u('/api/media/') && h('payloadcms') },
    { n: 'Directus', cat: 'cms', t: () => u('/assets/') && h('directus') },

    /* ---- commerce ---- */
    { n: 'Shopify', cat: 'platform', t: () => w('Shopify') || u('cdn.shopify.com') || u('shopifycdn.com') || h('shopify-section') },
    { n: 'BigCommerce', cat: 'platform', t: () => u('bigcommerce.com') || h('bigcommerce') },
    { n: 'Magento', cat: 'platform', t: () => w('Magento') || h('/static/version') || h('mage/cookies') },
    { n: 'PrestaShop', cat: 'platform', t: () => w('prestashop') || h('prestashop') },
    { n: 'Salesforce Commerce Cloud', cat: 'platform', t: () => h('demandware') || u('demandware.static') },
    { n: 'Shopware', cat: 'platform', t: () => h('shopware') },
    { n: 'Big Cartel', cat: 'platform', t: () => u('bigcartel.com') },
    { n: 'WooCommerce', cat: 'ecommerce', t: () => h('woocommerce') || u('/plugins/woocommerce/') },
    { n: 'Snipcart', cat: 'ecommerce', t: () => u('snipcart.com') },
    { n: 'Stripe', cat: 'ecommerce', t: () => w('Stripe') || u('js.stripe.com') },
    { n: 'Shopify Pay / Shop Pay', cat: 'ecommerce', t: () => u('shop.app') },
    { n: 'Gumroad', cat: 'ecommerce', t: () => u('gumroad.com') },
    { n: 'Lemon Squeezy', cat: 'ecommerce', t: () => u('lemonsqueezy.com') },
    { n: 'Paddle', cat: 'ecommerce', t: () => u('paddle.com') || w('Paddle') },

    /* ---- publishing / courses ---- */
    { n: 'Substack', cat: 'platform', t: () => u('substackcdn.com') || u('substack.com/') && h('substack') },
    { n: 'beehiiv', cat: 'platform', t: () => u('beehiiv.com') || h('beehiiv') },
    { n: 'Medium', cat: 'platform', t: () => u('cdn-client.medium.com') || GEN.includes('medium') },
    { n: 'Kajabi', cat: 'platform', t: () => u('kajabi-cdn.com') || u('kajabi.com') },
    { n: 'Teachable', cat: 'platform', t: () => u('teachablecdn.com') || h('teachable') },
    { n: 'Podia', cat: 'platform', t: () => u('podia.com') },
    { n: 'Circle', cat: 'platform', t: () => u('circle.so') },

    /* ---- WordPress page builders ---- */
    { n: 'Elementor', cat: 'ui', t: () => h('elementor-') || u('/plugins/elementor/') },
    { n: 'Divi', cat: 'ui', t: () => h('et_pb_') || u('/themes/divi/') },
    { n: 'WPBakery', cat: 'ui', t: () => h('vc_row') || u('js_composer') },
    { n: 'Bricks', cat: 'ui', t: () => h('brxe-') },
    { n: 'Oxygen', cat: 'ui', t: () => h('ct-section') && h('oxygen') },
    { n: 'Beaver Builder', cat: 'ui', t: () => h('fl-builder') },
    { n: 'Breakdance', cat: 'ui', t: () => h('breakdance') },

    /* ---- JS frameworks / meta-frameworks ---- */
    { n: 'Next.js', cat: 'framework', t: () => w('__NEXT_DATA__') || q('#__next') || u('/_next/static/') || h('self.__next_f') || j('__next_f'), v: () => { const n = g('next'); return (n && n.version) || null; } },
    { n: 'Nuxt', cat: 'framework', t: () => w('__NUXT__') || w('__NUXT_DATA__') || q('#__nuxt') || u('/_nuxt/'), v: () => { const n = g('__NUXT__'); return (n && n.config && n.config.app && n.config.app.buildId) ? null : null; } },
    { n: 'Astro', cat: 'framework', t: () => GEN.includes('astro') || q('astro-island') || h('data-astro-cid') || h('astro-') && h('data-astro'), v: () => { const m = /astro\s*v?([\d.]+)/.exec(GEN); return m ? m[1] : null; } },
    { n: 'SvelteKit', cat: 'framework', t: () => h('__sveltekit_') || u('/_app/immutable/') || q('[data-sveltekit-preload-data]') },
    { n: 'Svelte', cat: 'framework', t: () => h('svelte-') || cls(/\bsvelte-[a-z0-9]{5,7}\b/g) > 3 },
    { n: 'Remix', cat: 'framework', t: () => w('__remixContext') || h('__remixcontext') || h('/build/root-') },
    { n: 'Gatsby', cat: 'framework', t: () => q('#___gatsby') || w('___loader') || GEN.includes('gatsby') },
    { n: 'Qwik', cat: 'framework', t: () => q('[q\\:container]') || h('q:container') },
    { n: 'SolidJS', cat: 'framework', t: () => w('_$HY') || h('_$hy') },
    { n: 'Angular', cat: 'framework', t: () => w('ng') || q('[ng-version]') || h('ng-app') || h('_ngcontent'), v: () => at('[ng-version]', 'ng-version') },
    { n: 'Vue', cat: 'framework', t: () => w('__VUE__') || w('Vue') || h('data-v-app') || (() => { try { return !!(document.querySelector('#app') || {}).__vue_app__; } catch (e) { return false; } })(), v: () => { const V = g('Vue'); return (V && V.version) || null; } },
    { n: 'React', cat: 'framework', t: () => w('React') || h('data-reactroot') || (() => { try { const els = document.body ? document.body.children : []; for (let i = 0; i < Math.min(els.length, 30); i++) { for (const k in els[i]) if (k.startsWith('__reactContainer$') || k.startsWith('__reactFiber$')) return true; } const r = document.getElementById('root') || document.getElementById('app') || document.getElementById('__next'); if (r) for (const k in r) if (k.startsWith('__react')) return true; return false; } catch (e) { return false; } })(), v: () => { const R = g('React'); return (R && R.version) || null; } },
    { n: 'Preact', cat: 'framework', t: () => w('preact') || h('preact') && !w('React') },
    { n: 'Ember.js', cat: 'framework', t: () => w('Ember') || h('ember-application') },
    { n: 'Alpine.js', cat: 'framework', t: () => w('Alpine') || q('[x-data]'), v: () => { const A = g('Alpine'); return (A && A.version) || null; } },
    { n: 'htmx', cat: 'framework', t: () => w('htmx') || q('[hx-get],[hx-post],[data-hx-get]'), v: () => { const x = g('htmx'); return (x && x.version) || null; } },
    { n: 'Hotwire / Turbo', cat: 'framework', t: () => w('Turbo') || q('[data-turbo]') || h('turbo-frame') },
    { n: 'Stimulus', cat: 'framework', t: () => w('Stimulus') || q('[data-controller]') },
    { n: 'Lit', cat: 'framework', t: () => w('litHtmlVersions') || w('litElementVersions') },
    { n: 'jQuery', cat: 'library', t: () => w('jQuery') || w('$') && !!(g('$') || {}).fn, v: () => { const J = g('jQuery'); return (J && J.fn && J.fn.jquery) || null; } },
    { n: 'Backbone.js', cat: 'library', t: () => w('Backbone') },
    { n: 'Vite', cat: 'framework', t: () => h('/@vite/client') || h('type="module" crossorigin') && u('/assets/index-') },

    /* ---- server languages / frameworks ---- */
    { n: 'Laravel', cat: 'language', t: () => c('xsrf-token') || c('laravel_session') || q('meta[name="csrf-token"]') && h('laravel') },
    { n: 'Ruby on Rails', cat: 'language', t: () => q('meta[name="csrf-param"]') || h('authenticity_token') },
    { n: 'Django', cat: 'language', t: () => h('csrfmiddlewaretoken') || c('csrftoken') },
    { n: 'ASP.NET', cat: 'language', t: () => h('__viewstate') || c('asp.net_sessionid') },
    { n: 'PHP', cat: 'language', t: () => c('phpsessid') || u('.php') },

    /* ---- CSS / UI systems ---- */
    { n: 'Tailwind CSS', cat: 'ui', t: () => !!cssVar('--tw-ring-offset-shadow') || !!cssVar('--tw-border-spacing-x') || (cls(/\b(flex|grid|hidden|absolute|relative)\b/g) > 12 && cls(/\b(p|m|px|py|pt|pb|pl|pr|mx|my|mt|mb|w|h|gap|text|bg|rounded|border|shadow|ring|space|leading|tracking)-[a-z0-9[\]./%#-]+/g) > 25) },
    { n: 'Bootstrap', cat: 'ui', t: () => w('bootstrap') || cls(/\b(container-fluid|col-md-\d|navbar-toggler|btn-primary)\b/g) > 2, v: () => { const b = g('bootstrap'); return (b && b.Tooltip && b.Tooltip.VERSION) || null; } },
    { n: 'Bulma', cat: 'ui', t: () => cls(/\b(is-primary|column is-|hero-body)\b/g) > 2 },
    { n: 'Foundation', cat: 'ui', t: () => w('Foundation') },
    { n: 'Material UI', cat: 'ui', t: () => cls(/\bmui[a-z]+-root\b/g) > 1 || h('data-mui') },
    { n: 'Chakra UI', cat: 'ui', t: () => !!cssVar('--chakra-colors-transparent') || cls(/\bchakra-/g) > 2 },
    { n: 'Ant Design', cat: 'ui', t: () => cls(/\bant-[a-z]+\b/g) > 4 },
    { n: 'Radix UI', cat: 'ui', t: () => q('[data-radix-popper-content-wrapper]') || h('data-radix-') },
    { n: 'shadcn/ui', cat: 'ui', t: () => (h('data-radix-') || h('data-slot="')) && (!!cssVar('--tw-ring-offset-shadow') || !!cssVar('--radius')) && h('--radius') },
    { n: 'Mantine', cat: 'ui', t: () => cls(/\bmantine-/g) > 2 || h('data-mantine-color-scheme') },
    { n: 'styled-components', cat: 'ui', t: () => h('data-styled') || cls(/\bsc-[a-z0-9]{6,}\b/g) > 3 },
    { n: 'Emotion', cat: 'ui', t: () => h('data-emotion') || cls(/\bcss-[a-z0-9]{6,8}\b/g) > 4 },
    { n: 'Open Props', cat: 'ui', t: () => !!cssVar('--size-fluid-1') },

    /* ---- motion / graphics libraries ---- */
    { n: 'GSAP', cat: 'library', t: () => w('gsap') || w('TweenMax') || u('gsap'), v: () => { const G = g('gsap'); return (G && G.version) || null; } },
    { n: 'Framer Motion', cat: 'library', t: () => h('data-framer-motion') || h('framer-motion') || u('framer-motion') },
    { n: 'Three.js', cat: 'library', t: () => w('THREE') || u('three.min.js') || u('three.module'), v: () => { const T = g('THREE'); return T && T.REVISION ? 'r' + T.REVISION : null; } },
    { n: 'Spline', cat: 'library', t: () => u('spline.design') || u('splinetool') },
    { n: 'Rive', cat: 'library', t: () => u('rive-app') || w('rive') },
    { n: 'Lottie', cat: 'library', t: () => w('lottie') || w('bodymovin') || u('lottie') },
    { n: 'Lenis', cat: 'library', t: () => w('Lenis') || h('data-lenis') || h('lenis-smooth') || u('lenis') },
    { n: 'Locomotive Scroll', cat: 'library', t: () => w('LocomotiveScroll') || h('data-scroll-container') },
    { n: 'Barba.js', cat: 'library', t: () => w('barba') || h('data-barba') },
    { n: 'Swiper', cat: 'library', t: () => w('Swiper') || h('swiper-wrapper'), v: () => { const S = g('Swiper'); return (S && S.version) || null; } },
    { n: 'Splide', cat: 'library', t: () => w('Splide') || h('splide__') },
    { n: 'Embla Carousel', cat: 'library', t: () => h('embla__') || u('embla-carousel') },
    { n: 'D3.js', cat: 'library', t: () => w('d3'), v: () => { const d = g('d3'); return (d && d.version) || null; } },
    { n: 'Mapbox GL', cat: 'library', t: () => w('mapboxgl') || u('api.mapbox.com') },
    { n: 'Google Maps', cat: 'library', t: () => u('maps.googleapis.com') },
    { n: 'Video.js', cat: 'library', t: () => w('videojs') },
    { n: 'Vimeo Player', cat: 'library', t: () => u('player.vimeo.com') },
    { n: 'Mux Player', cat: 'library', t: () => u('mux.com') || h('mux-player') },

    /* ---- analytics / tags / support ---- */
    { n: 'Google Tag Manager', cat: 'analytics', t: () => u('googletagmanager.com/gtm.js') || j('gtm-') || h('googletagmanager.com/ns.html'), v: () => { const m = /gtm-[a-z0-9]+/i.exec(rawHtml); return m ? m[0].toUpperCase() : null; } },
    { n: 'Google Analytics 4', cat: 'analytics', t: () => u('googletagmanager.com/gtag/js') || j('g-') && j('gtag') || /["']g-[a-z0-9]{8,}["']/i.test(rawHtml.slice(0, 200000)), v: () => { const m = /["'](g-[a-z0-9]{6,})["']/i.exec(rawHtml.slice(0, 200000)); return m ? m[1].toUpperCase() : null; } },
    { n: 'Google Ads / Floodlight', cat: 'analytics', t: () => u('googleadservices.com') || u('doubleclick.net') },
    { n: 'Meta Pixel', cat: 'analytics', t: () => w('fbq') || u('connect.facebook.net') },
    { n: 'TikTok Pixel', cat: 'analytics', t: () => u('analytics.tiktok.com') || w('ttq') },
    { n: 'LinkedIn Insight', cat: 'analytics', t: () => u('snap.licdn.com') || w('_linkedin_partner_id') },
    { n: 'X / Twitter Pixel', cat: 'analytics', t: () => u('static.ads-twitter.com') || w('twq') },
    { n: 'Reddit Pixel', cat: 'analytics', t: () => u('redditstatic.com/ads') },
    { n: 'Pinterest Tag', cat: 'analytics', t: () => u('pintrk') || w('pintrk') },
    { n: 'Plausible', cat: 'analytics', t: () => u('plausible.io') || w('plausible') },
    { n: 'Fathom', cat: 'analytics', t: () => u('usefathom.com') || u('cdn.usefathom') || w('fathom') },
    { n: 'Umami', cat: 'analytics', t: () => u('umami') && q('script[data-website-id]') },
    { n: 'Simple Analytics', cat: 'analytics', t: () => u('simpleanalytics') },
    { n: 'Matomo', cat: 'analytics', t: () => w('_paq') || u('matomo') || u('piwik') },
    { n: 'Segment', cat: 'analytics', t: () => u('cdn.segment.com') || (w('analytics') && !!(g('analytics') || {}).track) },
    { n: 'Mixpanel', cat: 'analytics', t: () => w('mixpanel') || u('cdn.mxpnl.com') },
    { n: 'Amplitude', cat: 'analytics', t: () => w('amplitude') || u('amplitude.com') },
    { n: 'PostHog', cat: 'analytics', t: () => w('posthog') || u('posthog') },
    { n: 'Heap', cat: 'analytics', t: () => w('heap') || u('heapanalytics') },
    { n: 'Hotjar', cat: 'analytics', t: () => w('hj') || u('hotjar') },
    { n: 'Microsoft Clarity', cat: 'analytics', t: () => w('clarity') || u('clarity.ms') },
    { n: 'FullStory', cat: 'analytics', t: () => w('FS') || u('fullstory.com') },
    { n: 'Vercel Analytics', cat: 'analytics', t: () => u('/_vercel/insights') || u('va.vercel-scripts.com') },
    { n: 'Cloudflare Web Analytics', cat: 'analytics', t: () => u('static.cloudflareinsights.com') },
    { n: 'Sentry', cat: 'analytics', t: () => w('Sentry') || u('sentry') && u('browser.') || u('sentry-cdn') },
    { n: 'Intercom', cat: 'analytics', t: () => w('Intercom') || u('intercomcdn') },
    { n: 'Crisp', cat: 'analytics', t: () => w('$crisp') || u('crisp.chat') },
    { n: 'Drift', cat: 'analytics', t: () => w('drift') || u('driftt.com') },
    { n: 'Klaviyo', cat: 'analytics', t: () => u('klaviyo.com') || w('_learnq') },
    { n: 'Mailchimp', cat: 'analytics', t: () => u('list-manage.com') || u('chimpstatic.com') },
    { n: 'HubSpot', cat: 'analytics', t: () => u('hs-scripts.com') || u('hsforms') || w('_hsq') },
    { n: 'Typeform', cat: 'analytics', t: () => u('typeform.com') },
    { n: 'Calendly', cat: 'analytics', t: () => u('calendly.com') },
    { n: 'OneTrust', cat: 'analytics', t: () => u('onetrust') || w('OneTrust') },
    { n: 'Cookiebot', cat: 'analytics', t: () => u('cookiebot') || w('Cookiebot') },
    { n: 'Osano', cat: 'analytics', t: () => u('osano.com') },
    { n: 'Termly', cat: 'analytics', t: () => u('termly.io') },

    /* ---- infra hints visible from the page ---- */
    { n: 'Cloudinary', cat: 'infra', t: () => u('res.cloudinary.com') },
    { n: 'imgix', cat: 'infra', t: () => u('imgix.net') },
    { n: 'Cloudflare Images', cat: 'infra', t: () => u('imagedelivery.net') },
    { n: 'Vercel Image Optimization', cat: 'infra', t: () => u('/_next/image') },
    { n: 'AWS S3', cat: 'infra', t: () => u('.s3.amazonaws.com') || u('.s3.') && u('amazonaws.com') },
    { n: 'jsDelivr', cat: 'infra', t: () => u('cdn.jsdelivr.net') },
    { n: 'unpkg', cat: 'infra', t: () => u('unpkg.com') },
    { n: 'Google Fonts', cat: 'infra', t: () => u('fonts.googleapis.com') || u('fonts.gstatic.com') },
    { n: 'Adobe Fonts (Typekit)', cat: 'infra', t: () => u('typekit.net') },
    { n: 'Font Awesome', cat: 'infra', t: () => u('fontawesome') || h('fa-solid') || h('fas fa-') }
  ];

  const tech = [];
  const seen = new Set();
  for (const r of RULES) {
    let ok = false;
    try { ok = !!r.t(); } catch (e) { ok = false; }
    if (!ok || seen.has(r.n)) continue;
    seen.add(r.n);
    let version = null;
    if (r.v) { try { const vv = r.v(); if (vv) version = String(vv).slice(0, 24); } catch (e) { /* ignore */ } }
    tech.push({ name: r.n, cat: r.cat, version });
  }
  out.tech = tech;

  /* ------------------------------------------------------------------ */
  /* fonts                                                               */
  /* ------------------------------------------------------------------ */

  const stripQ = (s) => String(s || '').trim().replace(/^["']|["']$/g, '').trim();
  const GENERIC = new Set(['serif', 'sans-serif', 'monospace', 'cursive', 'fantasy', 'system-ui', 'ui-sans-serif', 'ui-serif', 'ui-monospace', 'ui-rounded', '-apple-system', 'blinkmacsystemfont', 'math', 'emoji', 'fangsong', 'inherit', 'initial', 'unset']);

  const providerOf = (url) => {
    const s = String(url || '').toLowerCase();
    if (!s) return null;
    if (s.includes('fonts.gstatic.com') || s.includes('fonts.googleapis.com')) return 'Google Fonts';
    if (s.includes('typekit.net') || s.includes('typekit.com')) return 'Adobe Fonts';
    if (s.includes('framerusercontent.com')) return 'Framer';
    if (s.includes('website-files.com') || s.includes('webflow.com')) return 'Webflow';
    if (s.includes('squarespace')) return 'Squarespace';
    if (s.includes('wixstatic') || s.includes('parastorage')) return 'Wix';
    if (s.includes('shopify')) return 'Shopify';
    if (s.includes('api.fontshare.com') || s.includes('cdn.fontshare.com')) return 'Fontshare';
    if (s.includes('fonts.bunny.net')) return 'Bunny Fonts';
    if (s.includes('fontsource')) return 'Fontsource';
    if (s.includes('cloud.typography.com')) return 'Hoefler&Co';
    if (s.includes('fast.fonts.net') || s.includes('cdn.fonts.net') || s.includes('fonts.net')) return 'Monotype';
    if (s.includes('fontawesome')) return 'Font Awesome';
    if (s.includes('use.typography')) return 'Typography.com';
    if (s.includes('fontstand') || s.includes('fonts.klim') || s.includes('commercialtype') || s.includes('grillitype') || s.includes('lineto') || s.includes('pangrampangram') || s.includes('displaay')) return 'Foundry-hosted';
    if (s.includes('jsdelivr') || s.includes('unpkg')) return 'CDN (npm)';
    try {
      const uu = new URL(s, location.href);
      if (uu.hostname === location.hostname) return 'Self-hosted';
      return uu.hostname;
    } catch (e) { return null; }
  };

  // @font-face declarations, walked from the CSSOM (same-origin sheets only).
  const faces = new Map(); // lowercase family -> record
  const sources = new Set();
  let ruleBudget = 20000;

  // Framer ships metric-matched "… Placeholder" faces; UraUI is our own panel
  // font. Neither is something the site is actually setting type in.
  const NOISE = (fam) => !fam || fam === 'UraUI' || /\bplaceholder\b/i.test(fam);

  const recordFace = (family, weight, style, srcText, sheetHrefStr) => {
    const fam = stripQ(family);
    if (NOISE(fam)) return;
    const key = fam.toLowerCase();
    let rec = faces.get(key);
    if (!rec) { rec = { family: fam, weights: [], styles: [], provider: null, formats: [], srcs: [] }; faces.set(key, rec); }
    const wgt = String(weight || '400').trim();
    if (wgt && rec.weights.indexOf(wgt) === -1) rec.weights.push(wgt);
    const st = String(style || 'normal').trim();
    if (st && st !== 'normal' && rec.styles.indexOf(st) === -1) rec.styles.push(st);
    const urls = String(srcText || '').match(/url\(([^)]+)\)/gi) || [];
    let best = null;
    for (const raw of urls) {
      const clean = stripQ(raw.slice(4, -1));
      const p = providerOf(clean);
      if (p && !rec.provider) rec.provider = p;
      if (p) sources.add(p);
      const fm = /\.(woff2|woff|otf|ttf|eot)(\?|#|$)/i.exec(clean);
      const ext = fm ? fm[1].toLowerCase() : null;
      if (ext && rec.formats.indexOf(ext) === -1) rec.formats.push(ext);
      // The popup re-declares these so it can preview each family in its own face.
      if (!best || (ext === 'woff2' && best.ext !== 'woff2')) {
        try { best = { url: new URL(clean, sheetHrefStr || location.href).href, ext }; } catch (e) { /* data: or blob: */ }
      }
    }
    if (best && rec.srcs.length < 6 && /^https?:/.test(best.url)) {
      rec.srcs.push({ weight: wgt || '400', style: st || 'normal', url: best.url });
    }
    if (!rec.provider && sheetHrefStr) rec.provider = providerOf(sheetHrefStr);
  };

  const walkRules = (rules, sheetHrefStr) => {
    if (!rules) return;
    for (const rule of rules) {
      if (ruleBudget-- < 0) return;
      const type = rule.type;
      if (type === 5 /* FONT_FACE */ || (rule.constructor && rule.constructor.name === 'CSSFontFaceRule')) {
        try {
          recordFace(
            rule.style.getPropertyValue('font-family'),
            rule.style.getPropertyValue('font-weight'),
            rule.style.getPropertyValue('font-style'),
            rule.style.getPropertyValue('src'),
            sheetHrefStr
          );
        } catch (e) { /* ignore */ }
      } else if (rule.cssRules) {
        walkRules(rule.cssRules, (rule.styleSheet && rule.styleSheet.href) || sheetHrefStr);
      }
    }
  };

  for (const sheet of document.styleSheets) {
    const href = sheet.href || '';
    if (href) { const p = providerOf(href); if (p && /google|adobe|framer|webflow|squarespace|wix|shopify|fontshare|bunny|fontsource|hoefler|monotype|font/i.test(p)) sources.add(p); }
    let rules = null;
    try { rules = sheet.cssRules; } catch (e) { rules = null; } // cross-origin
    if (rules) walkRules(rules, href);
  }

  // document.fonts also sees faces from cross-origin stylesheets.
  const loadedFamilies = new Set();
  try {
    for (const f of document.fonts) {
      const fam = stripQ(f.family);
      if (NOISE(fam)) continue;
      const key = fam.toLowerCase();
      if (f.status === 'loaded') loadedFamilies.add(key);
      let rec = faces.get(key);
      if (!rec) { rec = { family: fam, weights: [], styles: [], provider: null, formats: [], srcs: [] }; faces.set(key, rec); }
      const wgt = String(f.weight || '400');
      if (rec.weights.indexOf(wgt) === -1) rec.weights.push(wgt);
      if (f.style && f.style !== 'normal' && rec.styles.indexOf(f.style) === -1) rec.styles.push(f.style);
      rec.status = f.status;
    }
  } catch (e) { /* ignore */ }

  // Canvas metric probe: is a family actually resolvable in this page?
  const availCache = new Map();
  const probeCtx = (() => { try { return document.createElement('canvas').getContext('2d'); } catch (e) { return null; } })();
  const PROBE = 'mmmmmmmmmmlliWWOo0@#';
  const bases = ['monospace', 'serif', 'sans-serif'];
  const baseW = {};
  if (probeCtx) for (const b of bases) { probeCtx.font = '72px ' + b; baseW[b] = probeCtx.measureText(PROBE).width; }

  const fontAvailable = (name) => {
    const key = String(name || '').toLowerCase();
    if (!key) return false;
    if (GENERIC.has(key)) return 'generic';
    if (loadedFamilies.has(key)) return true;
    if (availCache.has(key)) return availCache.get(key);
    if (!probeCtx) return false;
    const quoted = /^[\w -]+$/.test(name) ? name : JSON.stringify(name);
    let found = false;
    for (const b of bases) {
      probeCtx.font = '72px ' + quoted + ',' + b;
      if (Math.abs(probeCtx.measureText(PROBE).width - baseW[b]) > 0.5) { found = true; break; }
    }
    availCache.set(key, found);
    return found;
  };

  const parseStack = (ff) => String(ff || '').split(',').map(stripQ).filter(Boolean);
  const resolveFamily = (ff) => {
    const stack = parseStack(ff);
    for (let i = 0; i < stack.length; i++) {
      const a = fontAvailable(stack[i]);
      // index > 0 means the page's first choice never resolved — the visitor is
      // looking at a substitute, which is worth flagging.
      if (a === true) return { family: stack[i], generic: false, wanted: i ? stack[0] : null };
      if (a === 'generic') return { family: stack[i], generic: true, wanted: i ? stack[0] : null };
    }
    return { family: stack[0] || 'unknown', generic: false, wanted: null };
  };

  const rgbToHex = (v) => {
    const m = /rgba?\(([^)]+)\)/.exec(String(v || ''));
    if (!m) return null;
    const parts = m[1].split(/[,\/\s]+/).filter(Boolean).map(Number);
    if (parts.length < 3 || parts.some((n) => Number.isNaN(n))) return null;
    const a = parts.length > 3 ? parts[3] : 1;
    if (a === 0) return null;
    const hex = '#' + parts.slice(0, 3).map((n) => Math.max(0, Math.min(255, Math.round(n))).toString(16).padStart(2, '0')).join('');
    return { hex: hex.toUpperCase(), alpha: a };
  };

  /* ---- walk visible text and tally ---- */

  const usage = new Map();
  const textColors = new Map();
  const bgColors = new Map();
  let scanned = 0;
  let totalChars = 0;

  const SKIP = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'IFRAME', 'SVG', 'CANVAS', 'HEAD', 'TITLE', 'META', 'LINK', 'OPTION']);

  try {
    const nodes = document.body ? document.body.getElementsByTagName('*') : [];
    const limit = Math.min(nodes.length, 4000);
    for (let i = 0; i < limit; i++) {
      const el = nodes[i];
      const tag = el.tagName;
      if (SKIP.has(tag)) continue;

      let text = '';
      for (const n of el.childNodes) if (n.nodeType === 3) text += n.nodeValue;
      text = text.replace(/\s+/g, ' ').trim();

      const cs = getComputedStyle(el);
      if (cs.display === 'none' || cs.visibility === 'hidden') continue;

      // background palette (independent of whether the node holds text)
      const bg = rgbToHex(cs.backgroundColor);
      if (bg && bg.alpha > 0.15) {
        const r = el.getBoundingClientRect();
        const area = Math.max(0, r.width) * Math.max(0, r.height);
        if (area > 400) bgColors.set(bg.hex, (bgColors.get(bg.hex) || 0) + Math.min(area, 2000000));
      }

      if (!text) continue;
      const rect = el.getBoundingClientRect();
      if (rect.width < 2 || rect.height < 2) continue;
      if (parseFloat(cs.opacity) === 0) continue;
      scanned++;
      totalChars += text.length;

      const fg = rgbToHex(cs.color);
      if (fg) textColors.set(fg.hex, (textColors.get(fg.hex) || 0) + text.length);

      const res = resolveFamily(cs.fontFamily);
      const key = res.family.toLowerCase();
      let rec = usage.get(key);
      if (!rec) {
        rec = { family: res.family, generic: res.generic, wanted: res.wanted, stack: cs.fontFamily, chars: 0, nodes: 0, tags: {}, styles: new Map() };
        usage.set(key, rec);
      }
      rec.chars += text.length;
      rec.nodes++;
      rec.tags[tag] = (rec.tags[tag] || 0) + 1;

      const sizePx = Math.round(parseFloat(cs.fontSize) * 10) / 10;
      const lh = cs.lineHeight === 'normal' ? 'normal' : Math.round(parseFloat(cs.lineHeight) * 10) / 10 + 'px';
      const ls = cs.letterSpacing === 'normal' ? '0' : Math.round(parseFloat(cs.letterSpacing) * 100) / 100 + 'px';
      const sk = [sizePx, cs.fontWeight, cs.fontStyle, lh, ls, cs.textTransform, cs.color].join('|');
      let st = rec.styles.get(sk);
      if (!st) {
        st = {
          size: sizePx,
          weight: cs.fontWeight,
          italic: cs.fontStyle !== 'normal',
          lineHeight: lh,
          ratio: cs.lineHeight === 'normal' ? null : Math.round((parseFloat(cs.lineHeight) / parseFloat(cs.fontSize)) * 100) / 100,
          letterSpacing: ls,
          transform: cs.textTransform === 'none' ? null : cs.textTransform,
          color: (fg && fg.hex) || cs.color,
          chars: 0, nodes: 0, tag,
          sample: text.slice(0, 70)
        };
        rec.styles.set(sk, st);
      }
      st.chars += text.length;
      st.nodes++;
    }
  } catch (e) { out._walkError = String(e && e.stack || e); }

  const inUse = [...usage.values()]
    .sort((a, b) => b.chars - a.chars)
    .slice(0, 8)
    .map((rec) => {
      const face = faces.get(rec.family.toLowerCase());
      const tags = Object.entries(rec.tags).sort((a, b) => b[1] - a[1]).slice(0, 5).map(([t, n]) => t.toLowerCase() + '×' + n);
      return {
        family: rec.family,
        generic: rec.generic,
        wanted: rec.wanted,
        stack: rec.stack,
        chars: rec.chars,
        nodes: rec.nodes,
        share: totalChars ? Math.round((rec.chars / totalChars) * 100) : 0,
        webfont: !!face,
        provider: face ? face.provider : null,
        weights: face ? face.weights.slice().sort() : [],
        formats: face ? face.formats : [],
        srcs: face ? face.srcs : [],
        tags,
        styles: [...rec.styles.values()].sort((a, b) => b.chars - a.chars).slice(0, 6)
      };
    });

  out.fonts = {
    inUse,
    declared: [...faces.values()]
      .map((f) => ({ family: f.family, weights: f.weights.slice().sort(), provider: f.provider, formats: f.formats, srcs: f.srcs, status: f.status || null }))
      .sort((a, b) => a.family.localeCompare(b.family))
      .slice(0, 40),
    sources: [...sources].sort(),
    scanned
  };

  out.colors = {
    text: [...textColors.entries()].sort((a, b) => b[1] - a[1]).slice(0, 10).map(([hex, n]) => ({ hex, weight: n })),
    background: [...bgColors.entries()].sort((a, b) => b[1] - a[1]).slice(0, 10).map(([hex, n]) => ({ hex, weight: Math.round(n) }))
  };

  /* ------------------------------------------------------------------ */
  /* page metadata                                                       */
  /* ------------------------------------------------------------------ */

  const iconEl = document.querySelector('link[rel~="icon"],link[rel="shortcut icon"],link[rel="apple-touch-icon"]');
  const nav = (() => { try { return performance.getEntriesByType('navigation')[0] || null; } catch (e) { return null; } })();

  out.page = {
    lang: document.documentElement.getAttribute('lang') || null,
    charset: document.characterSet || null,
    description: meta.description || meta['og:description'] || null,
    canonical: at('link[rel="canonical"]', 'href'),
    ogTitle: meta['og:title'] || null,
    ogImage: meta['og:image'] || null,
    twitterCard: meta['twitter:card'] || null,
    themeColor: meta['theme-color'] || null,
    viewport: meta.viewport || null,
    robots: meta.robots || null,
    generator: meta.generator || null,
    favicon: iconEl ? iconEl.href : location.origin + '/favicon.ico',
    h1: (() => { const e = document.querySelector('h1'); return e ? e.textContent.replace(/\s+/g, ' ').trim().slice(0, 120) : null; })(),
    headings: ['h1', 'h2', 'h3'].map((t) => t + ':' + document.querySelectorAll(t).length).join('  '),
    images: document.images.length,
    imagesNoAlt: (() => { let n = 0; for (const im of document.images) if (!im.getAttribute('alt')) n++; return n; })(),
    scripts: scriptSrc.length + inlineJs.length,
    stylesheets: document.styleSheets.length,
    domNodes: document.getElementsByTagName('*').length,
    loadMs: nav && nav.loadEventEnd ? Math.round(nav.loadEventEnd) : (nav ? Math.round(nav.domContentLoadedEventEnd) : null),
    ttfbMs: nav && nav.responseStart ? Math.round(nav.responseStart) : null,
    transferKb: nav && nav.transferSize ? Math.round(nav.transferSize / 1024) : null
  };

  return out;
}
