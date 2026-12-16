# Website Standard

<!--
Website standard and per-site runbook. Global rules: see ~/Code/AGENTS.md
(section 14, "Websites"). Distilled from the bankingonquantum.com rollout
(2026-12-02), the first site moved to Workers static assets.

Placeholders, filled once per site in its docs/WEBSITE-RUNBOOK.md:
  {{SITE}}        human name of the site
  {{DOMAIN}}      apex domain, no scheme (example.com)
  {{REPO}}        owner/name of the repository that builds it
  {{WORKER}}      production Worker name; the preview is {{WORKER}}-preview
  {{OUTPUT_DIR}}  directory the deploy publishes (docs, public, dist)
  {{CONTACT}}     security contact URI (mailto: or https:)
  {{POLICY_URL}}  security policy page
  {{RETIRED}}     old paths that redirect, with their targets

Rules baked into this shape:
  - Keep every section and its order in the runbook. An item that does not
    apply stays, ticked, with "Not applicable: <reason>."
  - Every tick cites what was run and what it returned, dated ISO 8601.
  - A site is done when every check in section 7 passes on the live domain,
    not on a preview, and the search consoles report no open issue.
  - Never use the em dash character; use commas, colons or parentheses.
-->

One standard for every public website in the portfolio: how it is hosted,
how its Cloudflare zone is set, how it is built, what its pages must carry
for search engines, and how all of it is checked. Part 1 is the rule; part
2 is the runbook copied into each site's repository and ticked there.

---

## Part 1: The standard

### 1. Hosting and deploy

- Each site is served from Cloudflare Workers static assets, deployed by
  GitHub Actions with `wrangler` pinned to an exact version. GitHub Pages
  stays configured as the fallback origin until the Worker has served the
  site for one full release.
- Two Workers per site: `{{WORKER}}-preview` on `workers.dev`, deployed on
  every pull request, and `{{WORKER}}`, deployed from `main` only, bound to
  the route `{{DOMAIN}}/*` under `env.production`.
- `assets.not_found_handling` is `"404-page"`, so a missing path returns
  the root `404.html` with status 404, never a soft 200.
- `assets.html_handling` stays `"auto-trailing-slash"`: `/x` and
  `/x/index.html` reach `/x/`.
- The deploy token is scoped to that one account's Workers, created by the
  owner and stored as a repository secret. Agents never see its value.
- The deployed tree is byte-identical to the committed `{{OUTPUT_DIR}}`;
  the pull request records its SHA-256 (PR-TEMPLATE `## Checksums`).

### 2. Cloudflare zone

**DNS**

- DNSSEC on, with the DS record at the registrar (a validating resolver
  returns `AD`).
- The apex and `www` are proxied. Verification records (Bing, Google,
  Ahrefs) are DNS-only, since a proxied verification CNAME fails.
- A domain that sends no mail says so: SPF `v=spf1 -all`, DMARC
  `p=reject`, a null MX (`0 .`), and an empty DKIM wildcard
  (`*._domainkey` TXT `v=DKIM1; p=`).
- CAA lists only the certificate authorities Cloudflare uses.

**TLS**

- SSL mode Full (strict). Minimum TLS 1.2, TLS 1.3 on, Always Use HTTPS
  and Automatic HTTPS Rewrites on, Certificate Transparency monitoring on.
- HSTS: `max-age=31536000; includeSubDomains; preload`, and the domain
  submitted to the preload list once every subdomain serves HTTPS.

**Redirects** (Single Redirects, first match wins, all 301, query kept)

1. Retired paths in `{{RETIRED}}` to their replacement, ordered first.
   Match `/old`, `/old/` and `/old/index.html`.
2. `www` to apex in one hop, for both schemes: wildcard
   `http*://www.{{DOMAIN}}/*` to `https://{{DOMAIN}}/${2}`.
3. `/index.html` to its directory:
   `ends_with(http.request.uri.path, "/index.html")` to
   `concat("https://{{DOMAIN}}", substring(http.request.uri.path, 0, -10))`.
4. A missing trailing slash on a directory path:
   `not ends_with(http.request.uri.path, "/") and not
   http.request.uri.path contains "." and not
   starts_with(http.request.uri.path, "/cdn-cgi/")` to
   `concat("https://{{DOMAIN}}", http.request.uri.path, "/")`.

Rules 3 and 4 turn the Worker's 307s into one permanent 301, so search
engines consolidate on one URL. Rule 4 cannot tell a directory from a
missing page, so a missing path without an extension also takes one 301
to its slash form before the 404; search engines treat that as a 404.

