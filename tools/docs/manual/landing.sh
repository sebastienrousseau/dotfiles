#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by tools/docs/build-manual.sh; inherits set -euo pipefail.
# The manual's landing page, one function per part, for
# tools/docs/build-manual.sh to source: it sets the variables used here and
# defines size_of.

MANUAL_URL="https://sebastienrousseau.github.io/dotfiles/manual"

# landing_meta: title, description, Open Graph and Twitter card.
landing_meta() {
  cat <<HTML
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>The .dotfiles Manual — v$VERSION</title>
  <meta name="description" content="Declarative dotfiles for macOS, Linux, and WSL. Multi-shell by default, with sub-second startup, wallpaper-driven themes, and signed releases.">
  <meta name="author" content="Sebastien Rousseau">
  <meta name="keywords" content="dotfiles, chezmoi, workstation, multi-shell, fish, zsh, nushell, macOS, Linux, WSL, themes, secrets, attestation">

  <!-- Open Graph -->
  <meta property="og:type" content="website">
  <meta property="og:title" content="The .dotfiles Manual — v$VERSION">
  <meta property="og:description" content="Declarative dotfiles for macOS, Linux, and WSL. Multi-shell by default, with sub-second startup, wallpaper-driven themes, and signed releases.">
  <meta property="og:url" content="$MANUAL_URL/">
  <meta property="og:site_name" content=".dotfiles">
  <meta property="og:locale" content="en_US">

  <!-- Twitter Card -->
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="The .dotfiles Manual — v$VERSION">
  <meta name="twitter:description" content="Declarative dotfiles for macOS, Linux, and WSL. Multi-shell by default, with sub-second startup, wallpaper-driven themes, and signed releases.">

  <link rel="canonical" href="$MANUAL_URL/">
  <link rel="stylesheet" href="style.css">

HTML
}

# landing_article_data: JSON-LD for the manual as an article.
landing_article_data() {
  cat <<HTML
  <!-- FAQ JSON-LD for SGE / Perplexity / Gemini capture -->
  <script type="application/ld+json">
  {
    "@context": "https://schema.org",
    "@type": "TechArticle",
    "headline": "The .dotfiles Manual",
    "description": "Declarative dotfiles for macOS, Linux, and WSL — multi-shell, fast-startup, signed",
    "author": {"@type": "Person", "name": "Sebastien Rousseau", "url": "https://sebastienrousseau.com"},
    "datePublished": "$BUILD_DATE",
    "dateModified": "$BUILD_DATE",
    "version": "$VERSION",
    "license": ["https://opensource.org/licenses/Apache-2.0", "https://opensource.org/licenses/MIT"],
    "codeRepository": "$REPO_URL",
    "programmingLanguage": "Shell"
  }
  </script>
HTML
}

# landing_faq_data: JSON-LD for the questions people ask first.
landing_faq_data() {
  cat <<HTML
  <script type="application/ld+json">
  {
    "@context": "https://schema.org",
    "@type": "FAQPage",
    "mainEntity": [
      {
        "@type": "Question",
        "name": "What is .dotfiles?",
        "acceptedAnswer": {"@type": "Answer", "text": "Declarative, chezmoi-managed dotfiles for macOS, Linux, and WSL. Multi-shell by default (fish, zsh, nushell, PowerShell), with sub-second startup, wallpaper-driven themes, encrypted secrets, and signed releases."}
      },
      {
        "@type": "Question",
        "name": "How do I install .dotfiles?",
        "acceptedAnswer": {"@type": "Answer", "text": "Download the release-pinned installer, verify its published SHA256 as documented in the install guide, run it, then verify the workstation with 'dot doctor'."}
      },
      {
        "@type": "Question",
        "name": "What platforms are supported?",
        "acceptedAnswer": {"@type": "Answer", "text": "macOS 15+, Ubuntu/Debian, Arch/CachyOS, Fedora, openSUSE, WSL2. PowerShell 7.5+ for baseline parity on Windows."}
      },
      {
        "@type": "Question",
        "name": "How are terminal themes generated?",
        "acceptedAnswer": {"@type": "Answer", "text": "K-Means clustering in CIELAB color space extracts dominant colors from wallpaper images and generates WCAG AAA-compliant palettes — no hand-crafted themes."}
      },
      {
        "@type": "Question",
        "name": "How do I switch themes?",
        "acceptedAnswer": {"@type": "Answer", "text": "Run 'dot theme' for an interactive picker, 'dot theme <name>' to switch directly, or 'dot theme toggle' to swap dark/light."}
      },
      {
        "@type": "Question",
        "name": "How are secrets managed?",
        "acceptedAnswer": {"@type": "Answer", "text": "Age encryption for individual files and SOPS for YAML/JSON. Encrypted at rest in the repository, decrypted on 'dot apply' using the local private key."}
      }
    ]
  }
  </script>
HTML
}

# landing_hero: top bar, headline and the two main links.
landing_hero() {
  cat <<HTML
</head>
<body>
  <a href="#main" class="skip-link">Skip to main content</a>

  <nav class="site-nav" aria-label="Site">
    <div class="site-nav-inner">
      <a href="./" class="brand-link">dotfiles<span class="version-badge">v$VERSION</span></a>
      <ul class="site-nav-links">
        <li><a href="html/index.html">Manual</a></li>
        <li><a href="dotfiles.html">Single page</a></li>
        <li><a href="$REPO_URL">GitHub</a></li>
      </ul>
    </div>
  </nav>

  <main id="main" role="main">
    <section class="hero">
      <h1>Your Shell, Everywhere.</h1>
      <p class="tagline">$SUBTITLE — multi-shell by default, sub-second startup, wallpaper-driven themes, encrypted secrets, and signed releases.</p>
      <div class="hero-actions">
        <a class="btn" href="html/index.html">Read the Manual</a>
        <a class="btn btn-secondary" href="$REPO_URL">View on GitHub</a>
      </div>
    </section>

HTML
}

