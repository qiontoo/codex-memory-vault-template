# Contributing

Changes to this memory vault should improve durable execution memory without turning the repository into a chat transcript archive.

## Change workflow

1. Read `AGENTS.md` and `now.md`; read `agent/kb-update-rules.md` before modifying any knowledge file.
2. Load only task-relevant notes, projects, or tasks.
3. Place current facts, procedures, principles, and unresolved work in their designated files.
4. Update frontmatter `updated` dates whenever content changes meaningfully.
5. Run `scripts/verify.ps1` and fix any findings before committing.
6. Review `git diff` for secrets, unrelated churn, and generated files.
7. Synchronize with `scripts/sync.ps1 -Message "type: concise description"`.

## Commit style

Use short imperative messages such as:

- `docs: update remote ssh runbook`
- `memory: record completed migration`
- `chore: tighten health checks`

Do not mix unrelated memory updates into one commit. Do not bypass a failed secret or retrieval check.
