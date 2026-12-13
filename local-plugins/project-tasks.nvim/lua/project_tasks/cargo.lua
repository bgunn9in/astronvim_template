local state = require "project_tasks.state"
local M, cache = {}, {}

local function stamp(path)
	local s = vim.uv.fs_stat(path)
	return s and table.concat({ s.size, s.mtime.sec, s.mtime.nsec }, ":") or ""
end

local function valid(data)
	if not data then return false end
	for path, ts in pairs(data.files) do
		if stamp(path) ~= ts then return false end
	end
	return true
end

function M.workspace(dir, hint)
	local data = cache[state.key(dir)]
	return data and data.root or hint or dir
end

function M.member(key, dir)
	local data = cache[key]
	return data and data.members[dir] ~= nil
end

function M.valid(p) return valid(cache[p.key]) end
function M.prepare(p, callback, failed)
	local dir = p.manifest or p.root
	local info = cache[state.key(dir)]
	if valid(info) then
		p.root = info.root
		return callback()
	end
	assert(vim.fn.executable "cargo" == 1, "Не найден cargo")
	local win, buf = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_buf()
	require("project_tasks.runner").request(
		p,
		dir,
		{ "cargo", "metadata", "--format-version", "1", "--no-deps" },
		function(out)
			if win ~= vim.api.nvim_get_current_win() or buf ~= vim.api.nvim_get_current_buf() then return end
			if out.code ~= 0 then return failed(out.stderr ~= "" and out.stderr or "cargo metadata · " .. out.code) end
			local meta = vim.json.decode(out.stdout)
			local root = state.path(meta.workspace_root)
			local data = {
				root = root,
				files = {},
				packages = {},
				bins = {},
				members = {},
				details = {},
				workspace = meta.workspace_members,
			}
			local function watch(path) data.files[path] = stamp(path) end
			watch(root .. "/Cargo.toml")
			watch(root)
			for _, pkg in ipairs(meta.packages) do
				if vim.tbl_contains(meta.workspace_members, pkg.id) then
					local base = vim.fs.dirname(pkg.manifest_path)
					watch(pkg.manifest_path)
					watch(base .. "/src")
					watch(base .. "/src/bin")
					data.packages[pkg.name] = pkg.id
					data.members[state.key(base)] = true
					data.details[pkg.name] = pkg
					for _, t in ipairs(pkg.targets) do
						if vim.tbl_contains(t.kind, "bin") then
							data.bins[pkg.name .. ":" .. t.name] = { package = pkg.name, id = pkg.id, name = t.name }
						end
					end
					cache[state.key(base)] = data
				end
			end
			cache[state.key(dir)], cache[state.key(root)], p.root = data, data, root
			callback()
		end
	)
end

function M.load(p)
	local data = cache[p.key] or { packages = {}, bins = {} }
	p.bins = data.bins
	p.packages = data.details or {}
	p.apps, p.builds = vim.tbl_keys(data.bins), vim.tbl_keys(data.packages)
	vim.list_extend(p.builds, p.apps)
	table.sort(p.apps)
	table.sort(p.builds)
	p.build = vim.tbl_contains(p.builds, p.state.build) and p.state.build or nil
	p.launch = data.bins[p.state.launch] and p.state.launch or nil
	if not p.state.launch and #p.apps == 1 then p.launch = p.apps[1] end
	if not cache[p.key] then
		-- Provisional IDs for the winbar only. prepare() validates them before use.
		p.launch, p.build = p.state.launch, p.state.build
	end
	p.config = p.state.config == "release" and "release" or "debug"
	p.display = p.config == "release" and "Release" or "Debug"
end

function M.command(p, action)
	local cmd = { "cargo", action == "debug" and "build" or action }
	local id = (action == "run" or action == "debug") and p.launch or p.build
	if action == "fmt" then return { "cargo", "fmt", "--all" } end
	local bin = p.bins[id]
	if id then
		vim.list_extend(cmd, { "--package", bin and bin.package or id })
		if bin and action ~= "test" then vim.list_extend(cmd, { "--bin", bin.name }) end
	else
		table.insert(cmd, "--workspace")
	end
	if p.config == "release" then table.insert(cmd, "--release") end
	if action == "build" or action == "debug" then table.insert(cmd, "--message-format=json") end
	return cmd
end

function M.execute(p, action, done)
	require("project_tasks.runner").run(p, {
		cmd = M.command(p, action),
		name = "Cargo " .. action,
		action = action,
		scope = ((action == "run" or action == "debug") and p.launch or p.build) or "*",
		interactive = action == "run",
		diagnostics = action ~= "fmt",
	}, done)
end

return M
