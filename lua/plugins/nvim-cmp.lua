require('core.utils')
return {
  'hrsh7th/nvim-cmp',
  dependencies = {
    'L3MON4D3/LuaSnip', -- snippets engine
    'petertriho/cmp-git', -- git source for nvim-cmp
    'hrsh7th/cmp-nvim-lsp', -- LSP source for nvim-cmp
    { 'antosha417/nvim-lsp-file-operations', config = true }, -- LSP based file operations
    'hrsh7th/cmp-buffer', -- buffer source for nvim-cmp
    'hrsh7th/cmp-path', -- path source for nvim-cmp
    'hrsh7th/cmp-cmdline', -- cmdline source for nvim-cmp
    'hrsh7th/cmp-emoji', -- emoji source for nvim-cmp
    'f3fora/cmp-spell', -- spell source for nvim-cmp
    'rafamadriz/friendly-snippets', -- good snippets
    'saadparwaiz1/cmp_luasnip', -- snippets source for nvim-cmp
    'onsails/lspkind.nvim', -- icons for nvim-cmp
    'windwp/nvim-ts-autotag', -- autopairs for nvim-cmp
  },
  event = 'InsertEnter',
  config = function()
    local cmp = require('cmp')

    local luasnip = require('luasnip')
    local lspkind = require('lspkind')

    -- loads vscode style snippets from installed plugins (e.g. friendly-snippets)
    require('luasnip.loaders.from_vscode').lazy_load()

    -- Conventional Comments (conventionalcomments.org) for PR review comments.
    -- Only offered in scratch markdown buffers (ghlite's comment editor), not in notes.
    do
      local s, t, i = luasnip.snippet, luasnip.text_node, luasnip.insert_node
      local function in_comment_editor()
        return vim.bo.buftype == 'nofile'
      end
      local cond = { condition = in_comment_editor, show_condition = in_comment_editor }
      local function label(trig, text, desc)
        return s({ trig = trig, desc = desc }, { t(text), i(0) }, cond)
      end
      luasnip.add_snippets('markdown', {
        label('iss', 'issue (blocking): ', 'Conventional Comments: issue'),
        label('sug', 'suggestion (non-blocking): ', 'Conventional Comments: suggestion'),
        label('nit', 'nitpick (non-blocking): ', 'Conventional Comments: nitpick'),
        label('que', 'question: ', 'Conventional Comments: question'),
        label('pra', 'praise: ', 'Conventional Comments: praise'),
        label('tod', 'todo: ', 'Conventional Comments: todo'),
        label('cho', 'chore: ', 'Conventional Comments: chore'),
        label('tho', 'thought: ', 'Conventional Comments: thought'),
        label('not', 'note (non-blocking): ', 'Conventional Comments: note'),
        s(
          { trig = 'sgg', desc = 'GitHub suggestion block' },
          { t({ 'suggestion: ', '```suggestion', '' }), i(0), t({ '', '```' }) },
          cond
        ),
      })
    end

    cmp.setup({
      -- INFO: keymaps
      mapping = cmp.mapping.preset.insert({
        ['<C-Space>'] = cmp.mapping.complete(),
        ['<M-e>'] = cmp.mapping.abort(),
        ['<C-j>'] = cmp.mapping.confirm({ select = true }),
        ['<C-b>'] = cmp.mapping.scroll_docs(-4),
        ['<C-f>'] = cmp.mapping.scroll_docs(4),
        ['<Tab>'] = cmp.mapping(function(fallback)
          local check_backspace = function()
            local col = vim.fn.col('.') - 1
            return col == 0 or vim.fn.getline('.'):sub(col, col):match('%s')
          end

          if cmp.visible() then
            cmp.select_next_item()
          elseif luasnip.expandable() then
            luasnip.expand()
          elseif luasnip.expand_or_jumpable() then
            luasnip.expand_or_jump()
          elseif check_backspace() then
            fallback()
          else
            fallback()
          end
        end, { 'i', 's' }),
        ['<S-Tab>'] = cmp.mapping(function(fallback)
          if cmp.visible() then
            cmp.select_prev_item()
          elseif luasnip.jumpable(-1) then
            luasnip.jump(-1)
          else
            fallback()
          end
        end, { 'i', 's' }),
      }),
      completion = {
        completeopt = 'menu,menuone,preview,noselect',
      },
      snippet = { -- configure nvim-cmp x snippet engine interaction
        expand = function(args)
          luasnip.lsp_expand(args.body)
        end,
      },
      confirm_opts = {
        behavior = cmp.ConfirmBehavior.Replace,
        select = false,
      },
      -- sources for autocompletion
      sources = cmp.config.sources({
        { name = 'nvim_lsp' },
        { name = 'luasnip' },
        { name = 'path' },
        { name = 'emoji' },
        -- { name = 'buffer' },
        -- { name = 'cmp_git' },
        -- { name = 'spell' },
        -- { name = 'gitlint' },
      }),
      -- configure lspkind for vs-code like pictograms in completion menu
      formatting = {
        format = lspkind.cmp_format({
          maxwidth = 50, -- prevent the popup from showing more than provided characters (e.g 50 will not show more than 50 characters)
          ellipsis_char = '...', -- when popup menu exceed maxwidth, the truncated part would show ellipsis_char instead (must define maxwidth first)
        }),
      },
      -- appearance
      style = {
        winhighlight = 'Normal:Normal,FloatBorder:BorderBG,CursorLine:PmenuSel,Search:None',
      },
      -- window appearance
      window = {
        fields = { 'kind', 'abbr', 'menu' },
        completion = {
          border = { '╭', '─', '╮', '│', '╯', '─', '╰', '│' },
          scrollbar = '║',
          autocomplete = {
            require('cmp.types').cmp.TriggerEvent.InsertEnter,
            require('cmp.types').cmp.TriggerEvent.TextChanged,
          },
        },
        documentation = {
          border = { '╭', '─', '╮', '│', '╯', '─', '╰', '│' },
          scrollbar = '║',
        },
      },
    })

    -- setting some visuals
    local highlits = {
      CmpItemAbbr = { fg = '#818EFF', bg = 'none' },
      CmpItemKind = { fg = '#818EFF', bg = 'none' },
      CmpItemMenu = { fg = '#818EFF', bg = 'none' },
      CmpItemAbbrMatch = { fg = '#00FF00', bold = true, bg = 'none' },
      CmpItemKindVariable = { fg = '#9CDCFE', bg = 'none', bold = true },
      CmpItemKindFunction = { fg = '#C586C0', bold = true, bg = 'none' },
      CmpItemKindKeyword = { fg = '#D4D4D4', bg = 'none', bold = true },
      CmpItemKindInterface = { link = 'CmpItemKindVariable' },
      CmpItemKindText = { link = 'CmpItemKindVariable' },
      CmpItemKindMethod = { link = 'CmpItemKindFunction' },
      CmpItemKindProperty = { link = 'CmpItemKindKeyword' },
      CmpItemKindUnit = { link = 'CmpItemKindKeyword' },
      PMenu = { bg = 'none' },
    }
    LOAD_HIGHLIGHTS(highlits)
  end,
}
