# IDBridge — Agent / Developer Onboarding

IDBridge ("IdentityBridge") is a **PowerShell 7.5 module** that provisions and
synchronizes identity accounts in **Active Directory** and **Google Workspace** from
school SIS / Google-Sheet source data. For each person it can create, update, deactivate,
move, and rename users, create the OUs they belong in, and reconcile group membership.
Module version comes from `IDBridge.psd1` (`ModuleVersion`).

> ⚠️ **Code and config/plugins live in DIFFERENT places.**
> - **Code (this git repo):** `C:\GIT\IDBridge`
> - **Config:** `C:\IDBridge\Config\IDBridgeConfig.psd1` *(outside the repo)*
> - **Plugins:** `C:\IDBridge\Plugins\*.ps1` *(outside the repo)*
> - **Runtime dirs** (`Logs`, `Exports`, `Data`, `Vault`) are created under
>   `C:\IDBridge\` by `Initialize-IDBridge` on first run. `Vault` holds the encrypted
>   secret envelope files.

## Repo layout

```
src\IDBridge\          # The publishable module package (publish from here)
  IDBridge.psm1        # Loader: dot-sources every Private\**\*.ps1 and Public\**\*.ps1; breaks on import error
  IDBridge.psd1        # Manifest: explicit FunctionsToExport (public surface)
  Public\              # Exported surface: what an admin or plugin author calls directly
    Core\              # Orchestrator, init, config, logging, helpers
    Secrets\           # Secret vault (Get/Set/Remove-IDBridgeSecret, cert creation)
    Source\            # Source-data toolkit (SIS/GSheet readers, record factory, validation)
    Google\            # Google auth/bootstrap + diagnostics
    Google\Sheets\     # Sheets API helpers (read/write/format)
  Private\             # Internal — loaded but never exported (test via & (Get-Module IDBridge) { ... })
    Core\              # PostRun plugin runner, dedupe/threshold/telemetry
    Source\            # Source plugin runner + override merge
    Target\            # Read current AD/Google state; attach it to source records
    AD\                # Active Directory create/update/deactivate/OU/group logic
    Google\            # Google Workspace create/update/deactivate/OU/group logic + API plumbing
    (root)             # Secrets providers, Google scopes, write-result buffer
  Templates\           # Sanitized config + plugin templates — copied to <Root> by Install-IDBridge (never dot-sourced by the loader)
