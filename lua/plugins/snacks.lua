if not vim.env.WT_SESSION then return {} end

return {
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      opts.image = opts.image or {}
      opts.image.enabled = false
      -- The image health check probes Kitty support even when the viewer is disabled.
      require("snacks.image").meta.health = false
    end,
  },
}
