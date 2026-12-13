local M = {}

local source = "https://github.com/bgunn9in/gram-cmake-template.git"
local revision = "55b4e292b9cdee61c6b6d8bb3c40f85ebd349117"
local installing = false

local function has_generator(directory)
  return vim.fn.filereadable(vim.fs.joinpath(directory, "create_project.py")) == 1
    and vim.fn.isdirectory(vim.fs.joinpath(directory, "template", "tools", "gramgen", "templates", "common")) == 1
end

local function ensure_installed(on_ready)
  local cache = vim.fs.joinpath(vim.fn.stdpath "data", "project-tasks.nvim", "cmake-template")
  local directory = vim.fs.joinpath(cache, revision)
  if has_generator(directory) then return on_ready(directory) end
  if installing then
    vim.notify "The CMake template is already downloading"
    return
  end
  if vim.fn.executable "git" ~= 1 then
    vim.notify("Git is required to download the CMake template", vim.log.levels.ERROR)
    return
  end

  local ok, mkdir_error = pcall(vim.fn.mkdir, cache, "p")
  if not ok then
    vim.notify(tostring(mkdir_error), vim.log.levels.ERROR)
    return
  end
  local staging, staging_error = vim.uv.fs_mkdtemp(vim.fs.joinpath(cache, "download-XXXXXX"))
  if not staging then
    vim.notify("Cannot prepare the CMake template cache: " .. tostring(staging_error), vim.log.levels.ERROR)
    return
  end

  installing = true
  vim.notify "Downloading the CMake template from GitHub"

  local function finish(err)
    installing = false
    if vim.uv.fs_stat(staging) then vim.fn.delete(staging, "rf") end
    if err then
      vim.notify("Cannot install the CMake template: " .. err, vim.log.levels.ERROR)
    else
      on_ready(directory)
    end
  end

  local commands = {
    { "git", "init", "--quiet", "--template=", staging },
    { "git", "-C", staging, "fetch", "--quiet", "--no-tags", "--depth=1", source, revision },
    { "git", "-C", staging, "checkout", "--quiet", "--detach", revision },
  }
  local function step(index)
    if not commands[index] then
      if not has_generator(staging) then return finish "The checkout is missing the generator or template files" end
      local moved, move_error = vim.uv.fs_rename(staging, directory)
      if not moved and not has_generator(directory) then return finish(tostring(move_error)) end
      return finish()
    end
    local started, spawn_error = pcall(
      vim.system,
      commands[index],
      { text = true, env = { GIT_TERMINAL_PROMPT = "0" } },
      vim.schedule_wrap(function(result)
        if result.code ~= 0 then
          local message = vim.trim(result.stderr or "")
          return finish(message ~= "" and message or ("Git exited with code " .. result.code))
        end
        step(index + 1)
      end)
    )
    if not started then finish(tostring(spawn_error)) end
  end
  step(1)
end

function M.install()
  ensure_installed(function(directory) vim.notify("CMake template available at " .. directory) end)
end

local function create_with_language(language, cwd)
  local interpreters = vim.fn.has "win32" == 1 and { "python", "python3" } or { "python3", "python" }
  local python = vim.fn.exepath(interpreters[1])
  if python == "" then python = vim.fn.exepath(interpreters[2]) end
  if python == "" then
    vim.notify("Python 3.10 or later is required to create a template project", vim.log.levels.ERROR)
    return
  end

  local script = vim.api.nvim_get_runtime_file("scripts/project-tasks/create.py", false)[1]
  if not script then
    vim.notify("The project-tasks.nvim creation script is missing", vim.log.levels.ERROR)
    return
  end

  ensure_installed(function(directory)
    local overseer = require "overseer"
    local task = overseer.new_task {
      name = "Create CMake template project",
      cmd = { python, "-B", "-u", script, directory, language },
      cwd = cwd,
      env = { PYTHONIOENCODING = "utf-8" },
      strategy = { "jobstart", use_terminal = true },
    }
    if not task:start() then return end
    overseer.open { enter = false }
    task:open_output "horizontal"
    vim.cmd.startinsert()
  end)
end

function M.create()
  local cwd = vim.fn.getcwd()
  vim.ui.select({
    { id = "cpp", label = "C++" },
    { id = "rust", label = "Rust" },
    { id = "mixed", label = "C++ + Rust" },
  }, {
    prompt = "Project language",
    format_item = function(language) return language.label end,
  }, function(language)
    if language then create_with_language(language.id, cwd) end
  end)
end

return M
