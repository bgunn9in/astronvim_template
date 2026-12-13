local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local state = require "project_tasks.state"
local M = {}

local function attached(task)
	local op = runner.cmake
	if not op then return require("overseer").open { enter = false } end
	runner.attach(op, task)
	local finish = op.finish
	vim.schedule(function()
		if not task:is_running() and not task:is_complete() then finish "FAILURE" end
	end)
end

function M.setup(opts)
	local cm = require "cmake-tools"
	local template = require "project_tasks.template"
	-- CMake Tools saves unrelated buffers again before both build and run.
	-- Our runner has already saved the project and recorded its changed ticks.
	local utils = require "cmake-tools.utils"
	local save = utils.save_all_named_buffers
	utils.save_all_named_buffers = function()
		if runner.cmake then return end
		local config = cm.get_config()
		if config and config.cwd and cm.is_cmake_project() then return runner.save(tostring(config.cwd)) end
		return save()
	end
	local regenerate = cm.create_regenerate_on_save_autocmd
	cm.create_regenerate_on_save_autocmd = function()
		if not template.is_root(vim.uv.cwd()) then regenerate() end
	end
	for _, key in ipairs { "cmake_executor", "cmake_runner" } do
		opts[key] = vim.tbl_deep_extend("force", opts[key] or {}, {
			name = "overseer",
			opts = {
				on_new_task = attached,
				new_task_opts = { strategy = {
					"jobstart",
					use_terminal = key == "cmake_runner",
				} },
			},
		})
	end
	cm.setup(opts)
end

local function matches(cm, p)
	return cm and cm.get_config().cwd and state.key(tostring(cm.get_config().cwd)) == state.key(p.root)
end

function M.activate(p)
	local ok, cm = pcall(require, "cmake-tools")
	assert(ok, "Установите cmake-tools.nvim")
	assert(
		matches(cm, p),
		"Другой корень CMake Tools. Откройте " .. p.root .. " как рабочий каталог"
	)
	local config = cm.get_config()
	local dir = cm.get_build_directory()
	-- A restored CMake Tools session may still contain the literal variant macro.
	if dir and dir.filename:find("${variant:", 1, true) and not cm.has_cmake_preset() then
		local expanded = dir.filename:gsub(
			"%${variant:(%w+)}",
			function(k) return (config.variant or {})[k] or (k == "buildType" and cm.get_build_type() or nil) end
		)
		if vim.fn.filereadable(expanded .. "/CMakeCache.txt") == 1 then
			config:update_build_dir(expanded, config:no_expand_build_directory_path())
		end
	end
	return cm
end

function M.load(p)
	local cm = package.loaded["cmake-tools"]
	p.builds, p.apps = {}, {}
	p.configured, p.dir, p.stale, p.launch, p.build = nil, nil, nil, nil, nil
	if not matches(cm, p) then
		p.display = "CMake"
		return
	end
	p.config = cm.get_build_type()
	p.build_preset = cm.get_build_preset()
	p.configure_preset = cm.get_configure_preset()
	p.test_preset = cm.get_test_preset()
	p.display = cm.get_build_preset() or cm.get_configure_preset() or p.config or "CMake"
	local dir = cm.get_build_directory()
	if not dir or not dir:joinpath("CMakeCache.txt"):is_file() then return end
	p.dir = state.path(dir.filename)
	local targets = cm.get_build_targets()
	if not targets:is_ok() then return end
	p.configured = true
	p.builds = targets.data.targets
	local apps = cm.get_launch_targets()
	if apps:is_ok() then p.apps = apps.data.targets end
	local build = cm.get_build_target() or {}
	p.build = #build > 0 and table.concat(build, ", ") or nil
	p.stale = vim.iter(build):any(function(t) return not vim.tbl_contains(p.builds, t) end)
	p.launch = cm.get_launch_target()
	if not vim.tbl_contains(p.apps, p.launch) then p.launch = nil end
end

function M.configure(p)
	local cm = M.activate(p)
	project.select(
		{ "Настроить проект CMake" },
		"Сначала выполните конфигурирование",
		function()
			M.activate(p)
			cm.generate({}, project.refresh)
		end
	)
