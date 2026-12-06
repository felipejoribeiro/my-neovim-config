# AI-assisted code review inside Neovim (state as of 2026-12-05)

Provenance notes for the report writer:

- "Local checkout" means I read the file from the user's installed plugin under `~/.local/share/nvim/lazy/` on 2026-12-05. The linked URL is the same file upstream. Local commits: claudecode.nvim `b9a7edf` (2026-12-03, `v0.4.0-153`), codecompanion.nvim `4280952b` (2026-12-04, `v20.5.0-2`), CopilotChat.nvim `2b7da97` (2026-10-23), avante.nvim `20470a7` (2026-05-30, older than upstream), greggh/claude-code.nvim `55c0cb5` (2026-02-04).
- Star counts, last-push dates and latest releases come from the GitHub REST API (`gh api repos/<repo>`), queried 2026-12-05.
- Local tool versions: `claude --version` = 2.1.337, `gh --version` = 2.46.0 (2024-03-20), Neovim 0.12.2 (given).
- Nothing in these notes was executed end to end. Lua snippets under "Inferences" are untested sketches assembled from documented APIs.

## 1. coder/claudecode.nvim in 2026: commands, Lua API, selection and at-mention context, sending a prompt programmatically

### Takeaway

claudecode.nvim is actively maintained (v0.4.0 on 2026-11-09, commits through 2026-12-03) and since v0.4.0 it has exactly the missing primitive: `:ClaudeCodeSendText {text}` and `require("claudecode.terminal").send_to_terminal(text, opts)` type a string into the running Claude terminal and submit it. Combined with automatic selection tracking and `:ClaudeCodeAdd <file> [start] [end]`, a one-key "ask about these lines" action needs no extra plugin.

### Cited Findings

Maintenance and requirements

- 3,177 stars, last push 2026-12-03, not archived; latest release v0.4.0 published 2026-11-09 (previous: v0.3.0 on 2025-09-15, v0.2.0 on 2025-06-18, v0.1.0 on 2025-06-02). — [GitHub repo](https://github.com/coder/claudecode.nvim), [CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md)
- Requirements: "Neovim >= 0.8.0", the Claude Code CLI, and "folke/snacks.nvim for enhanced terminal support". README badge says status "beta". — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- The plugin is a reverse-engineered reimplementation of the official IDE extension protocol: "This plugin implements the same WebSocket-based MCP protocol". It creates a WebSocket server on a random port and writes a lock file to `~/.claude/ide/[port].lock` (or `$CLAUDE_CONFIG_DIR/ide/[port].lock`). — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)

Full command list (15 commands registered in source at the local checkout)

