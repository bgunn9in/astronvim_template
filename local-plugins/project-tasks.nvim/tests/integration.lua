-- Windows integration checks. Uses only the plugins in LAZYROOT and fresh scratch projects.
local plugin = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
local tmp = vim.fn.tempname()
local initial_dir = vim.uv.cwd()
vim.fn.mkdir(tmp, "p")
-- Resolve the same physical path for Neovim, Cargo and CMake on Windows.
tmp = vim.fs.normalize(assert(vim.uv.fs_realpath(tmp)))
local lazy = vim.env.LAZYROOT or vim.fn.stdpath "data" .. "/lazy"
for _, key in ipairs { "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME" } do
	vim.env[key] = tmp
end
vim.env.CARGO_NET_OFFLINE = "true"
vim.env.CMAKE_BUILD_PARALLEL_LEVEL = "1"
vim.env.CARGO_BUILD_JOBS = "1"
vim.env.SHELL = nil
vim.opt.rtp:prepend(plugin)
for _, n in ipairs { "plenary.nvim", "cmake-tools.nvim", "overseer.nvim" } do
	vim.opt.rtp:append(lazy .. "/" .. n)
end
local pt = require "project_tasks"
local state = require "project_tasks.state"
local state_dir = vim.fn.stdpath "state"
assert(state.inside(state_dir, tmp), ("State directory %s is outside %s"):format(state_dir, tmp))
local project = require "project_tasks.project"
local runner = require "project_tasks.runner"

local function write(file, text)
	vim.fn.mkdir(vim.fs.dirname(file), "p")
	assert(vim.fn.writefile(vim.split(text or "", "\n", { plain = true }), file) == 0)
end
local function edit(file)
	vim.cmd.edit(vim.fn.fnameescape(file))
	return vim.api.nvim_get_current_buf()
end
local function later(ms)
	vim.wait(ms or 60, function() return false end, 5)
end
local function say(...)
	local args = { ... }
	for i = 1, select("#", ...) do
		args[i] = tostring(args[i])
	end
	print(table.concat(args, " | "))
end
vim.notify = function(s) say("notify", s) end
local ov = require "overseer"
ov.setup {}
local history = require "project_tasks.history"
local function until_ok(f, what)
	local ok = vim.wait(95000, f, 30)
	assert(ok, what)
	later(120)
end
local function run(p, action, expect)
	local prev = history.list(p)[1]
	if type(action) == "function" then
		action()
	else
		pt.action(action)
	end
	until_ok(function() return history.list(p)[1] ~= prev end, tostring(action))
	local entry = history.list(p)[1]
	say("RESULT", entry.name, entry.status, entry.seconds)
	if entry.status ~= (expect or "SUCCESS") then
		say("OUTPUT", table.concat(entry.log.lines, "\n"):sub(-750))
		error("Failed " .. entry.name)
	end
	return entry
end
local function leave()
	vim.cmd.stopinsert()
	if vim.bo.buftype ~= "" or vim.bo.filetype == "OverseerOutput" then vim.cmd "close!" end
end
local function coverage(p, source)
	if vim.env.PROJECT_TASKS_COVERAGE ~= "1" then return end
	run(p, "coverage")
	assert(vim.bo.filetype == "project_tasks" and vim.fn.getline(1):find("Покрыто", 1, true))
	local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
	assert(table.concat(lines):find(source, 1, true))
	leave()
end

