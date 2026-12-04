# Agent Integration

`scripts/install-agent-bridge.ps1` installs a small managed block that points each supported Agent to this vault's root `AGENTS.md`. Existing content is preserved and backed up before modification.

## Supported targets

| Agent | Global instruction file |
| --- | --- |
| Codex | `~/.codex/AGENTS.md` |
| Claude Code | `~/.claude/CLAUDE.md` |
| Gemini CLI | `~/.gemini/GEMINI.md` |
| OpenCode | `~/.config/opencode/AGENTS.md` |

Codex discovers global `AGENTS.md` from `CODEX_HOME` (normally `~/.codex`) and layers project files from the repository root toward the working directory. Gemini CLI uses the same hierarchy with `GEMINI.md`. Claude Code and OpenCode use their native global instruction locations while the managed block points to the shared vault.

## Install

```powershell
# Preview all writes
.\scripts\install-agent-bridge.ps1 -Agent All -WhatIf

# Install all supported bridges
.\scripts\install-agent-bridge.ps1 -Agent All

# Install selected bridges
.\scripts\install-agent-bridge.ps1 -Agent Codex,Claude
```

The installer is idempotent. Re-running it replaces only the block between:

```text
<!-- codex-memory-vault:start -->
<!-- codex-memory-vault:end -->
```

Use `-Uninstall` to remove that block without deleting any other rules.

## Verify

- Codex: start a new session and ask it to list the instruction sources it loaded.
- Claude Code: start a new session and ask it to identify the global memory file.
- Gemini CLI: run `/memory show` or `/memory reload`.
- OpenCode: start a new session and ask it to summarize the global instruction pointer.
