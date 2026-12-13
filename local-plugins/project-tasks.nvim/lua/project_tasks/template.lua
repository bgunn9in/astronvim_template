local state = require "project_tasks.state"
local M = {}
local apps = { console = true, ["qt-widgets"] = true, ["rust-console"] = true, ["rust-qt-widgets"] = true }

local interactive = { add = true, edit = true, run = true, select = true, setup = true, ["test-select"] = true }

function M.is_root(path)
	return type(path) == "string"
		and vim.uv.fs_stat(vim.fs.joinpath(path, "gram-project.json")) ~= nil
		and vim.uv.fs_stat(vim.fs.joinpath(path, "tools/run.cmake")) ~= nil
end

function M.tasks(root)
	local lines = vim.fn.readfile(vim.fs.joinpath(root, ".gram/tasks.jsonc"))
	local tasks = vim.json.decode(table.concat(lines, "\n"), { skip_comments = true })
	assert(vim.islist(tasks) and #tasks > 0, "Expected a list of generated project tasks")
	for _, task in ipairs(tasks) do
		assert(
			type(task) == "table"
				and type(task.label) == "string"
				and task.command == "cmake"
				and task.cwd == "$GRAM_WORKTREE_ROOT"
				and vim.islist(task.args)
				and task.args[#task.args - 1] == "-P"
				and task.args[#task.args] == "tools/run.cmake"
				and vim.iter(task.args):all(function(arg) return type(arg) == "string" end),
			"Expected a task using tools/run.cmake in the project root"
		)
	end
	return tasks
end

local function identify(profile)
	if type(profile) ~= "table" or profile.adapter ~= "CodeLLDB" or profile.request ~= "launch" then return end
	local b = profile.build
	if type(b) ~= "table" or b.command ~= "cmake" or b.cwd ~= "$GRAM_WORKTREE_ROOT" then return end
	local a = b.args
	if
		type(a) ~= "table"
		or #a ~= 5
		or a[2] ~= "-DGRAM_CONFIG=debug"
		or a[4] ~= "-P"
		or a[5] ~= "tools/run.cmake"
		or type(a[3]) ~= "string"
	then
		return
	end
	if a[1] == "-DGRAM_ACTION=build" then return a[3]:match "^%-DGRAM_TARGET=([%w_%.%-]+)$", false end
	if a[1] == "-DGRAM_ACTION=test-build" then return a[3]:match "^%-DGRAM_CASE=([^%c]+)$", true end
end

function M.load(p)
	local function read(name) return state.read(vim.fs.joinpath(p.root, name)) end
	local manifest = assert(read "gram-project.json", "Не удалось прочитать gram-project.json")
	local active = read "build/active.json" or {}
	if
		(vim.fn.has "win32" == 1 and active.profile == "macos-clang")
		or (vim.fn.has "mac" == 1 and active.profile == "windows-msvc")
		or not vim.tbl_contains({ "debug", "release", "asan" }, active.config)
	then
		active = {}
	end
	p.profile, p.config = active.profile, active.config or "debug"
	p.display = ({ debug = "Debug", release = "Release", asan = "ASan" })[p.config] or "?"
	if not p.profile then p.display = p.display .. " · без настройки" end
	p.name = manifest.name or p.name
	p.manifest_data = manifest
	p.builds, p.apps, p.profiles, p.tests = {}, {}, {}, {}
	for _, target in ipairs(manifest.targets) do
		if target.enabled ~= false then
			table.insert(p.builds, target.name)
			if apps[target.type] then table.insert(p.apps, target.name) end
		end
	end
	for _, test in ipairs(read "build/gram-tests/debug/catalog.json" or {}) do
		if vim.tbl_contains(p.builds, test.target) then
			assert(not p.tests[test.id], "Повторяется тест " .. test.id)
			p.tests[test.id] = test
		end
	end
	for _, entry in ipairs(read ".gram/debug.jsonc" or {}) do
		local id, test = identify(entry)
		if id and (test and p.tests[id] or not test and vim.tbl_contains(p.apps, id)) then
			assert(not p.profiles[id], "Повторяется профиль " .. id)
			p.profiles[id] = entry
		end
	end
	p.build = vim.tbl_contains(p.builds, p.state.build) and p.state.build or nil
	p.launch = vim.tbl_contains(p.apps, p.state.launch) and p.state.launch or nil
	if not p.state.launch and #p.apps == 1 then p.launch = p.apps[1] end
	p.debug = p.profiles[p.state.debug] and p.state.debug or nil
end

-- Older CMake policies can decode the Python cache helper's UTF-8 output as OEM.
-- Use a per-project ASCII cache only when the user has not selected a cache.
function M.environment(p)
	if vim.fn.has "win32" ~= 1 or not p.root:find "[\128-\255]" or vim.env.GRAM_CACHE_DIR then return end
	local presets = state.read(p.root .. "/CMakeUserPresets.json") or {}
	if vim.tbl_get(presets, "vendor", "gram-template.local/1", "cacheDir") then return end
	local dir = vim.fs.joinpath(vim.fn.stdpath "cache", "project-tasks.nvim", vim.fn.sha256(p.key):sub(1, 12))
	if not dir:find "[\128-\255]" then return { GRAM_CACHE_DIR = dir } end
end

function M.command(p, action, id, config)
	local cmd = { "cmake", "-DGRAM_ACTION=" .. action, "-DGRAM_CONFIG=" .. (config or p.config) }
	if id then table.insert(cmd, (action == "test-build" and "-DGRAM_CASE=" or "-DGRAM_TARGET=") .. id) end
	return vim.list_extend(cmd, { "-P", "tools/run.cmake" })
end

function M.execute(p, action, done)
	local config, target
	local original = action
	if action == "build" then
		target = p.build
	elseif action == "run" then
		target = p.launch
	elseif action == "debug" then
		target = p.debug or p.launch
		assert(
			p.profiles[target],
			"Нет профиля CodeLLDB. Обновите конфигурации отладки через :ProjectTasks"
		)
		action, config = p.tests[target] and "test-build" or "build", "debug"
	elseif action == "tests" then
		config = "debug"
	end
	require("project_tasks.runner").run(p, {
		cmd = M.command(p, action, target, config),
		action = original ~= "select" and original ~= "tests" and original or nil,
		scope = target or "*",
		config = config or p.config,
		name = "Gram " .. action .. " " .. (target or config or p.config),
		interactive = action == "run",
		diagnostics = action ~= "select",
	}, done)
end

function M.legacy(p, task)
	local action = task.args[1]:match "^%-DGRAM_ACTION=(.+)$"
	require("project_tasks.runner").run(p, {
		name = task.label,
		cmd = vim.list_extend({ task.command }, task.args),
		save = task.save == "all",
		interactive = interactive[action],
		diagnostics = vim.tbl_contains({ "build", "test", "run", "configure" }, action),
		show = true,
	})
end

return M
