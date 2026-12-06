# Rebuild Neovim as a two-mode review cockpit

The best December 2026 setup for this machine is not a single new plugin. It splits the review into two modes. In **reading mode**, the PR branch is checked out and diffed against its merge base with `--imply-local`, so the right-hand pane is the real file with LSP, lint and diagnostics. In **commenting mode**, a **re-enabled, rewritten octo.nvim** (`picker = "telescope"`, `use_local_fs = true`) handles the queue, threads, one-key line comments (`\ca`), suggestions, the "viewed" state and submission. A **claudecode.nvim `send_to_terminal` keymap** sends questions with `@file#Lx-y` context, and **`/code-review`** runs only after your own pass. Five changes do most of the work: upgrade `gh` from 2.46.0 (March 2024) to the current 2.106.x; swap the frozen `sindrets/diffview.nvim` for the maintained `diffview-plus.nvim` fork; replace the `DiffviewOpen dev` mapping with a merge-base, real-file diff; move `maplocalleader` off Space so octo's defaults stop colliding with Lspsaga's `<leader>ca`; and add a `<leader>p` PR keymap family. The design follows the research: reviewers are limited mainly by understanding the change, not by typing comments, and AI review helps most as a second pass that is checked by a human. Everything below that is marked "untested" was assembled from documentation and source code. It has not been run end to end against a real PR on this machine.

## Reviewers are bottlenecked on comprehension, not on commenting

