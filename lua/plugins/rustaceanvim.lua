return {
	"mrcjkb/rustaceanvim",
	optional = true,
	-- Override AstroCommunity's ^9 even before the first lazy.nvim lockfile update.
	version = "9.2.2",
	opts = function(_, opts)
		if vim.fn.has "win32" ~= 1 then return end
		-- CodeLLDB finds its bundled liblldb; Mason no longer provides the share/lldb path.
		local executable = opts.dap.adapter.executable
		executable.args = { "--port", "${port}" }
		executable.detached = false
	end,
}
