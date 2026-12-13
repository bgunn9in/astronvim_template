local eol = { dos = "CRLF", unix = "LF", mac = "CR" }

local function project_panel()
	local function value(self)
		local pt = package.loaded.project_tasks
		return pt and pt.snapshot(self.bufnr)
	end

	local function field(key, label, command, width, group)
		return {
			condition = function() return vim.api.nvim_win_get_width(0) >= width end,
			provider = function(self)
				local data = value(self)
				if not data then return "" end
				local text = key and data[key] or ""
				if key == "status" and not data.status then return "" end
				if key == "debug" and #text > 26 then
					text = "…" .. vim.fn.strcharpart(text, math.max(0, vim.fn.strchars(text) - 23))
				end
				return (" " .. label .. tostring(text) .. " "):gsub("%%", "%%%%")
			end,
			hl = group,
			on_click = {
				name = "ProjectTasksClick" .. command,
				callback = function()
					local win = vim.fn.getmousepos().winid
					vim.schedule(function()
						if vim.api.nvim_win_is_valid(win) then
							vim.api.nvim_set_current_win(win)
							vim.cmd("Project" .. command)
						end
					end)
				end,
			},
		}
	end

	return {
		condition = function(self)
			return vim.g.project_tasks_panel ~= false and vim.bo.buftype == "" and value(self) ~= nil
		end,
		field("name", "", "Tasks", 0, "Title"),
		field("config", "", "SelectConfig", 0, "DiagnosticInfo"),
		field("build", "Сборка: ", "SelectBuildTarget", 112),
		field("launch", "Запуск: ", "SelectTarget", 112),
		field("debug", "F5: ", "SelectDebug", 0, "DiagnosticHint"),
		{ provider = "%=" },
		field("status", "", "Log", 0, "DiagnosticInfo"),
		field(nil, "Собрать", "Build", 145),
		field(nil, "Запустить", "Run", 145, "DiagnosticOk"),
		field(nil, "Отладить", "Debug", 145),
		field(nil, "Тесты", "Test", 145),
		field(
			"errors",
			"Ошибки: ",
			"Problems",
			112,
			function(self) return (value(self).errors or 0) > 0 and "DiagnosticError" or "Comment" end
		),
	}
end

return {
	"rebelot/heirline.nvim",
	opts = function(_, opts)
		table.insert(opts.winbar, 1, project_panel())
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
