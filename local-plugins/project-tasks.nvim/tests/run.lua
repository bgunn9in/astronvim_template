-- Run from project-tasks.nvim with nvim --headless -u NONE -i NONE -l tests/run.lua
local plugin = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")))
vim.opt.runtimepath:prepend(plugin)
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
-- Resolve Windows short names and junctions before deriving not-yet-created XDG paths.
tmp = vim.fs.normalize(assert(vim.uv.fs_realpath(tmp)))
vim.env.XDG_STATE_HOME = tmp
vim.env.XDG_CACHE_HOME = tmp
local root = tmp .. "/Example Тест"
local other = tmp .. "/Example Тест2"
local state = require "project_tasks.state"
local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local issues = require "project_tasks.problems"
local debug_task = require "project_tasks.debug"
local cargo = require "project_tasks.cargo"
local gram = require "project_tasks.template"
local n = 0
local function check(x, y)
	n = n + 1
	assert(vim.deep_equal(x, y), ("Test %d: %s ~= %s"):format(n, vim.inspect(x), vim.inspect(y)))
end
local function write(file, text)
	vim.fn.mkdir(vim.fs.dirname(file), "p")
	assert(vim.fn.writefile({ text or "" }, file) == 0)
end
local function open(file)
	vim.cmd.edit(vim.fn.fnameescape(file))
	return vim.api.nvim_get_current_buf()
