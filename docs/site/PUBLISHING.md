# Before a page is published

For every page of dotfiles.io and doc.dotfiles.io. The build checks what a
program can judge and stops on a fault (`tools/docs/check-pages.py`). The rest
is for whoever writes and reviews the page.

## For the writer

**Is it worth a page?**

- It has something of our own: a measurement, a test, a real example or a
  reason. It does not repeat what others have written.
- It answers its question in full, so nobody has to search again.
- No other page answers the same question. Extend that page instead.
- It belongs to a group in `docs/_toc.yml`.

**Can one read it?**

- The first paragraph gives the answer. It is also the description that a
  search result shows, so write it in 70 to 160 letters.
- Headings say what stands below them.
- Paragraphs have two to four sentences. Steps are numbered.
- The words are plain. A picture is there only when it explains something, on
  cloudcdn.pro, with a text for those who do not see it.

**Is it true?**

- Every command was run, and every number has a source or a measurement.
- A claim about a standard is in `docs/security/claims.toml`.
- Health, money and law are not our subjects. A page that touches them links to
  the authority.

**Do others lead to it?**

- Two or three related pages link to it, in words that say where they go.

## What the build checks

| Point | Rule |
|-------|------|
| Title | Its own, 10 to 65 letters |
| Description | Its own, 70 to 160 letters |
| Headings | One `h1`, and no level left out |
| Address | Small letters and hyphens; it is the canonical one |
| Search engines | Not hidden; in `sitemap.xml` |
| Author and dates | Shown under the title, from git |
| Structured data | Article, breadcrumbs, and questions where a page has them; it can be read |
| Images | A text, a width and a height |
| Links | Each internal one works, and none says only "here" |
| Paragraphs | At most five sentences |

`docs/site/known-pages.json` lists the older pages with long paragraphs or
capitals in their address. The list only shrinks:

```bash
DOCS_UPDATE=1 make docs
```

The addresses in capitals change together, when doc.dotfiles.io moves to a host
that can send the old addresses on.

## After it is published

These need the maintainer's Google account:

1. Inspect the address in Search Console, and ask for indexing if it is new.
2. See that `sitemap.xml` was read without a fault.
3. After three months, look at the page's clicks. A page at place 8 to 15 is
   worth another look at its title and its first paragraph.
