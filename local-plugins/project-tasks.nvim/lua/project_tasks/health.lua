local tools = require "project_tasks.tools"
local project = require "project_tasks.project"
local M = {}

local function plugin(name, module, required)
	local lazy = package.loaded["lazy.core.config"]
	local present = package.loaded[module] or lazy and lazy.plugins[name]
	for _, suffix in ipairs { ".lua", "/init.lua" } do
		present = present or vim.api.nvim_get_runtime_file("lua/" .. module .. suffix, false)[1]
	end
	if present then
		vim.health.ok(name)
	elseif required then
		vim.health.error("Установите " .. name)
	else
		vim.health.info(name .. " не подключён")
	end
end

local context
function M.open()
	context = project.detect()
	local ok, err = pcall(vim.cmd, "checkhealth project_tasks")
	context = nil
	if not ok then error(err) end
end

function M.check()
	local h = vim.health
	h.start "Project tasks · Neovim"
	if vim.fn.has "nvim-0.12" == 1 then
		h.ok "Neovim 0.12+"
	else
		h.warn "Проверено на Neovim 0.12+"
	end
	local p = context or project.detect()
	local kind = p and p.kind
	if p then
		h.info((kind or "выберите :ProjectSelectProvider") .. " · " .. p.root)
	else
		h.info "Откройте проект или выполните :ProjectCreate"
	end
	plugin("overseer.nvim", "overseer", true)
	plugin("cmake-tools.nvim", "cmake-tools", kind == "cmake")
	plugin("nvim-dap", "dap")
	local function check(name, path, need, hint)
		if path then
			h.ok(name .. " · " .. path)
		else
			local msg = name .. " не найден" .. (hint and " · " .. hint or "")
			if need then
				h.warn(msg)
			else
				h.info(msg)
			end
		end
	end
	h.start "Сборка и отладка"
	local rust = kind == "cargo"
	if kind == "template" then
		local ok, data = pcall(project.load, p)
		if not ok then
			h.error(tostring(data))
		else
			rust = vim.iter(p.manifest_data.targets)
				:any(function(t) return t.enabled ~= false and vim.startswith(t.type, "rust") end)
			h.info(p.display .. " · целей " .. #p.builds .. " · тестов " .. vim.tbl_count(p.tests))
		end
	end
	for _, exe in ipairs { "cmake", "ctest", "cargo", "rustc", "git" } do
		local cpp = exe == "cmake" or exe == "ctest"
		check(
			exe,
			tools.find(exe),
			cpp and (kind == "template" or kind == "cmake") or (exe == "cargo" or exe == "rustc") and rust
		)
	end
	local py = tools.python()
	check("Python 3.10+", py, kind == "template", "генератор, время и покрытие")
	if py and not py:lower():find("windowsapps", 1, true) then
		local version = vim.system({ py, "--version" }, { text = true }):wait(2500)
		local major, minor = (version.stdout or ""):match "Python (%d+)%.(%d+)"
		if not major or tonumber(major) < 3 or major == "3" and tonumber(minor) < 10 then
			h.warn "Для генератора и отчётов нужен Python 3.10+"
		end
	end
	local adapter = vim.tbl_get(package.loaded.dap or {}, "adapters", "codelldb")
	local command = type(adapter) == "table" and vim.tbl_get(adapter, "executable", "command")
	local codelldb = command and tools.find(command) or tools.find "codelldb"
	check("CodeLLDB", codelldb, false, ":MasonInstall codelldb")
	if kind == "cmake" then
		local ok, cm = pcall(require("project_tasks.cmake").activate, p)
		if not ok then
			h.warn(tostring(cm))
		elseif not project.load(p).configured then
			h.info "Для получения списка целей выполните :CMakeGenerate"
		end
	end
	h.start "Дополнительные инструменты"
	for _, name in ipairs { "vcpkg", "conan", "Microsoft.CodeCoverage.Console" } do
		check(name, tools.find(name))
	end
	if tools.find "rustc" then
		local out = vim.system({ "rustc", "--print", "sysroot" }, { text = true, cwd = p and p.root or nil }):wait(4000)
		if out.code == 0 then
			local path = vim.fs.normalize(vim.trim(out.stdout)) .. "/lib/rustlib/*/bin/"
			for _, name in ipairs { "llvm-cov", "llvm-profdata" } do
				check(
					name,
					vim.fn.glob(path .. name .. (vim.fn.has "win32" == 1 and ".exe" or ""), false, true)[1],
					false,
					"rustup component add llvm-tools-preview"
				)
			end
		else
			h.info "Не удалось определить каталог LLVM для Rust"
		end
	end
end
return M
