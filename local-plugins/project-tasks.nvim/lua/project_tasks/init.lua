local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local state = require "project_tasks.state"
local M = { refresh = project.refresh, setup_cmake_tools = require("project_tasks.cmake").setup }

function M.snapshot(buf) return project.snapshots[buf or vim.api.nvim_get_current_buf()] end

local menu
local select_field
select_field = function(p, field, done)
	if p.kind == "cmake" then return p.provider.select(p, field, done) end
	local function persist(value)
		state.set(p.root, p.kind, field, value)
		project.refresh()
		if done then done() end
	end
	if field == "config" then
		local choices = { "Debug", "Release" }
		if p.kind == "template" then table.insert(choices, "ASan") end
		return project.select(choices, "Конфигурация", function(item)
			if p.kind == "cargo" then return persist(item:lower()) end
			p.config = item:lower()
			p.provider.execute(p, "select", function()
				local actual = project.load { kind = p.kind, root = p.root }
				assert(
					actual.config == p.config and actual.profile,
					"Gram не подтвердил выбранную конфигурацию"
				)
			end)
		end)
	end
	if field == "debug" and p.kind == "template" then
		local items = { { label = "Как у приложения" } }
		for _, id in ipairs(vim.tbl_keys(p.profiles)) do
			table.insert(items, { label = p.profiles[id].label, id = id })
		end
		table.sort(items, function(a, b) return b.id ~= nil and (not a.id or a.label < b.label) end)
		table.insert(
			items,
			{ label = "Обновить список тестов (сборка Debug)", refresh = true }
		)
		return project.select(items, "Профиль F5", function(item)
			if not item.refresh then return persist(item.id) end
			p.provider.execute(p, "tests", function(op)
				if vim.api.nvim_get_current_win() == op.win and vim.api.nvim_get_current_buf() == op.buf then
					local current = project.load { kind = p.kind, root = p.root }
					if not next(current.tests) then
						vim.notify "Нет тестов Debug. Проверьте версию шаблона и :ProjectLog"
					end
					select_field(current, "debug", done)
				end
			end)
		end)
	end
	if field == "debug" then field = "launch" end
	local build = field == "build"
	local choices = {}
	if build then table.insert(choices, { label = "Весь проект" }) end
	for _, id in ipairs(build and p.builds or p.apps) do
		table.insert(choices, { label = id, id = id })
	end
	if #choices == 0 then
		return vim.notify "Нет исполняемых целей. Доступны сборка и тесты"
	end
	project.select(
		choices,
		build and "Цель сборки" or "Приложение",
		function(item) persist(item.id) end
	)
end

local function perform(p, action)
	if action == "stop" then return runner.stop(p) end
	if action == "log" then return runner.log(p) end
	if action == "problems" then return require("project_tasks.problems").open(p) end
	if action:sub(1, 7) == "select_" then return select_field(p, action:sub(8)) end
	if runner.busy(p) then return end
	local function retry()
		project.resolve(p, function(fresh) perform(fresh, action) end)
	end
	if action == "history" or action == "repeat_last" then
		local h = require "project_tasks.history"
		if action == "history" then return h.open(p) end
		for _, entry in ipairs(h.list(p)) do
			if entry.action and entry.kind == p.kind then return h.repeat_action(p, entry) end
		end
		return vim.notify "Нет действия для повтора"
	end
	if action == "dependencies" then return require("project_tasks.dependencies").open(p) end
	if action == "explorer" then return require("project_tasks.explorer").open(p) end
	if action == "test_last_build" and p.kind ~= "cmake" then
		return vim.notify "Только для обычного CMake"
	end
	if p.kind == "cmake" and not p.configured then return p.provider.configure(p) end
	if p.kind == "cargo" and action ~= "run_config" then
		runner.save(p)
		if not p.provider.valid(p) then return retry() end
	end
	if
		(action == "build" or (action == "test" and p.kind == "cargo")) and (p.stale or (p.state.build and not p.build))
	then
		return select_field(p, "build", retry)
	end
	if action == "debug" and p.state.debug and not p.debug then return select_field(p, "debug", retry) end
	if
		(action == "run" or action == "profile" or action == "run_config" or action == "debug" and not p.debug)
		and not p.launch
	then
		return select_field(p, "launch", retry)
	end
	if action == "run_config" then return require("project_tasks.launch").open(p) end
	if action == "tests_tree" or action == "nearest" or action == "last_test" or action == "failed_tests" then
		return require("project_tasks.tests").action(p, action)
	end
	if action == "coverage" then return require("project_tasks.profile").coverage(p) end
	if action == "run" or action == "profile" then
		return require("project_tasks.launch").run(p, action == "profile")
	end
	if action == "debug" then return require("project_tasks.debug").run(p) end
	p.provider.execute(p, action)
