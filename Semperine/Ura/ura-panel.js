// Semperine's copy of Ura's panel (owner's own extension, built in on 2026-12-15; Mac,
// Shift-Command-U). Changed only where marked "Semperine": no fetches, faces as bytes.
//
// The whole Ura UI: a right-docked panel plus live hover-to-read typography.
// Injected as a classic script into the page's isolated world; re-injection
// toggles it. Everything lives in a shadow root so the page can't touch it.

(() => {
  if (globalThis.__uraPanel) { globalThis.__uraPanel.toggle(); return 'toggled'; }

  // Safari exposes the promise-based `browser` namespace; Chrome only has
  // `chrome`. One alias keeps every call site identical on both.
  const api = globalThis.browser ?? globalThis.chrome;

  const HOST_ID = '__ura_panel__';
  const UI_FONT = 'UraUI';

  /* ------------------------------------------------------------ font probe */

  const GENERIC = new Set(['serif', 'sans-serif', 'monospace', 'cursive', 'fantasy', 'system-ui',
    'ui-sans-serif', 'ui-serif', 'ui-monospace', 'ui-rounded', '-apple-system', 'blinkmacsystemfont', 'math', 'emoji']);
  const probe = document.createElement('canvas').getContext('2d');
  const PROBE = 'mmmmmmmmmmlliWWOo0@#';
  const BASES = ['monospace', 'serif', 'sans-serif'];
  const baseW = {};
  for (const b of BASES) { probe.font = '72px ' + b; baseW[b] = probe.measureText(PROBE).width; }
  const availCache = new Map();
  const loadedFamilies = new Set();
  try {
    for (const f of document.fonts) {
      if (f.status === 'loaded') loadedFamilies.add(f.family.replace(/^["']|["']$/g, '').toLowerCase());
    }
  } catch (e) { /* ignore */ }

  function available(name) {
    const k = String(name || '').toLowerCase();
    if (!k) return false;
    if (GENERIC.has(k)) return 'generic';
    if (loadedFamilies.has(k)) return true;
    if (availCache.has(k)) return availCache.get(k);
    const quoted = /^[\w -]+$/.test(name) ? name : JSON.stringify(name);
    let found = false;
    for (const b of BASES) {
      probe.font = '72px ' + quoted + ',' + b;
      if (Math.abs(probe.measureText(PROBE).width - baseW[b]) > 0.5) { found = true; break; }
    }
    availCache.set(k, found);
    return found;
  }

  function resolve(stack) {
    const list = String(stack || '').split(',').map((s) => s.trim().replace(/^["']|["']$/g, '')).filter(Boolean);
    for (let i = 0; i < list.length; i++) {
      const a = available(list[i]);
      if (a === true || a === 'generic') return { name: list[i], generic: a === 'generic', wanted: i ? list[0] : null };
    }
    return { name: list[0] || '—', generic: false, wanted: null };
  }

  /* ------------------------------------------------------------ helpers */

  // Foundries and Framer ship one "family" per weight — PP Neue Montreal Medium,
  // PP Neue Montreal Regular, futura-pt-bold. Collapse those to the real family.
  const FACE_SUFFIX = /[\s_-]+(thin|hairline|extra ?light|ultra ?light|light|regular|medium|semi ?bold|demi ?bold|extra ?bold|ultra ?bold|bold|black|heavy|italic|oblique|placeholder|variable|[1-9]00)$/i;
  function baseFamily(name) {
    let out = String(name || '').trim();
    for (let i = 0; i < 3; i++) {
      const next = out.replace(FACE_SUFFIX, '').trim();
      if (next === out || next.length < 2) break;
      out = next;
    }
    return out || String(name || '');
  }

  const ROOT_PX = parseFloat(getComputedStyle(document.documentElement).fontSize) || 16;
  const num = (n, places) => {
    const f = Math.pow(10, places == null ? 3 : places);
    return String(Math.round(n * f) / f);
  };
  // Author's units first, computed pixels behind them.
  const withPx = (main, px) => `${main} <span class="alt">(${num(px, 2)}px)</span>`;

  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"]/g, (m) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[m]));
  const cssStr = (s) => String(s || '').replace(/["'\\<>;{}]/g, '');
  const inFace = (family) => `'${cssStr(family)}', ${UI_FONT}, system-ui, sans-serif`;

  function hexOf(color) {
    const m = /rgba?\(([^)]+)\)/.exec(color || '');
    if (!m) return color || '';
    const p = m[1].split(/[,\/\s]+/).filter(Boolean).map(Number);
    if (p.length < 3) return color;
    return '#' + p.slice(0, 3).map((n) => Math.round(n).toString(16).padStart(2, '0')).join('').toUpperCase();
  }

  /* ------------------------------------------------------------ shell */

  const host = document.createElement('div');
  host.id = HOST_ID;
  host.style.cssText = 'position:fixed;inset:0;z-index:2147483647;pointer-events:none;display:block;';
  const root = host.attachShadow({ mode: 'closed' }) // Semperine: closed, so the page's scripts cannot read into it;
  root.innerHTML =
    '<div class="wrap">' +
      '<div class="top">' +
        '<div class="head">' +
          '<span class="eyebrow">Platform</span>' +
          '<button class="ico" data-act="rescan" title="Re-scan"><svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M20 11a8 8 0 1 0-.7 4.5"/><path d="M20 4v7h-7"/></svg></button>' +
          '<button class="ico" data-act="close" title="Close (Esc)"><svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M6 6l12 12M18 6L6 18"/></svg></button>' +
        '</div>' +
        '<div class="plat"></div>' +
        '<div class="sub"></div>' +
      '</div>' +
      '<div class="body"><div class="note">reading page…</div></div>' +
    '</div>' +
    '<div class="marks" hidden></div>' +
    '<div class="tally" hidden></div>' +
    '<div class="hl" hidden></div>' +
    '<div class="card" hidden></div>';

  // Shadow roots don't honour @font-face, so register the UI face on the document.
  try {
    for (const w of [400, 500, 600]) {
      // Semperine hands the face over as bytes: a page's font-src cannot refuse those.
      const src = api.runtime.fontData ? api.runtime.fontData(w) : `url(${api.runtime.getURL('fonts/inter-' + w + '.woff2')})`;
      const face = new FontFace(UI_FONT, src, { weight: String(w) });
      face.load().then((f) => document.fonts.add(f), () => {});
    }
  } catch (e) { /* fall back to system-ui */ }

  // Semperine hands the stylesheet over as text, so nothing is fetched.
  if (api.runtime.css) {
    const s = document.createElement('style'); s.textContent = api.runtime.css; root.prepend(s);
  } else {
    fetch(api.runtime.getURL('src/panel.css'))
      .then((r) => r.text())
      .then((css) => { const s = document.createElement('style'); s.textContent = css; root.prepend(s); })
      .catch(() => {});
  }

  document.documentElement.appendChild(host);

  const wrap = root.querySelector('.wrap');
  const elPlat = root.querySelector('.plat');
  const elSub = root.querySelector('.sub');
  const elBody = root.querySelector('.body');
  const marks = root.querySelector('.marks');
  const tally = root.querySelector('.tally');
  const hl = root.querySelector('.hl');
  const card = root.querySelector('.card');

  let DATA = null;
  let open = true;

  /* ------------------------------------------------------------ scan */

  const pick = (cat) => (DATA ? DATA.tech.filter((t) => t.cat === cat) : []);

  // Saying "React" under "Framer" tells you nothing you didn't already know.
  const IMPLIED = {
    'Framer': ['React'],
    'Squarespace': ['React'],
    'Wix': ['React'],
    'Substack': ['React'],
    'Next.js': ['React'],
    'Gatsby': ['React'],
    'Remix': ['React'],
    'Nuxt': ['Vue'],
    'SvelteKit': ['Svelte'],
    'Bubble': ['Vue']
  };

  async function scan() {
    elBody.innerHTML = '<div class="note">reading page…</div>';
    let res;
    try {
      res = await api.runtime.sendMessage({ type: 'ura:scan' });
    } catch (e) {
      res = { error: 'Ura was reloaded — refresh the page and try again.' };
    }
    if (!res || res.error) {
      DATA = null;
      elBody.innerHTML = `<div class="note">${esc((res && res.error) || 'Nothing came back.')}</div>`;
      return;
    }
    DATA = res;
    famIndex = null;
    render();
  }

  /* ------------------------------------------------------------ render */

  function render() {
    const primary = pick('platform')[0] || pick('framework')[0] || pick('cms')[0] || pick('hosting')[0];
    const name = primary ? primary.name : 'No platform detected';
    elPlat.innerHTML = globalThis.uraBrandChip(primary ? name : '?', 22) +
      `<span class="nm">${esc(name)}</span>` +
      (primary && primary.version ? `<span class="ver">${esc(primary.version)}</span>` : '');
    // A strict page CSP can block chrome-extension: images; fall back to the
    // lettermark sitting underneath rather than showing a broken tile.
    const logo = elPlat.querySelector('.brand img');
    if (logo) logo.addEventListener('error', () => logo.remove());

    const bits = [];
    const implied = IMPLIED[name] || [];
    const fw = pick('framework').map((t) => t.name).filter((n) => n !== name && !implied.includes(n));
    if (fw.length) bits.push(fw.slice(0, 2).join(' + '));
    const host2 = [...pick('hosting'), ...pick('cdn')].map((t) => t.name).filter((n) => n !== name);
    if (host2.length) bits.push(host2.slice(0, 2).join(' · '));
    elSub.textContent = bits.join('  ·  ');
    elSub.hidden = !bits.length;

    elBody.innerHTML = typeList();
  }

  const WEIGHT_NAMES = { 100: 'Thin', 200: 'Extra Light', 300: 'Light', 400: 'Regular', 500: 'Medium', 600: 'Semi Bold', 700: 'Bold', 800: 'Extra Bold', 900: 'Black' };
  const NAME_WEIGHTS = {
    thin: 100, hairline: 100, extralight: 200, ultralight: 200, light: 300,
    book: 400, regular: 400, normal: 400, roman: 400, medium: 500,
    semibold: 600, demibold: 600, bold: 700, extrabold: 800, ultrabold: 800,
    black: 900, heavy: 900
  };

  // What the page actually sets. Prefer the face's own name — "PP Neue Montreal
  // Medium" is more honest than a computed 500 — and fall back to the number.
  // Each label also carries the matchers that find it again in the page index.
  function stylesOf(members) {
    const seen = new Map();
    for (const f of members) {
      const tail = f.family.slice(baseFamily(f.family).length).replace(/[\s_-]+/g, ' ').trim();
      const words = tail.toLowerCase().replace(/\s+/g, '');
      const named = NAME_WEIGHTS[words.replace(/italic|oblique/g, '')];
      const tailItalic = /italic|oblique/.test(words);
      for (const st of f.styles) {
        const computed = parseInt(st.weight, 10) || 400;
        const weight = named || computed;
        const italic = st.italic || tailItalic;
        const label = (WEIGHT_NAMES[Math.round(weight / 100) * 100] || weight) + (italic ? ' Italic' : '');
        let rec = seen.get(label);
        if (!rec) seen.set(label, (rec = { label, weight, italic, match: [] }));
        // Match on what the page computes, not on the prettied-up label.
        const m = { f: f.family.toLowerCase(), w: computed, i: !!st.italic };
        if (!rec.match.some((x) => x.f === m.f && x.w === m.w && x.i === m.i)) rec.match.push(m);
      }
    }
    return [...seen.values()].sort((a, b) => a.weight - b.weight || a.italic - b.italic).slice(0, 8);
  }

  // Families, most-used first, with the weights in play underneath. Anything
  // more specific is a hover away.
  function typeList() {
    if (!DATA.fonts.inUse.length) return '<div class="note">No rendered text found.</div>';

    const groups = new Map();
    for (const f of DATA.fonts.inUse) {
      const name = baseFamily(f.family);
      const key = name.toLowerCase();
      const g = groups.get(key);
      if (g) { g.chars += f.chars; g.members.push(f); continue; }
      // Preview the group in its dominant face, which is the first one seen.
      groups.set(key, { key, name, face: f.family, chars: f.chars, wanted: f.wanted, members: [f] });
    }

    return '<div class="eyebrow sec">Fonts</div>' + [...groups.values()]
      .sort((a, b) => b.chars - a.chars)
      .map((g) => {
        const styles = stylesOf(g.members).map((st) =>
          `<span class="wt" data-m="${esc(JSON.stringify(st.match))}">${esc(st.label)}</span>`).join('');
        return `<div class="fam" data-key="${esc(g.key)}">` +
          `<span class="nm" style="font-family:${inFace(g.face)}">${esc(g.name)}</span>` +
          (g.wanted ? `<span class="warn" title="the page asked for ${esc(g.wanted)}">↩</span>` : '') +
          (styles ? `<span class="wts">${styles}</span>` : '') +
          '</div>';
      })
      .join('');
  }

  /* ------------------------------------------------------------ hover */

  const rectsOf = (node) => {
    const r = document.createRange();
    r.selectNodeContents(node);
    return [...r.getClientRects()].filter((x) => x.width > 0 && x.height > 0);
  };
  const hits = (rects, x, y) => rects.some((r) => x >= r.left - 1 && x <= r.right + 1 && y >= r.top - 1 && y <= r.bottom + 1);

  // Only ever reports text: the caret probe finds the glyph run under the
  // pointer, so containers, spacers, and padding never match.
  function textAt(x, y) {
    const el = document.elementFromPoint(x, y);
    if (!el || el === host) return null;

    let node = null;
    if (document.caretPositionFromPoint) {
      const pos = document.caretPositionFromPoint(x, y);
      node = pos && pos.offsetNode;
    } else if (document.caretRangeFromPoint) {
      const rng = document.caretRangeFromPoint(x, y);
      node = rng && rng.startContainer;
    }
    if (node && node.nodeType === 3 && node.nodeValue.trim() && node.parentElement) {
      const rects = rectsOf(node);
      if (hits(rects, x, y)) return { el: node.parentElement, rects };
    }

    for (const n of el.childNodes) {
      if (n.nodeType !== 3 || !n.nodeValue.trim()) continue;
      const rects = rectsOf(n);
      if (hits(rects, x, y)) return { el, rects };
    }
    return null;
  }

  function readout(el) {
    const cs = getComputedStyle(el);
    const r = resolve(cs.fontFamily);
    const sizePx = parseFloat(cs.fontSize);
    const lhPx = cs.lineHeight === 'normal' ? null : parseFloat(cs.lineHeight);
    const lsPx = cs.letterSpacing === 'normal' ? 0 : parseFloat(cs.letterSpacing);

    card.innerHTML =
      `<div class="fam2" style="font-family:${inFace(r.name)}">${esc(r.name)}</div>` +
      (r.wanted ? `<div class="warn2">↩ ${esc(r.wanted)} never loaded</div>` : '') +
      '<div class="grid">' +
      `<span class="k">Size</span><span class="v">${withPx(num(sizePx / ROOT_PX) + 'rem', sizePx)}</span>` +
      `<span class="k">Weight</span><span class="v">${cs.fontWeight}${cs.fontStyle !== 'normal' ? ' ' + cs.fontStyle : ''}</span>` +
      '<span class="k">Line height</span><span class="v">' +
        (lhPx ? num(lhPx / sizePx, 2) : 'normal') + '</span>' +
      '<span class="k">Tracking</span><span class="v">' +
        (lsPx ? withPx(num(lsPx / sizePx, 4) + 'em', lsPx) : '0') + '</span>' +
      `<span class="k">Color</span><span class="v"><span class="swi" style="background:${cs.color}"></span>${hexOf(cs.color)}</span>` +
      (cs.textTransform !== 'none' ? `<span class="k">Transform</span><span class="v">${cs.textTransform}</span>` : '') +
      '</div>';
  }

  function place(rects, x, y) {
    let l = Infinity, t = Infinity, rr = -Infinity, bb = -Infinity;
    for (const r of rects) { l = Math.min(l, r.left); t = Math.min(t, r.top); rr = Math.max(rr, r.right); bb = Math.max(bb, r.bottom); }
    hl.hidden = false;
    hl.style.left = (l - 2) + 'px';
    hl.style.top = (t - 2) + 'px';
    hl.style.width = (rr - l + 4) + 'px';
    hl.style.height = (bb - t + 4) + 'px';

    card.hidden = false;
    const cw = card.offsetWidth || 240;
    const ch = card.offsetHeight || 170;
    const panel = wrap.getBoundingClientRect();
    let cx = x + 18;
    let cy = y + 18;
    // Keep clear of the panel and the viewport edges.
    if (cx + cw > panel.left - 10 && cy < panel.bottom + 10) cx = x - cw - 18;
    if (cx + cw > innerWidth - 10) cx = x - cw - 18;
    if (cx < 10) cx = 10;
    if (cy + ch > innerHeight - 10) cy = Math.max(10, y - ch - 18);
    card.style.left = cx + 'px';
    card.style.top = cy + 'px';
  }

  let queued = null;
  function onMove(e) {
    if (queued) return;
    queued = requestAnimationFrame(() => {
      queued = null;
      const x = e.clientX;
      const y = e.clientY;
      if (document.elementFromPoint(x, y) === host) { hide(); return; }
      const found = textAt(x, y);
      if (!found) { hide(); return; }
      readout(found.el);
      place(found.rects, x, y);
    });
  }
  function hide() { hl.hidden = true; card.hidden = true; }

  /* ------------------------------------------------------------ show all */

  // Hovering a family in the panel lights up every place it's set on the page.
  const SKIP_TAGS = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'TITLE', 'OPTION']);
  let famIndex = null;

  function buildIndex() {
    const idx = new Map();
    if (!document.body) return idx;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
      acceptNode(n) {
        if (!n.nodeValue || !n.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
        const p = n.parentElement;
        if (!p || SKIP_TAGS.has(p.tagName)) return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    let n;
    let seen = 0;
    while ((n = walker.nextNode()) && seen < 5000) {
      const cs = getComputedStyle(n.parentElement);
      if (cs.display === 'none' || cs.visibility === 'hidden') continue;
      const face = resolve(cs.fontFamily).name;
      const key = baseFamily(face).toLowerCase();
      let arr = idx.get(key);
      if (!arr) idx.set(key, (arr = []));
      arr.push({ node: n, f: face.toLowerCase(), w: parseInt(cs.fontWeight, 10) || 400, i: cs.fontStyle !== 'normal' });
      seen++;
    }
    return idx;
  }

  // `match` narrows to one weight/style; without it the whole family lights up.
  function showAll(key, match) {
    if (!famIndex) famIndex = buildIndex();
    let hits = famIndex.get(key) || [];
    if (match && match.length) {
      hits = hits.filter((h) => match.some((m) => m.f === h.f && m.w === h.w && m.i === h.i));
    }
    const boxes = [];
    let onScreen = 0;
    // A zero viewport (background/hidden tab) must not read as "nothing visible".
    const vh = innerHeight || document.documentElement.clientHeight || 0;
    for (const hit of hits) {
      let visible = false;
      for (const r of rectsOf(hit.node)) {
        if (r.width < 1) continue;
        if (vh && (r.bottom < 0 || r.top > vh)) continue;
        visible = true;
        if (boxes.length < 400) {
          boxes.push(`<i style="left:${r.left - 1}px;top:${r.top - 1}px;width:${r.width + 2}px;height:${r.height + 2}px"></i>`);
        }
      }
      if (visible) onScreen++;
    }
    marks.innerHTML = boxes.join('');
    marks.hidden = false;

    // Without this, a match below the fold reads as "not used anywhere".
    tally.textContent = hits.length
      ? `${hits.length} ${hits.length === 1 ? 'use' : 'uses'}${onScreen < hits.length ? ` · ${onScreen} in view` : ''}`
      : 'not used on this page';
    tally.hidden = false;
  }

  function clearAll() {
    marks.hidden = true;
    marks.innerHTML = '';
    tally.hidden = true;
    for (const el of root.querySelectorAll('.wt.on')) el.classList.remove('on');
  }

  function onKey(e) {
    if (e.key === 'Escape' && open) { e.stopPropagation(); toggle(); }
  }

  function onScroll() { hide(); clearAll(); }

  /* ------------------------------------------------------------ wiring */

  root.addEventListener('click', (e) => {
    const btn = e.target.closest('button[data-act]');
    if (!btn) return;
    if (btn.dataset.act === 'close') toggle();
    else { famIndex = null; scan(); }
  });

  root.addEventListener('mouseover', (e) => {
    const fam = e.target.closest('.fam[data-key]');
    if (!fam) { if (!e.target.closest('.marks')) clearAll(); return; }
    // A weight label narrows the highlight; anywhere else on the row is the
    // whole family.
    const wt = e.target.closest('.wt[data-m]');
    for (const el of root.querySelectorAll('.wt.on')) el.classList.remove('on');
    if (wt) {
      wt.classList.add('on');
      let match = null;
      try { match = JSON.parse(wt.dataset.m); } catch (err) { match = null; }
      showAll(fam.dataset.key, match);
    } else {
      showAll(fam.dataset.key);
    }
  });
  wrap.addEventListener('mouseleave', clearAll);

  function toggle() {
    open = !open;
    host.style.display = open ? 'block' : 'none';
    if (open) {
      addEventListener('mousemove', onMove, true);
      addEventListener('scroll', onScroll, true);
      addEventListener('keydown', onKey, true);
      scan();
    } else {
      hide();
      clearAll();
      removeEventListener('mousemove', onMove, true);
      removeEventListener('scroll', onScroll, true);
      removeEventListener('keydown', onKey, true);
    }
    return open;
  }

  globalThis.__uraPanel = { toggle, get open() { return open; } };

  addEventListener('mousemove', onMove, true);
  addEventListener('scroll', onScroll, true);
  addEventListener('keydown', onKey, true);
  scan();
  return 'opened';
})();