**Headers, cache and security**

- One response-header rule sets the security headers for every response:
  `Content-Security-Policy` listing every third-party host the pages use,
  `X-Content-Type-Options: nosniff`, `Referrer-Policy:
  strict-origin-when-cross-origin`, `Permissions-Policy`, and
  `X-Frame-Options: DENY` or `frame-ancestors 'none'`. The zone is the
  only place that sets them: a generator's `_headers` file is not
  published.
- A cache rule gives fingerprinted assets a long edge and browser TTL;
  HTML stays revalidated.
- WAF managed ruleset on, plus a custom rule that blocks exploit scanners
  and methods other than `GET`, `HEAD` and `OPTIONS` (or `POST` to a form
  endpoint the site actually has).
- One rate-limit rule per IP, set loose enough that a crawler is never
  blocked; its log is read after the first week.
- Bot Fight Mode off and no AI-crawler block unless the owner decides
  otherwise, so search and answer engines can fetch the site. Email
  Obfuscation off (it rewrites HTML).
- `/.well-known/security.txt` (RFC 9116) with `Canonical`, `Contact:
  {{CONTACT}}`, `Expires` under one year ahead, `Policy: {{POLICY_URL}}`
  and `Preferred-Languages`; the root `security.txt` is the same file.

### 3. Build

- The generator is the latest release of `ssg`, installed by mise
  (`"cargo:ssg"` pinned in the mise config), never a copy on `PATH`. A
  generator upgrade is its own commit, with the rebuilt output.
- A post-build script owns every fix the generator does not make, so a
  rebuild never loses one. It runs from `make build` and is idempotent:
  running it twice gives the same tree.
- The post-build step removes outputs the site must not publish (a
  `_headers` file that contradicts the zone's CSP, a news sitemap on a site
  with no news articles, `.well-known` manifests pointing at endpoints that
  do not exist) and replaces any development host (`127.0.0.1`,
  `localhost`) with `https://{{DOMAIN}}` in HTML, feeds and JSON.
- Functions in the build scripts follow the complexity ceilings of
  `AGENTS.md`.

### 4. Pages and SEO

- **One URL per page.** The canonical tag, `og:url`, `hreflang`, the
  sitemap entry and every internal link use the directory form
  `https://{{DOMAIN}}/x/`. No internal link ends in `index.html`.
- **Title** 60 characters or fewer, unique per page. **Description** 110
  to 160 characters, unique per page.
- **One `h1`** per page; content headings start at `h2`.
- **Index control.** The 404 page, form thank-you pages and every retired
  path carry `<meta name="robots" content="noindex, follow">` and are left
  out of the sitemap.
- **Sitemap** lists every indexable page once, by its canonical URL;
  `robots.txt` allows all and names the sitemap.
- **Structured data** is valid JSON-LD for the page's real type
  (Organization, WebSite, Article, FAQPage only where the page is an FAQ).
- **`llms.txt`** lists the main pages by canonical URL.
- **Links.** Every external link returns 200 when the site is released;
  a moved source is replaced by its new URL and its label and dates are
  corrected to match it. Forms post to real endpoints.
- **Images** have `alt` text, width and height; social cards exist for the
  home page and each section.

### 5. Search consoles

- The site is verified, by DNS where possible, in Google Search Console,
  Bing Webmaster Tools and Ahrefs Webmaster Tools.
- Only `https://{{DOMAIN}}/sitemap.xml` is submitted; a sitemap the site
  no longer publishes is removed.
- After each release: request validation for every fixed issue, run an
  Ahrefs site audit, and record the counts in the runbook.

### 6. Release

- Site changes follow `AGENTS.md`: one `feat/v<next>` pull request into
  `main`, signed and signed-off commits, Conventional Commits subjects of
  50 characters or fewer, PR body per `PR-TEMPLATE.md`.
- The preview Worker is checked before the merge; the live domain is
  checked after it, with section 7.

### 7. Verification

Every check runs against the live domain after the deploy. Turn off any
redirect-following in your curl config for hop checks (`--max-redirs 0`).

