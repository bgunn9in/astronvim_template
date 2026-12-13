local eol = { dos = "CRLF", unix = "LF", mac = "CR" }

return {
	"rebelot/heirline.nvim",
	opts = function(_, opts)
		local line = opts.statusline
		-- AstroNvim ends the status line with navigation and the right mode cap.
		table.insert(line, #line - 1, {
			condition = function() return vim.bo.buftype == "" end,
			{
				condition = function() return vim.api.nvim_win_get_width(0) >= 110 end,
				provider = function()
					local enc = vim.bo.fileencoding
					return (" %s %s"):format((enc ~= "" and enc or vim.o.encoding):upper(), eol[vim.bo.fileformat])
				end,
			},
			{ provider = function() return " " .. require("indentation").mode() .. " " end },
			{
				condition = function() return vim.b.indent_mixed end,
				provider = "MIXED ",
				hl = "DiagnosticWarn",
			},
		})
	end,
}
