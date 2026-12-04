# GitHub Sync

## Normal workflow

```powershell
Set-Location "$HOME\Obsidian\AgentMemory"
.\scripts\sync.ps1 -Message "memory: describe the update"
```

The script performs these steps in order:

1. Verify the vault and repository secret boundary.
2. Fetch and rebase the current branch onto its upstream using Git autostash.
3. Stage allowed changes.
4. Check the staged diff for whitespace errors and denied paths.
5. Commit with the supplied message.
6. Push to the configured upstream.

Use `-NoPush` to create a local commit without pushing. Use `-SkipVerify` only when diagnosing verification scripts; it is not an accepted normal synchronization path.

## First clone on another machine

```powershell
gh auth login
gh repo clone <your-username>/<your-memory-vault> "$HOME\Obsidian\AgentMemory"
Set-Location "$HOME\Obsidian\AgentMemory"
.\scripts\install-agent-bridge.ps1 -Agent All
.\scripts\install-obsidian-plugins.ps1
.\scripts\verify.ps1
```

## Conflict handling

The sync script stops on rebase or push conflicts. Resolve the files deliberately, run `scripts/verify.ps1` again, then continue with ordinary Git commands. It never force-pushes and never discards local changes.

## Public sharing

Keep your personal vault repository private. If you ever publish your structure or selected notes publicly, export them into a separate sanitized repository with a fresh Git history and run `scripts/verify.ps1` plus a full personal-identifier audit before pushing.
