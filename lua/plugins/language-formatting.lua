return {
  {
    "AstroNvim/astrolsp",
    opts = {
      handlers = { stylua = false },
      formatting = { disabled = { "lua_ls" } },
    },
  },
  {
    "jay-babu/mason-null-ls.nvim",
    opts = {
      handlers = {
        -- Register these below in isort-then-Black order.
        black = function() end,
        isort = function() end,
      },
    },
  },
  {
    "nvimtools/none-ls.nvim",
    opts = function(_, opts)
      local formatting = require("null-ls").builtins.formatting
      opts.sources = vim.list_extend(opts.sources or {}, { formatting.isort, formatting.black })
    end,
  },
}
