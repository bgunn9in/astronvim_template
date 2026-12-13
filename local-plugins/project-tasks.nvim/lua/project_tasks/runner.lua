local state = require "project_tasks.state"
local project = require "project_tasks.project"
local problems = require "project_tasks.problems"
local history = require "project_tasks.history"
local M, active, last, pending, serial = {}, {}, {}, {}, 0

local function buffers(root)
	local list = {}
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(b) and vim.bo[b].buftype == "" then
			local file = vim.api.nvim_buf_get_name(b)
			if project.owns(root, file) then list[b] = file end
		end
	end
	return list
end

function M.save(root)
	local list = buffers(root)
	for b, file in pairs(list) do
		if vim.bo[b].modified then
			assert(
				not vim.bo[b].readonly
					and vim.bo[b].modifiable
					and (not vim.uv.fs_stat(file) or vim.fn.filewritable(file) == 1),
				"Файл доступен только для чтения · " .. file
			)
		end
	end
	for b, file in pairs(list) do
		if vim.bo[b].modified then
			local ok, err = pcall(vim.api.nvim_buf_call, b, function() vim.cmd "silent update" end)
			assert(
				ok and not vim.bo[b].modified,
				"Не удалось записать " .. file .. " " .. tostring(err or "")
			)
		end
	end
end

local function stamp(file)
	local s = vim.uv.fs_stat(file)
	return s and table.concat({ s.mtime.sec, s.mtime.nsec, s.size }, ":") or ""
end

function M.unchanged(op)
	for b in pairs(buffers(op.p)) do
		if vim.bo[b].modified or (op.ticks[b] and op.ticks[b] ~= vim.api.nvim_buf_get_changedtick(b)) then
			return false
		end
	end
	for file, ts in pairs(op.files) do
		if stamp(file) ~= ts then return false end
	end
	return true
end

function M.status(p)
	local op = active[p.key] or pending[p.key] or last[p.key]
	return op and op.status
end

function M.log(p)
	local op = active[p.key] or last[p.key]
	if op and op.entry then return history.show(p, op.entry) end
	if op and op.task and not op.task:is_disposed() then return op.task:open_output "horizontal" end
	require("overseer").open { enter = true }
end

-- Reserve the manifest before starting metadata. Cancellation must also win
-- against an already queued successful exit callback.
function M.request(p, dir, cmd, callback)
	local keys = { state.key(p.root), state.key(dir) }
	local request = pending[keys[2]]
	if request and request.dir == keys[2] then
		table.insert(request.callbacks, callback)
		return
	end
	for _, key in ipairs(keys) do
		if pending[key] then return vim.notify "Уже читаются метаданные Cargo" end
	end
	local req = { status = "Cargo metadata", dir = keys[2], callbacks = { callback } }
	for _, key in ipairs(keys) do
		pending[key] = req
	end
	local function release()
		for _, key in ipairs(keys) do
			if pending[key] == req then pending[key] = nil end
		end
		project.refresh()
	end
	function req.cancel()
		req.cancelled = true
		release()
		if req.process then pcall(req.process.kill, req.process, 15) end
	end
	local ok, handle = pcall(
		vim.system,
		cmd,
		{ cwd = dir, text = true, timeout = 30000 },
		vim.schedule_wrap(project.guard(function(out)
			if req.cancelled then return end
			release()
			for _, cb in ipairs(req.callbacks) do
				project.guard(cb)(out)
			end
		end))
	)
	if not ok then
		release()
		error(handle)
	end
	req.process = handle
	project.refresh()
end

function M.stop(p)
	local op = active[p.key]
	local req = pending[p.key]
	if req then req.cancel() end
	if not op then
		if not req then vim.notify "Нет активной задачи" end
		return
	end
	op.cancelled = true
	if op.task and op.task:is_running() then op.task:stop() end
	if op.finish then op.finish "CANCELED" end
end

function M.busy(p)
	if not active[p.key] then return false end
	vim.notify("Уже выполняется · " .. active[p.key].name)
	require("overseer").open { enter = false }
	return true
end

local function complete(op, status)
	local p = op.p
	if active[p.key] ~= op then return end
	active[p.key] = nil
	if M.cmake == op then M.cmake = nil end
	last[p.key] = op
	if op.cancelled then status = "CANCELED" end
	op.status = ({ SUCCESS = "Готово", CANCELED = "Отмена" })[status] or "Сбой"
	op.entry = history.record(op, status)
	if (op.action == "test" or op.action == "test_last_build") and status ~= "CANCELED" then
		require("project_tasks.tests").suite(p, op.log.lines, status == "SUCCESS")
	end
	project.refresh()
	if op.on_finish then project.guard(op.on_finish)(op, status) end
	if status == "CANCELED" then return end
	local success = status == "SUCCESS"
	if op.diagnostics then
		problems.publish(op, success)
		project.guard(problems.update_open)(p)
	end
	if success then
		if op.done then op.done(op) end
	else
		local code = op.task and op.task.exit_code
		if code == 0 then code = nil end
		vim.notify(
			op.name .. " · " .. (code and "код " .. code or "сбой") .. " · :ProjectLog",
			vim.log.levels.ERROR
		)
		if
			op.diagnostics
			and #op.parser.items > 0
			and vim.api.nvim_get_current_win() == op.win
			and vim.api.nvim_get_current_buf() == op.buf
			and vim.api.nvim_get_mode().mode == "n"
			and vim.bo.buftype == ""
			and not vim.bo.modified
		then
			problems.open(p, true)
		end
	end
end