end

local quick = {
	{ "Собрать", "build" },
	{ "Собрать и запустить", "run" },
	{ "Отладить", "debug" },
	{ "Запустить тесты", "test" },
	{ "Конфигурация", "select_config" },
	{ "Цель сборки", "select_build" },
	{ "Приложение", "select_launch" },
	{ "Профиль F5", "select_debug" },
	{ "Проблемы", "problems" },
	{ "Вывод задачи", "log" },
	{ "Остановить", "stop" },
	{ "Дерево тестов", "tests_tree" },
	{ "Тест под курсором", "nearest" },
	{ "Последний тест", "last_test" },
	{ "Упавшие тесты", "failed_tests" },
	{ "Профили запуска", "run_config" },
	{ "Дерево проекта", "explorer" },
	{ "Зависимости", "dependencies" },
	{ "Время и память", "profile" },
	{ "Покрытие кода", "coverage" },
	{ "История операций", "history" },
	{ "Повторить действие", "repeat_last" },
}

menu = function(p)
	local items = {}
	local function add(label, fn) table.insert(items, { label = label, run = fn }) end
	for _, entry in ipairs(quick) do
		add(entry[1], function() perform(p, entry[2]) end)
	end
	if p.choices then add("Сменить способ сборки", function() M.action "provider" end) end
	add("Проверить окружение", function() M.action "health" end)
	if p.kind == "cmake" then
		add("CTest · готовые файлы без сборки", function() perform(p, "test_last_build") end)
	end
	if p.kind == "template" then
		local ok, tasks = pcall(p.provider.tasks, p.root)
		if ok then
			for _, t in ipairs(tasks) do
				add(t.label, function() p.provider.legacy(p, t) end)
			end
		else
			add("Gram · восстановить профили (sync)", function() p.provider.execute(p, "sync") end)
		end
	elseif p.kind == "cargo" then
		for _, a in ipairs { "build", "run", "test", "check", "clippy", "fmt" } do
			add("cargo " .. a, function() perform(p, a) end)
		end
	else
		for _, cmd in ipairs {
			"Generate",
			"Build",
			"Run",
			"RunTest",
			"SelectBuildType",
			"SelectBuildTarget",
			"SelectLaunchTarget",
			"SelectConfigurePreset",
			"SelectBuildPreset",
			"SelectTestPreset",
		} do
			add("CMake: " .. cmd, function()
				local action = ({
					RunTest = "test",
					Build = "build",
					Run = "run",
					SelectBuildTarget = "select_build",
					SelectLaunchTarget = "select_launch",
				})[cmd]
				if action then
					perform(p, action)
				else
					p.provider.activate(p)
					vim.cmd("CMake" .. cmd)
				end
			end)
		end
	end
	project.select(items, p.name .. " · " .. (p.display or p.kind), function(item) item.run() end)
end

M.action = project.guard(function(action)
	if action == "debug" and package.loaded.dap and package.loaded.dap.session() then
		return package.loaded.dap.continue()
	end
	if action == "health" then return require("project_tasks.health").open() end
	local p = project.detect()
	if not p then
		if action == "menu" then
			return project.select(
				{ "Создать проект" },
				"Проект",
				function() vim.cmd.ProjectCreate() end
			)
		end
		return vim.notify "Откройте файл проекта Gram, CMake или Cargo"
	end
	if action == "stop" or action == "log" or action == "problems" then
		p.key, p.name = state.key(p.root), vim.fs.basename(p.root)
		return perform(p, action)
	end
	if action == "menu" and p.kind and p.choices then
		-- Keep this switch reachable even when the previous provider cannot load.
		return project.select(
			{ "Открыть меню " .. p.kind, "Сменить способ сборки" },
			"Проект",
			function(item) M.action(item == "Сменить способ сборки" and "provider" or "current_menu") end
		)
	end
	local function recover()
		if p.choices then
			project.select(
				{ "Сменить способ сборки", "Показать журнал", "Повторить" },
				"Настройка проекта",
				function(v)
					M.action(
						v == "Сменить способ сборки" and "provider"
							or v == "Показать журнал" and "log"
							or action
					)
				end
			)
		end
	end
	project.resolve(p, function(current)
		if action == "menu" or action == "current_menu" or action == "provider" then return menu(current) end
		perform(current, action)
	end, action == "provider", recover)
end)

function M.open() M.action "menu" end

function M.f5()
	local ft = vim.bo.filetype
	if
		vim.bo.buftype == ""
		and vim.tbl_contains({ "c", "cpp", "objc", "objcpp", "cuda", "cmake", "rust" }, ft)
		and project.detect()
	then
		return M.action "debug"
	end
	require("dap").continue()
end

return M