end

function M.select(p, field, done)
	local cm = M.activate(p)
	local function changed(result)
		project.refresh()
		if result and result:is_ok() and done then done() end
	end
	if field == "config" then
		if not cm.has_cmake_preset() then return cm.select_build_type(changed) end
		return project.select(
			{ "Configure preset", "Build preset", "Test preset", "Build type" },
			"CMake",
			function(choice)
				local f = ({
					["Configure preset"] = cm.select_configure_preset,
					["Build preset"] = cm.select_build_preset,
					["Test preset"] = cm.select_test_preset,
					["Build type"] = cm.select_build_type,
				})[choice]
				f(changed)
			end
		)
	end
	if not p.configured then return M.configure(p) end
	if field == "build" then return cm.select_build_target(false, changed) end
	if #p.apps == 0 then return vim.notify "Нет исполняемых целей" end
	cm.select_launch_target(false, changed)
end

function M.validate(p)
	local cm = M.activate(p)
	local dir = cm.get_build_directory()
	assert(
		dir
			and state.key(dir.filename) == state.key(p.dir)
			and cm.get_build_type() == p.config
			and cm.get_build_preset() == p.build_preset
			and cm.get_configure_preset() == p.configure_preset
			and cm.get_test_preset() == p.test_preset,
		"Изменились каталог или пресеты CMake. Запуск отменён"
	)
	return cm
end

function M.build_step(p, target, all)
	local cm = M.validate(p)
	assert(
		not cm.has_cmake_preset() or p.build_preset,
		"Сначала выберите Build preset через :ProjectSelectConfig"
	)
	if all or target == "all" then
		local vs = vim.iter(vim.fn.readfile(p.dir .. "/CMakeCache.txt"))
			:any(function(line) return line:find "^CMAKE_GENERATOR:INTERNAL=Visual Studio" ~= nil end)
		target = vs and "ALL_BUILD" or "all"
	end
	return {
		name = "CMake · сборка " .. (target or p.build or ""),
		scope = target or p.build or "*",
		diagnostics = true,
		external = function(op)
			M.validate(p)
			local finish = op.finish
			cm.build({ target = target }, function(result) finish(result:is_ok() and "SUCCESS" or "FAILURE") end)
			vim.schedule(function()
				if not op.task then finish "FAILURE" end
			end)
		end,
	}
end

function M.ctest(p, id, listing)
	M.validate(p)
	local cmd = { "ctest" }
	if p.test_preset then
		vim.list_extend(cmd, { "--preset", p.test_preset })
	else
		vim.list_extend(cmd, { "--test-dir", p.dir })
	end
	if p.config then vim.list_extend(cmd, { "-C", p.config }) end
	if listing then
		table.insert(cmd, "--show-only=json-v1")
	else
		vim.list_extend(cmd, { "--output-on-failure", "--no-tests=error" })
	end
	if id then
		vim.list_extend(cmd, { "--tests-regex", "^" .. id:gsub("([%.%+%-%*%?%[%]%^%$%(%)%{%}%|\\])", "\\%1") .. "$" })
	end
	return cmd
end

function M.execute(p, action, done)
	if not p.configured then return M.configure(p) end
	local spec
	if action == "test" or action == "test_last_build" then
		local function test() return { name = "CTest", cmd = M.ctest(p), diagnostics = true } end
		if action == "test" then
			spec = M.build_step(p, nil, true)
			spec.next = test
			spec.name = "Сборка и CTest"
		else
			spec = test()
			spec.save = false
			spec.diagnostics = false
		end
		spec.scope = "*"
	elseif action == "run" or action == "debug" or action == "profile" then
		spec = M.build_step(p, p.launch)
		if action == "profile" then spec.name = "Время и память · " .. p.launch end
		if action ~= "debug" then
			spec.next = function(op) return require("project_tasks.launch").program(p, op, action == "profile") end
		end
	else
		local all = not p.build or p.build == "all"
		spec = M.build_step(p, nil, all and (p.build ~= nil or not p.build_preset))
		if all then spec.scope = "*" end
	end
	spec.action = action
	runner.run(p, spec, done)
end

return M
