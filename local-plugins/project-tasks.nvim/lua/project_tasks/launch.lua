local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local state = require "project_tasks.state"
local M, profiles = {}, {}
local function store(p, name)
	local key = table.concat({ p.key, p.kind, name or p.launch }, "\0")
	profiles[key] = profiles[key] or { items = {} }
	return profiles[key]
end
function M.active(p, name)
	if not (name or p.launch) then return end
	local db = store(p, name)
	return db.items[db.active]
end

-- Profiles belong to this editor session only. Never serialize the environment
-- into task history, the project tree, a swap file or a shared state file.
function M.save(p, cfg, old)
	assert(
		type(cfg) == "table" and type(cfg.name) == "string" and vim.trim(cfg.name) ~= "",
		"Нужно имя профиля"
	)
	assert(type(cfg.args) == "table" and vim.islist(cfg.args), "args должен быть массивом строк")
	for _, s in ipairs(cfg.args) do
		assert(type(s) == "string", "Аргумент должен быть строкой")
	end
	assert(
		type(cfg.cwd) == "string" and vim.fn.isdirectory(state.path(cfg.cwd, p.root)) == 1,
		"Рабочая папка не найдена"
	)
	assert(type(cfg.env) == "table", "env должен быть объектом")
	for k, v in pairs(cfg.env) do
		assert(
			type(k) == "string" and k:match "^[%a_][%w_]*$" and type(v) == "string",
			"Проверьте переменные env"
		)
	end
	local db = store(p)
	assert(not db.items[cfg.name] or old == cfg.name, "Имя уже занято")
	if old then db.items[old] = nil end
	db.items[cfg.name] = vim.deepcopy(cfg)
	db.active = cfg.name
	project.refresh()
end

local function edit(p, old)
	local cfg = old or { name = "Local", args = {}, cwd = ".", env = vim.empty_dict() }
	vim.cmd "botright 12new"
	local b = vim.api.nvim_get_current_buf()
	vim.bo[b].buftype = "acwrite"
	vim.bo[b].swapfile = false
	vim.bo[b].undofile = false
	vim.bo[b].bufhidden = "wipe"
	vim.b[b].project_tasks_root = p.root
	vim.api.nvim_buf_set_name(b, "project-run://" .. b .. "/" .. p.launch .. ".json")
	vim.bo[b].filetype = "json"
	local lines = { "{" }
	for _, k in ipairs { "name", "args", "cwd", "env" } do
		table.insert(lines, '  "' .. k .. '": ' .. vim.json.encode(cfg[k]) .. (k == "env" and "" or ","))
	end
	table.insert(lines, "}")
	vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
	vim.bo[b].modified = false
	vim.api.nvim_create_autocmd("BufWriteCmd", {
		buffer = b,
		callback = project.guard(function()
			local obj = vim.json.decode(table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n"))
			M.save(p, obj, old and old.name)
			old = obj
			vim.bo[b].modified = false
			vim.notify("Активен профиль " .. obj.name .. " · " .. p.launch)
		end),
	})
	vim.notify "Настройки действуют до выхода из Neovim. Сохранить и закрыть — :wq"
end

function M.open(p)
	local db = store(p)
	local items = { { label = "Новый профиль", create = true }, { label = "По умолчанию" } }
	for _, k in ipairs(vim.fn.sort(vim.tbl_keys(db.items))) do
		table.insert(items, { label = (k == db.active and "✓ " or "") .. k, name = k })
	end
	project.select(items, "Запуск · " .. p.launch, function(item)
		if item.create then return edit(p) end
		if not item.name then
			db.active = nil
			project.refresh()
			return
		end
		project.select(
			{ "Использовать", "Редактировать", "Удалить" },
			item.name,
			function(action)
				if action == "Редактировать" then return edit(p, db.items[item.name]) end
				if action == "Удалить" then
					db.items[item.name] = nil
					if db.active == item.name then db.active = nil end
				else
					db.active = item.name
				end
				project.refresh()
			end
		)
	end)
end

function M.apply(p, cfg, name)
	local v = M.active(p, name)
	if v then
		cfg.cwd = state.path(v.cwd, p.root)
		cfg.args = vim.deepcopy(v.args)
		cfg.env = vim.tbl_extend("force", cfg.env or {}, v.env)
	end
	return cfg
end

function M.program(p, op, profile)
	local current = project.load { kind = p.kind, root = p.root }
	assert(
		current.launch == p.launch and current.config == p.config,
		"Приложение или конфигурация изменились"
	)
	local cfg
	if p.kind == "template" then
		local path = p.root .. "/build/gram-debug/" .. p.launch .. ".path"
		local file = state.path(vim.trim(vim.fn.readfile(path)[1]), p.root)
		local base = p.root .. "/build/" .. current.profile .. "/" .. p.config
		assert(state.inside(file, base), "Неверный каталог приложения Gram")
		local v = {}
		for _, target in ipairs(current.manifest_data.targets) do
			if target.name == p.launch then v = target.debug or {} end
		end
		local function expand(s)
			return (s:gsub("%$GRAM_WORKTREE_ROOT", function() return p.root end))
		end
		cfg = {
			program = file,
			args = vim.tbl_map(expand, v.args or {}),
			cwd = state.path(expand(v.cwd or "."), p.root),
			env = vim.tbl_map(expand, v.env or {}),
		}
		if vim.fn.has "win32" == 1 then
			cfg.env.PATH = table.concat({ base .. "/bin", base .. "/lib", cfg.env.PATH or vim.env.PATH }, ";")
		end
	else
		cfg = require("project_tasks.debug").configuration(p, op.parser.artifacts)
	end
	M.apply(p, cfg)
	assert(vim.fn.filereadable(cfg.program) == 1, "Файл приложения не найден")
	assert(vim.fn.isdirectory(cfg.cwd) == 1, "Каталог запуска не найден")
	local cmd = vim.list_extend({ cfg.program }, cfg.args or {})
	local spec = {
		name = "Запуск " .. p.launch,
		cmd = cmd,
		env = cfg.env,
		cwd = cfg.cwd,
		interactive = true,
		diagnostics = false,
	}
	if profile then return require("project_tasks.profile").measure(spec) end
	return spec
end

function M.run(p, profile)
	if p.kind == "cmake" then return p.provider.execute(p, profile and "profile" or "run") end
	if not profile and not M.active(p) then return p.provider.execute(p, "run") end
	local cmd = p.kind == "cargo" and p.provider.command(p, "debug") or p.provider.command(p, "build", p.launch)
	runner.run(p, {
		name = (profile and "Время и память · " or "Запуск · ") .. p.launch,
		cmd = cmd,
		scope = p.launch,
		action = profile and "profile" or "run",
		diagnostics = true,
		next = function(op) return M.program(p, op, profile) end,
	})
end
return M
