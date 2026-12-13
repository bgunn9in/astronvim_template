local M, records = {}, {}
local max_lines = 1200
function M.output(op, line)
	local log = op.log
	local clean = line:gsub("\27%[[0-9;?]*[ -/]*[@-~]", ""):gsub("\r", "")
	if #clean > 4096 then clean = clean:sub(1, 4096) .. "…" end
	log.total = log.total + 1
	log.lines[(log.total - 1) % max_lines + 1] = clean
end
function M.record(op, status)
	local list = records[op.p.key] or {}
	local entry = {
		name = op.name,
		kind = op.p.kind,
		id = op.id,
		status = status,
		time = os.date "%H:%M:%S",
		seconds = (vim.uv.hrtime() - op.started) / 1e9,
		log = op.log,
		action = op.action,
		test = op.test,
		config = op.config,
		scope = op.scope,
		metrics = op.metrics,
	}
	table.insert(list, 1, entry)
	if #list > 30 then table.remove(list) end
	records[op.p.key] = list
	return entry
end
function M.list(p) return records[p.key] or {} end

function M.show(p, entry)
	local lines = { entry.name .. " · " .. entry.status .. (" · %.2f s"):format(entry.seconds), "" }
	if entry.log.total > max_lines then table.insert(lines, "… начало журнала опущено …") end
	for i = math.max(1, entry.log.total - max_lines + 1), entry.log.total do
		table.insert(lines, entry.log.lines[(i - 1) % max_lines + 1])
	end
	vim.cmd "botright 14new"
	vim.bo.buftype = "nofile"
	vim.bo.bufhidden = "wipe"
	vim.bo.swapfile = false
	vim.b.project_tasks_root = p.root
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.bo.modifiable = false
	vim.keymap.set("n", "q", "<Cmd>close<CR>", { buffer = true })
end
function M.repeat_action(p, entry)
	if not entry or not entry.action then return vim.notify "Нет действия для повтора" end
	if entry.kind ~= p.kind then return vim.notify("Сначала выберите " .. entry.kind) end
	if entry.test then return require("project_tasks.tests").repeat_test(p, entry.test) end
	require("project_tasks").action(entry.action)
end
function M.open(p)
	local entries = M.list(p)
	if #entries == 0 then return vim.notify "История проекта пока пуста" end
	local choices = {}
	for _, e in ipairs(entries) do
		table.insert(choices, {
			label = ("%s  %-8s  %6.2f s  %s  %s"):format(e.time, e.status, e.seconds, e.name, e.config or "")
				.. (
					e.metrics
						and type(e.metrics.bytes) == "number"
						and ("  %.2f MiB"):format(e.metrics.bytes / 1048576)
					or ""
				),
			value = e,
		})
	end
	local choose = require("project_tasks.project").select
	choose(choices, "История · " .. p.name, function(item)
		local e = item.value
		choose(e.action and {
			"Показать журнал",
			"Повторить с текущими настройками",
		} or { "Показать журнал" }, e.name, function(action)
			if action == "Показать журнал" then
				M.show(p, e)
			else
				M.repeat_action(p, e)
			end
		end)
	end)
end
return M
