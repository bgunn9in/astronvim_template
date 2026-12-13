local state = require "project_tasks.state"
local M, results, diagnostics, dirty = {}, {}, {}, {}

local function location(p, file, base)
	if not file then return end
	file = vim.trim(file):gsub("^%d+>", ""):gsub('^"(.*)"$', "%1")
	local path = state.path(file, base or p.root)
	if vim.uv.fs_stat(path) then return path end
	local dirs = { p.root }
	if p.kind == "template" then
		for _, name in ipairs(p.builds) do
			table.insert(dirs, p.root .. "/projects/" .. name)
		end
		table.insert(dirs, p.root .. "/build/" .. (p.profile or "windows-msvc") .. "/" .. p.config)
	end
	local match
	for _, dir in ipairs(dirs) do
		local candidate = state.path(file, dir)
		if vim.uv.fs_stat(candidate) then
			if match and candidate ~= match then return end
			match = candidate
		end
	end
	return match or path
end

function M.parser(p)
	local parser = { items = {}, artifacts = {} }
	local pending, rust
	local function add(source, level, msg, file, row, col, base)
		local item = {
			source = source,
			type = level,
			text = vim.trim(msg),
			filename = location(p, file, base),
			lnum = tonumber(row) or 0,
			col = tonumber(col) or (row and 1 or 0),
		}
		table.insert(parser.items, item)
		return item
	end
	function parser:line(raw)
		local s = raw:gsub("\27%[[0-9;?]*[ -/]*[@-~]", ""):gsub("\r", "")
		if s:sub(1, 1) == "{" then
			local ok, event = pcall(vim.json.decode, s)
			if ok and type(event) == "table" then
				if event.reason == "compiler-artifact" and type(event.executable) == "string" then
					table.insert(self.artifacts, event)
				elseif event.reason == "compiler-message" and type(event.message) == "table" then
					local d = event.message
					local located = false
					for _, span in ipairs(d.spans or {}) do
						if span.is_primary then
							located = true
							add(
								"Cargo",
								d.level == "error" and "E" or "W",
								d.message,
								span.file_name,
								span.line_start,
								span.column_start
							)
							break
						end
					end
					if not located and (d.level == "error" or d.level == "warning") then
						add("Cargo", d.level == "error" and "E" or "W", d.message)
					end
				end
				return
			end
		end
		if pending and s:match "^%s+%S" then
			pending.text = vim.trim(pending.text .. " " .. vim.trim(s))
			return
		end
		pending = nil
		local f, r, c, msg = s:match "^%s*(.-)%((%d+),?(%d*)%)%s*:%s*(.+)$"
		if f and (msg:match "[A-Z]+%d%d%d%d%s*:" or msg:find "error" or msg:find "warning") then
			return add(
				"MSVC",
				(msg:find "warning" or msg:find "предупреждение") and "W" or "E",
				msg,
				f,
				r,
				c
			)
		end
		f, r, c, msg = s:match "^%s*(.-):(%d+):(%d+):%s*(.+)$"
		if not f then
			f, r, msg = s:match "^%s*(.-):(%d+):%s*(.+)$"
		end
		if f and (msg:find "^error" or msg:find "^fatal error" or msg:find "^warning") then
			return add("C/C++", msg:find "^warning" and "W" or "E", msg:gsub("^.-:%s*", ""), f, r, c)
		end
		local level
		level, f, r = s:match "^CMake (%a+) at (.-):(%d+)"
		if level then
			-- This is only the wrapper reporting the already logged child exit.
			if
				p.kind == "template"
				and f:gsub("\\", "/"):match "tools/run%.cmake$"
				and s:find("(execute_process)", 1, true)
			then
				return
			end
			pending = add("CMake", level == "Error" and "E" or "W", "", f, r)
			return
		end
		if s:find "LNK%d%d%d%d" or s:find "undefined reference" or s:find "ld: error:" then
			return add("Link", s:find "warning" and "W" or "E", s)
		end
		if s:match "^error[:%[]" or s:match "^warning[:%[]" then
			rust = { level = s:find "^error" and "E" or "W", text = s:gsub("^.-:%s*", "") }
		elseif rust then
			f, r, c = s:match "^%s*%-%->%s+(.+):(%d+):(%d+)"
			if f then
				add("rustc", rust.level, rust.text, f, r, c)
				rust = nil
			end
		end
	end
	return parser
end

function M.publish(op, success)
	local list = {}
	for _, item in ipairs(op.parser.items) do
		if item.text == "" then item.text = "CMake · :ProjectLog" end
		if item.lnum == 0 then item.text = item.text .. " · :ProjectLog" end
		if not success or item.type ~= "E" then table.insert(list, item) end
	end
	local p = op.p
	local bucket = results[p.key] or { scopes = {} }
	local prefix = (p.kind or "") .. "/" .. (op.config or p.config or "") .. "/"
	local scope = op.scope or p.build or "*"
	if scope == "*" then
		for k in pairs(bucket.scopes) do
			if vim.startswith(k, prefix) then bucket.scopes[k] = nil end
		end
	end
	bucket.scopes[prefix .. scope] = { id = op.id, items = list }
	bucket.id = op.id
	results[p.key] = bucket

	dirty[p.key] = true
