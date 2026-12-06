-- PR review helpers: merge-base diffs with real (LSP-attached) files,
-- commit-by-commit history, gitsigns review mode and Claude /code-review.
-- GitHub comments/reviews themselves are handled by ghlite.nvim (lua/plugins/ghlite.lua).
local M = {}

local function run(cmd)
  local r = vim.system(cmd, { text = true }):wait()
  if r.code ~= 0 then
    return nil
  end
  return vim.trim(r.stdout or '')
end

-- Base to compare against: the PR's real base branch when the current branch has
-- a PR, otherwise the remote default branch (origin/HEAD, main, master, dev).
function M.base_ref()
  local base = run({ 'gh', 'pr', 'view', '--json', 'baseRefName', '-q', '.baseRefName' })
  if base and base ~= '' then
    run({ 'git', 'fetch', '--quiet', 'origin', base })
    return 'origin/' .. base
  end
  local head = run({ 'git', 'symbolic-ref', '--quiet', '--short', 'refs/remotes/origin/HEAD' })
  if head and head ~= '' then
    return head
  end
  for _, ref in ipairs({ 'origin/main', 'origin/master', 'origin/dev' }) do
    if run({ 'git', 'rev-parse', '--verify', '--quiet', ref }) then
      return ref
    end
  end
  vim.notify('PR review: could not find a base branch', vim.log.levels.WARN)
end

function M.merge_base()
  local ref = M.base_ref()
  if not ref then
    return nil
  end
  return run({ 'git', 'merge-base', ref, 'HEAD' }), ref
end

-- While reviewing, saving a file must not reformat it (that would add hunks to the PR).
local function review_mode(on)
  vim.g.disable_autoformat = on
  vim.notify('PR review mode ' .. (on and 'ON (autoformat off)' or 'OFF (autoformat on)'))
end

-- Whole PR as a side-by-side diff; right side is the real file (--imply-local default_args).
function M.diff()
  local ref = M.base_ref()
  if not ref then
    return
  end
  review_mode(true)
  vim.cmd(('DiffviewOpen %s...HEAD'):format(ref))
end

-- Commit-by-commit review of the PR.
function M.history()
  local ref = M.base_ref()
  if not ref then
    return
  end
  vim.cmd(('DiffviewFileHistory --range=%s...HEAD --right-only --no-merges'):format(ref))
end

-- Gitsigns against the merge base in every buffer, all PR hunks in quickfix:
-- read the PR in ordinary buffers with ]q / [q.
function M.signs_on()
  local mb = M.merge_base()
  if not mb then
    return
  end
  review_mode(true)
  local gs = require('gitsigns')
  gs.change_base(mb, true, function()
    vim.schedule(function()
      gs.setqflist('all')
    end)
  end)
end

function M.signs_off()
  require('gitsigns').reset_base(true)
  review_mode(false)
end

-- Send text to the Claude terminal, opening Claude first when it is not running:
-- waits until the new session has connected back to Neovim, then sends.
-- opts.submit (default true) presses Enter after the text.
function M.send_to_claude(text, opts)
  local send_opts = { focus = true, submit = not (opts and opts.submit == false) }
  local terminal = require('claudecode.terminal')
  local bufnr = terminal.get_active_terminal_bufnr()
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    terminal.send_to_terminal(text, send_opts)
    return
  end
  terminal.open()
  vim.notify('Starting Claude…', vim.log.levels.INFO)
  local claudecode = require('claudecode')
  local deadline = vim.uv.now() + 30000
  local function try()
    if claudecode.is_claude_connected() then
      -- connected means the TUI is up; give its input box a moment
      vim.defer_fn(function()
        terminal.send_to_terminal(text, send_opts)
      end, 400)
    elseif vim.uv.now() < deadline then
      vim.defer_fn(try, 250)
    else
      vim.fn.setreg('+', text)
      vim.notify('Claude did not start in time; the text is in the clipboard', vim.log.levels.WARN)
    end
  end
  vim.defer_fn(try, 250)
end

-- Ask Claude for its /code-review of this PR.
function M.claude_code_review()
  local n = run({ 'gh', 'pr', 'view', '--json', 'number', '-q', '.number' })
  if not n or n == '' then
    vim.notify('No PR for the current branch', vim.log.levels.WARN)
    return
  end
  M.send_to_claude('/code-review ' .. n)
end

-- Restore autoformat when a diffview closes.
vim.api.nvim_create_autocmd('User', {
  pattern = 'DiffviewViewClosed',
  callback = function()
    if vim.g.disable_autoformat then
      review_mode(false)
    end
  end,
})

local function map(lhs, rhs, desc)
  vim.keymap.set('n', lhs, rhs, { desc = 'PR: ' .. desc })
end

map('<leader>pD', M.diff, 'diffview vs merge-base (real files, LSP)')
map('<leader>ph', M.history, 'commit by commit')
map('<leader>pg', M.signs_on, 'gitsigns vs merge-base + hunks to quickfix')
map('<leader>pG', M.signs_off, 'end gitsigns review mode')
map('<leader>pi', M.claude_code_review, 'Claude /code-review (terminal open)')
map('<leader>pf', '<cmd>cbuffer | copen<cr>', 'AI review output buffer -> quickfix')

return M
