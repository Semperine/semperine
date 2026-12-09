// Licensed under GPL-3.0. See LICENSE.
//
//  PageSession+Reader.swift
//  NookWeb
//
//  Reader: the page's article, set in one quiet column over the page. The script runs in its own
//  content world and draws inside a closed shadow root, so the page's scripts cannot reach it
//  and the page's styles do not apply to it. Nothing leaves the page: it is the same document,
//  re-set.
//

import Foundation
import WebKit

extension PageSession {
    static let readerWorld = WKContentWorld.world(name: "SemperineReader")

    /// Shows Reader, or takes it away when it is showing. A page with no article does nothing.
    public func toggleReader() {
        guard canTranslate, let webView else { return }
        Task { @MainActor in
            let result = try? await webView.evaluateJavaScript(Self.readerScript, contentWorld: Self.readerWorld)
            isReaderShown = (result as? Bool) == true
        }
    }

    /// Returns true when Reader is now showing, false when it was removed or nothing was found.
    private static let readerScript = #"""
    (function () {
        const HOST = 'semperine-reader';
        const existing = document.getElementById(HOST);
        if (existing) {
            existing.remove();
            document.documentElement.style.overflow = existing.dataset.overflow || '';
            return false;
        }

        // The element holding the most paragraph text is the article.
        const textOf = el => Array.from(el.querySelectorAll('p'))
            .reduce((n, p) => n + (p.closest('nav, aside, footer, header, form') ? 0 : p.innerText.trim().length), 0);
        let best = null, bestScore = 0;
        const candidates = document.querySelectorAll('article, main, [role="main"], [itemprop="articleBody"], section, div');
        for (const el of candidates) {
            const direct = Array.from(el.children).filter(c => c.tagName === 'P')
                .reduce((n, p) => n + p.innerText.trim().length, 0);
            // Paragraphs that are an element's own children count in full; deeper ones for less,
            // so the tightest wrapper around the text wins over the whole page.
            const score = direct + textOf(el) * (el.matches('article, [itemprop="articleBody"]') ? 0.5 : 0.15);
            if (score > bestScore) { best = el; bestScore = score; }
        }
        // An article cut into sections (Wikipedia, long reads): the winner is one section, and its
        // siblings of the same kind hold the rest. Step up while that is so.
        for (let i = 0; best && i < 3; i++) {
            const parent = best.parentElement;
            if (!parent || parent === document.body || parent === document.documentElement) break;
            const kin = Array.from(parent.children)
                .filter(c => c !== best && c.tagName === best.tagName && textOf(c) >= 200);
            if (!kin.length) break;
            best = parent;
        }
        if (!best || textOf(best) < 400) return false;

        const keep = new Set(['P', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'UL', 'OL', 'LI', 'BLOCKQUOTE', 'PRE', 'CODE',
            'IMG', 'FIGURE', 'FIGCAPTION', 'PICTURE', 'A', 'EM', 'STRONG', 'B', 'I', 'U', 'BR', 'HR', 'TABLE', 'THEAD',
            'TBODY', 'TR', 'TH', 'TD', 'SPAN', 'DIV', 'SECTION', 'ARTICLE', 'SUP', 'SUB', 'TIME', 'CITE', 'SMALL']);
        const dropped = 'script, style, noscript, nav, aside, footer, form, button, input, select, textarea, iframe, ' +
            'svg, video, audio, canvas, object, embed, dialog, [aria-hidden="true"], [hidden], [role="navigation"], ' +
            '[role="complementary"], [role="banner"]';

        function copy(node) {
            if (node.nodeType === Node.TEXT_NODE) return document.createTextNode(node.nodeValue);
            if (node.nodeType !== Node.ELEMENT_NODE || node.matches(dropped) || !keep.has(node.tagName)) return null;
            const style = getComputedStyle(node);
            if (style.display === 'none' || style.visibility === 'hidden') return null;
            const out = document.createElement(node.tagName);
            if (node.tagName === 'A') {
                const href = node.href || '';
                if (/^https?:/i.test(href)) out.href = href;
            } else if (node.tagName === 'IMG') {
                const src = node.currentSrc || node.src || '';
                if (!/^https?:/i.test(src) || node.naturalWidth && node.naturalWidth < 80) return null;
                out.src = src;
                out.alt = node.alt || '';
            } else if (node.tagName === 'TD' || node.tagName === 'TH') {
                if (node.colSpan > 1) out.colSpan = node.colSpan;
            }
            for (const child of node.childNodes) {
                const made = copy(child);
                if (made) out.appendChild(made);
            }
            const empty = !out.childNodes.length && !['IMG', 'BR', 'HR'].includes(out.tagName);
            return empty ? null : out;
        }

        const body = copy(best);
        if (!body) return false;

        const title = (document.querySelector('h1') || {}).innerText || document.title || '';
        const first = body.querySelector('h1');
        if (first && first.innerText.trim() === title.trim()) first.remove();

        const host = document.createElement('div');
        host.id = HOST;
        host.dataset.overflow = document.documentElement.style.overflow || '';
        host.style.cssText = 'all: initial; position: fixed; inset: 0; z-index: 2147483647;';
        const root = host.attachShadow({ mode: 'closed' });
        const sheet = document.createElement('style');
        sheet.textContent = `
            :host { color-scheme: light dark; }
            .page { position: absolute; inset: 0; overflow-y: auto; background: #fbfaf8; color: #1d1d1f;
                font: 19px/1.62 "New York", ui-serif, Georgia, serif; -webkit-font-smoothing: antialiased; }
            .column { max-width: 680px; margin: 0 auto; padding: 72px 28px 120px; }
            .site { font: 500 12px/1.4 -apple-system, system-ui, sans-serif; letter-spacing: .04em;
                text-transform: uppercase; color: #86868b; margin: 0 0 14px; }
            h1.title { font: 700 34px/1.18 "New York", ui-serif, Georgia, serif; margin: 0 0 32px; letter-spacing: -.01em; }
            h1, h2, h3, h4, h5, h6 { font-family: -apple-system, system-ui, sans-serif; line-height: 1.25; margin: 1.8em 0 .5em; }
            h2 { font-size: 24px; } h3 { font-size: 20px; } h4, h5, h6 { font-size: 17px; }
            p { margin: 0 0 1.1em; }
            a { color: inherit; text-decoration: underline; text-decoration-color: #b8b8bd; text-underline-offset: 3px; }
            img { max-width: 100%; height: auto; border-radius: 6px; margin: 1.2em 0; display: block; }
            figure { margin: 1.6em 0; } figcaption { font: 13px/1.45 -apple-system, system-ui, sans-serif; color: #86868b; }
            blockquote { margin: 1.4em 0; padding-left: 18px; border-left: 3px solid #d2d2d7; color: #515154; }
            pre, code { font: 14px/1.5 ui-monospace, SFMono-Regular, Menlo, monospace; }
            pre { background: rgba(0,0,0,.05); padding: 14px 16px; border-radius: 8px; overflow-x: auto; }
            ul, ol { padding-left: 1.3em; margin: 0 0 1.1em; } li { margin: .3em 0; }
            table { border-collapse: collapse; margin: 1.4em 0; font-size: 16px; }
            td, th { border-bottom: 1px solid #d2d2d7; padding: 6px 10px; text-align: left; }
            hr { border: 0; border-top: 1px solid #d2d2d7; margin: 2em 0; }
            @media (prefers-color-scheme: dark) {
                .page { background: #1c1c1e; color: #e8e8ed; }
                a { text-decoration-color: #5a5a5f; }
                blockquote { border-left-color: #48484a; color: #aeaeb2; }
                pre { background: rgba(255,255,255,.07); }
                td, th, hr { border-color: #3a3a3c; }
            }
        `;
        const page = document.createElement('div'); page.className = 'page';
        const column = document.createElement('div'); column.className = 'column';
        const site = document.createElement('p'); site.className = 'site'; site.textContent = location.hostname.replace(/^www\./, '');
        const heading = document.createElement('h1'); heading.className = 'title'; heading.textContent = title;
        column.append(site, heading, body);
        page.appendChild(column);
        root.append(sheet, page);
        document.documentElement.appendChild(host);
        document.documentElement.style.overflow = 'hidden';
        return true;
    })();
    """#
}
