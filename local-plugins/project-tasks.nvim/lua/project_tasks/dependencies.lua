local project = require "project_tasks.project"
local runner = require "project_tasks.runner"
local tools = require "project_tasks.tools"
local state = require "project_tasks.state"
local M = {}

local function edit(file, line)
	vim.cmd.edit(vim.fn.fnameescape(file))
	if line then vim.api.nvim_win_set_cursor(0, { line, 0 }) end
end

local function ask(prompt, pattern, fn)
	vim.ui.input(
		{ prompt = prompt },
		project.guard(function(value)
			if not value then return end
			value = vim.trim(value)
			assert(value:match(pattern), "Проверьте значение · " .. prompt)
			fn(value)
		end)
	)
end

local function execute(p, cmd, confirm)
	local title = vim.fs.basename(cmd[1]) .. " " .. cmd[2]
	local function start()
		runner.run(p, {
			name = title,
			cmd = cmd,
			scope = "dependencies",
			show = true,
			on_finish = function()
				if confirm then
					for _, b in ipairs(vim.api.nvim_list_bufs()) do
						if
							vim.api.nvim_buf_is_loaded(b)
							and vim.bo[b].buftype == ""
							and not vim.bo[b].modified
							and project.owns(p, vim.api.nvim_buf_get_name(b))
						then
							vim.cmd("silent! checktime " .. b)
						end
					end
				end
			end,
		})
	end
	if not confirm then return start() end
	project.select(
		{ "Отмена", "Выполнить" },
		"Изменить " .. p.name .. " · " .. table.concat(cmd, " "),
		function(v)
			if v == "Выполнить" then start() end
		end
	)
end

local function cargo(p)
	local packages = {}
	for name in pairs(p.packages or {}) do
		table.insert(packages, name)
	end
	if p.kind == "template" then
		for _, t in ipairs(p.manifest_data.targets) do
			if vim.startswith(t.type, "rust") then table.insert(packages, t.name) end
		end
	end
	table.sort(packages)
	local function for_package(name)
		local pkg = p.packages and p.packages[name]
		local path = pkg and pkg.manifest_path or p.root .. "/projects/" .. name .. "/Cargo.toml"
		project.select(
			{ "Открыть Cargo.toml", "cargo tree", "cargo add", "cargo rm", "cargo update" },
			"Cargo · " .. name,
			function(action)
				if action == "Открыть Cargo.toml" then return edit(path) end
				local verb = action:match "cargo (.+)"
				local cmd = { "cargo", verb, "--manifest-path", path }
				if verb == "tree" then return execute(p, cmd) end
				if verb == "update" then return execute(p, cmd, true) end
				ask(
					verb == "rm" and "Имя crate" or "Crate, например serde@1",
					verb == "rm" and "^[%w_][%w_%-]*$" or "^[%w_][%w_%.%@%-%+]*$",
					function(dep)
						table.insert(cmd, dep)
						execute(p, cmd, true)
					end
				)
			end
		)
	end
	if #packages == 0 then return edit(p.root .. "/Cargo.toml") end
	if #packages == 1 then return for_package(packages[1]) end
	project.select(packages, "Пакет Cargo", for_package)
end

local function manager(p, vcpkg)
	local name = vcpkg and "vcpkg" or "conan"
	local path = vcpkg and "vcpkg.json"
		or vim.fn.filereadable(p.root .. "/conanfile.py") == 1 and "conanfile.py"
		or "conanfile.txt"
	local file = p.root .. "/" .. path
	local choices = { "Открыть " .. path }
	if vcpkg then
		vim.list_extend(choices, { "add port", "install", "list" })
	else
		vim.list_extend(choices, { "graph info", "install" })
	end
	project.select(choices, name, function(v)
		if v == choices[1] then return edit(file) end
		local exe = assert(tools.find(name), "Не найден " .. name)
		assert(vim.fn.filereadable(file) == 1, "Сначала создайте " .. file)
		if v == "list" then return execute(p, { exe, "list" }) end
		if v == "add port" then
			return ask(
				"Порт vcpkg",
				"^[%l%d][%l%d%-]*$",
				function(port) execute(p, { exe, "add", "port", port }, true) end
			)
		end
		if v == "graph info" then return execute(p, { exe, "graph", "info", "." }, true) end
		execute(
			p,
			vcpkg and { exe, "install" } or { exe, "install", ".", "--output-folder=build/conan", "--build=missing" },
			true
		)
	end)