end

-- Cache per buffer, including the canonical path. Reading all diagnostics once per
-- window used to turn one DiagnosticChanged into hundreds of filesystem calls.
function M.invalidate(buf)
	if buf then
		diagnostics[buf] = nil
	else
		diagnostics = {}
	end
	dirty.all = true
end
local function buffer_items(buf)
	local ds = diagnostics[buf]
	if ds then return ds end
	local entries = vim.diagnostic.get(buf)
	ds = { entries = entries, owners = {} }
	if #entries > 0 and vim.bo[buf].buftype == "" then
		ds.file = vim.api.nvim_buf_get_name(buf)
		if ds.file ~= "" then ds.key = state.key(ds.file) end
	end
	diagnostics[buf] = ds
	return ds
end

function M.items(p, cached)
	local out, seen = {}, {}
	local function append(item, path)
		local key = table.concat(
			{ path or (item.filename and state.key(item.filename) or ""), item.lnum, item.col, item.type, item.text },
			"\0"
		)
		local found = seen[key]
		if found then
			if not found.source:find(item.source, 1, true) then found.source = found.source .. "/" .. item.source end
		else
			seen[key] = item
			table.insert(out, item)
		end
	end
	local scopes = vim.tbl_values((results[p.key] or {}).scopes or {})
	table.sort(scopes, function(a, b) return a.id > b.id end)
	for _, scope in ipairs(scopes) do
		for _, item in ipairs(scope.items) do
			item.canonical = item.canonical or (item.filename and state.key(item.filename))
			append(vim.deepcopy(item), item.canonical)
		end
	end
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		if not cached then diagnostics[b] = nil end
		local ds = buffer_items(b)
		if ds.key then
			if ds.owners[p.key] == nil then ds.owners[p.key] = require("project_tasks.project").owns(p, ds.file) end
			if ds.owners[p.key] then
				for _, d in ipairs(ds.entries) do
					append({
						filename = ds.file,
						lnum = d.lnum + 1,
						col = d.col + 1,
						type = ({ "E", "W", "I", "N" })[d.severity] or "I",
						text = d.message,
						source = d.source or "LSP",
					}, ds.key)
				end
			end
		end
	end
	return out
end

function M.count(p, cached)
	local n = 0
	for _, item in ipairs(M.items(p, cached)) do
		if item.type == "E" then n = n + 1 end
	end
	return n
end

local function quickfix(p, cached)
	local items = M.items(p, cached)
	local first
	for i, item in ipairs(items) do
		item.text = "[" .. item.source .. "] " .. item.text
		if not item.filename then item.valid = 0 end
		if not first and item.filename and item.type == "E" and vim.fn.filereadable(item.filename) == 1 then
			first = i
		end
	end
	return items, first
end

-- Keep an existing project list current without replacing another project's
-- quickfix list or taking focus on background completion.
function M.update_open(p, cached)
	local qf = vim.fn.getqflist { context = 1, id = 0, title = 1 }
	if type(qf.context) ~= "table" or qf.context.project_tasks ~= p.key then return end
	local items = quickfix(p, cached)
	vim.fn.setqflist({}, "r", {
		id = qf.id,
		title = qf.title,
		items = items,
		context = { project_tasks = p.key, operation = (results[p.key] or {}).id },
	})
	local trouble = package.loaded.trouble
	if trouble and trouble.is_open { mode = "quickfix" } then
		if #items == 0 then
			trouble.close { mode = "quickfix" }
		else
			trouble.refresh { mode = "quickfix" }
		end
	end
end

function M.sync(roots)
	if not next(dirty) then return end
	local q = vim.fn.getqflist { context = 1 }
	local key = type(q.context) == "table" and q.context.project_tasks
	if key and roots[key] and (dirty.all or dirty[key]) then M.update_open(roots[key], true) end
	dirty = {}
end

function M.open(p, auto)
	local items, first = quickfix(p)
	if #items == 0 then
		M.update_open(p, true)
		if not auto then vim.notify("Нет проблем · " .. p.name) end
		return
	end
	vim.fn.setqflist({}, " ", {
		title = "Project · " .. p.name,
		items = items,
		context = { project_tasks = p.key, operation = (results[p.key] or {}).id },
	})
	if auto and first and vim.g.project_tasks_auto_jump ~= false then pcall(vim.cmd.cc, { count = first }) end
	if vim.g.project_tasks_trouble ~= false and vim.fn.exists ":Trouble" == 2 then
		local ok = pcall(function()
			local trouble = require "trouble"
			if trouble.is_open { mode = "quickfix" } then trouble.close { mode = "quickfix" } end
			trouble.open {
				mode = "quickfix",
				focus = not auto,
				groups = {},
				format = "{severity_icon} {filename} {pos} {text}",
			}
		end)
		if ok then return end
	end
	local win = vim.api.nvim_get_current_win()
	vim.cmd.copen()
	if auto and vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win) end
end

return M
