local tree = require "project_tasks.tree"
local state = require "project_tasks.state"
local project = require "project_tasks.project"
local M = {}

function M.folder(path, label)
	return {
		label = label or vim.fs.basename(path),
		children = {},
		closed = true,
		lazy = function()
			local nodes = {}
			for name, kind in vim.fs.dir(path) do
				local file = vim.fs.joinpath(path, name)
				if kind == "file" then
					table.insert(nodes, { label = name, file = file })
				elseif
					kind == "directory"
					and not vim.tbl_contains({ ".git", "target", "build", "out", "vcpkg_installed" }, name)
				then
					table.insert(nodes, M.folder(file))
				end
			end
			table.sort(nodes, function(a, b) return a.label < b.label end)
			return nodes
		end,
	}
end

local function deps(items)
	if #items > 0 then return { label = "Зависимости", children = items } end
end

function M.nodes(p)
	local nodes = {}
	local function target(name, kind, children)
		local app = vim.tbl_contains(p.apps, name)
		local marker = (p.launch == name and " ▶" or "") .. (p.build == name and " ●" or "")
		return { label = name .. "  [" .. kind .. "]" .. marker, target = name, app = app, children = children }
	end
	local manifest = p.kind == "template" and "gram-project.json"
		or p.kind == "cargo" and "Cargo.toml"
		or "CMakeLists.txt"
	table.insert(nodes, { label = manifest, file = p.root .. "/" .. manifest })
	if p.kind == "template" then
		for _, t in ipairs(p.manifest_data.targets) do
			if t.enabled ~= false then
				local links = {}
				for _, v in ipairs(t.links or {}) do
					local name = type(v) == "string" and v or v.target
					if name then
						table.insert(
							links,
							{ label = name, target = name, file = p.root .. "/projects/" .. name .. "/CMakeLists.txt" }
						)
					end
				end
				table.insert(
					nodes,
					target(t.name, t.type, { M.folder(p.root .. "/projects/" .. t.name, "Файлы"), deps(links) })
				)
			end
		end
	elseif p.kind == "cargo" then
		for _, name in ipairs(vim.fn.sort(vim.tbl_keys(p.packages))) do
			local pkg = p.packages[name]
			local children = { { label = "Cargo.toml", file = pkg.manifest_path } }
			for _, t in ipairs(pkg.targets) do
				local id = name .. ":" .. t.name
				local child = p.bins[id] and target(id, "bin")
					or { label = t.name .. "  [" .. table.concat(t.kind, ",") .. "]" }
				child.file = t.src_path
				table.insert(children, child)
			end
			table.insert(children, M.folder(vim.fs.dirname(pkg.manifest_path), "Файлы"))
			local links = {}
			for _, d in ipairs(pkg.dependencies) do
				table.insert(
					links,
					{ label = d.name .. " " .. d.req, file = d.path and d.path .. "/Cargo.toml" or pkg.manifest_path }
				)
			end
			children[#children + 1] = deps(links)
			table.insert(nodes, target(name, "package", children))
		end
	elseif p.configured then
		local info = p.provider.validate(p).get_model_info()
		for _, name in ipairs(p.builds) do
			local t = info[name]
			if t then
				local files, links = {}, {}
				for _, src in ipairs(t.sources or {}) do
					if not src.isGenerated then
						table.insert(files, { label = src.path, file = state.path(src.path, p.root) })
					end
				end
				for _, d in ipairs(t.dependencies or {}) do
					local id = d.id:match "^(.-)::" or d.id
					local other = info[id]
					table.insert(links, {
						label = id,
						target = other and id,
						file = other and state.path(other.paths.source .. "/CMakeLists.txt", p.root),
					})
				end
				table.insert(
					nodes,
					target(name, t.type, { { label = "Файлы", children = files, closed = true }, deps(links) })
				)
			end
		end
	else
		table.insert(nodes, { label = "Настроить CMake", configure = true })
	end
	table.insert(nodes, M.folder(p.root, "Все файлы"))
	return nodes
end

function M.open(p)
	local function execute(action)
		return function(node)
			if not node.target or action ~= "build" and not node.app then
				return vim.notify "Выберите подходящую цель"
			end
			return function()
				local current = project.detect()
				assert(
					current and state.key(current.root) == p.key and current.kind == p.kind,
					"Проект изменился"
				)
				local field = action == "build" and "build" or "launch"
				assert(
					vim.tbl_contains(field == "build" and p.builds or p.apps, node.target),
					"Нет такой цели"
				)
				if p.kind == "cmake" then
					local config = p.provider.validate(p).get_config()
					if field == "build" then
						config.build_target = { node.target }
					else
						config.launch_target = node.target
					end
				else
					state.set(p.root, p.kind, field, node.target)
					if action == "debug" then state.set(p.root, p.kind, "debug", nil) end
				end
				project.refresh()
				require("project_tasks").action(action)
			end
		end
	end
	tree.open(p, "Проект", M.nodes(p), {
		["<CR>"] = function(n)
			if n.configure then
				return function() p.provider.configure(p) end
			end
			if n.file then
				return function()
					assert(vim.fn.filereadable(n.file) == 1, "Файл не найден · " .. n.file)
					vim.cmd.edit(vim.fn.fnameescape(n.file))
				end
			end
		end,
		b = execute "build",
		r = execute "run",
		d = execute "debug",
		R = function()
			return function() require("project_tasks").action "explorer" end
		end,
	}, "Enter открыть  b сборка  r запуск  d отладка  R обновить")
end
return M
