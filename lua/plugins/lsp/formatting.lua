require('core.utils')
require('core.lsp_identifiers')

return {
  'stevearc/conform.nvim',
  event = { 'BufReadPre', 'BufNewFile' },
  config = function()
    local conform = require('conform')

    -- INFO: keymaps
    vim.keymap.set('n', 'gf', function()
      conform.format({ lsp_fallback = true, async = false, timeout_ms = 500 })
    end, { desc = 'Format buffer' })

    local python_formatter = CHECK_RUFF() and { 'ruff_format' } or { 'black', 'isort' }

    conform.setup({
      formatters_by_ft = {
        css = { 'prettier' },
        scss = { 'prettier' },
        html = { 'prettier' },
        json = { 'prettier' },
        yaml = { 'prettier' },
        markdown = { 'prettier' },
        graphql = { 'prettier' },
        lua = { 'stylua' },
        gdscript = { 'gdformat' },
        python = python_formatter,
        go = { 'gofumpt', 'goimports-reviser', 'golines' },
        sql = { 'sqlfmt' }, -- WARNING: install sqlfmt
      },
      -- skipped while reviewing a PR (vim.g.disable_autoformat, see core/pr_review.lua),
      -- so saving a file under review never adds formatting-only hunks
      format_after_save = function(bufnr)
        if vim.g.disable_autoformat or vim.b[bufnr].disable_autoformat then
          return
        end
        return { lsp_fallback = true, async = true, timeout_ms = 500 }
      end,
    })
  end,
}
