-- Only opt in where both the editor and the project formatter use four-column tabs.
-- Unknown files, nested overrides and ambiguous settings stay manual.
local function has_settings(path, expected)
	local ok, lines = pcall(vim.fn.readfile, path, "", 129)
	if not ok or #lines > 128 then return false end
	local found = {}
	for _, line in ipairs(lines) do
		local key, value = line:match "^%s*([%w_]+)%s*[:=]%s*(.-)%s*$"
		if key and expected[key] then
			if found[key] or expected[key] ~= value then return false end
			found[key] = true
		end
	end
	for key in pairs(expected) do
		if not found[key] then return false end
	end
	return true
end

-- rust-analyzer can return edits for the previous revision on back-to-back saves.
-- In generated workspaces format a snapshot of the current buffer via stdin.
local function rust_workspace(buf)
	if vim.bo[buf].filetype ~= "rust" or vim.fn.executable "rustfmt" == 0 then return end
	local root = vim.fs.root(buf, "gram-project.json")
	if root and vim.fn.filereadable(root .. "/tools/run.cmake") == 1 then return root end
end

-- The two Python formatters run sequentially in one LSP request.
local python_tool_timeout = 10000
local function format_buffer(bufnr)
	local opts = { bufnr = bufnr }
	if vim.bo[bufnr].filetype == "python" then opts.timeout_ms = 2 * python_tool_timeout + 1000 end
	vim.lsp.buf.format(vim.tbl_extend("force", require("astrolsp").format_opts, opts))
end

local function format_current() format_buffer(0) end

local function tab_project(buf)
	local bo = vim.bo[buf]
	if bo.buftype ~= "" or bo.expandtab or bo.tabstop ~= 4 or bo.shiftwidth ~= 4 then return false end
	local ft = bo.filetype
	local root
	if ft == "lua" then
		root = vim.fs.normalize(vim.fn.stdpath "config")
	elseif ft == "rust" then
		root = rust_workspace(buf)
		if not root then return false end
	elseif ft == "cpp" or ft == "c" then
		root = vim.fs.root(buf, "gram-project.json")
		if not root or vim.fn.filereadable(root .. "/tools/run.cmake") == 0 then return false end
	else
		return false
	end
	local name = vim.api.nvim_buf_get_name(buf)
	if not vim.fs.relpath(root, name) then return false end
	local function matches(filename, alternative, settings)
		local path = root .. "/" .. filename
		local names = alternative and { filename, alternative } or { filename }
		local nearest = vim.fs.find(
			names,
			{ path = vim.fs.dirname(name), upward = true, stop = vim.fs.dirname(root), type = "file" }
		)[1]
		if nearest ~= path or (alternative and vim.uv.fs_stat(root .. "/" .. alternative)) then return false end
		return has_settings(path, settings)
	end
	if ft == "lua" then
		return matches(".stylua.toml", "stylua.toml", { indent_type = '"Tabs"', indent_width = "4" })
	end
	if not matches(".editorconfig", nil, { indent_style = "tab", indent_size = "4", tab_width = "4" }) then
		return false
	end
	if ft == "rust" then return matches("rustfmt.toml", ".rustfmt.toml", { hard_tabs = "true", tab_spaces = "4" }) end
	return matches(".clang-format", "_clang-format", { UseTab = "Always", IndentWidth = "4", TabWidth = "4" })
end

return {
	{
		"AstroNvim/astrolsp",
		opts = function(_, opts)
			-- Keep AstroNvim's capability checks and use the same timeout for every entry point.
			opts.mappings.n["<Leader>lf"][1] = format_current
			opts.mappings.v["<Leader>lf"][1] = format_current
			opts.commands.Format[1] = format_current
			opts.autocmds.lsp_auto_format[1].callback = function(_, _, bufnr)
				if require("astrolsp").autoformat_enabled(bufnr) then format_buffer(bufnr) end
			end
			opts.handlers = opts.handlers or {}
			opts.handlers.stylua = false
			opts.formatting = vim.tbl_extend("force", opts.formatting or {}, {
				disabled = { "lua_ls" },
				format_on_save = { enabled = true, filter = tab_project },
				filter = function(client)
					if vim.bo.filetype ~= "rust" then return true end
					if rust_workspace(0) then return client.name == "null-ls" end
					return client.name ~= "null-ls"
				end,
			})
		end,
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
			local null = require "null-ls"
			local formatting = null.builtins.formatting
			local rustfmt = {
				name = "gram_rustfmt",
				method = null.methods.FORMATTING,
				filetypes = { "rust" },
				generator = null.formatter {
					command = "rustfmt",
					to_stdin = true,
					runtime_condition = function(params) return rust_workspace(params.bufnr) ~= nil end,
					cwd = function(params) return vim.fs.dirname(params.bufname) end,
					-- The pinned generator creates Edition 2024 packages.
					args = { "--edition", "2024", "--emit", "stdout" },
				},
			}
			opts.sources = vim.list_extend(opts.sources or {}, {
				formatting.isort.with { timeout = python_tool_timeout },
				formatting.black.with { timeout = python_tool_timeout },
				rustfmt,
			})
		end,
	},
}
