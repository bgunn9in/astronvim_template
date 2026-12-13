-- AstroCommunity: import any community modules here
-- We import this file in `lazy_setup.lua` before the `plugins/` folder.
-- This guarantees that the specs are processed before any user plugins.

---@type LazySpec
return {
	"AstroNvim/astrocommunity",
	{ import = "astrocommunity.pack.lua" },
	{ import = "astrocommunity.pack.python.base" },
	{ import = "astrocommunity.pack.python.basedpyright" },
	{ import = "astrocommunity.pack.python.black" },
	{ import = "astrocommunity.pack.python.isort" },
	{ import = "astrocommunity.pack.cpp" },
	{ import = "astrocommunity.pack.rust" },
	{ import = "astrocommunity.code-runner.overseer-nvim" },
	{ import = "astrocommunity.diagnostics.trouble-nvim" },
	-- import/override with your plugins folder
}
