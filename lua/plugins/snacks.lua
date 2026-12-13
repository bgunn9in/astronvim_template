return {
	"folke/snacks.nvim",
	optional = true,
	-- Override AstroNvim's ^2 even if lazy.nvim rewrites the lockfile during bootstrap.
	version = "2.32.0",
	opts = function(_, opts)
		if not vim.env.WT_SESSION then return end
		opts.image = opts.image or {}
		opts.image.enabled = false
		-- The image health check probes Kitty support even when the viewer is disabled.
		require("snacks.image").meta.health = false
	end,
}