- `:ClaudeCode` (toggle terminal; accepts CLI args such as `--resume`, `--continue`), `:ClaudeCodeFocus`, `:ClaudeCodeOpen [args]`, `:ClaudeCodeClose`, `:ClaudeCodeSelectModel`, `:ClaudeCodeSend` (range command), `:ClaudeCodeSendText[!] {text}`, `:ClaudeCodeAdd <file-path> [start-line] [end-line]`, `:ClaudeCodeTreeAdd`, `:ClaudeCodeDiffAccept`, `:ClaudeCodeDiffDeny`, `:ClaudeCodeCloseAllDiffs`, `:ClaudeCodeStart`, `:ClaudeCodeStop`, `:ClaudeCodeStatus`. — [lua/claudecode/init.lua](https://github.com/coder/claudecode.nvim/blob/main/lua/claudecode/init.lua)
- README descriptions: "`:ClaudeCodeSend` - Send current visual selection to Claude"; "`:ClaudeCodeSendText {text}` - Send text to the open Claude terminal and submit it (`!` to insert without submitting; `native`/`snacks` providers only)"; "`:ClaudeCodeAdd <file-path> [start-line] [end-line]` - Add specific file to Claude context with optional line range. Paths with spaces work via `%`/`#` expansion (e.g. `:ClaudeCodeAdd %`) or by escaping the spaces". — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- The plugin sets no keymaps itself. The README's suggested lazy.nvim `keys` are `<leader>ac` ClaudeCode, `<leader>af` ClaudeCodeFocus, `<leader>ar` `ClaudeCode --resume`, `<leader>aC` `ClaudeCode --continue`, `<leader>am` ClaudeCodeSelectModel, `<leader>ab` `ClaudeCodeAdd %`, `<leader>as` ClaudeCodeSend (visual) and ClaudeCodeTreeAdd (in `NvimTree`, `neo-tree`, `oil`, `minifiles`, `netrw`, `snacks_picker_list`), `<leader>aa` ClaudeCodeDiffAccept, `<leader>ad` ClaudeCodeDiffDeny. The user's config matches this except that the tree filetype list lacks `snacks_picker_list` and there is no `cmd = {...}` list. — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- `:checkhealth claudecode` was added in v0.4.0; it "verifies Neovim version, `setup()`, the Claude CLI, terminal provider, WebSocket server, lock file, and live connection state". — [CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md)

Sending a prompt string programmatically (the "ask" primitive)

- Added in v0.4.0 (2026-11-09): "`:ClaudeCodeSendText {text}` command and `require("claudecode.terminal").send_to_terminal(text, opts)` to send arbitrary text to the open Claude terminal as if typed at the prompt (submitting by default; `:ClaudeCodeSendText!` inserts without submitting). Multi-line text is sent via bracketed paste. Works with the in-editor `native`/`snacks` providers only." (issue #197, PR #272). — [CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md)
- README example: `terminal.send_to_terminal("run the test suite") -- types + submits` and `terminal.send_to_terminal("draft prompt", { submit = false }) -- insert only`. "This writes directly to the terminal's job channel, so it only works with the in-editor providers (`native`/`snacks`)." — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- Source signature: `@param opts { submit?: boolean, focus?: boolean }?` where "`submit` (default true) appends a carriage return so Claude submits the line; `focus` (default false) focuses the terminal after a successful send". The function "is synchronous and does NOT open the terminal: it requires one to already be running, otherwise it warns and returns false". — [lua/claudecode/terminal.lua](https://github.com/coder/claudecode.nvim/blob/main/lua/claudecode/terminal.lua)

How selection and at-mention context works

- Automatic tracking: the plugin sends a `selection_changed` JSON-RPC notification "whenever the user's selection changes" with `text`, `filePath`, `fileUrl` and a 0-based `selection` range. — [PROTOCOL.md](https://github.com/coder/claudecode.nvim/blob/main/PROTOCOL.md)
- What the CLI does with it (official docs, written for the JetBrains plugin, same protocol): "While connected, the CLI includes your current editor selection and the path of the active file as context on each prompt you send. The transcript shows a `⧉ Selected N lines from <file>` line when this happens." A `Read` deny rule for a path blocks this sharing. — [Claude Code docs: JetBrains](https://code.claude.com/docs/en/jetbrains.md)
- Explicit mention: `:ClaudeCodeSend` and `:ClaudeCodeAdd` broadcast an `at_mentioned` notification with `filePath`, `lineStart`, `lineEnd`. "`lineStart` and `lineEnd` are 0-based ... Claude Code CLI 2.1.312 adds 1 to each and shows the mention as `@<path>#L<start>-<end>`, or `@<path>#L<line>` for one line, with the path relative to its working directory." — [PROTOCOL.md](https://github.com/coder/claudecode.nvim/blob/main/PROTOCOL.md)
- `:ClaudeCodeAdd` takes 1-based editor lines and converts them (`claude_start_line = start_line - 1`); it validates that start <= end and that the file or directory exists. — [lua/claudecode/init.lua](https://github.com/coder/claudecode.nvim/blob/main/lua/claudecode/init.lua)
- Lua equivalent: `require("claudecode").send_at_mention(file_path, start_line, end_line, context)` with 0-indexed lines; if Claude is not connected it queues the mention and launches the terminal. The README recommends it for custom picker actions. — [lua/claudecode/init.lua](https://github.com/coder/claudecode.nvim/blob/main/lua/claudecode/init.lua), [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- v0.4.0 fix relevant to quick questions: "Quickly-made and single-line visual selections are now pushed to Claude reliably; selections are flushed synchronously on visual-mode exit and persist until the cursor moves, including in the external `/ide` flow and Select mode." — [CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md)
- The same reference format is official in the terminal CLI: the JetBrains shortcut inserts "file references such as `@src/auth.ts#L1-99`"; the VS Code shortcut (`Option+K`) inserts "an @-mention with the file path and line numbers, for example `@app.ts#5-10`". — [Claude Code docs: JetBrains](https://code.claude.com/docs/en/jetbrains.md), [Claude Code docs: VS Code](https://code.claude.com/docs/en/vs-code.md)
- `User ClaudeCodeSendComplete` autocmd (v0.4.0) fires once per file when a send is accepted while Claude is connected, with `data = { file_path, start_line, end_line, context }` (0-indexed). It "fires at acceptance time, not delivery — sending is debounced". — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)

Options

- `track_selection = true`, `visual_demotion_delay_ms = 50`, `focus_after_send = false` ("When true, successful sends focus the in-editor Claude terminal if already connected ... it has no effect with provider = "none"/"external""), `auto_start = true`, `log_level = "info"`, `terminal_cmd = nil`, `port_range = { min = 10000, max = 65535 }`. — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- `terminal.provider = "auto"` with values "`auto`, `snacks`, `native`, `external`, `none`, or custom provider table"; `terminal.split_side`, `split_width_percentage = 0.30`, `diff_split_width_percentage`, `auto_close`, `auto_insert`, `snacks_win_opts`, `fix_streamed_paste = "auto"`, `provider_opts.external_terminal_cmd` (string with `%s`, or a function). — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- There is no dedicated tmux provider. `provider = "none"` is described as "useful for advanced setups where you manage the CLI externally (tmux, kitty, separate terminal windows) while still using the WebSocket server and tools"; you launch Claude yourself with "`claude --ide` or launching claude and then selecting the IDE using the `/ide` command". — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- `diff_opts`: `layout = "vertical"` (also `"horizontal"`, `"unified"`), `open_in_new_tab = false`, `keep_terminal_focus = false`, `hide_terminal_in_new_tab = false`, `auto_resize_terminal = true`, `on_new_file_reject`. Accept with `:w` or `:ClaudeCodeDiffAccept`; reject with `:q` or `:ClaudeCodeDiffDeny`. `User ClaudeCodeDiffOpened` / `ClaudeCodeDiffClosed` autocmds exist. — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- Working directory options: `cwd_provider(ctx)`, `cwd`, `git_repo_cwd = true`. — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)

Tools Claude can call back into Neovim

- Tool files at the local checkout: `openFile`, `openDiff`, `getCurrentSelection`, `getLatestSelection`, `getOpenEditors`, `getWorkspaceFolders`, `getDiagnostics`, `checkDocumentDirty`, `saveDocument`, `close_tab`, `closeAllDiffTabs`. — [lua/claudecode/tools](https://github.com/coder/claudecode.nvim/tree/main/lua/claudecode/tools)
- Official docs say the model itself only sees `mcp__ide__getDiagnostics` (plus `mcp__ide__executeCode` in VS Code); "The rest are internal RPC the CLI uses for its own UI, such as opening diffs and reading selections". — [Claude Code docs: JetBrains](https://code.claude.com/docs/en/jetbrains.md), [Claude Code docs: VS Code](https://code.claude.com/docs/en/vs-code.md)
- The plugin's `getDiagnostics` reads `vim.diagnostic.get(nil)` or `vim.diagnostic.get(bufnr)`, i.e. every diagnostic namespace, not only LSP. v0.4.0 made it return "grouped URI-based payloads with editor-native ranges and severity names". — [get_diagnostics.lua](https://github.com/coder/claudecode.nvim/blob/main/lua/claudecode/tools/get_diagnostics.lua), [CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md)

Known issues and limits

- `send_to_terminal` / `:ClaudeCodeSendText` do not work with `external`/`none` providers ("there is no pane to write to (a warning is logged)"). — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md)
- v0.4.0 upgrade note: the native provider "now adopts only terminal buffers it started"; a terminal started by an older plugin version is no longer adopted and "the next open starts a second Claude session". — [CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md)
- Open issues on 2026-12-05 are mostly maintainer follow-ups; user-facing ones include #600 "diff: Neovim hangs at exit after SIGTERM during :%s in a nested autocmd (split layouts)", #599 "terminal: fall back when a cwd_provider result names no folder (E475 today)", #586 "cwd: git_root misses a worktree or submodule (.git file) when git cannot run". — [Issues](https://github.com/coder/claudecode.nvim/issues)
- Community extensions listed in the README: `pittcat/claude-fzf.nvim` (28 stars, last push 2026-01-25) and `claude-fzf-history.nvim`. — [README](https://github.com/coder/claudecode.nvim/blob/main/README.md), [claude-fzf.nvim](https://github.com/pittcat/claude-fzf.nvim)

### Inferences

- Zero-config path with the user's current setup: select lines with `V`, press `<leader>af` and type the question. The selection is attached automatically (`track_selection = true`), and the transcript should show `⧉ Selected N lines from <file>`. Pressing `<leader>as` first pins an explicit `@path#Lx-y` mention instead.
- One-key "ask" action (untested sketch). It builds the same `@<path>#L<start>-<end>` text the CLI itself displays for IDE mentions, asks for the question, and submits both with the documented `send_to_terminal`:

  ```lua
  -- UNTESTED sketch; needs a running snacks/native Claude terminal
  vim.keymap.set({ "n", "x" }, "<leader>aq", function()
    local l1, l2 = vim.fn.line("."), vim.fn.line(".")
    if vim.fn.mode():match("[vV\22]") then
      l1, l2 = vim.fn.line("v"), vim.fn.line(".")
      if l1 > l2 then l1, l2 = l2, l1 end
    end
    local path = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":.")
    local ref = l1 == l2 and ("@%s#L%d"):format(path, l1) or ("@%s#L%d-%d"):format(path, l1, l2)
    vim.ui.input({ prompt = "Ask Claude: " }, function(q)
      if not q or q == "" then return end
      require("claudecode.terminal").send_to_terminal(ref .. " " .. q, { focus = true })
    end)
  end, { desc = "Ask Claude about this line/selection" })
  ```

- Caveats for that sketch: (1) `send_to_terminal` returns false when no terminal is running, so run `:ClaudeCode` first or call `require("claudecode.terminal").open()` and retry; (2) the path must be relative to Claude's working directory, which differs from Neovim's cwd if `git_repo_cwd` or `cwd_provider` is set; (3) prefixing the text with `/btw ` would make it a side question that does not add to the review conversation (see section 2).
- A fully documented alternative that avoids typed references: call `:ClaudeCodeAdd % <l1> <l2>` and then `send_to_terminal(question, { submit = false })`. The mention is debounced and arrives asynchronously, so ordering against the typed question is not guaranteed; this is why the single-string version above is simpler.
- Because `getDiagnostics` reads all namespaces, any review findings loaded into `vim.diagnostic` (for example by CopilotChat's `Review` prompt or a custom script) become readable by the connected Claude session.
- With `provider = "none"` plus tmux, the equivalent of `send_to_terminal` would be the user's own `tmux send-keys`; the plugin gives no helper for it beyond the `ClaudeCodeSendComplete` event.

### Gaps

- I found no documentation stating that a typed `@path#L10-20` string is resolved by the terminal prompt identically to an IDE-sent `at_mentioned` event. The format is what the CLI displays and what the JetBrains shortcut inserts, but the sketch above was not run.
- Whether opening a `vim.ui.input` float (snacks/dressing) clears the tracked visual selection before submission is not documented; the changelog only says selections "persist until the cursor moves".
- The total open-issue count and any r/neovim or Hacker News sentiment about v0.4.0 were not collected.

## 2. Claude Code CLI features useful for review in 2026

### Takeaway

`/code-review` (alias `/review`) is now a bundled skill that reviews the current branch, a PR number, a branch, a path or a revision range in a fresh subagent, with effort levels and `--comment` (inline GitHub PR comments), `--fix`, `--max-findings`, and an `ultra` cloud mode; it also runs headless via `claude -p`. There is no official structured "findings to editor" output for the local review except `claude ultrareview --json`, so quickfix integration is a DIY step.

### Cited Findings

Local review command

- Signature: `/code-review [low|medium|high|xhigh|max|ultra] [--fix] [--comment] [--max-findings n|all|default] [pr#|branch|path]`. "Review the current diff, or a PR number, branch, or path you pass, for correctness bugs." Alias: `/review` (also `/ship:review`). — [Commands reference](https://code.claude.com/docs/en/commands.md)
- "The command works on any plan. The review runs in your own session, so it counts toward your plan's usage or API billing". — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Targets: `/code-review` (branch commits ahead of upstream plus uncommitted changes), `/code-review HEAD~15..HEAD`, `/code-review main...my-feature`, `/code-review abc1234^..abc1234`, `/code-review 1234` (PR by number), `/code-review src/auth`. — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Flags: "`--fix`: also asks Claude to apply the findings to your working tree after the review"; "`--comment`: posts the findings on a GitHub pull request as inline comments, or on a GitLab merge request as a single note"; `--max-findings <n>|all|default` (requires v2.1.288+); `--post` only for `ultra` on github.com PRs (v2.1.227+). — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Effort: "At `low`, the review reports the findings it's most confident in, so you see fewer false positives. From `medium` through `max`, the review broadens coverage." With no level typed, it reuses the last level. — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Execution: "In a terminal session, the review runs as a background subagent with its own context window, so it doesn't fill your conversation. The findings arrive in your conversation when the review completes." — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Instructions: "the review follows your `CLAUDE.md`, including in a non-interactive `-p` run. It doesn't read `REVIEW.md`", which only configures the managed service. — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Output: findings are "text in the reply" in terminal sessions and in "a `-p` run with text or JSON output"; only host apps such as the desktop app get a structured list through the `ReportFindings` tool (file location, one-sentence summary, category tag). — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Foreground run: "Run it in non-interactive mode, with the `-p` flag or the Agent SDK. Claude Code waits for the review and includes the findings in the response, except for `ultra`". — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Customizing: it is a bundled skill with "no `SKILL.md` file on disk"; you can "write a project or personal skill named `code-review` to replace `/code-review`" or "write a reviewer subagent or a review skill". — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- `/security-review`: "Analyze the changes on your current branch for security vulnerabilities. Reviews the diff between your branch and origin's default branch ... Needs an `origin` remote". No flags are documented. — [Commands reference](https://code.claude.com/docs/en/commands.md)
- Neighbours: `/simplify [target]` (cleanup only, applies fixes, "doesn't look for correctness bugs"), `/verify` (builds and runs the app), `/diff` (review working-tree changes), `/btw [question]` ("Ask a side question about the current session without adding to the conversation"), `/ide` ("Manage IDE integrations and show status"). `/pr-comments` was "Removed in v2.1.91. Ask Claude directly to view pull request comments instead." — [Commands reference](https://code.claude.com/docs/en/commands.md)
- PR-watching skills: `/ship [level] [pr] [+bot]`, `/steward [pr] [+bot]`, and `/autofix-pr [prompt]` (cloud session that "pushes fixes when CI fails or reviewers leave comments"; requires `gh`). These are for the author's own PR, not for reviewing someone else's. — [Commands reference](https://code.claude.com/docs/en/commands.md)

Ultrareview (cloud)

- `/code-review ultra [base|PR#]` launches "a fleet of reviewer agents in a cloud sandbox"; "every reported finding is independently reproduced and verified". Research preview. Typical duration "5 to 15 minutes". — [Ultrareview](https://code.claude.com/docs/en/ultrareview.md)
- Pricing: 3 one-time free runs on Pro, Max and Ultra; afterwards "typically $5 to $25 in usage credits depending on the size of the change". Requires claude.ai login; not available via Bedrock, Google Cloud or Foundry, or with Zero Data Retention. — [Ultrareview](https://code.claude.com/docs/en/ultrareview.md)
- Limits: "up to 500 changed files and 8,000 changed lines by default". — [Ultrareview](https://code.claude.com/docs/en/ultrareview.md)
- Scripting: `claude ultrareview [target]` "blocks until the remote review finishes, and prints the findings to stdout"; flags `--json` ("Print the raw `bugs.json` payload instead of the formatted findings"), `--timeout <minutes>` (default 45), `--post`, `--no-post`, `--trust-workspace`. Exit codes 0, 1, 130. — [Ultrareview](https://code.claude.com/docs/en/ultrareview.md)
- Posting: `--post` posts "a single plain comment from your own GitHub account. The comment isn't a review or an approval". — [Ultrareview](https://code.claude.com/docs/en/ultrareview.md)

Headless mode

- `claude -p "<prompt>"` runs non-interactively; `--output-format` takes `text`, `json` ("structured JSON with result, session ID, and metadata") or `stream-json`. JSON output includes `total_cost_usd`. — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)
- Official PR example: `gh pr diff "$1" | claude -p --append-system-prompt "You are a security engineer. Review for vulnerabilities." --output-format json`; the review text is in the `result` field. — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)
- Structured output: `--output-format json` with `--json-schema '<schema>'` puts validated output in the `structured_output` field. — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)
- Official linter example that yields quickfix-shaped text: `git diff main | claude -p "you are a typo linter. for each typo in this diff, report filename:line on one line and the issue on the next. return nothing else."` — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)
- Skills in `-p`: "User-invoked skills and custom commands work. To run one, start the prompt with `/skill-name`." — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)
- Permissions: `--allowedTools "Bash(git diff *),Bash(git log *)"`, `--permission-mode` (`auto`, `dontAsk`, `acceptEdits`, `plan`...), and "With Claude Code v2.1.302 or later, `claude -p` runs start in Manual mode when nothing sets a permission mode", so unapproved tool calls are denied. — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)
- `--bare` skips hooks, skills, MCP servers and CLAUDE.md and "doesn't use your subscription login" (needs `ANTHROPIC_API_KEY`). Piped stdin is capped at 10MB. — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)
- Other flags: `--append-system-prompt`, `--append-system-prompt-file`, `--system-prompt`, `--max-turns` (print mode only), `--max-budget-usd` (print mode only), `--agents` (JSON-defined subagents), `--agent`, `--ide` ("Automatically connect to IDE on startup if exactly one valid IDE is available"), `--from-pr` (session picker filtered to a PR), `--effort`. — [CLI reference](https://code.claude.com/docs/en/cli-reference.md)
- Follow-ups: `claude -p "..." --continue`, or capture `session_id` and `--resume "$session_id"`. — [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)

Custom reviewers

- Official read-only reviewer subagent example, `.claude/agents/reviewer.md`, with frontmatter `name: reviewer`, `tools: Read, Grep, Glob` and the body "You're reviewing code you didn't write. Compare the changed files against the spec you're given ... report only the gaps that affect correctness. Skip style." — [Best practices](https://code.claude.com/docs/en/best-practices.md)
- Example prompt: "use a subagent to review the rate limiter diff against SPEC.md, check every requirement is implemented and the listed edge cases have tests, report gaps that affect correctness and skip style". — [Best practices](https://code.claude.com/docs/en/best-practices.md)

Posting comments and CI

- With `gh` signed in, "Claude will open pull requests and read review comments without any explanation from you". — [Best practices](https://code.claude.com/docs/en/best-practices.md)
- `gh pr review [<number>|<url>|<branch>]` supports `--approve`, `--comment`, `--request-changes`, `-b/--body`, `-F/--body-file`; it has no per-line flags. `gh pr diff` supports `--name-only`, `--patch`, `--color`. — [GitHub CLI manual](https://cli.github.com/manual/gh_pr_review)
- GitHub's official MCP server (34,992 stars, v2.3.0 on 2026-11-24) exposes `pull_request_read` (methods `get`, `get_diff`, `get_files`, `get_review_comments`, `get_reviews`...), `pull_request_review_write` ("create, submit, delete" plus `resolve_thread`), `add_comment_to_pending_review` (`path`, `line`, `side`, `startLine`, `subjectType`), `add_reply_to_pull_request_comment`, `request_copilot_review`. — [github/github-mcp-server](https://github.com/github/github-mcp-server)
- Claude Code GitHub Action: `anthropics/claude-code-action@v1` (10,207 stars, last push 2026-12-05). Setup with `/install-github-app`; secrets `ANTHROPIC_API_KEY` or `CLAUDE_CODE_OAUTH_TOKEN` (from `claude setup-token`). — [Claude Code GitHub Actions](https://code.claude.com/docs/en/github-actions.md), [claude-code-action](https://github.com/anthropics/claude-code-action)
- Review workflow from the docs: triggers `pull_request: [opened, synchronize, ready_for_review, reopened]`, `plugin_marketplaces: "https://github.com/anthropics/claude-plugins-official.git"`, `plugins: "code-review@claude-plugins-official"`, `prompt: "/code-review:code-review --comment ${{ github.repository }}/pull/${{ github.event.pull_request.number }}"`, `claude_args: '--allowedTools "mcp__github_inline_comment__create_inline_comment"'`. "Claude posts its review on the pull request, as an inline comment on each issue it finds or as one summary comment when it finds none." It skips drafts, closed PRs, trivial PRs and PRs that already have a Claude comment. — [Claude Code GitHub Actions](https://code.claude.com/docs/en/github-actions.md)
- Interactive mode: commenting `@claude ...` on a PR or issue triggers a run; the commenter needs write access. — [Claude Code GitHub Actions](https://code.claude.com/docs/en/github-actions.md)
- `anthropics/claude-code-security-review` is a separate security-review Action (7,272 stars, last push 2026-02-11, no releases). — [claude-code-security-review](https://github.com/anthropics/claude-code-security-review)

### Inferences

- Lowest-friction PR review from the existing Neovim setup: `gh pr checkout <n>`, open the Claude terminal, then `:ClaudeCodeSendText /code-review high <n>` (or type it). Because the PR branch is checked out, the reviewer subagent can read surrounding code, not only the diff.
- `gh pr diff <n> | claude -p ...` reviews the diff only unless the command runs inside the checked-out repo with read tools allowed; the docs note piping "means Claude doesn't need Bash permission to read it", which also means it has less context by default.
- DIY findings to quickfix (untested): ask for `path:line: message` lines (as in the official typo-linter example) and load them with `:cexpr system(...)` / `:cgetexpr` and an `errorformat` of `%f:%l: %m`; or request `--json-schema` output with `{file, line, severity, message}` items and feed `structured_output` to `vim.fn.setqflist()` or `vim.diagnostic.set()`.
- For posting, `/code-review --comment <n>` is the documented one-step route to inline comments. Manual routes are a pending review through the GitHub MCP tools or `gh api`, since `gh pr review` only posts a review body.
- The user's `gh` is 2.46.0 from March 2024; upgrading is prudent before relying on Claude-driven `gh` flows.

### Gaps

- The docs do not say which mechanism local `/code-review --comment` uses for GitHub (the Action uses an inline-comment MCP tool; GitLab uses `glab`). Whether it needs a newer `gh` than 2.46.0 is unknown.
- The schema of `claude ultrareview --json` (`bugs.json`) is not documented on the page I read.
- Whether `--json-schema` composes with a `/code-review` skill invocation in `-p` mode is undocumented; a plain custom prompt is the safe assumption.
- Line numbers produced by an LLM for a piped diff can be diff-relative or wrong; no source quantified this.

## 3. Alternatives and complements for quick in-editor Q&A with line context

### Takeaway

For "ask about these lines" on top of the Claude Code CLI, the two best options are claudecode.nvim's own `send_to_terminal` (section 1) and CodeCompanion's CLI interaction (`:CodeCompanionCLI Ask`, `#{this}`), which the user already has installed at v20.5.0. sidekick.nvim offers the same pattern with `{this}`/`{selection}` variables but duplicates what is installed; greggh/claude-code.nvim, avante.nvim and mcphub.nvim are redundant for this use case.

### Cited Findings

Maintenance snapshot (GitHub API, 2026-12-05)

| Plugin | Stars | Last push | Latest release | Neovim |
| --- | --- | --- | --- | --- |
| [coder/claudecode.nvim](https://github.com/coder/claudecode.nvim) | 3,177 | 2026-12-03 | v0.4.0 (2026-11-09) | >= 0.8 |
| [olimorris/codecompanion.nvim](https://github.com/olimorris/codecompanion.nvim) | 6,966 | 2026-12-04 | v20.5.0 (2026-12-03) | >= 0.12 |
| [folke/sidekick.nvim](https://github.com/folke/sidekick.nvim) | 2,835 | 2026-09-08 | v2.3.0 (2026-03-20) | >= 0.11.2 |
| [avante-corp/avante.nvim](https://github.com/avante-corp/avante.nvim) (was yetone/) | 18,221 | 2026-12-05 | v0.5.0 (2026-10-31) | >= 0.11 |
| [nickjvandyke/opencode.nvim](https://github.com/nickjvandyke/opencode.nvim) | 3,935 | 2026-10-30 | v1.0.2 (2026-09-14) | not checked |
| [CopilotC-Nvim/CopilotChat.nvim](https://github.com/CopilotC-Nvim/CopilotChat.nvim) | 3,643 | 2026-10-23 | v4.7.4 (2025-10-01) | >= 0.10 |
| [greggh/claude-code.nvim](https://github.com/greggh/claude-code.nvim) | 2,104 | 2026-02-04 | v0.4.3 (2025-03-21) | not checked |
| [ravitemer/mcphub.nvim](https://github.com/ravitemer/mcphub.nvim) | 1,794 | 2026-01-18 | v6.2.0 (2025-07-31) | not checked |
| [ThePrimeagen/99](https://github.com/ThePrimeagen/99) | 4,745 | 2026-06-12 | none | not checked |
| [carlos-algms/agentic.nvim](https://github.com/carlos-algms/agentic.nvim) | 671 | 2026-11-08 | none | not checked |
| [sudo-tee/opencode.nvim](https://github.com/sudo-tee/opencode.nvim) | 986 | 2026-12-01 | none | not checked |

olimorris/codecompanion.nvim (v20.5.0, local checkout)

- Requires Neovim 0.12: the plugin entry file checks `vim.fn.has("nvim-0.12")`. — [plugin/codecompanion.lua](https://github.com/olimorris/codecompanion.nvim/blob/main/plugin/codecompanion.lua)
- Config schema: "`strategies` is renamed to `interactions`" (v17.33.0 to v18.0.0 upgrade notes), and "`variables` are renamed to `editor_context`" (v18.7.0 to v19.0.0). Adapters are set per interaction, for example `interactions = { chat = { adapter = "anthropic" }, inline = { adapter = "anthropic" } }`, or `adapter = { name = "ollama", model = "qwen3:8b" }`. The upgrade file already has a "v20.0.1 to v21.0.0" section. — [doc/configuration/upgrading.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/configuration/upgrading.md), [doc/getting-started.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/getting-started.md)
- "CodeCompanion has six commands ... None are mapped to keys by default." `:CodeCompanionChat [prompt]`, `:CodeCompanionChat Toggle`, `:CodeCompanionChat Add` ("Add the visual selection to the last chat buffer"), `:CodeCompanionChat Changes` ("Open every file the LLM has changed in the quickfix list"), `:CodeCompanion [prompt]` (inline), `:CodeCompanionCLI ...`, `:CodeCompanionCodeReview ...`, `:CodeCompanionActions`, `:CodeCompanionCmd <prompt>`. — [doc/commands.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/commands.md)
- Editor context syntax is now `#{name}`: `#{buffer}` (also `#{buffer:init.lua}`, with `{diff}`/`{all}` sync parameters), `#{buffers}`, `#{code_review}`, `#{diagnostics}`, `#{diff}` ("The staged and unstaged git diff"), `#{messages}`, `#{quickfix}`, `#{selection}`, `#{terminal}`, `#{viewport}`. There is no `#lsp` entry in this list. — [doc/usage/chat-buffer/editor-context.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/chat-buffer/editor-context.md)
- Slash commands documented: `/buffer`, `/file`, `/symbols`, `/fetch`, `/compact`, `/fork`, `/mcp`, `/mcp-prompts`, `/rules`, `/skills`, `/tools`, `/resume`, `/save`, `/share`, `/now`, `/help`, `/command`, `/rename`, `/file-from-url`, `/skills-group`, `/acp_session_options`. — [doc/usage/chat-buffer/slash-commands.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/chat-buffer/slash-commands.md)
- Chat send keys: "`<C-s>` in insert mode or `<CR>` in normal mode". Inline questions: "If you ask a question rather than for a change, such as "what does this function do?", the LLM replies without editing and the reply opens in a float." — [doc/getting-started.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/getting-started.md), [doc/usage/inline.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/inline.md)
- CLI interaction (runs Claude Code in a Neovim terminal): `:CodeCompanionCLI`, `:CodeCompanionCLI <prompt>`, `:CodeCompanionCLI! <prompt>` (send and submit), `:CodeCompanionCLI Ask` ("Write the prompt in a buffer with editor context, then save to send it"), `:CodeCompanionCLI Install` (writes hooks into `~/.claude/settings.json`), `:CodeCompanionCLI Resume`. — [doc/commands.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/commands.md), [doc/usage/cli.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/cli.md)
- Line context in the CLI interaction: "`#{this}` is only available in the CLI interaction. It's the current buffer in normal mode and the selection in visual mode". With a selection the agent receives "What does the selected code in @your_file_path do?" plus "Selected code from @your_file_path (lines 3-4)" and the code. Typed context: `#selection` becomes `@lua/codecompanion/init.lua (lines 12-30)`; `#line`, `#buffer`, `#buffers`, `#diagnostics`, `#quickfix` also work. — [doc/usage/cli.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/cli.md)
- Documented ask keymap: `vim.keymap.set({ "n", "v" }, "<LocalLeader>cp", function() return require("codecompanion").cli({ prompt = true }) end)`. "In normal mode, this opens the prompt input. In visual mode, the selection is sent along with your prompt." Add-context keymap: `require("codecompanion").cli("#{this}", { focus = false })`. — [doc/usage/cli.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/cli.md)
- `cli()` options: `agent`, `focus` (default true), `submit` (default false), `prompt`, `resume`, `width`, `height`. "By default, a prompt is typed into the agent but not submitted". — [doc/usage/cli.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/cli.md)
- CLI agents must be configured: "CodeCompanion ships with no agents defined". Example: `interactions = { cli = { agent = "claude_code", agents = { claude_code = { cmd = "claude", args = {}, resume_args = { "--continue" }, description = "Claude Code CLI", provider = "terminal" } } } }`. — [doc/configuration/cli.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/configuration/cli.md)
- ACP: the `claude_code` chat adapter needs Zed's `claude-agent-acp` and a token from `claude setup-token` (`CLAUDE_CODE_OAUTH_TOKEN`) or an API key. "Agents only work in the chat buffer." The adapter repo is now `agentclientprotocol/claude-agent-acp` (2,837 stars, v0.115.0 on 2026-12-04). — [doc/configuration/adapters-acp.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/configuration/adapters-acp.md), [claude-agent-acp](https://github.com/agentclientprotocol/claude-agent-acp)
- Prompt library: `require("codecompanion").prompt("docs")`, `:CodeCompanion /docs`, and `/alias` in chat for prompts with `is_slash_cmd = true`. — [doc/usage/prompt-library.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/prompt-library.md)
- CodeCompanion configures MCP servers natively under `mcp.servers`. — [doc/configuration/mcp.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/configuration/mcp.md)

folke/sidekick.nvim

- Requirements: "Neovim >= 0.11.2"; Copilot LSP only for NES. "The AI CLI integration works independently with any CLI tool (Claude, Gemini, etc.) and doesn't require Copilot"; disable NES with `opts = { nes = { enabled = false } }`. — [sidekick.nvim README](https://github.com/folke/sidekick.nvim)
- Context variables: `{buffers}`, `{file}`, `{position}`, `{line}`, `{selection}`, `{diagnostics}`, `{diagnostics_all}`, `{quickfix}`, `{function}`, `{class}`, and `{this}` ("If the current buffer is a file, it resolves to `{position}`. Otherwise ... appends the current `{selection}`"). — [sidekick.nvim README](https://github.com/folke/sidekick.nvim)
- Built-in prompts: `changes` ("Can you review my changes?"), `diagnostics`, `diagnostics_all`, `document`, `explain` ("Explain {this}"), `fix`, `optimize`, `review` ("Can you review {file} for any issues or improvements?"), `tests`, `quickfix`. — [sidekick.nvim README](https://github.com/folke/sidekick.nvim)
- API and commands: `require("sidekick.cli").send({ msg = "{this}" })`, `.prompt()`, `.toggle({ name = "claude", focus = true })`, `.select()`, `.focus()`, `.close()`; `:Sidekick cli send|prompt|toggle|show|hide|focus|select|close`. — [sidekick.nvim README](https://github.com/folke/sidekick.nvim)
- Suggested keys in the README spec: `<c-.>` focus, `<leader>aa` toggle, `<leader>as` select, `<leader>ad` detach, `<leader>at` send `{this}`, `<leader>af` send `{file}`, `<leader>av` send `{selection}`, `<leader>ap` prompt picker, `<leader>ac` toggle Claude. CLI window defaults: `q`, `<c-q>`, `<c-z>`, `<c-p>` ("Insert prompt or context"). — [sidekick.nvim README](https://github.com/folke/sidekick.nvim)
- Session persistence through `cli.mux = { backend = "tmux" | "zellij", enabled = false }` (off by default). A Snacks picker action `require("sidekick.cli.picker.snacks").send(...)` sends grep results "with line numbers and positions". — [sidekick.nvim README](https://github.com/folke/sidekick.nvim)

CopilotChat.nvim (local checkout 2026-10-23)

- Requires Neovim 0.10+, curl 8+, and "Copilot chat in the IDE enabled in GitHub settings". — [CopilotChat README](https://github.com/CopilotC-Nvim/CopilotChat.nvim/blob/main/README.md)
- Resources: `#buffer:active`, `#buffer:listed` ("replaces old #buffers"), `#buffer:visible`, `#file:src/main.lua`, `#gitdiff:staged` (`unstaged` default, `staged`, or commit SHA), `#selection`, `#url:...`, `#glob`, `#grep`, `#clipboard`; `@copilot` grants tool use. — [CopilotChat README](https://github.com/CopilotC-Nvim/CopilotChat.nvim/blob/main/README.md)
- Prompts: `Explain`, `Review` ("Comprehensive code review with line-specific issue reporting"), `Fix`, `Optimize`, `Docs`, `Tests`, `Commit`; invoked as `:CopilotChat<PromptName>`. Chat mappings include `gqa` ("Add all answers from chat to quickfix") and `gqd` ("Add all diffs from chat to quickfix"). — [CopilotChat README](https://github.com/CopilotC-Nvim/CopilotChat.nvim/blob/main/README.md)
- The `Review` prompt's callback parses `line=N: message` and `line=A-B: message` lines and calls `vim.diagnostic.set(vim.api.nvim_create_namespace('copilot-chat-diagnostics'), source.bufnr, diagnostics)` with severity WARN. — [prompts.lua](https://github.com/CopilotC-Nvim/CopilotChat.nvim/blob/main/lua/CopilotChat/config/prompts.lua)

Others

- avante.nvim: "currently only compatible with Neovim 0.11.0 or later"; `:AvanteAsk [question] [position]` ("Ask AI about your code"), `:AvanteChat`, `:AvanteEdit`; an "ACP Support" section says "Avante provides a set of default providers (codex, gemini, claude-code,...)" configured under `acp_providers`. Confirmed against the upstream README on 2026-12-05 (v0.5.0 released 2026-10-31); the `claude-agent-acp` command name for the `claude-code` provider was seen only in the older local checkout (2026-05-30). — [avante.nvim README](https://github.com/avante-corp/avante.nvim)
- opencode.nvim (repo moved to nickjvandyke): recommended keymaps `require("opencode").ask("@this: ")` on `<C-a>`, `.select()` on `<C-x>`, `.operator("@this")` on `go`/`goo`; "Defaults to "main", supporting OpenCode v2". It drives the OpenCode TUI/server, not the Claude Code CLI. — [opencode.nvim README](https://github.com/nickjvandyke/opencode.nvim)
- greggh/claude-code.nvim: README documents `:ClaudeCode`, `:ClaudeCodeContinue`, `:ClaudeCodeResume`, `:ClaudeCodeVerbose` and terminal window options; I found no selection or line-context feature in it. Last release v0.4.3 on 2025-03-21. — [greggh/claude-code.nvim](https://github.com/greggh/claude-code.nvim)
- ThePrimeagen/99 (4,745 stars, last push 2026-06-12, no releases): its README calls it "an agentic workflow that is meant to meld the current programmers ability with the amazing powers of LLMs", says it is "Officially in beta", and warns "It will happen that apis will disapear or be changed." — [ThePrimeagen/99](https://github.com/ThePrimeagen/99)
- Other 2026 newcomers seen by description only: carlos-algms/agentic.nvim ("Agentic Chat Interface directly in Neovim with ACP providers"), ampcode/amp.nvim (200 stars, last push 2026-08-03). — [agentic.nvim](https://github.com/carlos-algms/agentic.nvim), [amp.nvim](https://github.com/ampcode/amp.nvim)
- One practitioner write-up (joshukraine/dotfiles, 429 stars, "Last reviewed: 2026-07-01") retired claudecode.nvim in favour of sidekick.nvim so that "Claude runs as a plain process in a plain tmux pane" beside Neovim. It lists what was given up: real-time selection tracking, native diff review in a Neovim split, open-editors awareness, `openFile` with line targeting, and LSP diagnostics access. Its keymaps send a file reference, the current line, `file:line:col` position, or the visual selection. Single-author opinion. — [joshukraine/dotfiles: claude-code-neovim.md](https://raw.githubusercontent.com/joshukraine/dotfiles/master/claude/claude-code-neovim.md)

### Inferences

- Best "ask about these lines" experience for a Claude Code CLI user: (a) claudecode.nvim's automatic selection plus a `send_to_terminal` keymap, because it keeps one Claude session with IDE diffs and diagnostics; (b) CodeCompanion's `cli({ prompt = true })`, which gives a real prompt buffer with completion and history but runs a second, separate Claude terminal unless the user standardizes on it.
- The two could share one session: claudecode.nvim's WebSocket server still starts with `auto_start`, and a `claude` process started by CodeCompanion with `args = { "--ide" }` should connect to it. This is untested.
- Redundant given claudecode.nvim: greggh/claude-code.nvim (a terminal wrapper, and both plugins define `:ClaudeCode`), sidekick.nvim's CLI half (same pattern, no IDE protocol), avante.nvim (a separate agent UI), and mcphub.nvim (no commits since 2026-01-18, while CodeCompanion has native MCP and Claude Code has its own MCP config).
- CopilotChat is the only installed plugin that already turns AI review output into `vim.diagnostic` entries, but it reviews a selection or buffer with a Copilot model, not a PR with repo context. The user's `copilot.lua` spec has `enabled = false`, so CopilotChat authentication may not work as configured.
- The user's CodeCompanion spec sets `model = 'claude-sonnet-4-20250514'` beside `adapter = 'anthropic'`; the current docs put the model inside `adapter = { name = ..., model = ... }`, so that line likely has no effect and names an old model.
- opencode.nvim has the nicest purpose-built `ask()` UX, but adopting it means switching agent CLI.
- The tmux trade-off is real for this user: sidekick.nvim (with `cli.mux` enabled) or claudecode.nvim's `provider = "none"` put Claude in a tmux pane that survives Neovim restarts, but the first loses the IDE protocol entirely and the second loses `send_to_terminal`. Keeping the snacks provider preserves selection tracking, diffs, diagnostics and the programmatic ask.

### Gaps

- A grep of every file under `doc/` in CodeCompanion v20.5.0 finds no `#lsp` / `#{lsp}` editor context, so it does not exist in the current docs; I did not trace when it was removed or renamed.
- The READMEs of agentic.nvim and amp.nvim were not read.
- A targeted search returned no r/neovim or Hacker News threads from 2025–2026, so community preference between these plugins is evidenced only by the single dotfiles write-up above.

## 4. AI PR review plugins and tools that surface findings in the editor or hand annotations to an agent

### Takeaway

There is a large 2026 crop of "annotate lines locally, export to an agent" tools, led by tuicr (TUI, can also post real PR reviews) and CodeCompanion's built-in Code Review (beta), but the reverse direction, AI findings shown as quickfix or diagnostics for a PR, is only covered by very small plugins (agentic-review.nvim, quickfix-review.nvim, mrcritic.nvim) and by CopilotChat's `Review` prompt for a selection. No mature, widely adopted "Claude PR review to quickfix" plugin was found.

### Cited Findings

Human annotations handed to an agent (mature options)

- CodeCompanion Code Review (beta, in v20.5.0, already installed): `:CodeCompanionCodeReview` opens a review tab of changes since the last snapshot; `:CodeCompanionCodeReview Branch` reviews "every change on the branch since it left the default branch"; `:CodeCompanionCodeReview Comment` comments "on the current line or visual selection" from any buffer. Comments show "as virtual text wherever the file is open". — [doc/usage/code-review.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/code-review.md)
- Review window keys: `ga` accept hunk, `gr` revert hunk, `gc` comment, `gC` edit pending comments, `gs` "Share the review with an agent outside of CodeCompanion", `u` undo, `i`/`I` open the real file, `]h`/`[h` next/previous row, `?` help. — [doc/usage/code-review.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/code-review.md)
- Handoff to an external Claude Code session: "`gs` to move your comments to a `review.md` file and copy its path", then paste "Please action my code review: /path/to/review.md". Inside CodeCompanion use `#{code_review}`. The baseline is the git ref `refs/worktree/codecompanion/baseline`, usable as `:DiffviewOpen refs/worktree/codecompanion/baseline`. — [doc/usage/code-review.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/code-review.md)
- Limitations stated: "Code reviews are in beta"; "Comments are stored against line numbers, which drift if the file changes a lot before you send them". Options live under `interactions.code_review` (`enabled`, `display.comments`, `keymaps`, `opts.auto_accept`, `opts.storage_dir`). — [doc/usage/code-review.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/code-review.md), [doc/configuration/code-review.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/configuration/code-review.md)
- tuicr (agavra/tuicr): 3,725 stars, v0.30.0 on 2026-11-23, last push 2026-12-04. "A code review TUI with vim keybindings". `tuicr -w` (uncommitted), `tuicr -r main..HEAD`, `tuicr pr 125`. Keys: `c`/`C` comment line/file, `v`/`V` range, `r`/`R` mark reviewed, `y` copy review, `:submit` "Post the review to the PR's forge" (Comment, Approve, Request changes, Draft; GitHub via `gh`). Install: `brew install tuicr`. — [tuicr README](https://github.com/agavra/tuicr)
- tuicr agent hooks: `tuicr --stdout` prints the markdown; a bundled skill "lets your agent open tuicr in a cmux, Rex, tmux, Zellij or Herdr split pane, then read your comments when you are done"; `tuicr review add --session <slug> --target-file src/main.rs --line 42 "Handle the empty case"` adds comments without the TUI. — [tuicr README](https://github.com/agavra/tuicr)
- review.nvim (georgeguimaraes): 178 stars, v1.12.0 on 2026-10-14. Requires Neovim >= 0.10, codediff.nvim, nui.nvim. Commands `:Review`, `:Review commits [SHA|REV1 REV2]`, `:Review branch [TARGET [BASE]]`, `:Review note`, `:Review export`, `:Review preview`, `:Review sidekick`, `:Review list`, `:Review close`. Diff keys `i` add comment, `F` file comment, `r` mark reviewed, `c` list, `C` export to clipboard, `S` send to sidekick.nvim, `q` close. Typed comments (Note, Suggestion, Issue, Praise); export lines look like ``1. **[ISSUE]** `src/api.ts:23` - ...``; `export.on_export = function(markdown, comments)` callback. — [review.nvim README](https://github.com/georgeguimaraes/review.nvim)
- codediff.nvim (esmuellert): 1,654 stars, v4.2.2 on 2026-12-04, "Live code review for Neovim with VSCode style diffs"; it is review.nvim's diff backend. — [codediff.nvim](https://github.com/esmuellert/codediff.nvim)
- remark.nvim (smnatale): 43 stars, last push 2026-12-04, requires Neovim >= 0.12. `:RemarkDone` copies all comments with snippets "ready to paste into Claude Code"; `:RemarkExport [name]` exports with "`clipboard`, `buffer`, `github`, `quickfix`, `loclist` or your own"; `:RemarkExport github` "turns your comments into a pending review on the PR". — [remark.nvim README](https://github.com/smnatale/remark.nvim)
- Smaller annotate-and-export plugins: postilla.nvim (22 stars; `:PostillaStart`, `:PostillaComment`, `:PostillaDiff [rev]`, `:PostillaPreview`, `:PostillaDone`), meow.review.nvim (15 stars; Neovim >= 0.11; typed annotations, auto-registered avante/codecompanion exporters), vuki656/review.nvim (61 stars), paul-enz/reviewr.nvim (26), ploMP4/draven.nvim (27). — [postilla.nvim](https://github.com/eltonsst/postilla.nvim), [meow.review.nvim](https://github.com/meowshed/meow.review.nvim), [vuki656/review.nvim](https://github.com/vuki656/review.nvim)
- Terminal diff reviewers outside Neovim: modem-dev/hunk (9,957 stars, "Review-first terminal diff viewer for agentic coders"), umputun/revdiff (978 stars), backnotprop/plannotator (16,565 stars, v0.29.19 on 2026-12-05, "shape, decide, plan, annotate, review code"). Descriptions only; READMEs not read. — [hunk](https://github.com/modem-dev/hunk), [revdiff](https://github.com/umputun/revdiff), [plannotator](https://github.com/backnotprop/plannotator)

AI findings brought back into the editor (all small or partial)

- agentic-review.nvim (AlucarDWeb): 2 stars, last push 2026-11-12. "Code review in Neovim with a read-only coding agent next to the diff, on a branch or a GitHub pull request." Needs Neovim 0.10+, `claude` or `pi`, and `gh`. Commands `Review`, `ReviewAsk`, `ReviewComment`, `ReviewCommentAll` ("Send every finding to GitHub"), `ReviewThread`, `ReviewSubmit`, `ReviewFiles`, `ReviewFindings`, and `:ReviewRefs` ("Send every `path:line` in the last answer to the quickfix list"). Actions `explain`, `explore`, `deep`, `ask`, `review` via `require("agentic_review").action(name)`. — [agentic-review.nvim README](https://github.com/AlucarDWeb/agentic-review.nvim)
- quickfix-review.nvim (leolaurindo): 6 stars, last push 2026-09-29, Neovim 0.10+. "bi-directional coding-agent workflow: send your location-aware notes to an agent, then receive its findings back as notes at the relevant files and ranges". The agent writes `.quickfix-review/agent-response.json` plus a `.ready` marker; a bundled skill defines the payload. — [quickfix-review.nvim README](https://github.com/leolaurindo/quickfix-review.nvim)
- mrcritic.nvim (alrad1): 0 stars, last push 2026-12-01. GitHub PR review in Neovim plus "a local AI agent (Claude Code, Codex, pi, any CLI) that learns from your past reviews and pre-checks new PRs"; `S` submits one atomic review. — [mrcritic.nvim README](https://github.com/alrad1/mrcritic.nvim)
- code-review.nvim (muzomer): 1 star, last push 2026-12-05. Threads live in a JSON file; agents read, reply and resolve "through a small CLI"; thread list opens as a quickfix list; a headless `claude -p --output-format stream-json` agent is supported. — [code-review.nvim README](https://github.com/muzomer/code-review.nvim)
- CopilotChat.nvim's `Review` prompt writes findings to `vim.diagnostic` (namespace `copilot-chat-diagnostics`) for the reviewed selection. — [prompts.lua](https://github.com/CopilotC-Nvim/CopilotChat.nvim/blob/main/lua/CopilotChat/config/prompts.lua)
- CodeCompanion: `:CodeCompanionChat Changes` opens "every file the LLM has changed in the quickfix list"; `#{quickfix}` shares the quickfix list with the model. — [doc/commands.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/commands.md), [editor-context.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/chat-buffer/editor-context.md)
- Official Claude routes that produce machine-readable findings: `claude ultrareview --json` and `claude -p ... --output-format json --json-schema ...`. — [Ultrareview](https://code.claude.com/docs/en/ultrareview.md), [Run Claude Code programmatically](https://code.claude.com/docs/en/headless.md)

PR-in-Neovim plugins (context; likely covered by another researcher)

- pwntester/octo.nvim: 3,418 stars, last push 2026-11-25, no tagged releases. The user's config has `octo.lua.disabled`. — [octo.nvim](https://github.com/pwntester/octo.nvim)
- Others seen: emrearmagan/atlas.nvim (430 stars), gh-tui-tools/gh-review.nvim (30), 0xKitsune/pr.nvim (20, last push 2026-04-03), undont/differ.nvim (59). — [atlas.nvim](https://github.com/emrearmagan/atlas.nvim), [gh-review.nvim](https://github.com/gh-tui-tools/gh-review.nvim), [pr.nvim](https://github.com/0xKitsune/pr.nvim)
- sindrets/diffview.nvim has had no push since 2024-08-02 (5,904 stars). — [diffview.nvim](https://github.com/sindrets/diffview.nvim)
- barrettruth/diffs.nvim (212 stars, last push 2026-12-02, "treesitter syntax highlighting for diffs") has a `:Diff review` command, "full-repo review diff with qflist/loclist navigation" (`:Diff review ++nountracked` excludes untracked files), and `:Diff files`. Its README mentions no AI agent, annotation or comment feature. — [diffs.nvim](https://github.com/barrettruth/diffs.nvim)

### Inferences

- The dependable pipeline today is two separate halves: an official Claude review (`/code-review <PR#>`, optionally `--comment`) for AI findings, and tuicr, CodeCompanion Code Review or review.nvim for the human's own line comments. A finished "AI findings as diagnostics on a PR" plugin does not exist at meaningful adoption.
- tuicr is the only tool found where an agent can add findings (`tuicr review add ...`) to a session that the human then reads, edits and posts with `:submit`. That gives a human gate between AI findings and PR comments, at the cost of leaving Neovim for a tmux pane.
- review.nvim's `export.on_export` callback could call `require("claudecode.terminal").send_to_terminal(markdown)` to deliver comments to the running Claude session in one step (untested).
- The sub-10-star plugins match the requested feature most closely but carry obvious bus-factor risk; treat them as references for a personal script rather than dependencies.

### Gaps

- None of the small plugins was installed or run; feature claims are from READMEs only.
- `gh search` keyword queries returned little, so the list relies on topic search (`neovim-plugin` plus "review") and may miss plugins without that topic.
- "diffs.nvim agent" does not correspond to a feature of barrettruth/diffs.nvim: its README has a quickfix-navigable review diff but nothing agent-related. Other plugins named diffs.nvim were not searched.
- PowerReview (a .NET CLI plus Neovim plugin with an MCP server, seen in one search snippet) was not verified.

## 5. Hosted AI reviewers that complement a human reviewer

### Takeaway

All hosted reviewers surface findings the same way, as PR comments, so in a Neovim workflow they appear wherever PR threads are read (octo.nvim, tuicr, `gh`), not as native diagnostics. Published accuracy numbers are almost entirely vendor-run and contradict each other; the only consistent signals are that no tool catches most issues and that precision varies widely.

### Cited Findings

| Reviewer | How it runs and what it posts | Pricing basics | Source |
| --- | --- | --- | --- |
| Claude Code Review (managed) | Team and Enterprise only; several agents plus "a verification step"; inline comments ranked by severity, a summary, and a check run named "Claude Code Review"; `@claude review` comment trigger; levels Quick, Standard, Deep; `REVIEW.md` customization read from the base branch; reads diff and surrounding code "without building or running your code" | Billed on tokens via usage credits to the organization; no flat price; launch blog said reviews "generally average $15–25" and take "around 20 minutes" | [Code Review docs](https://code.claude.com/docs/en/code-review.md), [costs](https://code.claude.com/docs/en/code-review-costs.md), [Anthropic blog, 2026-03-09](https://claude.com/blog/code-review) |
| Claude Code GitHub Action | Your own CI runners; `/code-review:code-review --comment` posts inline comments; `@claude` mentions | Actions minutes plus API tokens, or a subscription OAuth token | [GitHub Actions docs](https://code.claude.com/docs/en/github-actions.md) |
| GitHub Copilot code review | Assign Copilot as reviewer or enable automatic reviews; suggested fixes; "analyzes your entire repository"; custom rules in `.github/copilot-instructions.md`, `.github/instructions/**/*.instructions.md`, `AGENTS.md`; available on GitHub.com, GitHub CLI, Mobile, VS Code, Visual Studio, Xcode, JetBrains | Not in Copilot Free; consumes AI credits, estimated about $0.25 (Lite), $1.50 (Balanced), $10 (Max) per review | [GitHub Docs](https://docs.github.com/en/copilot/concepts/agents/code-review) |
| CodeRabbit | PR reviews plus a CLI (`coderabbit review`, alias `cr`) with `--committed`, `--uncommitted`, `--base`, `--deep`, `--agent` (NDJSON), and a Claude Code plugin with a `/coderabbit:code-review` skill | Essentials $24/dev/month annual ($30 monthly), Team $48 ($60), Advanced $72 ($90); free for public repos; overage $0.25 per reviewed file | [CLI docs](https://docs.coderabbit.ai/cli/overview), [Pricing](https://www.coderabbit.ai/pricing) |
| Greptile | PR reviewer with codebase context, learning, cross-repo context | Starter free (1 developer, 50 credits/month); Pro $1 per credit, no seat fee; base review 1 credit, Plus 3, Apex 10 | [Pricing](https://www.greptile.com/pricing) |
| Graphite "AI Reviews" | Part of the Graphite PR platform; the pricing page no longer uses the names Diamond or Graphite Agent | Hobby free (limited); Starter $20/user/month annual (limited); Team $40/user/month annual (unlimited) | [Pricing](https://graphite.com/pricing) |
| Cursor Bugbot | Runs on each PR update or on a `cursor review` / `bugbot run` comment; comments with fix suggestions, "Fix in Cursor" / "Fix in Web" links, optional Autofix via a cloud agent; rules in `.cursor/BUGBOT.md`; GitHub, GitLab, Bitbucket, Azure DevOps | Usage-based; no per-seat number on the docs page | [Bugbot docs](https://docs.grok.com/build/agents-window/bugbot) |
| Sourcery | PR reviews, summaries, security checks | Free for public repos; Pro $12/dev/month annual ($15 monthly); Team $24 ($30) | [Pricing](https://www.sourcery.ai/pricing) |

Accuracy evidence

- Anthropic's self-reported internal numbers (2026-03-09): "Before, 16% of PRs got substantive review comments. Now 54% do."; "on large PRs (over 1,000 lines changed), 84% get findings, averaging 7.5 issues"; "On small PRs under 50 lines, that drops to 31%, averaging 0.5 issues"; "less than 1% of findings are marked incorrect". — [Anthropic blog](https://claude.com/blog/code-review)
- Augment Code's vendor-run benchmark (published 2025-12-11, updated 2026-06-18; 50 PRs across Sentry, Grafana, Cal.com, Discourse, Keycloak), precision / recall / F-score: Augment 65/55/59, Cursor Bugbot 60/41/49, Greptile 45/45/45, Codex Code Review 68/29/41, CodeRabbit 36/43/39, Claude Code 23/51/31, GitHub Copilot 20/34/25. Augment ranks itself first. — [Augment Code blog](https://www.augmentcode.com/blog/we-benchmarked-7-ai-code-review-tools-on-real-world-prs-here-are-the-results)
- Greptile's vendor-run benchmark (July 2025; 50 reintroduced bugs in 5 open-source repos, default settings), catch rate: Greptile 82%, Bugbot 58%, Copilot 52%, CodeRabbit 44%, Graphite 6%. It states false positives "did not affect the catch rate" and reports no noise figures. — [Greptile benchmarks](https://www.greptile.com/benchmarks.md)
- Academic c-CRAB benchmark (arXiv 2603.23448, March 2026; PR-Agent, Devin, Claude Code, Codex): existing review agents together solve only "around 40% of the c-CRAB tasks", and agent reviews often address different aspects than human reviews. — [arXiv 2603.23448](https://arxiv.org/abs/2603.23448)
- Vendor caveats: GitHub says "Copilot is not guaranteed to spot all problems or issues in a pull request" and "Always validate Copilot's feedback carefully"; Anthropic says "A review with no findings doesn't mean your code is error-free or secure." — [GitHub Docs](https://docs.github.com/en/copilot/concepts/agents/code-review), [Code Review docs](https://code.claude.com/docs/en/code-review.md)
- Search-snippet level only (pages not successfully read): a GitHub/Microsoft "ReviewBench" (Oct 2026) reportedly puts Copilot first at 40.1% grounded F1, while The New Stack's headline says "An independent one tells a different story"; Martian's Code Review Bench (Feb 2026) is reported with conflicting leaders (CodeRabbit at 51.2% F1 in CodeRabbit's write-up versus Cubic at 64.9% in The New Stack's account). — [The New Stack](https://thenewstack.io/github-reviewbench-code-review/)

### Inferences

- Anthropic's "less than 1% marked incorrect" and Augment's "23% precision" for Claude Code are not comparable: one measures explicit developer rejections of a verified multi-agent managed service on Anthropic's own PRs, the other measures matches to "golden comments" for an unspecified Claude Code configuration in a competitor's benchmark.
- For a solo reviewer driving things from Neovim, the hosted bots add value as a pre-pass that is already on the PR when review starts; their comments are then read through the same PR-thread tooling as human comments.
- Managed Claude Code Review requires a Team or Enterprise organization, so for an individual the practical Claude options are local `/code-review`, `/code-review ultra`, or the GitHub Action.
- CodeRabbit's CLI with `--agent` NDJSON output is the only hosted reviewer found with a documented machine-readable local output that could be mapped to quickfix entries without prompt engineering.

### Gaps

- No independent, standardized benchmark covering Claude Code, Copilot, CodeRabbit, Greptile and Bugbot together was verified. ReviewBench and Martian numbers above are unverified snippets and conflict.
- Bugbot and Copilot plan prices and included review quotas were not confirmed on vendor pricing pages. The Bugbot docs URL on cursor.com redirected to docs.grok.com with mixed "Cursor" and "Grok Build" branding; I did not verify the ownership situation, nor the relationship implied by Graphite's pricing page linking to cursor.com.
- No vendor publishes false-positive rates measured by a third party; secondhand blog figures (for example CodeRabbit "11–12% false positives") were not traceable to a method and are omitted.
- Graphite's reviewer product naming history (Diamond, Graphite Agent) could not be confirmed from the current pricing page.

## 6. Evidence and practitioner guidance on using LLMs for code review effectively

### Takeaway

The evidence supports using AI review as a second, independent pass that is given full repository context, asked for few high-confidence correctness findings with file-and-line evidence, and then verified by the human. The best-documented failure modes are noise (low precision), missed issues that need cross-file context, and reviewers anchoring on whatever the AI flagged.

### Cited Findings

Empirical studies

- Controlled experiment, 29 experts, over 50 hours of recorded reviews (Tufano et al., arXiv 2411.11401, November 2024): reviewers considered most LLM-identified issues valid, but they focused on the code locations the LLM pointed to rather than searching elsewhere; those starting from an automated review found more low-severity issues but not more high-severity issues; the support did not save time and did not increase confidence. Evidence date 2024, older than the requested window. — [arXiv 2411.11401](https://arxiv.org/abs/2411.11401)
- Industrial case study (Cihan et al., ICSE 2025 SEIP track; tool based on Qodo PR-Agent; 4,335 PRs in three projects, 1,568 with automated reviews): 73.8% of automated comments were resolved; average PR closure time rose from 5 hours 52 minutes to 8 hours 20 minutes; drawbacks included faulty reviews, unnecessary corrections and irrelevant comments. — [arXiv 2412.18531](https://arxiv.org/abs/2412.18531)
- Mixed-methods study at a large multinational software company (Newman, Bird, Butler, Murphy-Hill; arXiv 2611.18939, submitted 2026-11-13; 24 interviews and 2,590 survey respondents): AI shifts the human reviewer's role toward design and intent; AI-assisted authoring increases reviewer burden; using AI for review "was not associated with less difficulty keeping up with PR volume"; most useful adaptations were resourcing review, shifting burden upstream to authors, and directing reviewer attention to what matters most. — [arXiv 2611.18939](https://arxiv.org/abs/2611.18939)
- c-CRAB (arXiv 2603.23448, March 2026): review agents solve about 40% of tasks derived from human review comments and tend to raise different concerns than humans. — [arXiv 2603.23448](https://arxiv.org/abs/2603.23448)
- Field study at WirelessCar Sweden AB (Aðalsteinsson et al., arXiv 2505.16339, 2025-05-22; preprint): two prototype variants were compared, LLM-generated reviews provided upfront versus on-demand interaction, both with a retrieval-augmented context pipeline. "AI-led reviews are overall more preferred", but the preference depended on the reviewer's familiarity with the codebase and on the severity of the pull request. Reported pain points of traditional review were context switching and insufficient contextual information; stated concerns about the tool were false positives and trust. — [arXiv 2505.16339](https://arxiv.org/abs/2505.16339)

Vendor and practitioner guidance

- Use a reviewer with fresh context: `/code-review` "reviews the diff in a fresh subagent that never saw your conversation. It isn't swayed by the reasoning that produced the code." Also: "A fresh reviewer does help, because it hasn't seen your reasoning, which is a different thing from delegating." — [Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)
- Constrain scope to cut noise: "Don't drop the `skip style` part of that prompt. A reviewer that's asked to find problems will always find *something*. If you fix every finding, you end up with extra abstraction layers and tests for cases that can't happen." — [Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)
- Trade coverage for confidence explicitly: "At `low`, the review reports the findings it's most confident in, so you see fewer false positives." — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md)
- Ask for evidence: "ask Claude for *evidence*: the command it ran and its output ... "All tests pass" on its own tells you very little". — [Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)
- Review against intent: have the reviewer "compare the changed files against the spec you're given, check that every requirement is implemented and the listed edge cases have tests". — [Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)
- Raise effort for unfamiliar code: use `/effort high` or `xhigh` for "a bug in code you didn't write ... or a schema change where Claude has to find every reader of the old shape". — [Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)
- Verification as a pipeline stage: Anthropic's managed review runs Find, Verify ("checks the candidate findings against the code and filters out false positives"), Rank, Post; ultrareview "independently reproduced and verified" findings. — [Code Review docs](https://code.claude.com/docs/en/code-review.md), [Ultrareview](https://code.claude.com/docs/en/ultrareview.md)
- Context beats diff-only: Augment attributes misses mainly to retrieval, "the model never sees the relevant code" (dependent modules, type definitions, caller/callee chains, related tests), and warns "tools that push recall higher often become noisy". Vendor source. — [Augment Code blog](https://www.augmentcode.com/blog/we-benchmarked-7-ai-code-review-tools-on-real-world-prs-here-are-the-results)
- Size effect: Anthropic reports findings on 84% of PRs over 1,000 changed lines versus 31% of PRs under 50 lines. — [Anthropic blog](https://claude.com/blog/code-review)
- Static limits: the managed review "works from reading the diff and the surrounding code, without building or running your code"; `/verify` exists to catch "the kind of problem that tests and typechecks miss". — [Code Review docs](https://code.claude.com/docs/en/code-review.md), [Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)

### Inferences

- Order of operations matters given the anchoring result: form your own read of the PR (or at least of the risky files) before opening the AI findings, and use AI questions ("explain the intent of these lines", "who else calls this?") during your own pass rather than starting from its list.
- A workable prompt shape for PR review, consistent with the sources: run in the checked-out repo; ask for correctness and security only, "skip style"; require `path:line`, a one-sentence failure scenario and the evidence for each finding; ask for findings ranked by risk and capped in number; then ask a second, fresh pass to try to refute each finding before you spend time on it.
- Treat "no findings" as no information, especially on small diffs and for behaviour that needs execution, concurrency reasoning or cross-service knowledge.
- AI review is unlikely to reduce review load by itself (Newman et al.; Cihan et al.'s longer closure times); its value is in catching additional defects and in faster comprehension, so budget time for triage of its comments.

### Gaps

- I found no 2025–2026 controlled experiment that measures automation bias or cognitive load for developers triaging AI review comments; the closest is the 2024 Tufano et al. experiment.
- All studies above were read at abstract level only; full-paper details (issue categories missed, effect sizes) were not extracted.
- No study was found comparing "full repo context" against "diff only" for the same model under controlled conditions; the claim rests on vendor explanations and product design.
- No engineering-blog or r/neovim/Hacker News practitioner threads were retrieved, so practitioner guidance here is mostly vendor documentation.

## 7. Recommended AI stack for this user

### Takeaway

Keep claudecode.nvim as the single hub and add one keymap built on `send_to_terminal` for quick questions; use Claude Code's own `/code-review <PR#>` (escalating to `ultra` for large or risky PRs) for AI findings; use CodeCompanion's already-installed Code Review or tuicr for your own line comments; drop or ignore the overlapping plugins.

### Cited Findings

- Quick ask: `:ClaudeCodeSendText {text}` / `require("claudecode.terminal").send_to_terminal(text, { submit, focus })` exist since v0.4.0 and the installed checkout (2026-12-03) includes them; selection is shared automatically with `track_selection = true`. — [claudecode.nvim README](https://github.com/coder/claudecode.nvim/blob/main/README.md), [CHANGELOG](https://github.com/coder/claudecode.nvim/blob/main/CHANGELOG.md)
- Side questions that should not pollute the review conversation: `/btw [question]`. — [Commands reference](https://code.claude.com/docs/en/commands.md)
- Alternative ask UI already installed: `require("codecompanion").cli({ prompt = true })` and `:CodeCompanionCLI Ask`, after defining `interactions.cli.agents.claude_code`. — [codecompanion doc/usage/cli.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/cli.md)
- AI PR review: `/code-review [level] [--comment] <PR#>` locally on any plan; `/code-review ultra <PR#>` for a verified cloud pass (3 free runs, then about $5–25); `/security-review` for a security pass on the current branch. — [Review locally with /code-review](https://code.claude.com/docs/en/code-review-local.md), [Ultrareview](https://code.claude.com/docs/en/ultrareview.md), [Commands reference](https://code.claude.com/docs/en/commands.md)
- Own comments to agent or PR: `:CodeCompanionCodeReview Comment` / `Branch` with `gs` export to `review.md` (beta); or tuicr `tuicr pr <n>` with `:submit` to post a real GitHub review. — [codecompanion doc/usage/code-review.md](https://github.com/olimorris/codecompanion.nvim/blob/main/doc/usage/code-review.md), [tuicr README](https://github.com/agavra/tuicr)
- Automated pre-pass on the user's own repos: `anthropics/claude-code-action@v1` with the `code-review` plugin and `--comment`, set up through `/install-github-app`. — [Claude Code GitHub Actions](https://code.claude.com/docs/en/github-actions.md)
- Installed Claude Code is 2.1.337, the latest release (v2.1.337, 2026-12-04), so every version-gated flag cited above (`--max-findings` v2.1.288, `--post` v2.1.227) is available. — [anthropics/claude-code](https://github.com/anthropics/claude-code)

### Inferences

Suggested stack, in priority order:

1. Quick questions (keep it minimal): rely on automatic selection sharing (`V` to select, `<leader>af`, type) and add the `<leader>aq` sketch from section 1 for a one-step "question plus `@file#Lx-y`". Consider a second mapping that prefixes `/btw ` for throwaway questions. Add the README's `cmd = {...}` list and `snacks_picker_list` filetype to the lazy spec, and optionally `focus_after_send = true`.
2. PR review session: `gh pr checkout <n>`; read the diff yourself first; then in the Claude terminal run `/code-review high <n>` (use `low` when you want only high-confidence findings). Ask Claude to restate findings as `path:line: message` and load them with `:cexpr`/`:cgetexpr`, or ask it to open each location (it can call `openFile`). Verify each finding before acting. Post with `/code-review --comment <n>` only after triage, or write your own comments.
3. Deep pass for large or risky PRs: `/code-review ultra <n>`, mindful of the three free runs and per-run cost.
4. Your own annotations: try CodeCompanion's `:CodeCompanionCodeReview Comment` since it is already installed (beta), or tuicr in a tmux pane if you want to post real inline PR reviews with a human gate.
5. Hosted complement: enable Copilot code review or the Claude Code GitHub Action on repositories you control, as an advisory first pass.
6. Simplify the config: remove greggh/claude-code.nvim from disk if it is no longer in a spec; leave avante.nvim and mcphub.nvim out of the review workflow (mcphub is stale); keep CopilotChat only if the Copilot subscription is active and its `Review` to diagnostics feature is wanted; fix the CodeCompanion adapter/model line and add a `cli.agents.claude_code` entry if its CLI or Code Review features are used; upgrade `gh` from 2.46.0.

Where another tool is better than the Claude-CLI-based option:

- Posting a human-written, multi-comment PR review from the terminal: tuicr (`:submit`) or a PR plugin such as octo.nvim, not Claude.
- Prebuilt "AI findings as diagnostics": only CopilotChat's `Review` prompt does this out of the box, and only for a selection.
- Machine-readable local review output without prompt engineering: CodeRabbit CLI `--agent` (NDJSON).

### Gaps

- None of the recommended keymaps or pipelines was executed in the user's environment; step 2's quickfix step and the `<leader>aq` sketch need a quick manual test.
- Whether CodeCompanion's Code Review (beta) and claudecode.nvim's diff handling interfere when both are active in one session was not tested.
- Cost per local `/code-review` run on the user's plan is not documented as a number; it "counts toward your plan's usage".
