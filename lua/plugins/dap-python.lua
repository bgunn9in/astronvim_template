if vim.fn.has "win32" ~= 1 then return {} end

return {
	"mfussenegger/nvim-dap-python",
	optional = true,
	config = function(_, opts)
		-- nvim-dap-python treats Mason's debugpy-adapter.cmd as a Python interpreter.
		local mason = require("mason.settings").current.install_root_dir
		local python = vim.fs.joinpath(mason, "packages", "debugpy", "venv", "Scripts", "python.exe")
		require("dap-python").setup(python, opts)

		-- nvim-dap warns after 4s by default, including time spent launching the debuggee.
		local adapters = require("dap").adapters
		local resolve = adapters.python
		adapters.python = function(callback, config, ...)
			return resolve(function(adapter)
				if adapter.type == "executable" then
					adapter.options = vim.tbl_extend("force", adapter.options or {}, { initialize_timeout_sec = 30 })
				end
				callback(adapter)
			end, config, ...)
		end
		adapters.debugpy = adapters.python
	end,
}