local function integration()
	local a, b = tmp .. "/Project A", tmp .. "/Project B"
	local function invoke(cmd, cwd)
		local r = vim.system(cmd, { text = true, cwd = cwd }):wait(60000)
		assert(r.code == 0, (r.stderr or "") .. (r.stdout or ""):sub(-300))
	end
	local cm = require "cmake-tools"
	local function cd(p) vim.cmd.cd(vim.fn.fnameescape(p)) end
	for _, root in ipairs { a, b } do
		write(
			root .. "/CMakeLists.txt",
			"cmake_minimum_required(VERSION 3.20)\nproject(Test CXX)\nadd_executable(App main.cpp)\ntarget_link_options(App PRIVATE /PROFILE)\nenable_testing()\nadd_test(NAME Sample COMMAND App)"
		)
		write(
			root .. "/main.cpp",
			'#include <iostream>\nint main(){ std::cout << "Executed project '
				.. root:sub(-1)
				.. '" << std::endl; return 0; }'
		)
		write(root .. "/out/.cmake/api/v1/query/codemodel-v2", "")
		invoke({ "cmake", "-S", ".", "-B", "out", "-G", "Visual Studio 17 2022", "-A", "x64" }, root)
	end
	invoke({ "cmake", "--build", "out", "--config", "Debug", "--target", "App" }, b)
	say(
		"A built?",
		vim.fn.filereadable(a .. "/out/Debug/App.exe"),
		"B built?",
		vim.fn.filereadable(b .. "/out/Debug/App.exe")
	)
	cd(a)
	edit(a .. "/main.cpp")
	pt.setup_cmake_tools { cmake_regenerate_on_save = false }
	local function setup(root)
		local c = cm.get_config()
		c.launch_target = "App"
		c.build_type = "Debug"
		c:update_build_dir(root .. "/out", root .. "/out")
		local p = project.load(project.detect())
		say("Active", p.root, p.configured, p.launch)
		assert(p.launch == "App")
		return p
	end
	local pa = setup(a)
	pt.action "run"
	say("Started", runner.cmake and runner.cmake.p.root)
	cd(b)
	edit(b .. "/main.cpp")
	local pb = setup(b)
	until_ok(function() return history.list(pa)[1] ~= nil end, "waiting for interrupted CMake operation")
	assert(not runner.cmake and history.list(pa)[1].status == "FAILURE")
	for _, t in ipairs(ov.list_tasks()) do
		assert(state.key(t.metadata.project_tasks_root) == pa.key)
		assert(type(t.cmd) == "string" and t.cmd:find("--build", 1, true), "Application from another project started")
	end
	local targets = require("project_tasks.explorer").nodes(pb)
	assert(vim.iter(targets):any(function(n) return n.target == "App" and n.app and #n.children[1].children > 0 end))
	local entry = run(pb, "run")
	assert(table.concat(entry.log.lines):find("Executed project B", 1, true))
	leave()
	edit(b .. "/main.cpp")
	vim.api.nvim_buf_set_lines(0, 1, 2, false, { "int main() { return 1; }" })
	local broken = run(pb, "test", "FAILURE")
	assert(vim.fn.readfile(b .. "/main.cpp")[2]:find("return 1", 1, true))
	assert(table.concat(broken.log.lines):find("Sample", 1, true), "CTest was not executed")
	vim.api.nvim_buf_set_lines(0, 1, 2, false, { "int main() { return 0; }" })
	run(pb, "test_last_build", "FAILURE")
	assert(vim.bo.modified, "CTest-only run saved changed sources")
	run(pb, "tests_tree")
	assert(vim.bo.filetype == "project_tasks" and vim.fn.getline(3):find "Sample")
	leave()
	local rerun = run(pb, "failed_tests")
	assert(rerun.test.id == "Sample")
	run(pb, "nearest")
	run(pb, "last_test")
	run(pb, "test")
	coverage(pb, "main.cpp")

	local root = tmp .. "/Rust demo"
	write(root .. "/Cargo.toml", '[package]\nname="one"\nversion="0.1.0"\nedition="2021"')
	write(
		root .. "/src/main.rs",
		[[fn main(){println!("Result {} {}",std::env::args().nth(1).unwrap_or_default(),std::env::var("DEMO").unwrap_or_default())}
#[test]
fn works(){assert_eq!(2,2)}
#[test]
fn fails(){assert_eq!(1,2)}]]
	)
	cd(root)
	edit(root .. "/src/main.rs")
	local before = #ov.list_tasks()
	pt.action "build"
	pt.action "stop"
	later(400)
	local pc = { key = state.key(root) }
	assert(#ov.list_tasks() <= before and not history.list(pc)[1], "Stopped metadata started a build")
	local manifest = edit(root .. "/Cargo.toml")
	edit(root .. "/src/main.rs")
	vim.api.nvim_buf_set_lines(manifest, 1, 2, false, { 'name="renamed"' })
	run(pc, "run")
	assert(vim.fn.readfile(root .. "/Cargo.toml")[2] == 'name="renamed"')
	assert(vim.inspect(ov.list_tasks()[1].cmd):find "renamed")
	leave()
	edit(root .. "/src/main.rs")
	pc = project.load(project.detect())
	assert(pc.launch == "renamed:renamed")
	local launch = require "project_tasks.launch"
	launch.save(pc, { name = "demo", args = { "two words" }, env = { DEMO = "variable" }, cwd = "." })
	local launched = run(pc, "run")
	assert(table.concat(launched.log.lines):find("Result two words variable", 1, true))
	leave()
	edit(root .. "/src/main.rs")
	run(pc, "tests_tree")
	assert(vim.bo.filetype == "project_tasks")
	leave()
	vim.api.nvim_win_set_cursor(0, { 3, 0 })
	local working = run(pc, "nearest")
	assert(table.concat(working.log.lines):find("works ... ok", 1, true))
	vim.api.nvim_win_set_cursor(0, { 5, 0 })
	run(pc, "nearest", "FAILURE")
	vim.api.nvim_buf_set_lines(0, 4, 5, false, { "fn fails(){assert_eq!(2,2)}" })
	run(pc, "failed_tests")
	run(pc, "repeat_last")
	run(pc, "test")
	coverage(pc, "main.rs")
	if require("project_tasks.tools").python() then
		local timed = run(pc, "profile")
		assert(timed.metrics and timed.metrics.seconds > 0 and timed.metrics.bytes > 0)
		leave()
	end
	local explorer = require("project_tasks.explorer").nodes(pc)
	assert(explorer[2].target == "renamed")
	local old = vim.ui.select
	vim.ui.select = function(list, _, cb)
		for _, v in ipairs(list) do
			if v == "cargo tree" then return cb(v) end
		end
		error "Missing cargo tree"
	end
	run(pc, "dependencies")
	local workspace = tmp .. "/Cargo workspace"
	write(workspace .. "/Cargo.toml", '[workspace]\nresolver="2"\nmembers=["app","math"]')
	for _, name in ipairs { "app", "math" } do
		write(
			workspace .. "/" .. name .. "/Cargo.toml",
			'[package]\nname="' .. name .. '"\nversion="0.1.0"\nedition="2021"'
		)
		write(workspace .. "/" .. name .. "/src/lib.rs", "pub fn answer() -> i32 {42}")
	end
	cd(workspace)
	edit(workspace .. "/app/src/lib.rs")
	local root_project = { key = state.key(workspace) }
	local old_input = vim.ui.input
	vim.ui.input = function(_, callback) callback "math" end
	for _, action in ipairs { "add", "update", "rm" } do
		local choices = { "app", "cargo " .. action, "Выполнить" }
		vim.ui.select = function(list, _, cb)
			local choice = table.remove(choices, 1)
			assert(vim.tbl_contains(list, choice))
			cb(choice)
		end
		run(root_project, "dependencies")
		local manifest_text = table.concat(vim.fn.readfile(workspace .. "/app/Cargo.toml"), "\n")
		assert((manifest_text:find("math", 1, true) ~= nil) == (action ~= "rm"))
	end
	vim.ui.input = old_input
	vim.ui.select = old
	print "Windows integration passed"
end
local ok, err = xpcall(integration, debug.traceback)
vim.cmd.cd(vim.fn.fnameescape(initial_dir))
vim.fn.delete(tmp, "rf")
assert(ok, err)
