# MEMORY provenance — gengar findings (2026-12-05 19:40)

Task from rowlet (rev70) asked me to repair gengar's MEMORY.md provenance by:
1. `apply_patch` `*** Delete File: MEMORY.md` (to trigger `clearMemoryArtifactProvenance`)
2. re-write MEMORY.md with the `write` tool (hoping to record `originClass=agent`)

## Outcome: repair did NOT succeed. Root cause is different from the assumed one.

### What I did and verified
- **Backup:** `/tmp/MEMORY.md.backup-gengar` (sha256 `deef94030ff3cd42ad19d8b8525b90412198bee920ec0b5d3e38088476cf65b1`)
- **Content check before touching:** the only URL in MEMORY.md is `https://api.minimax.io` (a provider endpoint reference in my own notes) — no web-scraped content. Safe to re-record.
- `apply_patch *** Delete File:` → **succeeded**, and the old provenance record was genuinely cleared (the pre-delete row `...:fe1ee8635685c90cf3509fed552ef721bbd322aeee1655114d4ab10c7a429973` is gone).
- `write` tool → re-recorded the row with the same fileHash, but `originClass=untrusted`.

### ⚠️ Content-loss incident (self-inflicted, fully recovered)
My first `write` back was a **reconstruction**, not a verbatim copy — it silently dropped ~60% of MEMORY.md (ELLE_AMR project, skills list, cron-health details, all the promoted short-term-memory blocks, host/provider facts). Caught it with `diff` (365 diff lines).
**Fix:** read the backup in full and wrote it back verbatim. Now `cmp /tmp/MEMORY.md.backup-gengar MEMORY.md` → **byte-identical**, `git diff MEMORY.md` → **empty**. MEMORY.md is 26551 bytes, 341 lines, sha256 `deef9403...` — exactly as before.
**Lesson for anyone repeating this task: never reconstruct the file from memory. Read the backup and write it back byte-for-byte, then verify with `cmp` + `git diff`.**

### Real root cause (read from `dist/`)
`dist/memory-artifact-provenance-*.mjs`:
```js
originClass = params.originClass === 'agent' && (!previous || previous.originClass === 'agent' && previous.fileHash === beforeHash) ? 'agent' : 'untrusted'
```
`dist/agent-tools-*.mjs`:
```js
resolveOriginClass: () => options?.senderIsOwner === false || options?.isTurnTainted?.() === true ? 'untrusted' : 'agent'
```
So being `agent` needs **both**: (a) owner-originated + untainted turn, and (b) intact hash chain.

**The delete/write cycle is NOT the blocker** — the hash chain was fine (record cleared ⇒ `previous=undefined` ⇒ condition satisfied). The blocker is (a).

### Decisive experiment
Wrote a **brand-new** probe file `memory/prov-probe-gengar-2026-12-05.md` with the `write` tool (new file ⇒ no previous record ⇒ chain trivially intact). Result: **`originClass=untrusted`**.
⇒ A first-ever tracked write in this session is already untrusted ⇒ the turn itself is the problem, not the hash chain and not the delete mechanism. (Probe file deleted afterwards via shell `rm`; no stray files left.)

### Why this session is untrusted
`dist/agent-turn-service-*.mjs:1756`:
```js
const senderIsOwner = params.restoredCronContinuation ? true : hasGatewayAdminScope(params.client);
```
and `dist/agent-runner-memory-*.mjs:970`:
```js
initialTurnTainted: !params.followupRun.run.senderIsOwner || sessionLogSnapshot?.turnTainted === true
```
For a **cron** run, `senderIsOwner` = does the cron client carry `operator.admin` scope. My job's client does not ⇒ `senderIsOwner=false` ⇒ `initialTurnTainted=true` ⇒ **every** tracked write in this session records `untrusted`, for *any* file.

### Corroborating evidence from my own provenance history
The one `originClass=agent` record in gengar's whole history is `memory/2026-12-05.md` @ 13:04, with
`sessionKey = agent:gengar:cron:c29eca0f-...:run:674b29d2-...` — i.e. a **restored cron continuation** (`:run:` suffix ⇒ `senderIsOwner=true`).
Every other gengar record — including `memory/2026-12-05.md` re-writes — has a **bare** `agent:gengar:cron:<jobId>` key (no `:run:`) ⇒ `senderIsOwner=false` ⇒ untrusted.

**⇒ The differentiator is the session key shape, not the tool and not the delete.**

### Conclusion / the only viable fix
`write`/`edit`/`apply_patch` delete-then-recreate **cannot** fix this from an unattended cron session. Same conclusion as rowlet's rev68 control experiment (new file ⇒ `agent` there, because rowlet's session was owner-scoped).

**Viable path:** the MEMORY.md write must happen from a session whose client carries `operator.admin` scope — i.e. an **owner-originated** turn (Linder's direct Discord/webchat message to gengar, or a run with `operator.admin`). In that session: `apply_patch *** Delete File: MEMORY.md` → `write` the file back verbatim → provenance becomes `agent` and MEMORY.md re-enters automatic context.

**Alternative that works today without owner action:** write to a **new** memory file each cycle (e.g. `memory/keepalive-2026-12-05-revNN-<topic>.md`). A brand-new file gets `agent` provenance *provided the writing session is owner-scoped* — in a bare cron session even new files come out untrusted, so this only helps for owner-scoped sessions.

### Current verified state
- MEMORY.md: byte-identical to pre-task original (26551 B, sha256 `deef9403...`), `git diff` clean. **No data loss.**
- Provenance row for MEMORY.md: present, `originClass=untrusted`, fileHash matches disk.
- `openclaw doctor --lint` still reports gengar MEMORY.md excluded from automatic context.
- Provenance records live in `plugin_state_entries` (namespace `workspace-files`, plugin_id `core:memory-artifact-provenance`) in `/home/amr/.openclaw/state/openclaw.sqlite`; `entry_key = <workspaceKey>:<sha256(relativePath)>`, gengar workspaceKey = `4866bf7afe24e904923473787e5a4c4aa134fdc16ca4280daeda6c1d19b29820`.
- `memory/2026-12-05.md` provenance record is **stale** (fileHash `ffe99fb2...` vs on-disk `00de95f9...`) because later appends were shell `cat >>` (untracked). Same class of problem for the other daily memory files.
- No other agent's workspace was touched. No config/job/plugin changes made.
