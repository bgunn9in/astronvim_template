if vim.fn.has "win32" ~= 1 then return {} end

return {
  "jay-babu/mason-nvim-dap.nvim",
  optional = true,
  opts = {
    handlers = {
      codelldb = function(config)
        config.adapters.enrich_config = function(launch, on_config)
          -- The Windows integrated terminal launcher can exit before the debuggee starts.
          if launch.request == "launch" and launch.terminal == nil then launch.terminal = "console" end
          on_config(launch)
        end
        require("mason-nvim-dap").default_setup(config)
      end,
    },
  },
}
