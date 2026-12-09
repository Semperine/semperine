# Semperine website

A one-page static site for Semperine, built with [Astro](https://astro.build). It loads nothing from anywhere else: no analytics, no trackers, no cookies, no third-party fonts, no scripts. The Allo font and the orb icon are served from `public/`.

## Local commands

Run these from this `website/` folder (Node 22.23.4 or later):

```sh
npm install        # install Astro
npm run dev        # dev server at http://localhost:4321
npm run build      # build the static site into dist/
npm run preview    # serve dist/ at http://localhost:4321
```

## Cloudflare Pages

Create a Pages project connected to the repository, with these build settings:

| Setting                | Value           |
| ---------------------- | --------------- |
| Framework preset       | Astro (or None) |
| Root directory         | `website`       |
| Build command          | `npm run build` |
| Build output directory | `dist`          |

Choose the branch Cloudflare publishes from in the project's settings, and set Build watch paths to `website/*`, so a change elsewhere in the repository does not rebuild the site. A push to `testflight` also starts an Xcode Cloud build of the phone app.

## Domain

The site's address is `https://semperine.app` (bought 2026-12-08; `site` in `astro.config.mjs`). `semperine.app` is an apex domain, so Cloudflare Pages can serve it only if the domain is a zone on the same Cloudflare account as the Pages project, with its nameservers pointing to Cloudflare (Cloudflare's Pages custom domain docs). A CNAME at another registrar works only for a subdomain such as `www`.

- Bought through Cloudflare Registrar: the zone exists already. In the Pages project, open Custom domains and add `semperine.app`; Cloudflare adds the record.
- Bought elsewhere: in Cloudflare, add `semperine.app` as a site (the Free plan is enough), then at the registrar replace its nameservers with the two that Cloudflare shows. When Cloudflare reports the zone active, add the custom domain in the Pages project as above.

The `.app` domain works only over HTTPS, which Cloudflare Pages always serves. Pages takes files up to 25 MiB each, so a Mac app download is hosted elsewhere (a GitHub release of the public source repository) and the site links to it.

Astro needs Node 22.23.4 or later. The `.node-version` file in this folder asks Cloudflare for it; if a build fails on the Node version, set the environment variable `NODE_VERSION` to `22.23.5` in the project's settings.

`public/_headers` is copied into `dist/` and gives Cloudflare Pages a strict Content Security Policy, `Referrer-Policy: no-referrer` and a Permissions Policy. The page also carries the same policy in a meta tag.

## Files

- `src/pages/index.astro`: the page.
- `src/styles/global.css`: styles, colours and the `@font-face` rules.
- `public/fonts/`: Allo, under the SIL Open Font License (`Allo-OFL.txt`).
- `public/orb.webp`, `public/favicon.png`, `public/apple-touch-icon.png`: the app icon, resized from `SemperineiOS/logo.icon/Assets/Orb.png`.
