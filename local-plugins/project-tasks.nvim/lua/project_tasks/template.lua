local M = {}

local interactive = { add = true, edit = true, run = true, select = true, setup = true, ["test-select"] = true }

function M.is_root(path)
  return type(path) == "string"
    and vim.uv.fs_stat(vim.fs.joinpath(path, "gram-project.json")) ~= nil
    and vim.uv.fs_stat(vim.fs.joinpath(path, "tools/run.cmake")) ~= nil
end

function M.find_root()
  if M.is_root(vim.b.project_tasks_root) then return vim.b.project_tasks_root end
  local root = vim.fs.root(0, "gram-project.json")
  if M.is_root(root) then return root end
  root = vim.fs.root(vim.fn.getcwd(), "gram-project.json")
  if M.is_root(root) then return root end
end

local function load_tasks(root)
  local lines = vim.fn.readfile(vim.fs.joinpath(root, ".gram/tasks.jsonc"))
  local tasks = vim.json.decode(table.concat(lines, "\n"), { skip_comments = true })
  assert(vim.islist(tasks) and #tasks > 0, "Expected a list of generated project tasks")
  for _, task in ipairs(tasks) do
    assert(
      type(task) == "table"
        and type(task.label) == "string"
        and task.command == "cmake"
        and task.cwd == "$GRAM_WORKTREE_ROOT"
        and vim.islist(task.args)
        and task.args[#task.args - 1] == "-P"
        and task.args[#task.args] == "tools/run.cmake"
        and vim.iter(task.args):all(function(arg) return type(arg) == "string" end),
      "Expected a task using tools/run.cmake in the project root"
    )
  end
  return tasks
end

local function run(root, definition)
  local overseer = require "overseer"
  if
    definition.allow_concurrent_runs == false
    and #overseer.list_tasks {
        filter = function(task) return task.metadata.template_root == root and task:is_running() end,
      }
      > 0
  then
    vim.notify("A template task is already running in this project", vim.log.levels.WARN)
    return
  end
  if definition.save == "all" then
    local ok, err = pcall(vim.cmd.wall)
    if not ok then
      vim.notify(err, vim.log.levels.ERROR)
      return
    end
  end

  local action = definition.args[1]:match "^%-DGRAM_ACTION=(.+)$"
  local task = overseer.new_task {
    name = definition.label,
    cmd = vim.list_extend({ definition.command }, definition.args),
    cwd = root,
    metadata = { template_root = root },
  }
  if not task:start() then return end

  local buf = task:get_bufnr()
  if buf then vim.b[buf].project_tasks_root = root end
  overseer.open { enter = false }
  if interactive[action] then
    task:open_output "horizontal"
    vim.cmd.startinsert()
  end
end

function M.open(root)
  local ok, tasks = pcall(load_tasks, root)
  if not ok then
    vim.notify("Unable to load .gram/tasks.jsonc: " .. tostring(tasks), vim.log.levels.ERROR)
    return
  end
  vim.ui.select(tasks, {
    prompt = "Project tasks",
    format_item = function(task) return task.label end,
  }, function(task)
    if task then run(root, task) end
  end)
end

return M
