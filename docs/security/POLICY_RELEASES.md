---
render_with_liquid: false
---

# Policy Bundle Releases

Policy bundles are released as tracked governance artifacts.

They include:

- policy bundles
- model registry
- prompt registry
- agent profiles
- agent card
- MCP policy, registry, and lock
- A2A discovery metadata

## Local packaging

```bash
bash tools/release/package-policy-bundles.sh --version 2026.03
bash tools/release/package-policy-bundles.sh --json
```

## Release workflow

Use the `Policy Bundle Release` workflow.

Release controls:

- source ref must be signed
- governance JSON must validate with `jq`
- bundle archive gets a SHA-256 checksum
- the uploaded bundle archive gets GitHub provenance attestation

To check a downloaded bundle, in the directory with both files:

```bash
sha256sum --check policy-bundles-VERSION.sha256   # macOS: shasum -a 256 --check
gh attestation verify policy-bundles-VERSION.tar.gz --repo sebastienrousseau/dotfiles
```

Signed commits remain mandatory for any policy change.
