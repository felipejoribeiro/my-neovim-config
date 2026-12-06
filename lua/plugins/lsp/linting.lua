return {
  'mfussenegger/nvim-lint',
  event = { 'BufReadPre', 'BufNewFile' },
  config = function()
    local lint = require('lint')

    lint.linters_by_ft = {
      csharp = { 'sonarlint-language-server' },
      go = { 'golangci-lint' },
      make = { 'checkmake' },
      gdscript = { 'gdlint' },
    }

    local sqlfluff = require('lint').linters.sqlfluff
    sqlfluff.args = {
      'lint',
      '--format=json',
      '--dialect=postgres',
    }

    local lint_augroup = vim.api.nvim_create_augroup('lint', { clear = true })
    -- only run linters whose executable exists (e.g. golangci-lint may be missing)
    local function available(names)
      return vim.tbl_filter(function(name)
        local linter = lint.linters[name]
        if type(linter) == 'function' then
          linter = linter()
        end
        local cmd = linter and linter.cmd
        if type(cmd) == 'function' then
          cmd = cmd()
        end
        return type(cmd) == 'string' and vim.fn.executable(cmd) == 1
      end, names)
    end

    -- lint every real file, including the right side of a PR diff (--imply-local);
    -- skip scratch/virtual buffers such as diffview:// and ghlite comment editors
    vim.api.nvim_create_autocmd({ 'BufEnter', 'BufWritePost' }, {
      group = lint_augroup,
      callback = function(args)
        if vim.bo[args.buf].buftype ~= '' then
          return
        end
        if vim.api.nvim_buf_get_name(args.buf):match('^%a[%w+.-]*://') then
          return
        end
        require('core.lsp_identifiers')

        if vim.bo[args.buf].filetype == 'python' then
          if CHECK_RUFF() == true then
            lint.try_lint('ruff')
          else
            lint.try_lint('flake8')
          end
        end
        local linters = available(lint.linters_by_ft[vim.bo[args.buf].filetype] or {})
        if #linters > 0 then
          lint.try_lint(linters)
        end
      end,
    })
  end,
}
