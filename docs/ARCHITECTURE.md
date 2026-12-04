# Architecture

## Source of truth

The Obsidian vault is the only knowledge source. GitHub stores reviewed versions and runs quality gates; Agent instruction files contain only a pointer into the vault.

```text
Global Agent instruction
        |
        v
     AGENTS.md ------> agent/kb-update-rules, agent/writing-rules, agent/practices, agent/tooling (on demand)
        |
        v
      now.md  --------> kb/<page> for anything needing detail
```

Startup reads exactly two files: `AGENTS.md` (rules) and `now.md` (current facts). `MOC.md` is the map, read only when the agent needs to know what exists. Everything else is reached through deterministic keyword retrieval.

## Three-layer separation

The v2 layout separates content by how often it is read, rather than by note format:

| Layer | Location | Read frequency |
| --- | --- | --- |
| Rules — how the agent should act | `AGENTS.md`, `agent/` | Every session (`AGENTS.md` only) |
| Facts — what the world currently looks like | `now.md`, `kb/`, `user.md`, `tasks/` | On demand, by keyword |
| History — what happened | `archive/` | Almost never; explicit opt-in (`-IncludeHistory`) |

`archive/` is frozen: no new files and no edits to retired records. It is excluded from the default retrieval corpus so historical configurations cannot override current procedures.

## Information placement

| Information | Location |
| --- | --- |
| Durable startup rules | `AGENTS.md` |
| Mandatory pre-write gate | `agent/kb-update-rules.md` |
| Writing and metadata conventions | `agent/writing-rules.md` |
| Working-method detail | `agent/practices.md` |
| Facts affecting the next session | `now.md` (one line + link, <= 200 chars) |
| Runbooks, project state, host facts, principles | `kb/` |
| Collaboration preferences | `user.md` |
| Unfinished work and open questions | `TODO.md` |
| Cross-session complex tasks | `tasks/` |
| Anything retired | `archive/` |

`kb/` is flat. Domains are expressed as filename prefixes (for example `infra-*`, `net-*`, `dev-*`, `principle-*`) rather than deep subdirectories, which keeps paths short and `rg` patterns simple.

## current-first

Every `status: active` + `sensitivity: sensitive` page in `kb/` must open with `## 当前状态与核验` carrying a verification date, current facts, and a live verification command. Dated incidents live at the bottom under a history section or in `archive/`. Any change to authentication, topology, version, port, or recovery order must refresh the top section in the same edit — appending a new dated entry while an old approach still occupies the "current" slot is a health-check failure (`current_authority_findings`).

## Quality model

Structure health and retrieval capability are measured independently and never combined into one number:

- `check-memory-health.ps1` — metadata, links, lifecycle, sensitive-page requirements, current-first ordering, per-entry length in `now.md`, task indexing, retrieval noise.
- `test-memory-retrieval.ps1` — 40 fixed cases across exact, paraphrase, knowledge-update, temporal, multi-hop, operational, and abstention categories.
- `test-repository-secrets.ps1` — rejects credential paths and common secret patterns before content reaches GitHub.

The `now.md` constraint is measured in characters per entry instead of total lines, preventing single oversized bullets from defeating the token budget while remaining readable.