end
local function get() return project.load(project.detect()) end
local function run()
	local state_dir = vim.fn.stdpath "state"
	assert(state.inside(state_dir, tmp), ("State directory %s is outside %s"):format(state_dir, tmp))
	local src = root .. "/projects/Core/main.cpp"
	local foreign = other .. "/src/main.rs"
	write(src, "old")
	write(foreign, "foreign")
	write(root .. "/tools/run.cmake")
	write(root .. "/projects/Core/CMakeLists.txt")
	write(root .. "/projects/Core/Cargo.toml")
	write(other .. "/Cargo.toml")
	local manifest = {
		targets = {
			{ name = "Core", type = "static" },
			{ name = "App", type = "console" },
			{ name = "Disabled", type = "console", enabled = false },
			{ name = "Custom", type = "unknown" },
		},
	}
	write(root .. "/gram-project.json", vim.json.encode(manifest))
	local id = "rust:calc:bin:calc:math::answer"
	local function profile(target, test)
		return {
			adapter = "CodeLLDB",
			request = "launch",
			label = target,
			build = {
				command = "cmake",
				cwd = "$GRAM_WORKTREE_ROOT",
				args = vim.list_slice(gram.command({ config = "debug" }, test and "test-build" or "build", target), 2),
			},
			args = { "one word", "$GRAM_WORKTREE_ROOT/data" },
			cwd = "$GRAM_WORKTREE_ROOT",
			env = { NAME = "demo" },
			preRunCommands = { "ignored" },
			targetCreateCommands = { "ignored" },
		}
	end
	local fake = profile "Custom"
	fake.build.args[1] = "-DGRAM_ACTION=shell"
	write(root .. "/.gram/debug.jsonc", vim.json.encode { profile "App", profile(id, true), fake } .. " // JSONC")
	write(root .. "/build/active.json", '{"profile":"tool","config":"debug"}')
	local app = root .. "/build/tool/debug/bin/App.exe"
	write(app)
	write(root .. "/build/gram-debug/App.path", app)
	local catalog = { { id = id, target = "Core", args = { "--exact", "math::answer" }, executable = app, cwd = root } }
	write(root .. "/build/gram-tests/debug/catalog.json", vim.json.encode(catalog))
	local b = open(foreign)
	check(project.detect().kind, "cargo")
	local a = open(src)
	local p = get()
	check(p.kind, "template")
	check(p.key, state.key(root))
	check(p.apps, { "App" })
	check(p.builds, { "Core", "App", "Custom" })
	check(p.profiles.Custom, nil)
	check(state.inside(foreign, root), false)
	local cfg = debug_task.configuration(p)
	check(cfg.args, { "one word", p.root .. "/data" })
	check(cfg.targetCreateCommands, nil)
	check(cfg.preRunCommands, nil)
	state.set(root, "template", "build", "Core")
	state.set(root, "template", "debug", id)
	state.set(root, "cargo", "config", "release")
	p = get()
	check(p.build, "Core")
	check(p.debug, id)
	check(p.launch, "App")
	check(p.config, "debug")
	check(debug_task.configuration(p).args, { "--exact", "math::answer" })
	check(gram.command(p, "test-build", id)[4], "-DGRAM_CASE=" .. id)
	p.tests[id].executable = foreign
	check(pcall(debug_task.configuration, p), false)
	write(root .. "/build/gram-tests/debug/catalog.json", "[]")
	check(get().debug, nil)
	manifest.targets[1].enabled = false
	write(root .. "/gram-project.json", vim.json.encode(manifest))
	check(get().build, nil)
	local file =
		vim.fs.joinpath(vim.fn.stdpath "state", "project-tasks.nvim", vim.fn.sha256(state.key(root)) .. ".json")
	write(file, "{broken")
	check(state.get(root, "template"), {})
	check(get().launch, "App")

	vim.api.nvim_buf_set_lines(a, 0, -1, false, { "local" })
	vim.api.nvim_buf_set_lines(b, 0, -1, false, { "unsaved" })
	vim.bo[a].readonly = true
	check(pcall(runner.save, root), false)
	vim.bo[a].readonly = false
	runner.save(root)
	check(vim.fn.readfile(src)[1], "local")
	check(vim.fn.readfile(foreign)[1], "foreign")
	check(vim.bo[b].modified, true)

	p = get()
	local parser = issues.parser(p)
	parser:line("\27[31m" .. src .. "(12,7): error C2065: bad\27[0m\r")
	parser:line(src .. "(15): warning C4005: redefined")
	parser:line(src .. ":16:3: error: wrong type")
	parser:line "CMake Error at projects/Core/CMakeLists.txt:5 (message):"
	parser:line "  broken configuration"
	parser:line "error[E0308]: mismatched types"
	parser:line "   --> projects/Core/main.cpp:8:13"
	parser:line "link.obj : error LNK2019: unresolved external symbol"
	parser:line '{"reason":"compiler-message","message":{"message":"bad item","level":"error","spans":[{"is_primary":true,"file_name":"projects/Core/main.cpp","line_start":23,"column_start":6}]}}'
	parser:line "unrelated log line"
	check(#parser.items, 7)
	check(parser.items[1].col, 7)
	check(parser.items[2].type, "W")
	check(parser.items[3].lnum, 16)
	check(parser.items[4].text, "broken configuration")
	check(parser.items[5].col, 13)
	check(parser.items[6].lnum, 0)
	check(parser.items[7].lnum, 23)
	local op = { p = p, id = 2, parser = parser }
	issues.publish(op, false)
	local ns = vim.api.nvim_create_namespace "pt_test"
	vim.diagnostic.set(ns, b, { { lnum = 0, col = 0, severity = 1, message = "foreign" } })
	vim.diagnostic.set(ns, a, { { lnum = 15, col = 2, severity = 1, message = "wrong type", source = "clangd" } })
	check(#issues.items(p), 7)
	check(issues.items(p)[3].source, "C/C++/clangd")
	vim.fn.setqflist({}, " ", { title = "Search" })
	issues.open(p, false)
	check(vim.fn.getqflist({ context = 1 }).context.project_tasks, p.key)
	vim.cmd.cclose()
	local qid = vim.fn.getqflist({ id = 0 }).id
	issues.publish(op, true)
	issues.update_open(p)
	check(vim.fn.getqflist({ id = 0 }).id, qid)
	check(#vim.fn.getqflist(), 2)
	vim.cmd.colder()
	check(vim.fn.getqflist({ title = 1 }).title, "Search")
	issues.publish(op, true)
	check(#issues.items(p), 2)
	check(issues.count(p), 1)
	local pkg = {
		root = other,
		kind = "cargo",
		config = "release",
		launch = "two:app",
		bins = { ["two:app"] = { name = "app", id = "ID2", package = "two" } },
	}
	check(
		cargo.command(pkg, "debug"),
		{ "cargo", "build", "--package", "two", "--bin", "app", "--release", "--message-format=json" }
	)
	local art = {
		{ package_id = "ID1", target = { name = "app", kind = { "bin" } }, executable = "bad" },
		{ package_id = "ID2", target = { name = "app", kind = { "bin" } }, executable = app },
	}
	check(debug_task.configuration(pkg, art).program, app)
	check(pcall(debug_task.configuration, pkg, {}), false)

	-- A second checkout below the current project is not part of this save.
	local nested = root .. "/vendor/lib"
	write(nested .. "/.git", "gitdir: ../other")
	write(nested .. "/Cargo.toml")
	write(nested .. "/src/main.rs", "original")
	local sub = open(nested .. "/src/main.rs")
	check(project.detect().kind, "cargo")
	check(project.owns(p, nested .. "/src/main.rs"), false)
	vim.api.nvim_buf_set_lines(sub, 0, -1, false, { "new content" })
	open(src)
	runner.save(p)
	check(vim.fn.readfile(nested .. "/src/main.rs")[1], "original")
	check(vim.bo[sub].modified, true)
	vim.diagnostic.reset(ns)
	issues.publish({ p = p, parser = { items = {} }, id = 21, scope = "*" }, true)
	local link = issues.parser(p)
	link:line '{"reason":"compiler-message","message":{"message":"link failed","level":"error","spans":[]}}'
	check(#link.items, 1)
	check(link.items[1].lnum, 0)
	issues.publish({ p = p, parser = link, id = 22, scope = "Core" }, false)
	local empty = { items = {} }
	issues.publish({ p = p, parser = empty, id = 23, scope = "App" }, true)
	check(issues.count(p), 1)
	issues.open(p, false)
	vim.cmd.cclose()
	local list_id = vim.fn.getqflist({ id = 0 }).id
	issues.publish({ p = p, parser = empty, id = 24, scope = "Core" }, true)
	issues.update_open(p)
	check(issues.count(p), 0)
	check(vim.fn.getqflist({ id = 0 }).id, list_id)
	check(#vim.fn.getqflist(), 0)
	local many = {}
	for i = 1, 100 do
		many[i] = { lnum = 0, col = i, severity = 1, message = "issue " .. i }
	end
	local bufs = { a }
	for _, suffix in ipairs { "also.cpp", "third.cpp" } do
		local path = root .. "/projects/Core/" .. suffix
		write(path, "// benchmark")
		vim.cmd.split(vim.fn.fnameescape(path))
		table.insert(bufs, vim.api.nvim_get_current_buf())
	end
	for _, buf in ipairs(bufs) do
		vim.diagnostic.set(ns, buf, many)
	end
	issues.invalidate()
	project.refresh()
	local function flush()
		local done = false
		vim.schedule(function() done = true end)
		assert(vim.wait(1000, function() return done end, 1))
	end
	flush()
	for i = 1, 3 do
		local read_diagnostics, realpath = vim.diagnostic.get, vim.uv.fs_realpath
		local reads, calls = 0, 0
		vim.diagnostic.get = function(...)
			reads = reads + 1
			return read_diagnostics(...)
		end
		vim.uv.fs_realpath = function(path)
			calls = calls + 1
			return realpath(path)
		end
		local t = vim.uv.hrtime()
		issues.invalidate(bufs[i])
		project.refresh(true)
		local ms
		vim.schedule(function() ms = (vim.uv.hrtime() - t) / 1e6 end)
		flush()
		vim.diagnostic.get, vim.uv.fs_realpath = read_diagnostics, realpath
		check(project.snapshots[bufs[i]].errors, 300)
		check(reads, 1)
		check(calls < 25, true)
		print(("3 windows, 300 diagnostics, %d reads, %d fs_realpath calls, %.2f ms"):format(reads, calls, ms))
	end
	vim.cmd.only()
	open(src)
	vim.diagnostic.reset(ns)
	issues.invalidate()
	local wrapper = issues.parser(p)
	wrapper:line "CMake Error at tools/run.cmake:17 (execute_process):"
	check(#wrapper.items, 0)

	local launch = require "project_tasks.launch"
	local conf = { name = "example", env = { NAME = "text" }, args = { "a b", "2" }, cwd = "." }
	launch.save(p, conf)
	conf.args[1] = "changed"
	check(launch.apply(p, {}).args[1], "a b")
	check(launch.apply(p, { env = { OLD = "1" } }).env, { OLD = "1", NAME = "text" })
	check(pcall(launch.save, p, conf), false)
	check(pcall(launch.save, p, { name = "bad", env = {}, args = { 1 }, cwd = "." }), false)
	check(launch.active(p, "Different"), nil)
	check(table.concat(vim.fn.readfile(file)):find("example", 1, true), nil)
	local cases = { { case = "math::works", dir = root }, { case = "other", dir = root } }
	local tests = require "project_tasks.tests"
	check(tests.nearest(cases, src, { "fn works() {" }), { cases[1] })
	check(tests.nearest(cases, src, { "unknown" }), cases)
	local ct = { { case = "Suite.Case" }, { case = "Suite.Other" } }
	check(tests.nearest(ct, src, { "TEST_F(Suite, Case) {" }), { ct[1] })
	local dep = require "project_tasks.dependencies"
	write(root .. "/CMakeLists.txt", "FetchContent_Declare(example")
	write(root .. "/build/ignore.cmake", "FetchContent_Declare(other")
	check(#dep.declarations(p), 1)
	local history = require "project_tasks.history"
	local sample =
		{ p = { key = "separate", kind = "cargo" }, started = vim.uv.hrtime(), log = { total = 0, lines = {} } }
	for i = 1, 1210 do
		history.output(sample, tostring(i))
	end
	check(#sample.log.lines, 1200)
	for i = 1, 33 do
		sample.id = i
		history.record(sample, "SUCCESS")
	end
	check(#history.list(sample.p), 30)
	check(history.list(sample.p)[1].id, 33)

	local tasks = {}
	local notify = vim.notify
	vim.notify = function() end
	package.loaded.overseer = {
		list_tasks = function() return {} end,
		open = function() end,
		new_task = function(spec)
			local task = {
				metadata = spec.metadata,
				subscribe = function(self, key, f) self[key] = f end,
				is_running = function() return true end,
				start = function() return true end,
				stop = function(self) self:on_complete "CANCELED" end,
			}
			table.insert(tasks, task)
			return task
		end,
	}
	local spec = { cmd = { vim.v.progpath, "--version" }, name = "build" }
	local launches = 0
	local function start()
		runner.run(p, spec, function() launches = launches + 1 end)
	end
	local function drain()
		vim.wait(40, function() return false end, 5)
	end
	start()
	start()
	check(#tasks, 1)
	runner.stop(p)
	tasks[1]:on_complete "SUCCESS"
	drain()
	check(launches, 0)
	start()
	tasks[2]:on_complete "FAILURE"
	drain()
	check(launches, 0)
	start()
	tasks[2]:on_complete "SUCCESS"
	tasks[3]:on_complete "SUCCESS"
	drain()
	check(launches, 1)
	local completion, starts = nil, 0
	local saved_system = vim.system
	vim.system = function(_, _, cb)
		starts = starts + 1
		completion = cb
		return { kill = function() end }
	end
	local late = false
	runner.request(p, p.root, { "cargo", "metadata" }, function() late = true end)
	runner.request(p, p.root, { "cargo", "metadata" }, function() late = true end)
	check(starts, 1)
	completion { code = 0, stdout = "already queued" }
	runner.stop(p)
	vim.system = saved_system
	drain()
	check(late, false)
	local calls = 0
	vim.system = function(_, _, cb)
		completion = cb
		return { kill = function() end }
	end
	for _ = 1, 2 do
		runner.request(p, p.root, { "cargo", "metadata" }, function() calls = calls + 1 end)
	end
	completion { code = 0, stdout = "ok" }
	vim.system = saved_system
	drain()
	check(calls, 2)
	local saved_select = vim.ui.select
	local fallback
	vim.ui.select = function(list, _, cb) cb(list[1]) end
	local invalid = { base = root, choices = { cmake = root, cargo = root }, root = root }
	project.resolve(invalid, function() error "unexpected provider" end, true, function() fallback = true end)
	check(fallback, true)
	check(state.get(root, "choice").provider, nil)
	vim.ui.select = saved_select
	vim.notify = notify
end
local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(tmp, "rf")
assert(ok, err)
print(("project-tasks.nvim · %d checks passed"):format(n))