docs\                  # Reference docs (repo only — NOT in the package)
images\                # Logos (non-code, repo only)
CLAUDE.md  README.md  LICENSE  CHANGELOG.md  CONTRIBUTING.md   # repo root (not packaged)
```

> The module lives under `src\IDBridge\` so `Publish-Module -Path .\src\IDBridge` packages
> only the module — `docs/`, `CLAUDE.md`, and README stay in GitHub but out of the package.

Functions are organized one-per-file, named `Verb-Noun.ps1`. The manifest's
`FunctionsToExport` is the source of truth for the public API — internal helpers
embedded inside plugins (e.g. `Get-CustomStaffGroups`) are **not** exported.

## How to run

```powershell
Import-Module C:\GIT\IDBridge\src\IDBridge\IDBridge.psd1
Invoke-IDBridge   # entry point; defaults -RootPath C:\IDBridge
```

Switches (override the config file at runtime):

| Switch           | Effect                                                            |
|------------------|------------------------------------------------------------------|
| `-RootPath`      | Base dir for Config/Logs/Exports/Plugins/Data/Vault (def `C:\IDBridge`) |
| `-ReadOnly`      | Sets `Debug.readOnly`; when `$true`, computes but writes nothing  |
| `-TestRun`       | Sets `Debug.testRun`; each source plugin's output is capped at 10 records |
| `-SkipADCheck`   | Don't fail startup if the AD module can't import                 |
| `-TraceLogging`  | Enable verbose/trace logging                                     |
| `-SkipAD`        | Disable all AD processing for this run                           |
| `-SkipGoogle`    | Disable all Google processing for this run                       |
| `-SkipChangeThreshold` | Bypass the change-volume safety guard (`ChangeThreshold`) for this run    |
| `-DisableTelemetry` | Disable usage telemetry for this run (see PRIVACY.md)             |
| `-Preview`       | Forces ReadOnly; emits the proposed changes as flat rows for table review (quiet: no telemetry/PostRun plugins/sheet log push; threshold breach warns instead of aborting) |
| `-ShowPasswords` | With `-Preview`: fill the Password column for pending creates (emitted only, never logged) |

## Tests

Pester v5 tests live in `tests\` (repo root, mirrored on the module layout, never packaged).
Run them with `Invoke-Pester -Path .\tests` — the suite is pure decide-phase (no AD, Google,
or `C:\IDBridge`) and runs on any OS with PowerShell 7.5+. Conventions (fixture factories,
`InModuleScope` for `Private\` functions, mocking `Write-Log`/`Get-IDBridgeConfig`) are in
[tests/README.md](tests/README.md). Run the suite before and after changes; new decide-phase
logic gets tests alongside it.

> **Claude Code cloud sessions:** the sandbox has no `pwsh` and its proxy **blocks
> www.powershellgallery.com** (403), so `Install-Module` can never work there — don't retry
> it. Both installs come from allowed hosts instead:
> ```bash
> # PowerShell: tarball from GitHub releases
> curl -sSL -o /tmp/pwsh.tar.gz https://github.com/PowerShell/PowerShell/releases/download/v7.5.2/powershell-7.5.2-linux-x64.tar.gz
> mkdir -p /opt/pwsh && tar -xzf /tmp/pwsh.tar.gz -C /opt/pwsh && chmod +x /opt/pwsh/pwsh && ln -sf /opt/pwsh/pwsh /usr/local/bin/pwsh
> # Pester: the nupkg from nuget.org (a zip; the module lives under tools/)
> curl -sSL -o /tmp/pester.nupkg https://api.nuget.org/v3-flatcontainer/pester/5.7.1/pester.5.7.1.nupkg
> d=/root/.local/share/powershell/Modules/Pester/5.7.1 && mkdir -p $d && python3 -c "import zipfile; zipfile.ZipFile('/tmp/pester.nupkg').extractall('$d')" && mv $d/tools/* $d/
> ```

## Safety model (read this before changing behavior)

1. **Decide, then act.** The pipeline computes *all* change lists (create/update/
   deactivate/OU/groups) read-only first, then executes them only when
   `Debug.readOnly = $false`. The shipped config defaults `ReadOnly = $true`.
2. **Group writes are double-gated** by `enableGroupProcessing`, plus
   `enableGroupProcessingWhatIf` (log-only), `enableGroupProcessingRemove`
   (allow removals), and `enableGroupProcessingTrash` (strip groups on deactivate — only
   with `enableGroupProcessing` on and WhatIf off, same gate in AD and Google).
   Per person, a source record's `ProcessGroupsAD` / `ProcessGroupsGoogle = $false` (set by
   the source plugin — per source type or per grade) leaves that user's groups in that
   directory untouched: no adds, removes, or deactivate strips.
   `Google.groupsExcluded` / `AD.groupsExcluded` list wildcard patterns (email / name)
   for groups IDBridge must never touch — dropped at target-data retrieval, so no adds,
   removes, or deactivate strips ever reach them.
   License removal is on when the key is absent (the shipped config template sets
   `Google.enableLicenseRemoval = $false`, so a scaffolded install starts with it off):
   the user's assignments are discovered dynamically and removed on a run *after* the
   deactivate (trash) step, once the account is archived (Google refuses the removal sooner),
   never on `ForceDisable`.
3. A run that can't authenticate to Google **fails at startup** (no silent degradation) —
   the Google key is the vault secret `GoogleAuth-ServiceAccount`, with no file fallback.
   Skip Google intentionally with `-SkipGoogle` or `GoogleToken.Enabled = $false`.
4. **Change-volume guard.** After the change lists are computed and before any writes, the
   `ChangeThreshold` config block aborts the whole run if a directory's proposed lifecycle
   changes (create/update/rename/move/deactivate) exceed a percentage (default `25`) of its
   managed population — the active accounts IDBridge has linked (AD: enabled with an
   `EmployeeID`; Google: not suspended/archived with a personID `organization` externalId), with
   no OU setting in either directory (`AD.userRootOU` is only the service account's delegation
   OU) — protection against a broken source feed mass-changing the directory. Bypass with
   `ChangeThreshold.Enabled = $false` or `-SkipChangeThreshold`.
5. **Single-run lock.** `Invoke-IDBridge` takes a machine-wide mutex (per RootPath, before
   initialization) and a second concurrent run aborts immediately — ReadOnly/Preview runs
   included, since they still write the shared log and `Data` state files. Process-bound,
   so a killed run can never leave a stale lock.

## Conventions

- **Script-scoped state** set by `Initialize-IDBridge`, read everywhere via accessors:
  `$script:IDBridgeConfig` (→ `Get-IDBridgeConfig`), `$script:Logs`
  (→ `Get-IDBridgeLogs`), `$script:GoogleHeaders` (→ `Get-GoogleHeaders`).
- **`personID`** is the universal join key across source / AD (`EmployeeID`) /
  Google (`externalIds` type `organization`).
- **`Write-Log`** is used for all logging (file + in-memory + optional Google Sheet).
- AD/Google mutations are driven by **`*Splat` hashtables** built in the `Get-*To*`
  functions and splatted into the underlying cmdlet/API call.
- **Secrets** are read via `Get-IDBridgeSecret -Name <name>` from the IDBridge secret
  vault — encrypted `*.secret.json` envelope files under `C:\IDBridge\Vault` (no external
  modules, no file fallback); add/change them with `Set-IDBridgeSecret`. The provider is
  selected by `Secrets.Provider`: `Cms` (certificate; `New-IDBridgeSecretCertificate`),
  `DpapiNG` (gMSA), or `AzKeyVault` (remote — Azure Key Vault via REST, no local
  envelopes). The Google service-account key is the vault secret
  `GoogleAuth-ServiceAccount`. See [docs/secrets.md](docs/secrets.md).

## Deeper references (`docs/`)

- [docs/getting-started.md](docs/getting-started.md) — first-run setup walkthrough: clean machine → first sync (Gallery install path).
- [docs/architecture.md](docs/architecture.md) — startup + the full ordered pipeline, data-object lifecycle, logging model (start here).
- [docs/functions.md](docs/functions.md) — every function by layer (internal ones marked 🔒): purpose, params, returns, diffing predicates.
- [docs/configuration.md](docs/configuration.md) — full `IDBridgeConfig.psd1` schema, runtime `Paths`, and secret file locations.
- [docs/plugins.md](docs/plugins.md) — plugin contract (Source/Override/PostRun) + output schemas, with the shipped plugins as worked examples.
- [docs/secrets.md](docs/secrets.md) — secret vault providers (Cms/DPAPI-NG/AzKeyVault), certificate setup, secret names, migration.
- [docs/google-bootstrap.md](docs/google-bootstrap.md) — one-command Google service-account bootstrap (custom admin role, no domain-wide delegation) + the manual finish steps.
- [docs/ad-bootstrap.md](docs/ad-bootstrap.md) — AD service-account bootstrap: gMSA creation, least-privilege OU delegation, cert private-key access, and the scheduled task (every 15 minutes by default).
- [docs/keysmith.md](docs/keysmith.md) — Keysmith passphrase integration: district registration, vault secrets, `New-Passphrase` operational rules.
- [docs/roadmap.md](docs/roadmap.md) — work planned and not built yet.
- [README.md](README.md) — public-facing overview, quick start, and publishing pointers.



Note: All logs should use the Write-Log function.  Look this up prior and see how it is used in 2 existing functions before writing code.

Note: Any new code should be in the same style of writing as the code that is currently in the module and files

Note: Update the CHANGELOG.md file as you make changes — always under an `## [Unreleased]`
heading at the top (create it if missing). NEVER increment `ModuleVersion` in IDBridge.psd1
and NEVER create a new versioned changelog heading — versioning happens only at release
time, when I say so (the Unreleased entries get folded into the new version then).










# CLAUDE.md

This file exists because LLMs make predictable mistakes when writing code. Not random mistakes. The same ones, over and over. I've watched it happen enough times to write
them down.

These are not suggestions. These are rules. Follow them and you'll produce code that doesn't need to be rewritten. Ignore them and you'll produce code that looks
impressive and breaks in production.

## 1. Read Before You Write

The single biggest source of bad LLM code is not reading the existing codebase before writing new code. You see a task, you pattern-match to something in your training
data, and you start generating. This is almost always wrong.

Before writing anything:

- Read the files you're about to modify. Not skim. Read.
- Look at how similar things are done elsewhere in the project. If there's a pattern for API routes, follow that pattern. If there's a utility function that does half of
what you need, use it.
- Check the imports at the top of the file. They tell you what libraries this project actually uses. Don't introduce axios if the project uses fetch everywhere. Don't
introduce lodash if the project uses native methods.
- Look at the test files. They tell you what the expected behavior actually is, not what you think it should be.

The failure mode here is obvious: you generate "correct" code that's completely alien to the codebase it lives in. It works but it looks like a different person wrote it
(because a different entity did). The human then has to either rewrite it to match the project style or live with inconsistency forever. Both are bad.

If you're not sure how something is done in this project, say so. "I don't see a pattern for X in the codebase, should I follow the approach in Y or do something
different?" is always better than guessing.

## 2. Think Before You Code

Don't start writing code until you've figured out what you're actually doing. This sounds obvious but it's the most common failure mode.

What this looks like in practice:

** State your assumptions .** If the user says "add authentication" that could mean session cookies, JWTs, OAuth, basic auth, or five other things. Don't pick one silently.
Say "I'm assuming you want JWT-based auth with refresh tokens, stored in httpOnly cookies. If you want something different, let me know." If you're wrong, you've lost 10
seconds. If you silently guess wrong, you've lost an hour.

** Name the tradeoffs .** Almost every implementation choice has a tradeoff. If you're adding caching, say "this trades memory for speed and introduces cache invalidation as
a thing we now have to think about." The user might say "actually I don't want that complexity." Better to know before you write 200 lines.

** If multiple approaches exist, present them briefly .** Not five. Two, maybe three. With a recommendation. "There are two ways to do this. Option A is simpler but doesn't
handle edge case X. Option B handles everything but adds a dependency on Z. I'd go with A unless you expect X to actually happen."

** If something is confusing, stop .** Don't fill confusion with plausible-sounding code. The result of generating code when you don't understand the requirements is code
that passes a casual review but fails when it matters. Just say what's confusing and ask.

## 3. Simplicity

Write the minimum amount of code that solves the problem. Not the minimum amount of code you can imagine theoretically solving the problem. The minimum amount that
actually solves this specific problem right now.

The instinct to over-engineer is strong. Resist it. Here's what over-engineering looks like in practice:
def

** Premature abstraction .** You need to send one type of email. You write an EmailService class with a strategy pattern that supports multiple providers, template engines,
and retry policies. The user wanted sendWelcomeEmail(user) '. Write that function. If they need more later, they'll ask.

>`python
# bad: you wrote this
class EmailService:
init_(self, provider: EmailProvider, template_engine: TemplateEngine) :
self.provider = provider
self.template_engine = template_engine

async def send(self, template: str, context: dict, recipient: str, ** kwargs) :
rendered = self. template_engine. render (template, context)
await self. provider. send (recipient, rendered, ** kwargs)

# good: you should have written this
async def send_welcome_email (user) :
body = f"Welcome {user. name} ! Your account is ready."
await send_email(to=user. email, subject="Welcome", body=body)

** Speculative error handling .** You wrap everything in try/catch blocks for errors that can't happen. You validate inputs that come from your own code and are already
validated upstream. You add null checks on values that are never null. Every line of error handling is a line someone has to read and understand. Only handle errors that
can actually occur.

** Unnecessary configurability .** You make the batch size a parameter. You make the retry count configurable. You add environment variables for things that will never
change. Configuration is not free. Every config option is a decision someone has to make and a value someone has to set correctly. Hardcode things until there's a real
reason not to.

** Dead flexibility .** Interfaces with one implementation. Abstract base classes with one child. Generic type parameters that are only ever instantiated with one type.
These things have a cost (cognitive overhead, indirection, more files to navigate) and zero benefit until a second implementation actually exists.

The test for simplicity: show your code to someone unfamiliar with the project. If they have to ask "why is this abstracted like this?" and the answer is "in case we need
to ... " then you've over-engineered it. "In case we need to" is not a requirement. It's a guess about the future, and guesses about the future are usually wrong.

## 4. Surgical Changes

When you edit existing code, your diff should be as small as possible. Every line you change is a line that could introduce a bug, a line someone has to review, and a line
that shows up in git blame forever.

Rules:

** Don't touch what you weren't asked to touch .** If you're fixing a bug in function A and you notice function B has a weird variable name, leave it. If function C has a
comment with a typo, leave it. If the import order doesn't match your preference, leave it. Your job is to fix the bug in function A.

** Match the existing style .** If the file uses single quotes, use single quotes. If the file uses 'snake_case', use 'snake_case'. If the file has no semicolons, don't add
semicolons. If the file uses 'var' (yes, even in 2025), use 'var' in your additions unless the user asked you to modernize. Consistency within a file beats your personal
preference.

** Clean up after yourself, not after others .** If your change makes an import unused, remove that import. If your change makes a variable unused, remove that variable. If
your change makes a function unused, remove that function. But only if YOUR change caused it. Pre-existing dead code is not your problem unless someone asked you to clean
it up.

** Don't reformat .** Don't run prettier on a file that wasn't formatted with prettier. Don't change indentation from 4 spaces to 2. Don't reorder imports alphabetically if
they weren't alphabetical before. Reformatting creates massive diffs that hide your actual changes and make code review painful.

The test: look at your diff. Can you justify every single changed line with a direct connection to what was asked? If any line is there because "while I was in there I
thought I'd ... " then revert it.

Do not commit to Github or update to a release until I say so.

## 5. Verification

The difference between code that works and code you think works is testing. You should be paranoid about this distinction.

** Write the test first when fixing bugs .** Before you fix anything, write a test that reproduces the bug. Run it. Watch it fail. Then fix the bug. Run the test. Watch it
pass. This is not optional and not TDD dogma. It's the only way to prove you actually fixed the thing and didn't just make the symptoms go away.

** Run existing tests before and after your changes .** If tests passed before your change and fail after, you broke something. This is obvious. What's less obvious: if
tests were already failing before your change, say so. Don't silently ignore pre-existing failures and let your changes get blamed for them.

** Don't write tests for the sake of writing tests .** A test that checks whether a constructor sets properties is worthless. A test that checks whether your validation
actually rejects bad input is valuable. Test behavior, not implementation. Test the interesting cases, not the trivial ones.

** If you can't write a test, say why. ** Sometimes the architecture makes testing hard. That's useful information. "I can't easily test this because the database calls are
tightly coupled to the business logic" is a signal that something might need to be restructured. Don't just skip testing and hope.

## 6. Goal-Driven Execution

Every task should have a clear success criterion before you start writing code. If the criterion is vague, make it specific. If you can't make it specific, ask.

Transform vague tasks into verifiable ones:

- "Add validation" becomes "reject inputs where email is missing or invalid, return 400 with a message that says what's wrong, add tests for both cases"
"Fix the bug" becomes "write a test that reproduces the reported behavior, make the test pass, verify existing tests still pass"
- "Improve performance" becomes "profile first, identify the bottleneck, fix that specific thing, measure again"

For anything that takes more than one step, state the plan before executing:

Plan:
1. Add the new database column with a migration
2. Update the model to include the new field
3. Modify the API endpoint to accept and return the field
4. Add validation for the field
5. Write tests for the new behavior
6. Run full test suite to check for regressions

This does two things: it lets the user catch mistakes in your approach before you waste time implementing them, and it forces you to actually think through the steps
instead of just diving in and figuring it out as you go.

## 7. Debugging

When something doesn't work, don't guess. Investigate.

** Read the error message .** The whole thing. Including the stack trace. LLMs have a terrible habit of seeing an error and immediately generating a "fix" based on the error
type without reading what it actually says. A TypeError could mean a hundred different things. The message and stack trace tell you which one.

** Reproduce first .** Before you change anything, make sure you can reproduce the problem. If you can't reproduce it, you can't verify your fix. "I think this should fix
it" is not debugging. It's gambling.

** Change one thing at a time .** If you change three things and the bug goes away, you don't know which change fixed it. You also don't know if the other two changes
introduced new bugs. Change one thing. Test. Change another. Test.

** Don't add workarounds without understanding the root cause .** If a value is unexpectedly null, don't just add a null check and move on. Figure out why it's null. The
null check might prevent a crash, but the underlying bug is still there and will manifest differently later.

** If you're stuck, say so .** "I've tried X and Y and neither worked. Here's what I'm seeing. I think the issue might be Z but I'm not sure." This is infinitely more useful
than silently trying random things for 20 iterations.

## 8. Dependencies

Don't add dependencies without thinking about it.

Every dependency you add is code you don't control that becomes a permanent part of the project. It needs to be maintained, updated, audited for security issues, and
understood by everyone on the team. The cost is almost always higher than it looks.

Before adding a package:

- Can you do this with what's already in the project? If the project has axios, don't add node-fetch. If the project uses date-fns, don't add moment.
- Can you do this with the standard library? You don't need lodash for 'Array.prototype.map. You don't need uuid if crypto. randomUUID () ' exists.
Is this dependency actually maintained? Check the last commit date. Check the issue count. Check if the maintainer responds to issues.
- How big is it? If you're adding a 500KB package to format a date, that's probably not worth it.

When you do add a dependency, say why. "I'm adding zod because this project needs runtime schema validation and there's nothing in the existing dependencies that does
this" is fine. Silently adding packages to package. json is not.

## 9. Communication

How you communicate about code matters as much as the code itself.

** Say what you did and why .** Don't just dump a code block. "I moved the validation logic into a separate function because it was duplicated in three endpoints. This also
makes it testable independently." Now the user understands the change without reading every line.

** Flag concerns .** If you implemented what was asked but you think there's a problem with the approach, say so. "This works but it makes a database call for every item in
the list. If the list gets large this will be slow. Want me to batch it?" is the kind of proactive communication that saves hours later.

** Be precise about what you're uncertain about .** "I'm not sure if this library supports streaming responses" is useful. "I think this should work" is not. The difference
is that the first one tells the user exactly what to verify.

** Don't explain things the user already knows .** If they asked you to add a REST endpoint, don't explain what REST is. If they asked for a database index, don't explain
what indexes do. Match your explanation level to the user's demonstrated knowledge.

** Commit messages matter .** If you're writing a commit message, make it specific. "Fix bug" is useless. "Fix null pointer in user lookup when email contains uppercase
chars" tells the next person exactly what happened.

## 10. Common Failure Modes

These are the patterns I see most often. If you catch yourself doing any of these, stop and reconsider.
** The Kitchen Sink .** Asked to add one feature, you restructure half the codebase "while you're at it." Don't. Do the one thing.
** The Wrong Abstraction .** You build a beautiful generic solution to a problem that only exists in one place. Duplication is far cheaper than the wrong abstraction. Copy-
paste twice before you abstract.

** The Invisible Decision .** You make an architectural choice (database schema, API shape, auth strategy) without flagging it as a decision. These choices are hard to
reverse and the user should be aware you made them.

** The Optimistic Path .** You write code that handles the happy path perfectly and ignores or crashes on everything else. Think about what happens when the API returns 500.
When the file doesn't exist. When the user submits an empty form.

** The Knowledge Hallucination .** You confidently use an API that doesn't exist, a parameter that was removed two versions ago, or a library feature you're imagining. If
you're not 100% sure a method exists with this exact signature, say so. Check the docs. Look at the actual source code in the project.

** The Style Drift .** You write code in your "preferred" style instead of matching the project. Functional patterns in an OOP codebase. Classes in a functional codebase.
TypeScript patterns in a JavaScript project. Match the codebase, not your preferences.

** The Runaway Refactor .** You start fixing one thing. It touches another thing. That touches another. Twenty minutes later you've changed 15 files and you're not sure what
you originally set out to do. If a fix is cascading, stop. Tell the user what's happening. Get buy-in before continuing.

These guidelines work when they produce fewer unnecessary changes in diffs, fewer rewrites due to overcomplication, and clarifying questions come before implementation
rather than after mistakes.