-- GitHub PR review from normal buffers: comments from any file (LSP attached),
-- PR threads as diagnostics + quickfix, pending reviews, resolve, viewed files.
-- All review keys live under <leader>p (see also lua/core/pr_review.lua).

-- `claude -p` review whose output is one finding per line (path:line: ...),
-- so `:cbuffer` in the output buffer turns it into a quickfix list.
local ai_review_prompt = table.concat({
  'Review the GitHub pull request checked out in this repository.',
  'Get the diff with `gh pr diff` and read the surrounding code as needed.',
  'Report only real problems (bugs, security, data loss, broken contracts, missing error handling),',
  'most severe first, one per line, formatted exactly as',
  '`path:line: [blocking|non-blocking] message` with paths relative to the repository root.',
  'No preamble and no summary.',
}, ' ')

local ai_review_cmd = "claude -p '"
  .. ai_review_prompt:gsub("'", "'\\''")
  .. "' --allowedTools 'Read,Grep,Glob,Bash(gh pr diff:*),Bash(gh pr view:*),Bash(git diff:*),Bash(git log:*),Bash(git show:*)'"

-- Send exported review comments to the running Claude terminal (not submitted,
-- so you can add instructions); fall back to the clipboard.
local function to_claude(markdown)
  require('core.pr_review').send_to_claude(markdown, { submit = false })
end

return {
  'daliusd/ghlite.nvim',
  dependencies = { 'lewis6991/async.nvim' },
  cmd = {
    'GHLitePRList',
    'GHLitePRSelect',
    'GHLitePRCheckout',
    'GHLitePRView',
    'GHLitePRDiff',
    'GHLitePRDiffview',
    'GHLitePRLoadComments',
    'GHLitePRAddComment',
    'GHLitePRAddPRComment',
    'GHLitePRUpdateComment',
    'GHLitePRDeleteComment',
    'GHLitePRResolveComment',
    'GHLitePRUnresolveComment',
    'GHLitePRToggleFileViewed',
    'GHLitePROpenComment',
    'GHLitePRStartReview',
    'GHLitePRSubmitReview',
    'GHLitePRDiscardReview',
    'GHLitePRApprove',
    'GHLitePRRequestChanges',
    'GHLitePRExportComments',
    'GHLiteCommitView',
  },
  config = function()
    require('ghlite').setup({
      view_split = 'vsplit',
      diff_split = 'tabnew',
      diff_tool = 'diffview',
      comment_split = 'split',
      comment_wrap = true,
      comments_quickfix = 'fill',
      refresh_interval = 60, -- pick up new comments/threads while reviewing
      pr_commands = {
        { name = 'AI Review (claude)', cmd = ai_review_cmd, key = 'cr' },
      },
      agent = {
        output = to_claude,
      },
    })
  end,
  keys = {
    -- open
    { '<leader>pl', '<cmd>GHLitePRList<cr>', desc = 'PR: list (co checkout, <CR> open)' },
    { '<leader>po', '<cmd>GHLitePRCheckout<cr>', desc = 'PR: pick and checkout' },
    { '<leader>pv', '<cmd>GHLitePRView<cr>', desc = 'PR: view (description, checks, files)' },
    { '<leader>pd', '<cmd>GHLitePRDiff<cr>', desc = 'PR: diff with threads (gf to file)' },
    {
      '<leader>pc',
      '<cmd>GHLitePRLoadComments<cr>',
      desc = 'PR: threads -> diagnostics + quickfix',
    },
    -- comment
    { '<leader>pa', '<cmd>GHLitePRAddComment<cr>', desc = 'PR: comment on line' },
    { '<leader>pa', ':GHLitePRAddComment<cr>', mode = 'x', desc = 'PR: comment on range' },
    { '<leader>pm', '<cmd>GHLitePRAddPRComment<cr>', desc = 'PR: top-level comment' },
    { '<leader>pe', '<cmd>GHLitePRUpdateComment<cr>', desc = 'PR: edit my comment' },
    { '<leader>px', '<cmd>GHLitePRDeleteComment<cr>', desc = 'PR: delete my comment' },
    { '<leader>pr', '<cmd>GHLitePRResolveComment<cr>', desc = 'PR: resolve thread' },
    { '<leader>pR', '<cmd>GHLitePRUnresolveComment<cr>', desc = 'PR: unresolve thread' },
    { '<leader>pb', '<cmd>GHLitePROpenComment<cr>', desc = 'PR: open comment in browser' },
    { '<leader>pw', '<cmd>GHLitePRToggleFileViewed<cr>', desc = 'PR: toggle file viewed' },
    -- review
    { '<leader>ps', '<cmd>GHLitePRStartReview github<cr>', desc = 'PR: start pending review' },
    { '<leader>pS', '<cmd>GHLitePRSubmitReview<cr>', desc = 'PR: submit review' },
    { '<leader>pX', '<cmd>GHLitePRDiscardReview<cr>', desc = 'PR: discard pending review' },
    { '<leader>pA', '<cmd>GHLitePRApprove<cr>', desc = 'PR: approve' },
    { '<leader>pC', '<cmd>GHLitePRRequestChanges<cr>', desc = 'PR: request changes' },
    -- hand review threads to Claude
    { '<leader>pE', '<cmd>GHLitePRExportComments<cr>', desc = 'PR: export threads to Claude' },
  },
}
