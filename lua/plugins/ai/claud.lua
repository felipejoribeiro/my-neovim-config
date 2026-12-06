local function set_claude_profile()
  local cwd = vim.fn.getcwd()
  if string.match(cwd, 'miio') then
    vim.env.CLAUDE_CONFIG_DIR = os.getenv('HOME') .. '/.claude-miio'
  end
end

vim.api.nvim_create_autocmd({ 'VimEnter', 'DirChanged' }, { callback = set_claude_profile })

-- The path and revision of a diffview buffer that is not on disk (the old side of
-- a diff): from diffview's current view, else parsed from its buffer name
-- diffview://<git dir>/<rev>/<path>.
-- Returns path, revision label, side ('old' | 'new').
local function diffview_source(bufnr, name)
  local ok, lib = pcall(require, 'diffview.lib')
  local view = ok and lib.get_current_view() or nil
  local layout = view and view.cur_layout
  for _, win in ipairs(layout and layout.windows or {}) do
    local f = win.file
    if f and f.bufnr == bufnr and f.path then
      local rev = f.rev
      local label = rev and rev.commit and rev:abbrev(10)
        or (rev and rev.stage and ('the index (stage %d)'):format(rev.stage))
        or 'an earlier revision'
      return f.path, label, win == layout.a and 'old' or 'new'
    end
  end
  local rev, path = name:match('^diffview://.-/%.git/([^/]+)/(.+)$')
  if path then
    return path, rev, 'old'
  end
end

-- Ask Claude about the current line / visual selection: prompts for a question and
-- sends it to Claude (starting it if needed).
--  * a file on disk (the right side of a diff): "@file#Lx-y <question>"
--  * a buffer that is not on disk (the left/old side of a diff, deleted code):
--    the selected lines themselves, labelled with their path, revision and lines.
-- prefix '/btw ' asks a side question that does not derail the main session.
local function ask(prefix)
  return function()
    local l1, l2 = vim.fn.line('.'), vim.fn.line('.')
    if vim.fn.mode():match('[vV\22]') then
      l1 = vim.fn.line('v')
      if l1 > l2 then
        l1, l2 = l2, l1
      end
      vim.api.nvim_feedkeys(vim.keycode('<Esc>'), 'nx', false)
    end
    local bufnr = vim.api.nvim_get_current_buf()
    local file = vim.api.nvim_buf_get_name(bufnr)
    local lines = l1 == l2 and ('L%d'):format(l1) or ('L%d-%d'):format(l1, l2)
    local label, build

    if file ~= '' and not file:match('^%a[%w+.-]*://') then
      local ref = ('@%s#%s'):format(vim.fn.fnamemodify(file, ':.'), lines)
      label = ref
      build = function(question)
        return ref .. ' ' .. question
      end
    elseif file == 'diffview://null' then
      vim.notify('Ask Claude: this side of the diff is empty (the file does not exist here)', vim.log.levels.WARN)
      return
    else
      local path, rev, side = diffview_source(bufnr, file)
      local code = table.concat(vim.api.nvim_buf_get_lines(bufnr, l1 - 1, l2, false), '\n')
      local where
      if path then
        local now = vim.uv.fs_stat(path) and ('the file on disk is @' .. path) or 'the file is not on disk now'
        where = side == 'old'
            and ('the old version of %s at %s, %s (left side of the diff: code this change removed or replaced; %s)'):format(
              path,
              rev,
              lines,
              now
            )
          or ('%s at %s, %s (right side of the diff; %s)'):format(path, rev, lines, now)
      else
        where = ('%s, %s'):format(file ~= '' and file or 'an unnamed buffer', lines)
      end
      label = path and ('%s@%s#%s (%s)'):format(path, rev, lines, side) or lines
      build = function(question)
        return ('%s\n\nAbout this code from %s:\n```%s\n%s\n```'):format(
          question,
          where,
          vim.bo[bufnr].filetype,
          code
        )
      end
    end

    vim.ui.input({ prompt = 'Ask Claude (' .. label .. '): ' }, function(question)
      if not question or question == '' then
        return
      end
      require('core.pr_review').send_to_claude(prefix .. build(question))
    end)
  end
end

return {
  'coder/claudecode.nvim',
  dependencies = {
    'folke/snacks.nvim',
    { 'S1M0N38/ccusage.nvim', version = '1.*', opts = {} },
  },
  opts = {
    terminal = {
      snacks_win_opts = {
        keys = {
          nav_h = {
            '<C-h>',
            function()
              vim.cmd('stopinsert')
              vim.cmd('TmuxNavigateLeft')
            end,
            mode = 't',
            desc = 'Navigate left',
          },
          nav_j = {
            '<C-j>',
            function()
              vim.cmd('stopinsert')
              vim.cmd('TmuxNavigateDown')
            end,
            mode = 't',
            desc = 'Navigate down',
          },
          nav_k = {
            '<C-k>',
            function()
              vim.cmd('stopinsert')
              vim.cmd('TmuxNavigateUp')
            end,
            mode = 't',
            desc = 'Navigate up',
          },
          nav_l = {
            '<C-l>',
            function()
              vim.cmd('stopinsert')
              vim.cmd('TmuxNavigateRight')
            end,
            mode = 't',
            desc = 'Navigate right',
          },
        },
      },
    },
  },
  keys = {
    { '<leader>a', nil, desc = 'AI/Claude Code' },
    { '<leader>ac', '<cmd>ClaudeCode<cr>', desc = 'Toggle Claude' },
    { '<leader>af', '<cmd>ClaudeCodeFocus<cr>', desc = 'Focus Claude' },
    { '<leader>ar', '<cmd>ClaudeCode --resume<cr>', desc = 'Resume Claude' },
    { '<leader>aC', '<cmd>ClaudeCode --continue<cr>', desc = 'Continue Claude' },
    { '<leader>am', '<cmd>ClaudeCodeSelectModel<cr>', desc = 'Select Claude model' },
    { '<leader>ab', '<cmd>ClaudeCodeAdd %<cr>', desc = 'Add current buffer' },
    { '<leader>as', '<cmd>ClaudeCodeSend<cr>', mode = 'v', desc = 'Send to Claude' },
    { '<leader>aq', ask(''), mode = { 'n', 'x' }, desc = 'Ask Claude about line/selection' },
    { '<leader>aQ', ask('/btw '), mode = { 'n', 'x' }, desc = 'Side question to Claude (/btw)' },
    {
      '<leader>as',
      '<cmd>ClaudeCodeTreeAdd<cr>',
      desc = 'Add file',
      ft = { 'NvimTree', 'neo-tree', 'oil', 'minifiles', 'netrw' },
    },
    -- Diff management
    { '<leader>aa', '<cmd>ClaudeCodeDiffAccept<cr>', desc = 'Accept diff' },
    { '<leader>ad', '<cmd>ClaudeCodeDiffDeny<cr>', desc = 'Deny diff' },
  },
}
