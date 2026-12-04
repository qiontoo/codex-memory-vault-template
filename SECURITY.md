# Security Policy

## Repository visibility

This template repository is public and contains only synthetic examples and reusable governance rules. When you create your own personal memory vault from this template, set your repository visibility to **Private** before adding real hostnames, topologies, or operational notes.

## Never commit

- Passwords, tokens, cookies, API keys, OAuth payloads, private keys, or full credential blobs.
- `.env`, `.secrets/`, credential archives, raw account exports, or Obsidian plugin data that may embed secrets.
- `.omo/` execution evidence, recovery copies, local workspaces, caches, or generated maintenance reports.

Non-secret hostnames, paths, ports, counts, and current operational state may exist in a **private** vault when they are necessary for execution. They still require deliberate sanitization before any public export.

## Required checks

Run the repository gate before every push:

```powershell
.\scripts\verify.ps1
```

The gate checks denied paths, common credential patterns, Markdown health, retrieval isolation, and the fixed retrieval regression suite. GitHub Actions runs the same checks on pushes and pull requests.

## Incident response

If a credential is ever committed to your vault:

1. Revoke or rotate it immediately. Rewriting Git history is not a substitute for rotation.
2. Stop synchronization and identify every affected ref and clone.
3. Purge the value from current files and repository history before resuming pushes.
4. Record only a non-secret incident summary after remediation.
