local M = {}

local function yaml(ft) return ft == "yaml" or vim.startswith(ft, "yaml.") end

function M.defaults(buf)
	if not vim.api.nvim_buf_is_loaded(buf) then return end
	local bo = vim.bo[buf]
	if bo.buftype ~= "" then return end
	bo.expandtab = yaml(bo.filetype)
	if not bo.expandtab then
		bo.tabstop, bo.shiftwidth, bo.softtabstop = 4, 4, 4
	end
end

function M.mode() return (vim.bo.expandtab and "SPACE:" .. vim.fn.shiftwidth() or "TAB:" .. vim.bo.tabstop) end

-- Ignore blank lines and partial levels used to align continuations.
local function scan(buf, width)
	local stats = { tabs = 0, spaces = 0, suspect = 0, examples = {} }
	local first_tab, first_level
	local level = string.rep(" ", width)
	local count = vim.api.nvim_buf_line_count(buf)
	for start = 0, count - 1, 2000 do
		local lines = vim.api.nvim_buf_get_lines(buf, start, math.min(start + 2000, count), false)
		for index, line in ipairs(lines) do
			local prefix = line:match "^([ \t]+)[^ \t]"
			if prefix then
				local n = start + index
				if not prefix:find "\t" then
					stats.spaces = stats.spaces + 1
					if #prefix >= width then first_level = first_level or n end
				elseif prefix:find " \t" or prefix:find(level, 1, true) then
					stats.suspect = stats.suspect + 1
					if #stats.examples < 5 then table.insert(stats.examples, n) end
				else
					stats.tabs = stats.tabs + 1
					first_tab = first_tab or n
				end
			end
		end
	end
	if first_tab and first_level then
		vim.list_extend(stats.examples, { first_tab, first_level })
		table.sort(stats.examples)
	end
	return stats
end

function M.refresh(buf, explicit)
	if buf == 0 then buf = vim.api.nvim_get_current_buf() end
	if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then return end
	local b, width = vim.b[buf], vim.bo[buf].tabstop
	local tick = vim.api.nvim_buf_get_changedtick(buf)
	local stats = b.indent_stats
	if stats and stats.tick == tick and stats.width == width then return stats end
	local limits = require("astrocore").config.features.large_buf
	if not explicit and require("astrocore.buffer").is_large(buf, limits) then
		b.indent_mixed, b.indent_stats = false, nil
		return
	end
	stats = scan(buf, width)
	stats.tick, stats.width = tick, width
	b.indent_stats, b.indent_mixed = stats, #stats.examples > 0
	vim.cmd.redrawstatus()
	return stats
end

function M.info()
	local stats = M.refresh(0, true)
	if not stats then return vim.notify "Выберите окно с файлом" end
	local lsp = require "astrolsp"
	local auto = lsp.autoformat_enabled(0) and lsp.autoformat_available(0)
	local lines = {
		("Ввод %s · ширина таба %d"):format(M.mode(), vim.bo.tabstop),
		("Строк с табами %d, с пробелами %d, с подозрительным отступом %d"):format(
			stats.tabs,
			stats.spaces,
			stats.suspect
		),
		"Форматирование при сохранении "
			.. (auto and "включено" or "выключено"),
	}
	if #stats.examples > 0 then
		table.insert(lines, "MIXED · проверьте строки " .. table.concat(stats.examples, ", "))
	end
	vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "Отступы" })
end

local function warn(message) vim.notify(message, vim.log.levels.WARN, { title = "Отступы" }) end

-- :retab! can mark an already tab-indented line as modified.
local function needs_conversion(first, last, spaces)
	local level = string.rep(" ", vim.bo.tabstop)
	for start = first - 1, last - 1, 2000 do
		for _, line in ipairs(vim.api.nvim_buf_get_lines(0, start, math.min(start + 2000, last), false)) do
			local prefix = line:match "^[ \t]+"
			if prefix then
				if spaces and prefix:find "\t" then return true end
				if not spaces and (prefix:find " \t" or prefix:find(level, 1, true)) then return true end
			end
		end
	end
	return false
end

function M.convert(spaces, selection)
	local bo = vim.bo
	if bo.buftype ~= "" or not bo.modifiable or bo.readonly then
		return warn "Нужен файл, доступный для редактирования"
	end
	if not spaces and yaml(bo.filetype) then return warn "Для отступов в YAML нужны пробелы" end
	if spaces and bo.filetype == "make" then
		return warn "В Makefile команды могут требовать начальный таб"
	end
	local first, last = 1, vim.api.nvim_buf_line_count(0)
	if selection then
		first, last = vim.fn.line "'<", vim.fn.line "'>"
	end
	if bo.vartabstop ~= "" then
		return warn "Для этой команды нужен постоянный шаг табуляции"
	end
	if not needs_conversion(first, last, spaces) then
		return vim.notify "Отступы уже соответствуют выбранному виду"
	end
	if bo.filetype == "python" and (first > 1 or last < vim.api.nvim_buf_line_count(0)) then
		warn "В Python проверьте весь блок. Смешение отступов может вызвать TabError"
	end

	local view, col = vim.fn.winsaveview(), vim.fn.virtcol "."
	local tick, original = vim.b.changedtick, bo.expandtab
	bo.expandtab = spaces
	local ok, err = pcall(vim.cmd, ("silent keepjumps %d,%dretab! -indentonly"):format(first, last))
	bo.expandtab = original
	view.col = math.max(0, vim.fn.virtcol2col(0, view.lnum, col) - 1)
	vim.fn.winrestview(view)
	if not ok then return warn(tostring(err)) end
	if vim.b.changedtick == tick then
		return vim.notify "Отступы уже соответствуют выбранному виду"
	end

	local message = spaces and "Отступы заменены на пробелы"
		or "Отступы заменены на табы"
	if require("astrolsp").autoformat_enabled(0) then
		vim.b.autoformat = false
		message = message
			.. "\nАвтоформатирование буфера отключено. Вернуть — Space u f"
	end
	M.refresh(0)
	vim.notify(message)
end

-- Matches belong to a window, including when two splits share the same buffer.
function M.highlight()
	local win = vim.api.nvim_get_current_win()
	local active = vim.wo.list and vim.bo.buftype == "" and vim.bo.filetype ~= "neo-tree"
	for _, match in ipairs(vim.fn.getmatches(win)) do
		if match.group == "IndentTrailing" or match.group == "IndentMixed" then vim.fn.matchdelete(match.id, win) end
	end
	if active then
		vim.fn.matchadd("IndentTrailing", [[ \+$]], 15)
		local mixed = ([[^[ \t]*\%%( \t\|\t \{%d,}\)[ \t]*\ze\S]]):format(vim.bo.tabstop)
		vim.fn.matchadd("IndentMixed", mixed, 14)
	end
end

return M
