// Nook Translate
// Runs in the NookTranslate world, main frame only, installed on first use by PageSession+Translate.
// Text nodes get ids; Swift translates them and writes back. Originals stay here for Show Original.
(function () {
    if (window.__nookTranslate) { return; }

    const SKIP = 'script, style, noscript, template, code, pre, kbd, samp, textarea, input, svg, math, '
        + '[contenteditable]:not([contenteditable="false"]), [translate="no"], .notranslate';
    const SAMPLE_LIMIT = 2048;
    const SAMPLE_NODES = 4000;
    const FLUSH_DELAY = 300;

    // Letters outside the Latin script: Japanese, Korean, Chinese, Cyrillic, Arabic, Thai and so on.
    const FOREIGN = /[^\p{Script=Latin}\P{L}]/u;
    // Attributes a person reads: a field's hint and a button's caption.
    const ATTRS = [['[placeholder]', 'placeholder'], ['input[type="button"][value], input[type="submit"][value]', 'value'],
        ['[title]', 'title'], ['img[alt], area[alt]', 'alt'], ['[aria-label]', 'aria-label']];
    // True while only text in another script is translated, on a page that is mostly readable already.
    let foreignOnly = false;

    let originals = new Map(); // id -> { node, text } or { element, attr, text }
    let tracked = new WeakSet();
    let seenAttrs = new WeakMap(); // element -> attribute names already taken
    let inner = new WeakSet();     // shadow roots and frame bodies already walked
    let applied = new WeakMap();   // text node -> the translation written into it
    let nextID = 0;
    let observer = null;
    let pendingRoots = [];
    let flushScheduled = false;

    function walk(root, visit) {
        if (root.nodeType === Node.TEXT_NODE) {
            if (!root.parentElement || root.parentElement.closest(SKIP)) { return; }
            visit(root);
            return;
        }
        if (root.nodeType === Node.ELEMENT_NODE) { if (root.closest(SKIP)) { return; } }
        else if (root.nodeType !== Node.DOCUMENT_FRAGMENT_NODE) { return; }
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_ELEMENT | NodeFilter.SHOW_TEXT, {
            acceptNode(node) {
                if (node.nodeType === Node.ELEMENT_NODE) {
                    return node.matches(SKIP) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_SKIP;
                }
                return NodeFilter.FILTER_ACCEPT;
            }
        });
        let node;
        while ((node = walker.nextNode())) {
            if (visit(node) === false) { return; }
        }
    }

    // Untracked text nodes under root, as { id, text } with surrounding whitespace removed.
    // Where a piece sits for the reader: p is 0 on screen, 1 further down or up the page, 2 hidden;
    // d is how far from the screen, so nearer text is translated sooner.
    function place(element) {
        if (!element || !element.checkVisibility({ visibilityProperty: true })) { return { p: 2, d: 0 }; }
        const rect = element.getBoundingClientRect();
        if (rect.width === 0 && rect.height === 0) { return { p: 2, d: 0 }; }
        if (rect.bottom >= 0 && rect.top <= window.innerHeight) { return { p: 0, d: Math.max(0, Math.round(rect.top)) }; }
        const d = rect.top > window.innerHeight ? rect.top - window.innerHeight : -rect.bottom;
        return { p: 1, d: Math.round(d) };
    }

    function wanted(trimmed) {
        if (!trimmed || !/\p{L}/u.test(trimmed)) { return false; }
        return !foreignOnly || FOREIGN.test(trimmed);
    }

    function collect(root) {
        const out = [];
        walk(root, (node) => {
            if (tracked.has(node)) { return; }
            const text = node.nodeValue;
            const trimmed = text.trim();
            if (!wanted(trimmed)) { return; }
            const id = String(nextID++);
            tracked.add(node);
            originals.set(id, { node: node, text: text });
            out.push(Object.assign({ id: id, text: trimmed }, place(node.parentElement)));
        });
        if (root.nodeType === Node.ELEMENT_NODE || root.nodeType === Node.DOCUMENT_FRAGMENT_NODE) {
            // Web components keep their text in a shadow root, and a frame from the same site is
            // its own document: neither is reached by walking the page.
            const hosts = root.nodeType === Node.ELEMENT_NODE ? [root, ...root.querySelectorAll('*')] : [...root.querySelectorAll('*')];
            for (const element of hosts) {
                if (element.shadowRoot && !inner.has(element.shadowRoot)) {
                    inner.add(element.shadowRoot);
                    watch(element.shadowRoot);
                    out.push(...collect(element.shadowRoot));
                } else if (element.tagName === 'IFRAME') {
                    let doc = null;
                    try { doc = element.contentDocument; } catch (error) { doc = null; }
                    if (doc && doc.body && !inner.has(doc.body)) {
                        inner.add(doc.body);
                        watch(doc.body);
                        out.push(...collect(doc.body));
                    }
                }
            }
        }
        if (root.nodeType === Node.ELEMENT_NODE || root.nodeType === Node.DOCUMENT_FRAGMENT_NODE) {
            for (const [selector, attr] of ATTRS) {
                const found = root.matches && root.matches(selector) ? [root] : [];
                found.push(...root.querySelectorAll(selector));
                for (const element of found) {
                    const key = attr + '\u0000';
                    if ((seenAttrs.get(element) || '').includes(key) || element.closest('[translate="no"], .notranslate')) { continue; }
                    const text = element.getAttribute(attr) || '';
                    if (!wanted(text.trim())) { continue; }
                    const id = String(nextID++);
                    seenAttrs.set(element, (seenAttrs.get(element) || '') + key);
                    originals.set(id, { element: element, attr: attr, text: text });
                    out.push(Object.assign({ id: id, text: text.trim() }, place(element)));
                }
            }
        }
        return out;
    }

    function flush() {
        flushScheduled = false;
        const roots = pendingRoots;
        pendingRoots = [];
        const nodes = [];
        for (const root of roots) {
            if (root.isConnected) { nodes.push(...collect(root)); }
        }
        if (nodes.length) {
            window.webkit.messageHandlers.nookTranslate.postMessage({ nodes: nodes });
        }
    }

    function noticed(records) {
        for (const record of records) {
            if (record.type === 'characterData') {
                const node = record.target;
                // The page wrote new text into a node already translated (a counter, a re-rendered
                // label): translate it again. The translation being written in is not a change.
                if (tracked.has(node) && applied.get(node) !== node.nodeValue) {
                    tracked.delete(node);
                    if (node.parentNode) { pendingRoots.push(node); }
                }
                continue;
            }
            for (const node of record.addedNodes) { pendingRoots.push(node); }
        }
        if (pendingRoots.length && !flushScheduled) {
            flushScheduled = true;
            setTimeout(flush, FLUSH_DELAY);
        }
    }

    function watch(root) {
        if (!observer) { return; }
        observer.observe(root, { childList: true, subtree: true, characterData: true });
    }

    function observe() {
        if (observer) { return; }
        observer = new MutationObserver(noticed);
        watch(document.body || document.documentElement);
    }

    window.__nookTranslate = {
        // About 2 KB of the text the page shows and its declared language, for detection. Hidden
        // menus and language pickers are left out: they are not what the reader sees.
        sample() {
            let text = '';
            let seen = 0;
            if (document.body) {
                walk(document.body, (node) => {
                    const trimmed = node.nodeValue.trim();
                    if (!trimmed) { return true; }
                    if (node.parentElement.checkVisibility({ visibilityProperty: true })) { text += trimmed + ' '; }
                    return text.length < SAMPLE_LIMIT && ++seen < SAMPLE_NODES;
                });
            }
            return { text: text.slice(0, SAMPLE_LIMIT), lang: document.documentElement.lang || '' };
        },

        // Up to 2 KB of the visible text written in another script, for a page that is mostly in
        // the reader's language but has foreign parts.
        foreign() {
            let text = '';
            let seen = 0;
            if (document.body) {
                walk(document.body, (node) => {
                    const trimmed = node.nodeValue.trim();
                    if (trimmed && FOREIGN.test(trimmed) && node.parentElement.checkVisibility({ visibilityProperty: true })) {
                        text += trimmed + ' ';
                    }
                    return text.length < SAMPLE_LIMIT && ++seen < SAMPLE_NODES * 4;
                });
            }
            return { text: text.slice(0, SAMPLE_LIMIT) };
        },

        // Starts translating: returns the text nodes not yet sent and watches for new ones.
        start(onlyForeign) {
            foreignOnly = onlyForeign === true;
            observe();
            return document.body ? collect(document.body) : [];
        },

        // pairs: [[id, translatedText]]. Keeps the original's leading and trailing whitespace.
        apply(pairs) {
            for (const [id, translated] of pairs) {
                const entry = originals.get(id);
                if (!entry) { continue; }
                if (entry.element) {
                    if (entry.element.isConnected) { entry.element.setAttribute(entry.attr, translated); }
                    continue;
                }
                if (!entry.node.isConnected) { continue; }
                const lead = entry.text.match(/^\s*/)[0];
                const trail = entry.text.match(/\s*$/)[0];
                applied.set(entry.node, lead + translated + trail);
                entry.node.nodeValue = lead + translated + trail;
            }
        },

        restore() {
            if (observer) { observer.disconnect(); observer = null; }
            pendingRoots = [];
            for (const entry of originals.values()) {
                if (entry.element) { entry.element.setAttribute(entry.attr, entry.text); } else { entry.node.nodeValue = entry.text; }
            }
            foreignOnly = false;
            originals = new Map();
            tracked = new WeakSet();
            seenAttrs = new WeakMap();
            inner = new WeakSet();
            applied = new WeakMap();
        }
    };
})();
