---
render_with_liquid: false
---

# How these pages are written and checked

Sebastien Rousseau maintains `.dotfiles` and is responsible for these pages.
AI tools help to write them, and programs check them against the code before
they are published.

## Who writes them

[Sebastien Rousseau](https://sebastienrousseau.com/about/) wrote `.dotfiles`,
runs it on his own computers and releases it. He is its only
[maintainer](MAINTAINERS.md). Corrections from readers are welcome: each page
has a link to its source and one to report a problem.

## What AI tools do

Much of the text and the code is drafted with AI coding tools, mainly Claude
Code. Since May 2026 the message of such a commit names the tool, on a line that
starts with `Assisted-by`; older ones may not. Each commit is signed by the maintainer, and only the maintainer
merges and releases.

## How a page is checked

| What | How |
|------|-----|
| Commands, options, settings and error ids | Their reference pages are generated from the code. A page that differs from the code stops the release |
| Links and headings | Each internal link, and each heading a link names, must exist |
| Claims about standards | Each has its evidence in [a public list](https://github.com/sebastienrousseau/dotfiles/blob/main/docs/security/claims.toml), and a check that the evidence still exists |
| Measurements | They come from the [benchmarks](BENCHMARKS.md), with the computer they ran on |
| Colours | Text has a contrast of 7:1 or more, in light and in dark |
| Structure | One title, headings in order, a description, an author and a date on each page |

A person has not tested every sentence. When a page is wrong, the code is
right: please [say so](https://github.com/sebastienrousseau/dotfiles/issues/new).

## When a page changes

The date under the title is the day of the last change to the page's source.
[The history](https://github.com/sebastienrousseau/dotfiles/commits/main/docs)
shows what changed and why.