| Check | Command | Pass |
| :--- | :--- | :--- |
| Apex serves | `curl -sI https://{{DOMAIN}}/` | `200`, HSTS and the security headers present |
| www, one hop | `curl -sI --max-redirs 0 http://www.{{DOMAIN}}/x/?q=1` | `301` to `https://{{DOMAIN}}/x/?q=1` |
| HTTP upgrades | `curl -sI --max-redirs 0 http://{{DOMAIN}}/` | `301` to `https://` |
| index.html | `curl -sI --max-redirs 0 https://{{DOMAIN}}/x/index.html` | `301` to `/x/` |
| Trailing slash | `curl -sI --max-redirs 0 https://{{DOMAIN}}/x` | `301` to `/x/` |
| Retired paths | `curl -sI --max-redirs 0 https://{{DOMAIN}}/old/` | `301` to the replacement |
| 404 | `curl -sL -o /dev/null -w '%{http_code} %{num_redirects}' https://{{DOMAIN}}/no-such-page` | `404` after at most one redirect (rule 4's 301), the site's own page |
| DNSSEC | `dig +dnssec {{DOMAIN}} @1.1.1.1` | `ad` flag set |
| Mail lockdown | `dig TXT {{DOMAIN}}`, `dig TXT _dmarc.{{DOMAIN}}`, `dig MX {{DOMAIN}}` | `-all`, `p=reject`, `0 .` |
| security.txt | `curl -s https://{{DOMAIN}}/.well-known/security.txt` | all five fields, `Expires` in the future |
| Sitemap | fetch every `<loc>` | each `200`, no redirect, no `noindex` |
| Deployed tree | compare the live files with `{{OUTPUT_DIR}}` | byte-identical |
| Consoles | Google, Bing, Ahrefs | no open error |

---

## Part 2: Per-site runbook

Copy this part to `docs/WEBSITE-RUNBOOK.md` in `{{REPO}}`, fill the
placeholders, and tick each line with its evidence.

```markdown
# {{SITE}} Website Runbook

Domain: {{DOMAIN}} · Repository: {{REPO}} · Worker: {{WORKER}}
Last verified: YYYY-MM-DD

## 1. Hosting and deploy
- [ ] wrangler config: preview and env.production, route {{DOMAIN}}/*
- [ ] not_found_handling 404-page; html_handling auto-trailing-slash
- [ ] Deploy workflow: preview on pull requests, production from main
- [ ] Deploy token created by the owner and stored as a secret
- [ ] GitHub Pages kept as fallback until one release has shipped

## 2. Cloudflare zone
- [ ] DNSSEC on, DS at registrar, AD returned
- [ ] Apex and www proxied; verification records DNS-only
- [ ] SPF -all, DMARC reject, null MX, empty DKIM (or real mail records)
- [ ] CAA
- [ ] Full (strict), TLS >= 1.2, TLS 1.3, Always HTTPS, HTTPS rewrites
- [ ] HSTS 12 months, includeSubDomains, preload; preload list submitted
- [ ] Redirect 1: retired paths ({{RETIRED}}), ordered first
- [ ] Redirect 2: www to apex, one hop, both schemes
- [ ] Redirect 3: /index.html to directory
- [ ] Redirect 4: trailing slash
- [ ] Security headers rule, CSP covering every third-party host
- [ ] Cache rule for fingerprinted assets
- [ ] WAF managed rules and the scanner/method block rule
- [ ] Rate limit, log read after one week
- [ ] Bot Fight Mode off, no AI-crawler block, Email Obfuscation off
- [ ] security.txt: Contact {{CONTACT}}, Policy {{POLICY_URL}}, Expires

## 3. Build
- [ ] ssg at the latest release, pinned in mise
- [ ] Post-build script idempotent; drops unpublished outputs
- [ ] No development host in the output

## 4. Pages and SEO
- [ ] Canonical, og:url, hreflang, sitemap and links use /x/
- [ ] Titles <= 60, descriptions 110 to 160, unique
- [ ] One h1 per page
- [ ] noindex on 404, thank-you and retired pages; not in the sitemap
- [ ] JSON-LD valid
- [ ] llms.txt
- [ ] Every external link 200; forms post to real endpoints
- [ ] Image alt, width and height; social cards

## 5. Search consoles
- [ ] Google Search Console verified; sitemap submitted; old ones removed
- [ ] Bing Webmaster Tools verified; sitemap submitted
- [ ] Ahrefs Webmaster Tools verified; site audit run
- [ ] Fixed issues sent for validation after the release

## 6. Release
- [ ] feat/v<next> pull request, preview checked, merged by the owner

## 7. Verification (live domain, after deploy)
- [ ] Every check in WEBSITE-STANDARD.md section 7 passes

## Log
- YYYY-MM-DD: what was checked or changed, with evidence
```
