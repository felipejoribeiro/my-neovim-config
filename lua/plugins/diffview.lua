-- Maintained fork of sindrets/diffview.nvim (upstream frozen since 2024-06).
-- Same `require('diffview')` module and :Diffview* commands.
return {
  'dlyongemallo/diffview-plus.nvim',
  version = '*',
  cmd = { 'DiffviewOpen', 'DiffviewToggle', 'DiffviewFileHistory', 'DiffviewClose' },
  dependencies = {
    'nvim-lua/plenary.nvim',
  },
  keys = {
    -- merge-base diff of the current branch/PR (see lua/core/pr_review.lua)
    {
      '<leader>vd',
      function()
        require('core.pr_review').diff()
      end,
      desc = 'Diff vs merge-base',
    },
    { '<leader>vh', '<cmd>DiffviewOpen HEAD~1<CR>', desc = 'Diff last commit' },
    { '<leader>vv', '<cmd>DiffviewToggle<CR>', desc = 'Toggle diffview' },
    { '<leader>vc', '<cmd>DiffviewClose<CR>', desc = 'Close diffview' },
    { '<leader>v', '<cmd>DiffviewFileHistory<CR>', mode = 'v', desc = 'History of selection' },
  },
  config = function()
    require('diffview').setup({
      enhanced_diff_hl = true,
      default_args = {
        -- right side of the diff is the real on-disk file: LSP, lint, gd, K all work
        DiffviewOpen = { '--imply-local' },
      },
      -- old version on top, new below (diffview calls stacked "vertical");
      -- g<C-x> cycles back to side by side
      view = {
        default = { layout = 'diff2_vertical' },
        file_history = { layout = 'diff2_vertical' },
      },
    })
  end,
}