local stage
local function failed(op, err)
	if op.task and op.task:is_running() then op.task:stop() end
	history.output(op, tostring(err))
	complete(op, "FAILURE")
	vim.notify(tostring(err):gsub("^.-%.lua:%d+: ", ""), vim.log.levels.ERROR)
end

function M.attach(op, task)
	op.task = task
	local finish = op.finish
	task.metadata.project_tasks_root = op.p.root
	if op.p.kind == "template" then task.metadata.template_root = op.p.root end
	task:subscribe("on_start", function(t)
		local b = t:get_bufnr()
		if b then vim.b[b].project_tasks_root = op.p.root end
	end)
	task:subscribe("on_output_lines", function(_, lines)
		if active[op.p.key] ~= op or op.task ~= task then return end
		for _, line in ipairs(lines) do
			if not op.step.interactive then history.output(op, line) end
			if op.step.diagnostics ~= false and op.diagnostics then op.parser:line(line) end
			if op.step.output then op.step.output(line, op) end
		end
	end)
	task:subscribe("on_complete", function(_, status)
		if not op.step.external or status ~= "SUCCESS" then finish(status) end
	end)
	task:subscribe("on_dispose", function()
		if op.task == task and active[op.p.key] == op then finish "CANCELED" end
	end)
end

stage = function(op, spec)
	local p = op.p
	if active[p.key] ~= op or op.cancelled then return complete(op, "CANCELED") end
	op.step = spec
	op.status = spec.name
	history.output(op, "── " .. spec.name .. " ──")
	local ended = false
	op.finish = function(status)
		if ended then return end
		ended = true
		vim.schedule(project.guard(function()
			if active[p.key] ~= op then return end
			if op.cancelled then return complete(op, "CANCELED") end
			if spec.interactive and op.task then
				local b = op.task:get_bufnr()
				if b and vim.api.nvim_buf_is_loaded(b) then
					local lines =
						vim.api.nvim_buf_get_lines(b, math.max(0, vim.api.nvim_buf_line_count(b) - 1200), -1, false)
					while #lines > 0 and vim.trim(lines[#lines]) == "" do
						table.remove(lines)
					end
					for _, line in ipairs(lines) do
						history.output(op, line)
					end
				end
			end
			if spec.after then project.guard(spec.after)(op) end
			if status == "SUCCESS" and spec.next then
				local ok, err = pcall(function()
					if not M.unchanged(op) then
						error "Исходники изменились. Повторите команду"
					end
					local next_step = spec.next(op)
					if next_step then
						stage(op, next_step)
					else
						complete(op, "SUCCESS")
					end
				end)
				if not ok then failed(op, err) end
			else
				complete(op, status)
			end
		end))
	end
	project.refresh()
	if spec.external then
		assert(not M.cmake or M.cmake == op, "CMake Tools уже занят другим проектом")
		M.cmake = op
		spec.external(op)
		return
	end
	if M.cmake == op then M.cmake = nil end
	assert(vim.fn.executable(spec.cmd[1]) == 1, "Не найден " .. spec.cmd[1])
	local overseer = require "overseer"
	local task = overseer.new_task {
		name = spec.name,
		cmd = spec.cmd,
		cwd = spec.cwd or p.root,
		metadata = {},
		env = spec.env or (p.kind == "template" and p.provider.environment(p) or nil),
		strategy = {
			"jobstart",
			use_terminal = spec.interactive or false,
			wrap_opts = { pty = spec.interactive and #vim.api.nvim_list_uis() > 0 or false },
		},
	}
	M.attach(op, task)
	assert(task:start(), "Не удалось запустить " .. spec.name)
	if spec.show then overseer.open { enter = false } end
	if spec.interactive and vim.api.nvim_get_current_win() == op.win and vim.api.nvim_get_current_buf() == op.buf then
		task:open_output "horizontal"
		vim.cmd.startinsert()
	end
end

function M.run(p, spec, done)
	if M.busy(p) then return end
	assert(not spec.external or not M.cmake, "CMake Tools уже занят другим проектом")
	local overseer = require "overseer"
	if spec.cmd then assert(vim.fn.executable(spec.cmd[1]) == 1, "Не найден " .. spec.cmd[1]) end
	for _, t in ipairs(overseer.list_tasks()) do
		local root = t.metadata.project_tasks_root or t.metadata.template_root
		if root and state.key(root) == p.key and t:is_running() then
			return vim.notify("Уже выполняется · " .. t.name)
		end
	end
	serial = serial + 1
	local op = {
		id = serial,
		p = p,
		name = spec.name,
		started = vim.uv.hrtime(),
		log = { lines = {}, total = 0 },
		scope = spec.scope,
		config = spec.config or p.config,
		action = spec.action,
		test = spec.test,
		done = done,
		on_finish = spec.on_finish,
		parser = problems.parser(p),
		diagnostics = spec.diagnostics,
		win = vim.api.nvim_get_current_win(),
		buf = vim.api.nvim_get_current_buf(),
		ticks = {},
		files = {},
	}
	active[p.key] = op
	local ok, err = pcall(function()
		if spec.save ~= false then M.save(p) end
		if op.cancelled then return complete(op, "CANCELED") end
		if done or spec.next then
			for b, file in pairs(buffers(p)) do
				op.ticks[b] = vim.api.nvim_buf_get_changedtick(b)
				op.files[file] = stamp(file)
			end
		end
		if spec.diagnostics and p.provider then
			local current = project.load { root = p.root, kind = p.kind }
			assert(
				current.build == p.build
					and current.launch == p.launch
					and current.debug == p.debug
					and current.config == p.config,
				"Выбор изменился при сохранении. Повторите команду"
			)
		end
		stage(op, spec)
	end)
	if not ok then failed(op, err) end
	return op
end

return M