# landing_features: the four feature cards.
landing_features() {
  cat <<HTML
    <section class="features" aria-label="Key features">
      <div class="feature-card">
        <h3>Modern Core</h3>
        <p>Chezmoi-managed templates, mise-pinned toolchains, and a single <code>dot</code> CLI surface across fish, zsh, nushell, bash, and PowerShell.</p>
      </div>
      <div class="feature-card">
        <h3>Hardened Security</h3>
        <p>SLSA L3 provenance, signed releases, in-toto attestations, age + SOPS-encrypted secrets, and an OpenSSF Scorecard 10/10 baseline.</p>
      </div>
      <div class="feature-card">
        <h3>Infrastructure Approach</h3>
        <p>Self-healing apply, fleet-aware namespacing, drift detection, and reproducible environment manifests for every workstation.</p>
      </div>
      <div class="feature-card">
        <h3>Cross-Platform</h3>
        <p>First-class macOS, Ubuntu, Arch, Fedora, openSUSE, WSL2, and PowerShell 7.5+ support — the same UX everywhere.</p>
      </div>
    </section>

HTML
}

# landing_search: the search box, which search.js drives.
landing_search() {
  cat <<HTML
    <div class="search-widget" role="search">
      <label for="manual-search">Search the manual</label>
      <input type="search" id="manual-search" placeholder="Type at least 2 characters..." aria-label="Search the manual" autocomplete="off">
      <div id="manual-search-results" aria-live="polite"></div>
    </div>

HTML
}

# landing_formats: every format with its size; the PDF only where it was built.
landing_formats() {
  cat <<HTML
    <h2>Available formats</h2>
    <p>This manual is published from a single Markdown source in the following formats:</p>
    <ul class="formats">
      <li><a href="html/index.html">HTML</a> — one page per chapter, with search</li>
      <li><a href="dotfiles.html">HTML single page</a> <span class="size">$(size_of dotfiles.html)</span></li>
      <li><a href="html.tar.gz">HTML compressed (multi-page)</a> <span class="size">$(size_of html.tar.gz)</span></li>
      <li><a href="dotfiles.html.gz">HTML compressed (single page)</a> <span class="size">$(size_of dotfiles.html.gz)</span></li>
      <li><a href="dotfiles.epub">EPUB</a> <span class="size">$(size_of dotfiles.epub)</span></li>
HTML
  if [[ -f "$BUILD_DIR/dotfiles.pdf" ]]; then
    echo "      <li><a href=\"dotfiles.pdf\">PDF</a> <span class=\"size\">$(size_of dotfiles.pdf)</span></li>"
  fi
  cat <<HTML
      <li><a href="dotfiles.txt">ASCII text</a> <span class="size">$(size_of dotfiles.txt)</span></li>
      <li><a href="dotfiles.txt.gz">ASCII text compressed</a> <span class="size">$(size_of dotfiles.txt.gz)</span></li>
      <li><a href="dotfiles-md.tar.gz">Markdown source</a> <span class="size">$(size_of dotfiles-md.tar.gz)</span></li>
    </ul>

    <p>Integrity: <a href="SHA256SUMS">SHA256SUMS</a> · Version history: <a href="$REPO_URL/releases">GitHub Releases</a></p>

HTML
}

# landing_quick_start: install commands and the source links.
landing_quick_start() {
  cat <<HTML
    <h2>Quick start</h2>
    <pre><code># In this terminal, do step 1 (download and check) of the install guide first.
bash "\$installer_dir/dotfiles-install.sh"
dot doctor
dot help tour</code></pre>

    <h2>Source</h2>
    <p>Repository: <a href="$REPO_URL">sebastienrousseau/dotfiles</a> · License: <a href="$REPO_URL/blob/main/LICENSE-MIT">MIT</a> OR <a href="$REPO_URL/blob/main/LICENSE-APACHE">Apache-2.0</a></p>
HTML
}

# landing_footer: end of the page.
landing_footer() {
  cat <<HTML
  </main>

  <footer class="site-footer">
    <div class="footer-inner">
      <p>Generated $BUILD_DATE from <a href="dotfiles-md.tar.gz">docs/manual/</a> via <code>tools/docs/build-manual.sh</code>.
      Questions? <a href="$REPO_URL/issues">Open an issue</a> or <a href="$REPO_URL/discussions">start a discussion</a>.</p>
      <p>&copy; 2015–$(date +%Y) Sebastien Rousseau · <a href="$REPO_URL/blob/main/LICENSE-APACHE">Apache-2.0</a> OR <a href="$REPO_URL/blob/main/LICENSE-MIT">MIT</a></p>
    </div>
  </footer>

  <script src="search.js" defer></script>
</body>
</html>
HTML
}

# landing_page: the whole page.
landing_page() {
  landing_meta
  landing_article_data
  landing_faq_data
  landing_hero
  landing_features
  landing_search
  landing_formats
  landing_quick_start
  landing_footer
}
