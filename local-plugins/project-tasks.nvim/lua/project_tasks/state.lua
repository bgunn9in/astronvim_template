local M = {}
local win = vim.fn.has "win32" == 1

function M.path(path, base)
	if base and not path:match "^%a:[/\\]" and not path:match "^[/\\]" then path = vim.fs.joinpath(base, path) end
	return vim.fs.normalize(vim.uv.fs_realpath(path) or path, { expand_env = false })
end

function M.key(path)
	local p = M.path(path)
	return win and vim.fn.tolower(p) or p
end

function M.inside(path, root)
	if not path or path == "" or not root then return false end
	local p, r = M.key(path), M.key(root)
	return p == r or vim.startswith(p, r:gsub("/?$", "/"))
end

function M.read(file)
	local ok, data = pcall(
		function() return vim.json.decode(table.concat(vim.fn.readfile(file), "\n"), { skip_comments = true }) end
	)
	if ok and type(data) == "table" then return data end
end

local function filename(root)
	return vim.fs.joinpath(vim.fn.stdpath "state", "project-tasks.nvim", vim.fn.sha256(M.key(root)) .. ".json")
end

local function load(root)
	local obj = M.read(filename(root))
	if obj and obj.version == 1 and not vim.islist(obj) then return obj end
	return { version = 1 }
end

function M.get(root, kind)
	local data, ids = load(root)[kind], {}
	if type(data) == "table" then
		for _, k in ipairs { "build", "launch", "debug", "config", "provider" } do
			if type(data[k]) == "string" then ids[k] = data[k] end
		end
	end
	return ids
end

function M.set(root, kind, key, value)
	local data, file = load(root), filename(root)
	data[kind] = M.get(root, kind)
	data[kind][key] = value
	vim.fn.mkdir(vim.fs.dirname(file), "p")
	local temp = file .. "." .. vim.fn.getpid() .. ".tmp"
	assert(vim.fn.writefile({ vim.json.encode(data) }, temp) == 0, "Cannot write " .. temp)
	local ok, err = vim.uv.fs_rename(temp, file)
	if not ok then
		vim.uv.fs_unlink(temp)
		error(err)
	end
end

return M
