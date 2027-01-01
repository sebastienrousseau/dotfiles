# doc.dotfiles.io (ssg + Opensource)

The whole of `https://doc.dotfiles.io/` is built by
[ssg](https://github.com/sebastienrousseau/static-site-generator) with the
[Opensource](https://themes.static-site-generator.com/opensource/) theme:

- the documentation pages listed in `docs/_toc.yml`, in that order and
  grouped into its sections;
- the landing page, from the front matter of `docs/index.md`;
- the manual, from `docs/manual/_toc.yml`, published under `/manual/`.

```bash
make docs          # build into _build/site (needs ssg >= 0.0.63 and python3)
make docs-serve    # build, then serve at http://127.0.0.1:8000/
make manual-site   # the manual alone, into _build/site/manual
```

`.github/workflows/pages.yml` runs the same `tools/docs/build-site.sh` with a
pinned, SHA-256-verified ssg release and publishes `_build/site` as-is.

[PUBLISHING.md](PUBLISHING.md) says what a page needs before it is published,
and which of it the build checks.

## How it is put together

- `themes/opensource/` is vendored from
  [ssg-themes.github.io](https://github.com/sebastienrousseau/ssg-themes.github.io)
  at commit `d485e31` (Apache-2.0 OR MIT, see its two licence files), byte for
  byte. Never edit it: a change belongs in the theme's own repository.
- `layouts/` is ours. `tools/docs/site-layouts.py` lays it over a copy of the
  theme for each build:
  - `dot-colours.css`: the colours of a Beonux, Dusk and Porcelain, under the
    theme's names. `make colours` writes it from `lib/dot/colour/colours.toml`,
    and refuses a pair below 7:1;
  - `dot-docs.css`: the menu of almost 200 pages, and the terminal mark;
  - `doc.html`: a documentation page, with the menu, the contents, the
    breadcrumbs and the pager from front matter;
  - `docs-home.html`: the front page, in the parts of the theme's home page;
  - `favicon.ico`: the icon dotfiles.io serves. Pages link the SVG logo, but
    browsers and crawlers still request `/favicon.ico`.
- The words and addresses of the top bar and the footer are `CHROME` in
  `tools/docs/build-manual-site.py`.
- `tools/docs/build-manual-site.py` does what the template engine cannot
  (it has no loops): it reads the table of contents, writes one ssg content
  page per entry with the side navigation, contents list and pager in front
  matter, and rewrites links between pages to their published URLs (links
  into `docs/manual/` go to `/manual/`, anything else in the repository to
  GitHub). After the build it adds heading ids, drops ssg's injected
  `highlight.css` (its colours follow the OS scheme rather than the
  theme's toggle, so a light page on a dark OS got dark text on a dark block), and
  fails on any internal link or fragment that does not resolve, across the
  whole site.
- `tools/docs/finalize-site.py` runs that last step for the whole site, then
  copies `favicon.ico` to the root, removes the `sitemap.xml`,
  `news-sitemap.xml` and `robots.txt` ssg writes beside every page, writes
  `/sitemap.xml` from each page's canonical URL (ssg's own comes out
  empty), and fails if a sitemap URL or an hreflang alternate is not a page
  in the build.
- `tests/unit/docs/test_manual_site.sh` holds the palette to WCAG AAA in both
  schemes and requires ssg's quality gate to pass for the manual;
  `tests/unit/docs/test_site_build.sh` builds the whole site and checks the
  published pages, layouts, stylesheets, SRI hashes, CNAME, favicon and
  sitemap.

To pick up a newer Opensource, copy its `_layouts` and `theme.toml` over
`themes/opensource`, update the commit here, and run both tests.