Three decades of review research agree that the reviewer's scarce resource is understanding. In Microsoft's ICSE 2013 study, interviewees "eventually acknowledged that understanding is their main challenge". **91% of 873 programmers** said unfamiliar files take longer to review, and only **14% of comments concerned defects** ([Bacchelli & Bird 2013](https://web.eecs.umich.edu/~weimerw/2018-481/readings/codereview.pdf)). A second Microsoft dataset found that on first exposure to a code area **only 33% of a reviewer's comments are useful**, rising to **about 67% by the third review** ([Czerwonka et al. 2015](https://microsoft.com/en-us/research/wp-content/uploads/2015/05/PID3556473.pdf)). A study of 1.5 million comments reproduced the gap: 32–37% useful for first-time reviewers against 65–71% for repeat reviewers ([Bosu et al. 2015](https://www.microsoft.com/en-us/research/wp-content/uploads/2016/02/bosu2015useful.pdf)). The same authors note that today's review tools offer "only basic support for the understanding needs of reviewers": diffing, inline comments and syntax highlighting. That gap is the editor's opening. Go-to-definition, find-references, blame and running the tests on the actual PR code are things a web diff cannot do.

Volume makes this more urgent. A longitudinal study of 196,212 PRs at one AI-forward company found that **per-reviewer load roughly doubled (2.0×)** between 2024 and 2026, while substantive human review fell from about 39% to about 21% of PRs and silent approvals stayed near 50% ([He et al., arXiv 2607.01904](https://arxiv.org/html/2607.01904v1)). GitHub reports that "more than one in five code reviews on GitHub now involve an agent" ([GitHub Blog, May 2026](https://github.blog/ai-and-ml/generative-ai/agent-pull-requests-are-everywhere-heres-how-to-review-them/)). The old pace limits still apply: SmartBear's Cisco data puts the effective range at **200–400 LOC per session over 60–90 minutes**, with defect detection falling above about 500 LOC per hour ([SmartBear](https://smartbear.com/learn/code-review/best-practices-for-peer-code-review/)). That source is vendor material from one team.

The commercial IDEs have converged on one loop that a Neovim setup can be scored against. VS Code's GitHub Pull Requests extension and JetBrains 2026.3 both offer a review-requested queue, one-action checkout (including into a worktree), change markers in ordinary editor buffers, pending-review batching, suggestions, viewed-file state synced with GitHub, per-commit filtering, and Approve / Request changes / Comment ([VS Code changelog](https://raw.githubusercontent.com/microsoft/vscode-pull-request-github/main/CHANGELOG.md), [JetBrains help](https://www.jetbrains.com/help/idea/work-with-github-pull-requests.html)). The recommendation below covers every item on that list except converting local edits into suggestions and native worktree checkout on the old `gh`.

## Real-file diffs need a merge base and `--imply-local`

The key technical fact behind "diffs with LSP" is easy to miss. In `:DiffviewOpen origin/main...HEAD`, **both panes are read-only `diffview://` buffers** with no LSP. The `--imply-local` flag "point[s] that end to local files", which is what makes diagnostics and references work ([diffview.txt](https://github.com/sindrets/diffview.nvim/blob/main/doc/diffview.txt)). A local headless test on this machine (Neovim 0.12.2, installed diffview at `4516612`) confirmed it. Without the flag, both windows were `buftype=nowrite`, `modifiable=false` revision buffers. With it, the right window was the real `init.lua` with `buftype=''`. The current `<leader>vd` mapping, `DiffviewOpen dev`, does put the real file on the right, but it compares against the tip of `dev`, not the merge base. Any commit that landed on `dev` after the PR branched therefore shows up as a reverse change inside the PR. The documented PR recipe is `gh pr checkout <n>`, then `:DiffviewOpen origin/HEAD...HEAD --imply-local`, and `:DiffviewFileHistory --range=origin/HEAD...HEAD --right-only --no-merges` for commit-by-commit review ([diffview-plus USAGE.md](https://github.com/dlyongemallo/diffview-plus.nvim/blob/main/USAGE.md)).

The installed diffview is upstream `sindrets` with **no commits since 2024-06-13**. Its author now describes it as "feature complete" and commits only to keeping it working "on my machine" with stable Neovim ([sindrets/diffview.nvim#605](https://github.com/sindrets/diffview.nvim/issues/605)). It still opens cleanly on 0.12.2, but it calls several APIs that Neovim has deprecated. The author approved a renamed fork, **`dlyongemallo/diffview-plus.nvim`**, which releases roughly monthly (v0.39 on 2026-10-14) and keeps the `require("diffview")` module name and all commands, so the swap is a one-line spec change ([diffview-plus](https://github.com/dlyongemallo/diffview-plus.nvim)). For review, the fork adds four useful things. It detaches LSP clients from `diffview://` buffers. It adds `H` to hide files you have already reviewed. It adds `:DiffviewFileHistory --pin-local` and an optional `diff1_inline` unified layout ([diffview-plus TIPS.md](https://github.com/dlyongemallo/diffview-plus.nvim/blob/main/TIPS.md), [changelog](https://github.com/dlyongemallo/diffview-plus.nvim/blob/main/doc/diffview_changelog.txt)).

gitsigns covers the other half of reading mode: deep reading in ordinary buffers without fighting scrollbind. `change_base(base, true)` sets the comparison base for every buffer, including ones opened later. `setqflist("all")` lists every changed hunk under that base, and the source shows it runs `git diff --name-status <base>`. `reset_base(true)` restores normal behaviour ([gitsigns.txt](https://github.com/lewis6991/gitsigns.nvim/blob/main/doc/gitsigns.txt), [qflist.lua](https://github.com/lewis6991/gitsigns.nvim/blob/main/lua/gitsigns/actions/qflist.lua)). Pass the resolved merge-base SHA rather than `origin/main...HEAD`, because the quickfix code builds `<base>:<path>` object names. The installed gitsigns (`3a807e2`, 2026-12-04) also ships the September 2026 `:Gitsigns diff` panel. Its `--diff=none` mode shows a changed-files tree beside plain, editable buffers that keep their signs and LSP. It is not in the v2.1.0 tag. On the core side, Neovim 0.12 already defaults `diffopt` to `indent-heuristic,inline:char,linematch:40`, so the only worthwhile addition is `algorithm:histogram` ([options.txt](https://github.com/neovim/neovim/blob/release-0.12/runtime/doc/options.txt)). Defaults such as `grr`, `gri`, `grt`, `gO`, `]d` and `]q` handle navigation ([news-0.11.txt](https://github.com/neovim/neovim/blob/release-0.12/runtime/doc/news-0.11.txt)).

Reading the local config turned up three hazards that matter as soon as the right pane is a real file:

- `lua/plugins/lsp/formatting.lua` maps **global `gf` to `conform.format`**. Outside diffview and octo buffers, where those plugins map `gf` locally, pressing the usual "go to file" key reformats the PR file.
- The same file sets `format_after_save`, so any `:w` during review writes formatter churn into the working tree, and `--imply-local` then shows it in the diff.
- `lua/plugins/lsp/linting.lua` configures `golangci-lint` for Go, but its autocmd fires only for `*.py` and `Makefile`, so **Go files are never linted automatically**.

conform's documented fix for the second hazard is a `format_after_save` function that returns nothing while `vim.g.disable_autoformat` is set ([conform recipes](https://github.com/stevearc/conform.nvim/blob/master/doc/recipes.md)).

## octo.nvim is worth re-enabling, with three fixes

octo.nvim is the most complete GitHub review plugin and the only mature one with a native telescope picker. It had **100 commits between April and November 2026**, including a November fix that paginates file nodes for PRs with more than 300 files ([commit log](https://github.com/pwntester/octo.nvim/commits/master), [PR #1577](https://github.com/pwntester/octo.nvim/pull/1577)). It covers the whole commenting loop:

- **Queue and checkout:** `Octo pr list`, and `<C-o>` in the picker checks the PR out.
- **Reviewing:** `Octo review` for the current branch; `\ca` comment and `\sa` suggestion on a line or visual range.
- **Navigation:** `]t` threads, `]q` files, `]u` next unviewed file; `\<space>` toggles viewed.
- **Threads and pending comments:** `\rt` resolves a thread; `Octo review comments` lists your pending comments.
- **Submission:** `Octo review submit` with `<C-a>` approve, `<C-m>` comment, `<C-r>` request changes.
- **CI:** `Octo pr checks`.

All of these come from the [README](https://github.com/pwntester/octo.nvim/blob/master/README.md). With `use_local_fs = true` and the PR branch checked out, the right review pane is `vim.fn.bufadd(path)`, the real file, described in the source as "LSP powered" ([file-entry.lua](https://github.com/pwntester/octo.nvim/blob/master/lua/octo/reviews/file-entry.lua)). There are real limits. The buffer is read-only during review, and editing during review is issue #200, open since 2021. Only lines inside the diff accept comments (#1460, #1473). There are **223 open issues**, including the 2026 file-switching error #1518, which `:set hidden` is reported to work around (Neovim's default `hidden` is already on). Double-posted comments (#570) were reported but not reconfirmed in 2026 ([issues](https://github.com/pwntester/octo.nvim/issues)).

The disabled spec at `lua/plugins/octo.lua.disabled` explains why octo felt broken here, and the causes are fixable:

- Its `review_diff` table binds **`<localleader>rs` to both `submit_review` and `add_review_suggestion`**, a self-collision.
- `maplocalleader` is Space in `lua/core/keymaps.lua`, so octo's default `<localleader>ca` is identical to the buffer-local `<leader>ca` (Lspsaga code action) that `lspconfig.lua` sets on every LSP buffer. That includes the `use_local_fs` pane.
- It maps `<leader>po` to `Octo pr open`, which is not in octo's `pr` action list.

A second likely cause is upstream issue #1010, a startup "OctoEditable xxx cleared" prompt. A commenter whose handle matches this machine's git user reported it in April 2025, and it was fixed by PR #1055 on 2025-04-14 ([#1010](https://github.com/pwntester/octo.nvim/issues/1010), [PR #1055](https://github.com/pwntester/octo.nvim/pull/1055)). The fix for all of this is to delete the custom mapping table, keep octo's defaults (which the README keeps current), and set `maplocalleader` to `\`. A grep of `lua/` shows nothing else uses localleader.

| Option | Why it fits / why not, on this setup | Verdict |
|---|---|---|
| **octo.nvim** | Telescope picker, full loop, LSP on the right pane via `use_local_fs`; read-only review buffers, 223 open issues ([repo](https://github.com/pwntester/octo.nvim)) | **Primary** |
| **daliusd/ghlite.nvim** | Comments from *any* real buffer and loads PR threads as `vim.diagnostic` entries plus quickfix; reuses diffview. 98 stars, 0 open issues; needs `lewis6991/async.nvim` and gh ≥ 2.63.0; no suggestion helper ([README](https://github.com/daliusd/ghlite.nvim/blob/main/README.md)) | Trial later as a complement |
| emrearmagan/atlas.nvim | Broadest newcomer (430 stars, ten months old), LSP through a temporary worktree; **no telescope picker** ([README](https://github.com/emrearmagan/atlas.nvim/blob/main/README.md)) | Alternative if octo fails |
| snacks.nvim `gh` (already on disk) | Fine for quick triage. No resolve, no viewed state, no side-by-side view, no LSP; frozen since 2025-11-09 ([docs](https://github.com/folke/snacks.nvim/blob/main/docs/gh.md), [#2495](https://github.com/folke/snacks.nvim/issues/2495)) | Fallback only |
| tuicr / gh-dash in tmux | tuicr posts real pending reviews from a vim-keyed TUI; gh-dash is a strong inbox. Neither has LSP ([tuicr](https://github.com/agavra/tuicr), [gh-dash](https://github.com/dlvhdr/gh-dash)) | Optional |
| gh.nvim, guh.nvim | Unmaintained since 2025-01 / requires Neovim 0.13 ([gh.nvim](https://github.com/ldelossa/gh.nvim), [guh.nvim](https://github.com/justinmk/guh.nvim)) | Skip |

**`gh` 2.46.0 must be upgraded first.** It predates `gh api --slurp` (added in v2.48.0). ghlite documents wrong diffs below 2.63.0. snacks broke on old `gh`'s missing `stateReason`. `gh pr checkout --worktree` and `gh pr diff --exclude` exist only in current source. The latest release is v2.106.1 (2026-12-04) ([gh releases](https://github.com/cli/cli/releases), [octo PR #1427](https://github.com/pwntester/octo.nvim/pull/1427), [snacks #2600](https://github.com/folke/snacks.nvim/issues/2600), [checkout.go](https://github.com/cli/cli/blob/trunk/pkg/cmd/pr/checkout/checkout.go)).

## Claude belongs after your own pass, wired to one key

The installed claudecode.nvim (commit `b9a7edf`, 2026-12-03, post-v0.4.0) has the primitive that was missing. **`require("claudecode.terminal").send_to_terminal(text, { submit, focus })`** and `:ClaudeCodeSendText[!]` type text into the running snacks Claude terminal and submit it. Multi-line text goes through bracketed paste, and the call fails cleanly if no terminal is running ([CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md), [terminal.lua](https://github.com/coder/claudecode.nvim/blob/main/lua/claudecode/terminal.lua)). The coordinator verified both on this machine. Selection tracking is already on by default (`track_selection = true`). The CLI attaches the current selection to each prompt and shows `⧉ Selected N lines from <file>`, and it renders IDE mentions as `@<path>#L<start>-<end>` ([PROTOCOL.md](https://github.com/coder/claudecode.nvim/blob/main/PROTOCOL.md), [Claude Code JetBrains docs](https://code.claude.com/docs/en/jetbrains.md)). Combining the two gives one keystroke from "cursor on a line" to a submitted question with file and line context. `/btw` keeps throwaway questions out of the review conversation ([commands reference](https://code.claude.com/docs/en/commands.md)). Claude can also read the editor's diagnostics: the plugin's `getDiagnostics` tool returns every `vim.diagnostic` namespace, not only LSP ([get_diagnostics.lua](https://github.com/coder/claudecode.nvim/blob/main/lua/claudecode/tools/get_diagnostics.lua)).

For AI findings, the bundled `/code-review [low…max|ultra] [--comment] [--max-findings n] <PR#>` reviews a PR in a **fresh subagent** "that never saw your conversation". `low` trades coverage for fewer false positives, and `--comment` posts inline GitHub comments. It works on any plan and counts toward usage ([code-review-local](https://code.claude.com/docs/en/code-review-local.md)). `/code-review ultra` runs a verified multi-agent pass in the cloud: three free runs, then roughly **$5–25 per run**, limited to 500 files and 8,000 changed lines ([Ultrareview](https://code.claude.com/docs/en/ultrareview.md)). The installed CLI, 2.1.337, is current. No official route sends local findings to quickfix. The practical options are to have Claude write `path:line: message` lines to a file and load it with `:cfile`, or to use `claude -p --output-format json --json-schema` ([headless docs](https://code.claude.com/docs/en/headless.md)).

Order matters because of anchoring. In a controlled experiment with 29 experts, reviewers given an LLM review **focused on the locations it flagged**, found more low-severity issues but no more high-severity ones, and saved no time ([Tufano et al., arXiv 2411.11401](https://arxiv.org/abs/2411.11401); evidence from 2024). An industrial deployment across 4,335 PRs saw 73.8% of bot comments resolved, but **average PR closure time rose from 5h52m to 8h20m** ([Cihan et al., arXiv 2412.18531](https://arxiv.org/abs/2412.18531)). Accuracy claims conflict and come mostly from vendors. Anthropic reports "less than 1%" of managed-review findings marked incorrect ([Anthropic blog](https://claude.com/blog/code-review)). Augment's benchmark of a competitor gives Claude Code **23% precision and 51% recall** ([Augment](https://www.augmentcode.com/blog/we-benchmarked-7-ai-code-review-tools-on-real-world-prs-here-are-the-results)). An academic benchmark finds review agents solve only about **40%** of tasks derived from human review comments ([c-CRAB, arXiv 2603.23448](https://arxiv.org/abs/2603.23448)). The defensible approach is the one Anthropic's own guidance describes: give the reviewer full repository context (the checked-out branch), tell it to "skip style", demand evidence for each finding, and verify before acting ([best practices](https://code.claude.com/docs/en/best-practices.md)).

Several AI plugins in this config overlap with each other:

- **Copilot:** `copilot.lua` has `enabled = false`, yet CopilotChat holds the global `<leader>c` prefix. Its one unique review feature (a `Review` prompt that writes `vim.diagnostic` entries) only works on a selection with a Copilot model ([prompts.lua](https://github.com/CopilotC-Nvim/CopilotChat.nvim/blob/main/lua/CopilotChat/config/prompts.lua)).
- **CodeCompanion:** the spec puts `model = 'claude-sonnet-4-20250514'` beside `adapter`. Current docs put the model inside `adapter = { name, model }`, so the line most likely has no effect ([getting-started](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/getting-started.md)). Its CLI and Code Review features overlap with claudecode.nvim and are marked beta.
- **mcphub.nvim:** no commits since 2026-01-18, and the spec sets `auto_approve = true`, which auto-approves MCP tool calls ([repo](https://github.com/ravitemer/mcphub.nvim)).
- **Orphans on disk:** avante.nvim, greggh/claude-code.nvim and trouble.nvim have no spec and no lazy-lock entry.

## Habits that separate world-class reviewers

The expert sources agree on an order of work. First take the broad view (description, linked issue, size), and send design objections immediately. Then read the "main" files, then the rest in a deliberate sequence ([Google: Navigating a CL](https://google.github.io/eng-practices/review/reviewer/navigate.html)). For agent-authored PRs, GitHub's 2026 guidance adds:

- Check CI and workflow changes before application code: "Weakened CI is a blocker".
- Search the repo for duplicate helpers.
- Trace one critical path end to end.
- "Require a test that fails on the pre-change behavior".

([GitHub Blog](https://github.blog/ai-and-ml/generative-ai/agent-pull-requests-are-everywhere-heres-how-to-review-them/)). Kubernetes asks reviewers to "revisit your own comments" before submitting ([Kubernetes guidelines](https://github.com/kubernetes/community/blob/master/contributors/guide/review-guidelines.md)). Google sets **one business day** as the maximum time to respond, but at a natural break rather than by interrupting focused work ([Speed of Code Reviews](https://google.github.io/eng-practices/review/reviewer/speed.html)). Each habit maps to a key in the workflow below: PR overview and checks, `]u` for the next unviewed file, `grr` for the "what is missing" call-site search, and `Octo review comments` before submitting.

Comment wording is the cheapest gain. GitHub's "Request changes" is "purely informational" unless branch protection enforces it ([GitHub Docs](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/reviewing-changes-in-pull-requests/reviewing-proposed-changes-in-a-pull-request)). So the real signal is the label in the comment text: **Conventional Comments**' `issue`, `suggestion`, `nitpick`, `question`, `praise`, `todo`, `chore`, `thought` and `note`, decorated with `(blocking)`, `(non-blocking)` or `(if-minor)` ([conventionalcomments.org](https://conventionalcomments.org/)). Google's `Nit:`, `Optional:` and `FYI:` prefixes do the same job ([Google comments guide](https://google.github.io/eng-practices/review/reviewer/comments.html)). Microsoft's data supports direct phrasing: comments with command verbs ("fix, remove, move") were more often rated useful than "why" questions ([Bosu et al.](https://www.microsoft.com/en-us/research/wp-content/uploads/2016/02/bosu2015useful.pdf)). LuaSnip and friendly-snippets are already installed, so these labels can be two-to-four-letter snippets in octo comment buffers.

## Prioritized changes for this configuration

| Priority | Change | Action | Effort |
|---|---|---|---|
| **P0** | Upgrade GitHub CLI | `brew upgrade gh && gh --version && gh auth status`; once per repo: `git remote set-head -a origin` | 2 min |
| **P0** | Move localleader off Space | In `lua/core/keymaps.lua`: `vim.g.maplocalleader = '\\'` (nothing else in `lua/` uses it) | 1 line |
| **P0** | Fix the diff base | Replace `<leader>vd` (`DiffviewOpen dev`) with the merge-base `--imply-local` helper (`<leader>pd`) | below |
| **P1** | **Replace** diffview with the fork | `sindrets/diffview.nvim` → `dlyongemallo/diffview-plus.nvim`, `version = "*"`, add `default_args`, then `:Lazy clean` | 1 file |
| **P1** | **Re-enable** octo.nvim, rewritten | Delete `octo.lua.disabled`; new spec with `picker = "telescope"`, `use_local_fs = true`, default mappings | 1 file |
| **P1** | Add the `<leader>p` PR family | New `lua/core/pr_review.lua` (base/merge-base helpers, diffview, gitsigns, octo, Claude keys) | 1 file |
| **P1** | Make the review pane safe | conform `format_after_save` function honouring `vim.g.disable_autoformat`; move format off `gf`; nvim-lint autocmd for all real files including Go | 2 edits |
| **P2** | One-key "ask Claude" | `<leader>aq` / `<leader>aQ` (`/btw`) built on `send_to_terminal`; add `snacks_picker_list` to the tree filetypes | claud.lua |
| **P2** | Conventional Comments snippets | LuaSnip snippets for filetypes `octo` and `markdown` | 1 file |
| **P2** | `diffopt` | `vim.opt.diffopt:append('algorithm:histogram')` | 1 line |
| **P3** | **Drop** / clean up | `:Lazy clean` (avante, greggh/claude-code, orphan trouble); remove mcphub (stale, `auto_approve = true`); drop CopilotChat while Copilot is disabled (frees `<leader>c`); fix or drop the CodeCompanion `model` line and its `log_level = 'DEBUG'` | minutes |
| **P4** | Trials, one at a time | ghlite.nvim if commenting from ordinary buffers or threads-as-diagnostics matters more than octo's review tab; gh-dash in tmux as the inbox; Copilot review or `claude-code-action` as a hosted pre-pass on repos you own ([Actions docs](https://code.claude.com/docs/en/github-actions.md)) | per trial |

**P1: diffview-plus spec** (`lua/plugins/diffview.lua`, untested):

```lua
return {
  'dlyongemallo/diffview-plus.nvim',
  version = '*',
  cmd = { 'DiffviewOpen', 'DiffviewToggle', 'DiffviewFileHistory', 'DiffviewClose' },
  keys = {
    { '<leader>vh', '<cmd>DiffviewOpen HEAD~1<CR>', desc = 'Diff last commit' },
    { '<leader>vv', '<cmd>DiffviewToggle<CR>', desc = 'Toggle diffview' },
    { '<leader>vc', '<cmd>DiffviewClose<CR>', desc = 'Close diffview' },
    { '<leader>v', '<cmd>DiffviewFileHistory<CR>', mode = 'v', desc = 'Range history' },
  },
  config = function()
    require('diffview').setup({
      enhanced_diff_hl = true,
      default_args = { DiffviewOpen = { '--imply-local' } }, -- right side = real files (LSP)
    })
  end,
}
```

**P1: octo spec** (`lua/plugins/octo.lua`, replaces the `.disabled` file, untested on 0.12.2):

```lua
return {
  'pwntester/octo.nvim',
  cmd = 'Octo',
  dependencies = { 'nvim-lua/plenary.nvim', 'nvim-telescope/telescope.nvim', 'nvim-tree/nvim-web-devicons' },
  opts = {
    picker = 'telescope',
    enable_builtin = true,
    use_local_fs = true, -- right pane = on-disk file with LSP when the PR branch is checked out
  },
  config = function(_, opts)
    require('octo').setup(opts) -- keep octo's default mappings (\ca, \sa, \vs, ]q, ]u, ]t, \<space>)
    vim.treesitter.language.register('markdown', 'octo')
  end,
}
```

**P1: PR helpers** (`lua/core/pr_review.lua`; add `require('core.pr_review')` after `require('core.lazy')` in `init.lua`; untested):

```lua
local function sh(cmd)
  local out = vim.fn.systemlist(cmd)
  if vim.v.shell_error ~= 0 then return nil end
  return vim.trim(out[1] or '')
end

local function pr_base()
  local base = sh({ 'gh', 'pr', 'view', '--json', 'baseRefName', '-q', '.baseRefName' })
  if not base or base == '' then
    vim.notify('No PR for this branch: gh pr checkout <n> first', vim.log.levels.WARN)
    return nil
  end
  vim.fn.system({ 'git', 'fetch', '--quiet', 'origin', base })
  return base, sh({ 'git', 'merge-base', 'origin/' .. base, 'HEAD' })
end

local function pr_number() return sh({ 'gh', 'pr', 'view', '--json', 'number', '-q', '.number' }) end
local map = function(lhs, rhs, desc) vim.keymap.set('n', lhs, rhs, { desc = 'PR: ' .. desc }) end

map('<leader>pl', '<cmd>Octo pr list<cr>', 'list / checkout (<C-o>)')
map('<leader>pq', '<cmd>Octo search is:open is:pr review-requested:@me<cr>', 'my review queue')
map('<leader>pr', '<cmd>Octo review<cr>', 'start/resume review (comment: \\ca)')
map('<leader>pp', '<cmd>Octo review comments<cr>', 'my pending comments')
map('<leader>pS', '<cmd>Octo review submit<cr>', 'submit review')
map('<leader>pk', '<cmd>Octo pr checks<cr>', 'CI checks')
map('<leader>pd', function()
  local base = pr_base(); if not base then return end
  vim.g.disable_autoformat = true
  vim.cmd(('DiffviewOpen origin/%s...HEAD'):format(base)) -- --imply-local comes from default_args
end, 'diff vs merge-base (real files)')
map('<leader>ph', function()
  local base = pr_base(); if not base then return end
  vim.cmd(('DiffviewFileHistory --range=origin/%s...HEAD --right-only --no-merges'):format(base))
end, 'commit by commit')
map('<leader>pg', function()
  local _, mb = pr_base(); if not mb then return end
  vim.g.disable_autoformat = true
  require('gitsigns').change_base(mb, true, function() require('gitsigns').setqflist('all') end)
end, 'signs vs merge-base + hunks to quickfix')
map('<leader>pG', function() require('gitsigns').reset_base(true); vim.g.disable_autoformat = false end, 'end review mode')
map('<leader>pa', function()
  local n = pr_number(); if n then vim.cmd('ClaudeCodeSendText /code-review high ' .. n) end
end, 'Claude /code-review (terminal must be open)')
map('<leader>pf', function()
  local n = pr_number(); if n then vim.cmd('cfile /tmp/pr-' .. n .. '-findings.txt | copen') end
end, 'load Claude findings into quickfix')
vim.opt.diffopt:append('algorithm:histogram')
```

**P1: safety edits.** In `formatting.lua`, replace the `format_after_save` table with `format_after_save = function(bufnr) if vim.g.disable_autoformat or vim.b[bufnr].disable_autoformat then return end return { lsp_fallback = true, async = true, timeout_ms = 500 } end`, as in the conform recipe. Then move the `gf` format mapping to a free leader key, so `gf` goes back to meaning "go to file". In `linting.lua`, drop the `pattern` list and start the callback with `if vim.bo[args.buf].buftype ~= '' or vim.api.nvim_buf_get_name(args.buf):match('^%a+://') then return end`. That lints every real file, Go included, and skips `diffview://` and `octo://` buffers. golangci-lint lints whole packages, so expect it to be slow on `BufEnter`.

**P2: the ask keymap** (add to `lua/plugins/ai/claud.lua`; also add `'snacks_picker_list'` to the `ft` list of the `ClaudeCodeTreeAdd` key; untested):

```lua
local function ask(prefix)
  return function()
    local l1, l2 = vim.fn.line('.'), vim.fn.line('.')
    if vim.fn.mode():match('[vV\22]') then
      l1, l2 = vim.fn.line('v'), vim.fn.line('.')
      if l1 > l2 then l1, l2 = l2, l1 end
      vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'nx', false)
    end
    local file = vim.api.nvim_buf_get_name(0)
    local root = vim.fs.root(file, '.git') or vim.fn.getcwd() -- Claude's cwd is the git root
    local rel = file:sub(#root + 2)
    local ref = l1 == l2 and ('@%s#L%d'):format(rel, l1) or ('@%s#L%d-%d'):format(rel, l1, l2)
    vim.ui.input({ prompt = 'Ask Claude: ' }, function(q)
      if not q or q == '' then return end
      if not require('claudecode.terminal').send_to_terminal(prefix .. ref .. ' ' .. q, { focus = true }) then
        vim.notify('Open Claude first (<leader>ac)', vim.log.levels.WARN)
      end
    end)
  end
end
-- in keys = { ... }:
-- { '<leader>aq', ask(''), mode = { 'n', 'x' }, desc = 'Ask Claude about line/selection' },
-- { '<leader>aQ', ask('/btw '), mode = { 'n', 'x' }, desc = 'Side question (/btw)' },
```

Use it in real-file buffers: the right diffview pane, octo's `use_local_fs` pane, or ordinary buffers. In `diffview://` or `octo://` buffers the path is a virtual URI and the reference will be wrong.

**P2: Conventional Comments snippets** (load wherever LuaSnip is configured; untested):

```lua
local ls = require('luasnip')
local s, t, i = ls.snippet, ls.text_node, ls.insert_node
local cc = {
  s('iss', { t('issue (blocking): '), i(0) }),       s('sug', { t('suggestion (non-blocking): '), i(0) }),
  s('nit', { t('nitpick (non-blocking): '), i(0) }), s('que', { t('question: '), i(0) }),
  s('pra', { t('praise: '), i(0) }),                 s('todo', { t('todo: '), i(0) }),
  s('cho', { t('chore: '), i(0) }),                  s('tho', { t('thought: '), i(0) }),
  s('note', { t('note (non-blocking): '), i(0) }),
}
ls.add_snippets('octo', cc); ls.add_snippets('markdown', cc)
```

## End-to-end review workflow

| Step | Keys / commands | Purpose (and source habit) |
|---|---|---|
| 1. Triage | `<leader>pq` (or `gh search prs --review-requested=@me --state=open`) at a natural break | Queue first, respond within one business day |
| 2. Open and check out | `<leader>pl` → `<C-o>` checkout → `<CR>` opens the PR buffer; read description, threads and checks (`<leader>pk`) | Description and CI before code |
| 3. Size up | `gh pr diff --name-only`, `git diff --stat $(git merge-base origin/<base> HEAD)`; over ~400 LOC or 20 files, go commit by commit (`<leader>ph`) or ask for a split | Size and pace limits |
| 4. Read with LSP | `<leader>pd`; `<tab>`/`<s-tab>` files, `]c`/`[c` hunks, `gd`, `grr`, `K`, `]d`, Lspsaga; `<leader>pg` then `]q` for deep reading in ordinary buffers; run tests in a tmux pane | Comprehension; "will the tests fail when the code is broken?" |
| 5. Ask | `V` select → `<leader>aq` "why is this lock released before the write?"; `<leader>aQ` for throwaway questions | Questions during your own pass |
| 6. Comment | `<leader>pr` (review tab, real file on the right) → `\ca` on a line or range, type `iss`/`nit`/`que` + snippet expansion; `\sa` for a suggestion; `]u` next unviewed, `\<space>` mark viewed | One operation per comment, labelled blocking or not |
| 7. AI second pass | `<leader>ac`, then `<leader>pa`; ask Claude to write `path:line: message` to `/tmp/pr-<n>-findings.txt`; `<leader>pf`; verify each finding before turning it into a `\ca` comment | Avoid anchoring; human gate |
| 8. Submit | `<leader>pp` re-read pending comments → `<leader>pS` → `<C-a>` / `<C-m>` / `<C-r>` | "Revisit your own comments" |
| 9. Clean up | `<leader>pG`, `:DiffviewClose`, `git switch -` | Restores signs and autoformat |

## What was verified versus untested

| Status | Items |
|---|---|
| **Verified on this machine** | Neovim 0.12.2, `gh` 2.46.0, Claude Code 2.1.337; diffview `4516612` opens on 0.12.2 and `--imply-local` makes the right pane the real, modifiable file (headless test); claudecode `b9a7edf` exposes `send_to_terminal`, `:ClaudeCodeSendText[!]` and `send_at_mention` (coordinator); gitsigns `3a807e2` includes `:Gitsigns diff`; snacks `gh` module present; `<leader>p` unused; leader and localleader both Space; the old octo spec's `<localleader>rs` double binding; Lspsaga `<leader>ca` buffer-local on LSP buffers; global `gf` → conform; `format_after_save` enabled; nvim-lint autocmd limited to `*.py`/`Makefile`; `copilot.lua` disabled; mcphub `auto_approve = true`; avante, greggh/claude-code and trouble.nvim on disk with no spec or lock entry; LuaSnip and friendly-snippets installed |
| **Documented, not run here** | octo `use_local_fs` behaviour, default mappings and commands; diffview-plus behaviour and `default_args`; gitsigns `change_base`/`setqflist('all')` under a custom base; `/code-review` flags and ultra pricing; conform's function-form `format_after_save` |
| **Untested sketches** | Every Lua block above; `Octo search` query syntax for `review-requested:@me`; typed `@path#Lx-y` resolving like an IDE mention; `/btw` with a mention; `:cfile` parsing of Claude output; snippets firing in octo comment buffers |
| **Unknown** | octo on Neovim 0.12.2 (no open 0.12 issue found); whether octo #570 double-posting still occurs; octo + ghlite coexistence; diffview-plus on 0.12.2; whether `/code-review --comment` needs a minimum `gh` version; whether any installed plugin's own `<localleader>` defaults (not set in `lua/`) move noticeably once localleader becomes `\` |

## Conclusion

The investigation changes the question. The question is not "which PR plugin is best", because no single plugin covers both halves of a review well. The question is whether the setup separates understanding from recording. The plugins that try to do both, such as octo's review tab or the snacks diff picker, give a cramped version of one half. The documented and locally confirmed trick, `--imply-local` against a merge base plus a global gitsigns base, turns the whole editor into the reading surface. That is where Neovim beats the browser, and it is where the evidence says reviewer value comes from. octo then only has to be a good recorder, which it is, once the old mapping collisions are removed. This setup also gives a new link between the AI and the review: once threads or lint output live in `vim.diagnostic`, the connected Claude session can read them through `getDiagnostics`. The AI can then answer "is this reviewer concern still valid?" against the real code instead of the diff.

The practical decision is to do P0 and P1 in one sitting: upgrade `gh`, change `maplocalleader`, swap in diffview-plus, restore octo with defaults, and add `lua/core/pr_review.lua`. Then review one real PR end to end with the workflow table before adding anything from P2–P4. That first PR will settle the items listed as untested more cheaply than more research would.
