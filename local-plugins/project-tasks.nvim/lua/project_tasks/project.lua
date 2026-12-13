local state = require "project_tasks.state"
local M = { snapshots = {} }

local function has(dir, file) return vim.uv.fs_stat(vim.fs.joinpath(dir, file)) ~= nil end

function M.detect(buf)
	buf = buf or 0
	local pinned = vim.b[buf].project_tasks_root
	local file = vim.api.nvim_buf_get_name(buf)
	local dir = pinned or (vim.bo[buf].buftype == "" and file ~= "" and vim.fs.dirname(file)) or vim.fn.getcwd()
	if not dir then return end
	dir = state.path(dir)
	local cmake, cargo, workspace, boundary
	local selected = package.loaded["cmake-tools"]
	local configured = selected and selected.get_config().cwd
	while dir do
		if require("project_tasks.template").is_root(dir) then return { root = dir, kind = "template" } end
		if not boundary then
			if has(dir, "Cargo.toml") then
				cargo = cargo or dir
				if not workspace and dir ~= cargo then
					-- A hint for the panel on restart. Only cargo metadata can confirm membership.
					local ok, lines = pcall(vim.fn.readfile, dir .. "/Cargo.toml")
					if ok and vim.iter(lines):any(function(s) return s:match "^%s*%[workspace%]" ~= nil end) then
						workspace = dir
					end
				end
			end
			if has(dir, "CMakeLists.txt") then
				cmake = dir
				if
					has(dir, "CMakePresets.json")
					or has(dir, "CMakeUserPresets.json")
					or (configured and state.key(tostring(configured)) == state.key(dir))
				then
					boundary = true
				end
			end
		end
		if has(dir, ".git") then break end
		local parent = vim.fs.dirname(dir)
		if parent == dir then break end
		dir = parent
	end
	if not cmake and not cargo then return end
	local kind, choices, base = cmake and "cmake" or "cargo", nil, cargo or cmake
	if cmake and cargo then
		choices = { cmake = cmake, cargo = cargo }
		kind = state.get(base, "choice").provider
		if not choices[kind] then kind = nil end
	end
	local root = choices and choices[kind] or base
	if kind == "cargo" then root = require("project_tasks.cargo").workspace(root, workspace) end
	return { root = root, kind = kind, choices = choices, base = base, manifest = cargo }
end

-- An independent checkout is a boundary even when its path is below this root.
-- Cargo can explicitly include a checkout as a member of its workspace.
function M.owns(p, file)
	if type(p) == "string" then p = { root = p } end
	if not state.inside(file, p.root) then return false end
	local root = p.key or state.key(p.root)
	local dir = vim.fs.dirname(state.key(file))
	while dir and dir ~= root do
		if has(dir, ".git") then
			return p.kind == "cargo" and require("project_tasks.cargo").member(root, dir) or false
		end
		local nextdir = vim.fs.dirname(dir)
		if dir == nextdir then break end
		dir = nextdir
	end
	return true
end

function M.load(p)
	p.key = state.key(p.root)
	p.name = vim.fs.basename(p.root)
	p.state = state.get(p.root, p.kind)
	p.provider = require("project_tasks." .. p.kind)
	p.provider.load(p)
	return p
end

function M.guard(fn)
	return function(...)
		local ok, err = pcall(fn, ...)
		if not ok then
			local text = tostring(err):gsub("^.-project_tasks[/\\][%w_]+%.lua:%d+: ", "")
			vim.notify(text, vim.log.levels.ERROR, { title = "Project tasks" })
		end
	end
end

function M.select(items, prompt, callback)
	vim.ui.select(
		items,
		{ prompt = prompt, format_item = function(v) return type(v) == "table" and v.label or v end },
		M.guard(function(item)
			if item then callback(item) end
		end)
	)
end

function M.resolve(p, callback, change, on_failure)
	local function failed(err)
		vim.notify(tostring(err), vim.log.levels.ERROR, { title = "Project tasks" })
		if on_failure then on_failure(p) end
	end
	local function ready()
		local ok, err = pcall(M.load, p)
		if not ok then return failed(err) end
		if p.choices then state.set(p.base, "choice", "provider", p.kind) end
		M.refresh()
		M.guard(callback)(p)
	end
	local function prepare()
		if p.kind == "cargo" then return require("project_tasks.cargo").prepare(p, ready, failed) end
		if p.kind == "cmake" then require("project_tasks.cmake").activate(p) end
		ready()
	end
	if not p.kind or change then
		assert(p.choices, "Доступен только один способ сборки")
		return M.select({ "cmake", "cargo" }, "Способ сборки", function(kind)
			local fresh =
				{ kind = kind, root = p.choices[kind], choices = p.choices, base = p.base, manifest = p.manifest }
			M.resolve(fresh, callback, false, on_failure)
		end)
	end
	local ok, err = pcall(prepare)
	if not ok then failed(err) end
end

local function snapshot(p)
	if not p.kind then return { name = vim.fs.basename(p.root), config = "CMake / Cargo" } end
	M.load(p)
	return {
		key = p.key,
		root = p.root,
		kind = p.kind,
		name = p.name,
		config = p.display or p.config or "—",
		build = p.build or "Все",
		launch = p.launch or "—",
		debug = p.debug or p.launch or "—",
		status = require("project_tasks.runner").status(p),
	}
end

local pending, full
function M.refresh(diagnostics_only)
	full = full or diagnostics_only ~= true
	if pending then return end
	pending = true
	vim.schedule(function()
		pending = false
		local rebuild, seen, roots = full, {}, {}
		full = false
		local issues = require "project_tasks.problems"
		for _, win in ipairs(vim.api.nvim_list_wins()) do
			local buf = vim.api.nvim_win_get_buf(win)
			if not seen[buf] and vim.api.nvim_win_get_config(win).relative == "" then
				seen[buf] = true
				local info = M.snapshots[buf]
				if rebuild or not info then
					info = nil
					if vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= "" then
						local ok, p = pcall(M.detect, buf)
						if ok and p then
							local key = state.key(p.root)
							info = roots[key]
							if not info then
								local loaded, value = pcall(snapshot, p)
								if loaded then info = value end
							end
						end
					end
					M.snapshots[buf] = info
				end
				if info and info.key then
					if not roots[info.key] then
						roots[info.key] = info
						info.errors = issues.count(info, true)
					else
						info.errors = roots[info.key].errors
					end
				end
			end
		end
		issues.sync(roots)
		vim.api.nvim_exec_autocmds("User", { pattern = "ProjectTasksChanged", modeline = false })
		vim.cmd.redrawstatus { bang = true }
	end)
end
return M
