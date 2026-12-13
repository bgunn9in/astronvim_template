local indent = require "indentation"

local function refresh(args)
	local buf = args.buf
	local tick = vim.api.nvim_buf_get_changedtick(buf)
	vim.defer_fn(function()
		if vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_changedtick(buf) == tick then
			indent.refresh(buf)
		end
	end, 250)
end

local function conversions(selection)
	-- Leave Visual mode first, so '< and '> include the current selection.
	local prefix = selection and "<Esc>" or ""
	local function mapping(spaces, desc)
		local rhs = ("<Cmd>lua require('indentation').convert(%s, %s)<CR>"):format(spaces, selection)
		return { prefix .. rhs, desc = desc }
	end
	return {
		["<Leader>bt"] = mapping(false, "Отступы в табы (целые строки)"),
		["<Leader>bT"] = mapping(true, "Отступы в пробелы (целые строки)"),
	}
end

return {
	{
		"AstroNvim/astrocore",
		opts = {
			options = {
				opt = {
					expandtab = false,
					tabstop = 4,
					shiftwidth = 4,
					softtabstop = 4,
					list = true,
					listchars = { tab = "»─»", space = "·", trail = "·", nbsp = "+" },
				},
			},
			mappings = {
				n = vim.tbl_extend("force", conversions(false), {
					["<Leader>uW"] = {
						"<Cmd>setlocal list!<CR>",
						desc = "Показать или скрыть пробелы и табы",
					},
					["<Leader>uI"] = { indent.info, desc = "Отступы и автоформатирование" },
				}),
				x = conversions(true),
			},
			autocmds = {
				GuessIndent = false,
				fixed_tab_indent = {
					{
						event = { "FileType", "BufReadPost", "BufNewFile", "BufFilePost" },
						desc = "Set indentation after filetype plugins and EditorConfig",
						callback = function(args)
							vim.schedule(function()
								indent.defaults(args.buf)
								indent.refresh(args.buf)
							end)
						end,
					},
					{ event = { "TextChanged", "TextChangedI", "TextChangedP" }, callback = refresh },
					{
						event = "OptionSet",
						pattern = "tabstop",
						callback = function(args)
							refresh(args)
							indent.highlight()
						end,
					},
					{ event = { "BufWinEnter", "WinEnter", "FileType" }, callback = indent.highlight },
					{ event = "OptionSet", pattern = "list", callback = indent.highlight },
				},
			},
		},
	},
	{
		"AstroNvim/astroui",
		opts = {
			highlights = {
				init = {
					IndentTrailing = { fg = "#ff6464", ctermfg = 9 },
					IndentMixed = { link = "DiagnosticWarn" },
				},
			},
		},
	},
}
