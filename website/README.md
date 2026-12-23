# The Moonswing website

The project's website: <https://miracle-wm-org.github.io/moonswing/>

Built with [Astro](https://astro.build) and [Starlight](https://starlight.astro.build),
Astro's documentation theme. It is a static site — the build produces plain HTML with a
client-side search index, and nothing runs at request time.

## Running it locally

Node 20 or newer, then from this directory:

```sh
npm install
npm run dev          # http://localhost:4321/moonswing/
```

The dev server hot-reloads on every edit under `src/`, and on edits to `CONFIG.md` after a
`npm run sync` (see below).

Other scripts:

```sh
npm run build        # static site into dist/
npm run preview      # serve dist/ exactly as it will be deployed
npm run check        # type-check content collections, frontmatter and links
npm run sync         # regenerate the parts taken from the repository
```

## What is generated, and what is written by hand

`npm run sync` — which `npm run dev` and `npm run build` both run first — writes everything
the site takes from the repository itself, so no fact about Moonswing is maintained in
two places:

| Generated | From |
|---|---|
| `src/content/docs/configuration/` | `../CONFIG.md`, split into pages |
| `public/favicon.svg`, `public/favicon.png` | `../assets/moonswing-mark.svg` |
| `src/assets/moonswing-banner.svg`, `public/og.png` | `../assets/moonswing-banner.svg` |
| `public/app-icons/` | each app's `../<app>/linux/icons/*.svg` |

All of it is gitignored. **Do not edit those files** — edit `CONFIG.md` or the SVGs in
`assets/` at the root of the repository, and re-run `npm run sync`.

Which `## ` sections of `CONFIG.md` land on which page is the `PAGES` table in
[`scripts/pages.mjs`](scripts/pages.mjs), which the Configuration sidebar is built from too.
Every heading must be claimed by exactly one page: a new section that no page claims fails the
build rather than quietly vanishing from the site. A `split` page — Modules — becomes a
directory instead, with each `### ` heading of its section a page of its own nested under it,
so a new module's `### ` heading in `CONFIG.md` is a new page with nothing else to change.
Links within `CONFIG.md` (`[…](#anchor)`) are rewritten to whichever page the anchor landed on.

Everything else — the landing page, `start/`, `privacy.md` and `terms.md` — is hand-written
Markdown under `src/content/docs/`. Architecture notes for contributors live in `CLAUDE.md`
at the repository root, not on the site.

## The landing page

`src/content/docs/index.mdx` is the page; its pieces are components. Starlight's own `Hero`,
`Search` and `SiteTitle` are overridden in `astro.config.mjs`:

| Component | What it is |
|---|---|
| `src/components/Hero.astro` | the full-window night sky: stars, the rising moon, the hills, and a screenshot |
| `src/components/landing/DemoVideo.astro` | the demo video under it, played only while on screen |
| `src/components/landing/Features.astro` | the feature list, each linking to its page |
| `src/components/landing/Apps.astro` | the apps, each with its screenshot |
| `src/components/landing/Footer.astro` | the quick links at the foot of the page, the privacy policy among them |
| `src/components/SiteTitle.astro` | the title, with the Docs and Configuration links beside it |
| `src/components/Search.astro` | Starlight's search, listing every page while the field is empty |

The screenshots and video are in `public/media/`, two of each: `-dark` shows Moonswing's
default theme and `-light` the Forest theme, and the page shows whichever matches the site's
theme. They are shot from the nightly snap running in miracle-wm by
[`tool/website_media/`](../tool/website_media/README.md) — **reshoot them whenever the
shell or an app looks different**, rather than editing them by hand.

## Deploying

`.github/workflows/website.yml` builds this directory and publishes it to GitHub Pages on
every push to `main` that touches the site, `CONFIG.md` or `assets/`. It needs **Settings →
Pages → Source: GitHub Actions** enabled on the repository once.

The site is configured for a project page at `/moonswing/`. Moving it to a custom domain
is `site` in [`astro.config.mjs`](astro.config.mjs) and `BASE` in
[`scripts/pages.mjs`](scripts/pages.mjs) (set it to `''`).
