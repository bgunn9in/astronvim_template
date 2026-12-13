local tree = require "project_tasks.tree"
local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local state = require "project_tasks.state"
local M, cache, last, failed = {}, {}, {}, {}
local function key(p)
	return table.concat({ p.key, p.kind, p.config or "", p.dir or "", p.test_preset or "", p.build_preset or "" }, "\0")
end

local function harness(event)
	if event.profile and event.profile.test and type(event.executable) == "string" then
		return vim.json.encode { event.package_id, event.target.kind[1], event.target.name }
	end
end
local function cargo_step(p)
	local cmd = { "cargo", "test", "--workspace", "--no-run", "--message-format=json" }
	if p.config == "release" then table.insert(cmd, "--release") end
	return { name = "Cargo · сборка тестов", cmd = cmd, diagnostics = true, scope = "*" }
end
local function cargo_cases(p, callback)
	local step = cargo_step(p)
	local result = {}
	step.next = function(op)
		local queue = {}
		local seen = {}
		for _, event in ipairs(op.parser.artifacts) do
			local id = harness(event)
			if id and not seen[id] then
				for name, pkg in pairs(p.packages) do
					if pkg.id == event.package_id then
						seen[id] = true
						table.insert(
							queue,
							{ key = id, event = event, package = name, dir = vim.fs.dirname(pkg.manifest_path) }
						)
					end
				end
			end
		end
		local function list()
			local h = table.remove(queue, 1)
			if not h then return end
			local target = h.event.target
			local group = h.package .. " · " .. target.kind[1] .. " " .. target.name
			return {
				name = "Тесты " .. group,
				cmd = { h.event.executable, "--list", "--format=terse" },
				cwd = h.dir,
				diagnostics = false,
				next = list,
				output = function(line)
					local name = line:gsub("\r", ""):match "^(.-): test$"
					if name then
						table.insert(result, {
							id = vim.json.encode { h.key, name },
							case = name,
							group = group,
							harness = h.key,
							label = name,
							dir = h.dir,
							source = target.src_path,
						})
					end
				end,
			}
		end
		return list()
	end
	runner.run(p, step, function() callback(result) end)
end

local function ctest_list(p, items)
	local out = {}
	return {
		cmd = p.provider.ctest(p, nil, true),
		name = "CTest · список",
		diagnostics = false,
		output = function(line) table.insert(out, line) end,
		next = function()
			local model = vim.json.decode(table.concat(out, "\n"))
			for _, t in ipairs(model.tests or {}) do
				local props = {}
				for _, v in ipairs(t.properties or {}) do
					props[v.name] = v.value
				end
				local env = vim.empty_dict()
				for _, v in ipairs(props.ENVIRONMENT or {}) do
					local k, s = v:match "^([^=]+)=(.*)$"
					if k then env[k] = s end
				end
				table.insert(items, {
					id = t.name,
					case = t.name,
					label = t.name,
					group = (props.LABELS or {})[1] or "CTest",
					command = t.command,
					dir = props.WORKING_DIRECTORY or p.dir,
					env = env,
				})
			end
		end,
	}
end

local function gram_cases(p)
	local list = {}
	for id, t in pairs(p.tests) do
		table.insert(
			list,
			{ id = id, label = id, case = t.case, group = t.target, dir = p.root .. "/projects/" .. t.target }
		)
	end
	return list
end

function M.discover(p, refresh, done)
	local function finish(items)
		table.sort(items, function(a, b) return a.id < b.id end)
		cache[key(p)] = items
		if #items == 0 then return vim.notify "Тесты не найдены · :ProjectLog" end
		done(items)
	end
	if p.kind == "template" then
		if not refresh and next(p.tests) then return finish(gram_cases(p)) end
		local function discover()
			p.provider.execute(p, "tests", function()
				local fresh = project.load { kind = p.kind, root = p.root }
				p.config = fresh.config
				finish(gram_cases(fresh))
			end)
		end
		if p.config == "debug" then return discover() end
		return project.select(
			{ "Перейти на Debug и обновить список", "Отмена" },
			"Тесты Gram",
			function(v)
				if v ~= "Отмена" then discover() end
			end
		)
	end
	if not refresh and cache[key(p)] then return finish(cache[key(p)]) end
	if p.kind == "cargo" then return cargo_cases(p, finish) end
	local items = {}
	local step = p.provider.build_step(p, nil, true)
	step.scope = "*"
	step.next = function() return ctest_list(p, items) end
	runner.run(p, step, function() finish(items) end)
