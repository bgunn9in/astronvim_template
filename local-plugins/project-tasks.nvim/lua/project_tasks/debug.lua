local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local state = require "project_tasks.state"
local M = {}

local function gram(p)
	local id = p.debug or p.launch
	local profile = assert(p.profiles[id], "Профиль отладки исчез")
	local test = p.tests[id]
	local data = test or profile
	assert(p.profile and p.config == "debug", "Gram не выбрал Debug")
	local build = state.path("build/" .. p.profile .. "/debug", p.root)
	assert(state.inside(build, p.root .. "/build"), "Неверный каталог сборки")
	local function expand(s)
		assert(type(s) == "string", "Ожидалась строка в профиле отладки")
		return (s:gsub("%$GRAM_WORKTREE_ROOT", function() return p.root end))
	end
	local program
	if test then
		program = state.path(test.executable, p.root)
	else
		local path = p.root .. "/build/gram-debug/" .. id .. ".path"
		assert(vim.fn.filereadable(path) == 1, "Нет файла " .. path)
		program = state.path(vim.trim(vim.fn.readfile(path)[1]), p.root)
	end
	assert(state.inside(program, build), "Программа вне активной сборки Debug")
	local args, env = {}, vim.empty_dict()
	for _, arg in ipairs(data.args or {}) do
		table.insert(args, expand(arg))
	end
	for k, v in pairs(data.env or {}) do
		env[k] = expand(v)
	end
	if vim.fn.has "win32" == 1 then
		env.PATH = table.concat({ build .. "/bin", build .. "/lib", env.PATH or env.Path or vim.env.PATH }, ";")
		env.Path = nil
	end
	local cfg = {
		name = profile.label,
		program = program,
		args = args,
		env = env,
		cwd = state.path(expand(data.cwd or "."), p.root),
		sourceLanguages = profile.sourceLanguages,
		stopOnEntry = profile.stopOnEntry == true,
	}
	if
		vim.g.project_tasks_rust_formatters == true
		and vim.fn.filereadable(p.root .. "/tools/gramgen/lldb_formatters.py") == 1
	then
		cfg.preRunCommands =
			{ 'command script import "' .. p.root:gsub('"', '\\"') .. '/tools/gramgen/lldb_formatters.py"' }
	end
	return cfg
end

function M.configuration(p, artifacts)
	if p.kind == "template" then return gram(p) end
	if p.kind == "cmake" then
		local cm = p.provider.validate(p)
		assert(cm.get_launch_target() == p.launch, "Изменилась цель CMake")
		return {
			name = p.launch,
			program = cm.get_launch_target_path(),
			args = cm.get_launch_args(),
			env = cm.get_run_environment(p.launch),
			cwd = cm.get_launch_path(p.launch),
		}
	end
	local bin = p.bins[p.launch]
	local file
	for _, event in ipairs(artifacts) do
		if
			bin
			and event.package_id == bin.id
			and event.target.name == bin.name
			and vim.tbl_contains(event.target.kind, "bin")
		then
			assert(not file or file == event.executable, "Cargo вернул несколько программ")
			file = event.executable
		end
	end
	return {
		name = p.launch,
		program = assert(file, "Cargo не сообщил путь к программе"),
		cwd = p.root,
		sourceLanguages = { "rust" },
	}
end

function M.run(p, confirmed)
	local ok, dap = pcall(require, "dap")
	assert(ok, "Установите nvim-dap")
	if dap.session() then return dap.continue() end
	local adapter = dap.adapters.codelldb
	local exe = type(adapter) == "table" and adapter.executable and adapter.executable.command
	assert(
		adapter and (not exe or vim.fn.executable(exe) == 1),
		"Установите CodeLLDB через :MasonInstall codelldb и настройте адаптер codelldb"
	)
	if p.kind == "template" and p.config ~= "debug" and not confirmed then
		return project.select(
			{ "Переключиться на Debug и отлаживать", "Отмена" },
			p.display,
			function(choice)
				if choice ~= "Отмена" then M.run(p, true) end
			end
		)
	end
	p.provider.execute(p, "debug", function(op)
		local current = project.load { kind = p.kind, root = p.root }
		local id = p.debug or p.launch
		assert(
			not dap.session()
				and runner.unchanged(op)
				and current.debug == p.debug
				and current.launch == p.launch
				and (p.kind == "template" or current.config == p.config)
				and (not p.profiles or vim.deep_equal(current.profiles[id], p.profiles[id])),
			"Файлы, профиль или сеанс изменились. Повторите F5"
		)
		if p.kind == "cmake" then p.provider.validate(p) end
		local cfg = M.configuration(current, op.parser.artifacts)
		if not p.debug or not p.tests[p.debug] then
			require("project_tasks.launch").apply(p, cfg, p.debug or p.launch)
		end
		M.launch(cfg)
	end)
end

function M.launch(cfg)
	local dap = require "dap"
	assert(not dap.session(), "Уже идёт отладка")
	assert(dap.adapters.codelldb, "Установите CodeLLDB через :MasonInstall codelldb")
	assert(
		type(cfg.program) == "string" and vim.fn.filereadable(cfg.program) == 1,
		"Программа не найдена"
	)
	assert(vim.fn.isdirectory(cfg.cwd) == 1, "Не найден рабочий каталог " .. cfg.cwd)
	-- Empty Lua tables become JSON arrays, whereas CodeLLDB expects an env object.
	if cfg.env and not next(cfg.env) then cfg.env = nil end
	cfg.type, cfg.request = "codelldb", "launch"
	if vim.fn.has "win32" == 1 then cfg.terminal = "console" end
	dap.run(cfg)
end
return M
