local tools = require "project_tasks.tools"
local state = require "project_tasks.state"
local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local history = require "project_tasks.history"
local M = {}

local function command(mode, report, args)
	local py = assert(tools.python(), "Установите Python 3.10+")
	local path = vim.api.nvim_get_runtime_file("scripts/project-tasks/analyze.py", false)[1]
	assert(path, "Не найден scripts/project-tasks/analyze.py")
	return vim.list_extend({ py, path, mode, report }, args)
end

function M.measure(spec)
	local report = vim.fn.tempname()
	spec.cmd = command("measure", report, spec.cmd)
	spec.name = "Время и память"
	spec.after = function(op)
		local v = state.read(report)
		if not v then return end
		vim.fn.delete(report)
		op.metrics = v
		local line = ("Программа · %.3f с"):format(v.seconds)
		if type(v.bytes) == "number" then line = line .. (" · пик %.2f МиБ"):format(v.bytes / 1048576) end
		history.output(op, line)
		vim.notify(line)
	end
	return spec
end

local function show(p, report)
	local data = assert(state.read(report), "Не удалось прочитать отчёт")
	local items, hit, total = {}, 0, 0
	for _, row in ipairs(data) do
		hit, total = hit + row.covered, total + row.total
		local label = ("%d/%d  %s"):format(row.covered, row.total, vim.fs.relpath(p.root, row.file) or row.file)
		table.insert(items, {
			label = label,
			file = row.file,
			children = vim.tbl_map(
				function(n) return { label = "Нет покрытия · " .. n, file = row.file, line = n } end,
				row.missed
			),
			closed = true,
		})
	end
	local function open(n)
		return function()
			vim.cmd.edit(vim.fn.fnameescape(n.file))
			if n.line then vim.api.nvim_win_set_cursor(0, { n.line, 0 }) end
		end
	end
	require("project_tasks.tree").open(
		p,
		("Покрыто %d/%d строк (%.1f%%)"):format(hit, total, 100 * hit / total),
		items,
		{ ["<CR>"] = open, e = open },
		"Enter пропуски  e файл"
	)
end

function M.collect(p, language)
	local dir = vim.fs.joinpath(vim.fn.stdpath "cache", "project-tasks.nvim", vim.fn.sha256(p.key):sub(1, 16))
	vim.fn.mkdir(dir, "p")
	local report = dir .. "/" .. language .. ".json"
	local step
	if language == "rust" then
		local options = p.config == "release" and { "--release" } or {}
		step = { cmd = command(language, report, options) }
	else
		local console = assert(
			tools.find "Microsoft.CodeCoverage.Console",
			"Установите Microsoft.CodeCoverage.Console из Visual Studio"
		)
		if p.kind == "cmake" then
			step = p.provider.build_step(p, nil, true)
		else
			step = { cmd = p.provider.command(p, "tests", nil, "debug"), config = "debug" }
		end
		step.next = function()
			local test
			if p.kind == "cmake" then
				test = p.provider.ctest(p)
			else
				local fresh = project.load { kind = p.kind, root = p.root }
				assert(fresh.profile and fresh.config == "debug", "Не найдена сборка Gram Debug")
				test = {
					"ctest",
					"--test-dir",
					p.root .. "/build/" .. fresh.profile .. "/debug",
					"-C",
					"Debug",
					"--output-on-failure",
					"--no-tests=error",
				}
			end
			return {
				name = "Покрытие CTest",
				cmd = command(language, report, vim.list_extend({ console }, test)),
			}
		end
	end
	step.name = language == "cpp" and "Покрытие C++" or "Покрытие Rust"
	step.diagnostics = true
	step.scope = "coverage:" .. language
	step.action = "coverage"
	local source, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
	runner.run(p, step, function()
		if source == vim.api.nvim_get_current_buf() and win == vim.api.nvim_get_current_win() then
			show(p, report)
		else
			vim.notify("Отчёт · " .. report)
		end
	end)
end

function M.coverage(p)
	if p.kind ~= "template" then return M.collect(p, p.kind == "cargo" and "rust" or "cpp") end
	local cpp, rust = false, false
	for _, t in ipairs(p.manifest_data.targets) do
		if t.enabled ~= false then
			if t.type:find "^rust" then
				rust = true
			else
				cpp = true
			end
		end
	end
	local function choose(lang)
		if lang == "cpp" and p.config ~= "debug" then
			return project.select(
				{ "Отмена", "Перейти на Debug" },
				"Покрытие C++",
				function(choice)
					if choice ~= "Отмена" then M.collect(p, lang) end
				end
			)
		end
		M.collect(p, lang)
	end
	if cpp and rust then
		return project.select(
			{ "C++ · CTest", "Rust · Cargo" },
			"Покрытие",
			function(v) choose(v:find "Rust" and "rust" or "cpp") end
		)
	end
	choose(rust and "rust" or "cpp")
end
return M