end

local function config(p, item, op)
	if p.kind == "template" then
		local fresh = project.load { root = p.root, kind = p.kind }
		fresh.debug = item.id
		assert(fresh.tests[item.id], "Тест исчез. Обновите список")
		return require("project_tasks.debug").configuration(fresh, {})
	end
	if p.kind == "cmake" then
		p.provider.validate(p)
		local found
		for _, t in ipairs(op.cases) do
			if t.id == item.id then
				assert(not found, "Несколько тестов CTest с одинаковым именем")
				found = t
			end
		end
		assert(
			found and found.command and found.command[1],
			"Нет команды CTest для выбранного теста"
		)
		return {
			name = item.case,
			program = found.command[1],
			cwd = found.dir,
			env = found.env,
			args = vim.list_slice(found.command, 2),
		}
	end
	local file
	for _, a in ipairs(op.parser.artifacts) do
		if harness(a) == item.harness then
			assert(not file or a.executable == file, "Неоднозначный тест Cargo")
			file = a.executable
		end
	end
	return {
		name = item.case,
		program = assert(file, "Тестовый файл Cargo не найден. Обновите список"),
		cwd = item.dir,
		args = { "--exact", item.case, "--nocapture", "--include-ignored", "--test-threads=1" },
		sourceLanguages = { "rust" },
	}
end

function M.run(p, item, debugging)
	if runner.busy(p) then return end
	if p.kind == "cargo" then
		runner.save(p)
		if not p.provider.valid(p) then
			return project.resolve(
				p,
				function(fresh) M.repeat_test(fresh, { id = item.id, debug = debugging }, true) end
			)
		end
	end
	if debugging and p.kind == "template" and p.config ~= "debug" then
		return project.select({ "Отлаживать в Debug", "Отмена" }, item.label, function(v)
			if v ~= "Отмена" then M.run_confirmed(p, item, true) end
		end)
	end
	return M.run_confirmed(p, item, debugging)
end

