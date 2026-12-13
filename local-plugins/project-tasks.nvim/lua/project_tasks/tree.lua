local project = require "project_tasks.project"
local M = {}

-- Each window owns its rows and actions. Close it before invoking code which
-- needs the source buffer (project resolution, debugger and focus checks).
function M.open(p, title, items, keys, help)
	local source = vim.api.nvim_get_current_win()
	vim.cmd "botright 14new"
	local b = vim.api.nvim_get_current_buf()
	vim.bo[b].buftype = "nofile"
	vim.bo[b].bufhidden = "wipe"
	vim.bo[b].swapfile = false
	vim.bo[b].filetype = "project_tasks"
	vim.bo[b].buflisted = false
	vim.wo.cursorline = true
	vim.wo.wrap = false
	vim.wo.number = false
	vim.wo.relativenumber = false
	vim.b[b].project_tasks_root = p.root
	local rows = {}
	local function draw()
		local lines = { title .. " · " .. p.name .. "    " .. help .. "    q закрыть" }
		rows = {}
		local function visit(node, indent)
			local mark = node.children and (node.closed and "▸ " or "▾ ") or "  "
			table.insert(lines, indent .. mark .. node.label)
			rows[#lines] = node
			if not node.closed then
				for _, child in ipairs(node.children or {}) do
					visit(child, indent .. "  ")
				end
			end
		end
		for _, node in ipairs(items) do
			visit(node, "")
		end
		vim.bo[b].modifiable = true
		vim.api.nvim_buf_set_lines(b, 0, -1, false, lines)
		vim.bo[b].modifiable = false
	end
	local function close()
		if vim.api.nvim_get_current_buf() == b then vim.cmd.close() end
		if vim.api.nvim_win_is_valid(source) then vim.api.nvim_set_current_win(source) end
	end
	local function bind(k, f) vim.keymap.set("n", k, project.guard(f), { buffer = b, silent = true, nowait = true }) end
	local function act(k)
		local node = rows[vim.fn.line "."]
		if not node then return end
		if node.children and k == "<CR>" then
			if node.lazy then
				node.children = node.lazy()
				node.lazy = nil
			end
			node.closed = not node.closed
			draw()
			return
		end
		local action = keys[k]
		if action then
			local callback = action(node)
			if callback then
				close()
				callback()
			end
		end
	end
	for k in pairs(keys) do
		bind(k, function() act(k) end)
	end
	bind("q", close)
	bind("<2-LeftMouse>", function() act "<CR>" end)
	draw()
	vim.api.nvim_win_set_cursor(0, { math.min(2, vim.api.nvim_buf_line_count(b)), 0 })
end

function M.nodes(map)
	local out = {}
	for _, k in ipairs(vim.fn.sort(vim.tbl_keys(map))) do
		table.insert(out, { label = k, children = map[k] })
	end
	return out
end
return M