end

-- Limit traversal to source directories. Never evaluate CMake code to list declarations.
function M.declarations(p)
	local items = {}
	local count = 0
	for rel, kind in
		vim.fs.dir(p.root, {
			depth = 12,
			skip = function(s)
				return not vim.tbl_contains(
					{ ".git", "target", "out", "build", "_deps", "vcpkg_installed" },
					vim.fs.basename(s)
				) and (not p.dir or state.key(p.root .. "/" .. s) ~= state.key(p.dir))
			end,
		})
	do
		count = count + 1
		if count > 12000 then
			vim.notify "Достигнут лимит поиска FetchContent"
			break
		end
		if kind == "file" and (vim.fs.basename(rel) == "CMakeLists.txt" or rel:match "%.cmake$") then
			local file = p.root .. "/" .. rel
			local ok, lines = pcall(vim.fn.readfile, file, "", 12000)
			if ok then
				for i, line in ipairs(lines) do
					local tail = line:lower():match "^%s*fetchcontent_declare%s*%((.*)"
					if tail then
						local name = (tail .. " " .. (lines[i + 1] or "")):match "^%s*([%w_%.%-]+)" or "…"
						table.insert(
							items,
							{ label = name .. " · " .. rel .. " (" .. i .. ")", file = file, line = i }
						)
					end
				end
			end
		end
	end
	return items
end

local function insert(p)
	ask("Имя FetchContent", "^[%a_][%w_%-]*$", function(name)
		ask("URL Git", "^https://[%w%._~%-%/]+$", function(url)
			ask("Тег или коммит", "^[%w_][%w_%-%./]*$", function(tag)
				edit(p.root .. "/CMakeLists.txt")
				local n = vim.api.nvim_buf_line_count(0)
				vim.api.nvim_buf_set_lines(0, -1, -1, false, {
					"",
					"include(FetchContent)",
					"FetchContent_Declare(" .. name,
					"    GIT_REPOSITORY " .. url,
					"    GIT_TAG " .. tag,
					")",
					"FetchContent_MakeAvailable(" .. name .. ")",
				})
				vim.api.nvim_win_set_cursor(0, { n + 2, 0 })
				vim.notify "Проверьте вставку и сохраните CMakeLists.txt"
			end)
		end)
	end)
end

local function fetch(p)
	local items = M.declarations(p)
	table.insert(items, { label = "Вставить объявление в CMakeLists.txt", add = true })
	table.insert(items, { label = "Выполнить конфигурирование CMake", configure = true })
	project.select(items, "FetchContent", function(v)
		if v.file then return edit(v.file, v.line) end
		if v.add then return insert(p) end
		if p.kind == "cmake" then return p.provider.configure(p) end
		project.select({ "Отмена", "Выполнить" }, "Gram · configure", function(choice)
			if choice == "Выполнить" then p.provider.execute(p, "configure") end
		end)
	end)
end

function M.open(p)
	local items = {}
	if p.kind == "cargo" or vim.fn.filereadable(p.root .. "/Cargo.toml") == 1 then table.insert(items, "Cargo") end
	if p.kind ~= "cargo" then vim.list_extend(items, { "vcpkg", "Conan", "FetchContent" }) end
	local function open(item)
		if item == "Cargo" then return cargo(p) end
		if item == "FetchContent" then return fetch(p) end
		return manager(p, item == "vcpkg")
	end
	if #items == 1 then return open(items[1]) end
	project.select(items, "Зависимости · " .. p.name, open)
end
return M