function M.run_confirmed(p, item, debugging)
	local spec
	if p.kind == "template" then
		local cmd = p.provider.command(p, debugging and "test-build" or "test", nil, debugging and "debug" or p.config)
		table.insert(cmd, #cmd - 1, "-DGRAM_CASE=" .. item.id)
		spec = { cmd = cmd, diagnostics = true }
	elseif p.kind == "cargo" then
		spec = cargo_step(p)
		if not debugging then
			spec.next = function(op)
				local cfg = config(p, item, op)
				return {
					name = item.case,
					cwd = cfg.cwd,
					cmd = vim.list_extend({ cfg.program }, cfg.args),
					diagnostics = false,
				}
			end
		end
	else
		spec = p.provider.build_step(p, nil, true)
		spec.next = function(op)
			if debugging then
				op.cases = {}
				return ctest_list(p, op.cases)
			end
			return { name = item.case, cmd = p.provider.ctest(p, item.id), diagnostics = false }
		end
	end
	local record = { id = item.id, debug = debugging }
	spec.name = (debugging and "Отладка · " or "Тест · ") .. item.case
	spec.scope = "test:" .. item.id
	spec.action = "last_test"
	spec.test = record
	spec.on_finish = function(_, status)
		if not debugging and status ~= "CANCELED" then
			local k = key(p)
			failed[k] = failed[k] or {}
			failed[k][item.id] = status == "FAILURE" or nil
			if status == "SUCCESS" then failed[k]["name:" .. item.case] = nil end
		end
	end
	last[p.key .. p.kind] = record
	runner.run(p, spec, debugging and function(op)
		assert(runner.unchanged(op), "Файлы изменились, повторите отладку")
		require("project_tasks.debug").launch(config(p, item, op))
	end or nil)
end

function M.repeat_test(p, record, refresh)
	if not record then return vim.notify "В этом проекте ещё не выбирали тест" end
	M.discover(p, refresh, function(items)
		for _, t in ipairs(items) do
			if t.id == record.id then return M.run(p, t, record.debug) end
		end
		vim.notify "Тест исчез. Обновите дерево тестов"
	end)
end

-- Suite output uses test names, while individual launches carry an exact ID.
function M.suite(p, lines, success)
	local k = key(p)
	if success then
		failed[k] = {}
		return
	end
	local cases = p.kind == "template" and gram_cases(p) or cache[k] or {}
	for _, s in ipairs(lines) do
		local name = s:match "test (.-) %.%.%. FAILED" or s:match "Test #%d+:%s*(.-)%s+%.+%s*%*%*%*Failed"
		if name then
			failed[k] = failed[k] or {}
			failed[k]["name:" .. name] = true
			for _, v in ipairs(cases) do
				if v.case == name then failed[k][v.id] = true end
			end
		end
	end
end

function M.nearest(items, file, lines)
	local candidates = {}
	local name
	for i = #lines, 1, -1 do
		name = lines[i]:match "fn%s+([%w_]+)%s*%("
		local suite, case = lines[i]:match "TEST[%w_]*%s*%(%s*([%w_]+)%s*,%s*([%w_]+)"
		if suite then name = suite .. "." .. case end
		if name then break end
	end
	local exact = {}
	for _, v in ipairs(items) do
		if (v.source and state.key(file) == state.key(v.source)) or (v.dir and state.inside(file, v.dir)) then
			table.insert(candidates, v)
		end
		if name and (v.case == name or vim.endswith(v.case, "::" .. name)) then table.insert(exact, v) end
	end
	if #exact > 0 then
		local within = {}
		for _, v in ipairs(candidates) do
			if vim.tbl_contains(exact, v) then table.insert(within, v) end
		end
		return #within > 0 and within or exact
	end
	return #candidates > 0 and candidates or items
end

function M.action(p, action, refresh)
	if action == "last_test" then return M.repeat_test(p, last[p.key .. p.kind]) end
	local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
	local file = vim.api.nvim_buf_get_name(buf)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, vim.fn.line ".", false)
	M.discover(p, refresh, function(items)
		if vim.api.nvim_get_current_win() ~= win or vim.api.nvim_get_current_buf() ~= buf then return end
		local groups, bad = {}, failed[key(p)] or {}
		if action == "nearest" then
			local choices = M.nearest(items, file, lines)
			if #choices == 1 then return M.run(p, choices[1]) end
			return project.select(choices, "Выберите тест", function(t) M.run(p, t) end)
		end
		local failures = {}
		for _, item in ipairs(items) do
			local fail = bad[item.id] or bad["name:" .. item.case]
			if fail then table.insert(failures, item) end
			local group = item.group
			groups[group] = groups[group] or {}
			table.insert(groups[group], { label = (fail and "✗ " or "") .. item.label, item = item })
		end
		if action == "failed_tests" then
			if #failures == 0 then return vim.notify "Нет отмеченных падений" end
			if #failures == 1 then return M.run(p, failures[1]) end
			return project.select(
				failures,
				"Повторить упавший тест",
				function(item) M.run(p, item) end
			)
		end
		local function run(n)
			if n.item then
				return function() M.run(p, n.item) end
			end
		end
		tree.open(p, "Тесты", tree.nodes(groups), {
			["<CR>"] = run,
			r = run,
			d = function(n)
				if n.item then
					return function() M.run(p, n.item, true) end
				end
			end,
			R = function()
				return function() M.action(p, action, true) end
			end,
			f = function()
				return function() M.action(p, "failed_tests") end
			end,
		}, "Enter группа/тест  r запуск  d отладка  f падения  R обновить")
	end)
end

return M
