local cmake_actions = {
  { label = "CMake: Configure", command = "CMakeGenerate" },
  { label = "CMake: Build", command = "CMakeBuild" },
  { label = "CMake: Run", command = "CMakeRun" },
  { label = "CMake: Test", command = "CMakeRunTest" },
  { label = "CMake: Select build type", command = "CMakeSelectBuildType" },
  { label = "CMake: Select build target", command = "CMakeSelectBuildTarget" },
  { label = "CMake: Select launch target", command = "CMakeSelectLaunchTarget" },
}

local cmake_preset_actions = {
  { label = "CMake: Select configure preset", command = "CMakeSelectConfigurePreset" },
  { label = "CMake: Select build preset", command = "CMakeSelectBuildPreset" },
  { label = "CMake: Select test preset", command = "CMakeSelectTestPreset" },
}

local function run_cmake(command)
  if command ~= "CMakeRunTest" then return vim.cmd(command) end

  local cmake = require "cmake-tools"
  if cmake.get_test_preset() then return vim.cmd.CMakeRunTest() end

  local build_dir = cmake.get_build_directory()
  if not build_dir or not build_dir:joinpath("CMakeCache.txt"):is_file() then
    vim.notify("Configure and build the CMake project before running tests", vim.log.levels.WARN)
    return
  end

  -- The CMake Tools test picker omits the build configuration during discovery.
  local cmd = { "ctest", "--test-dir", build_dir.filename, "--output-on-failure", "--no-tests=error" }
  local build_type = cmake.get_build_type()
  if build_type then vim.list_extend(cmd, { "-C", build_type }) end
  local overseer = require "overseer"
  overseer.new_task({ cmd = cmd }):start()
  overseer.open { enter = false }
end

local function project_tasks()
  local template_tasks = require "template_tasks"
  local template_root = template_tasks.find_root()
  if template_root then return template_tasks.open(template_root) end

  local cwd = vim.uv.cwd()
  local cargo_root = vim.fs.root(0, "Cargo.toml") or vim.fs.root(vim.fn.getcwd(), "Cargo.toml")
  local actions = {}
  if cwd and vim.uv.fs_stat(vim.fs.joinpath(cwd, "CMakeLists.txt")) then
    vim.list_extend(actions, cmake_actions)
    if
      vim.uv.fs_stat(vim.fs.joinpath(cwd, "CMakePresets.json"))
      or vim.uv.fs_stat(vim.fs.joinpath(cwd, "CMakeUserPresets.json"))
    then
      vim.list_extend(actions, cmake_preset_actions)
    end
  end
  if cargo_root then
    for _, action in ipairs { "build", "run", "test", "check", "clippy", "fmt" } do
      table.insert(actions, { label = "cargo " .. action })
    end
  end
  if #actions == 0 then
    vim.notify("Open a Cargo project or set the working directory to a CMake project root", vim.log.levels.WARN)
    return
  end

  vim.ui.select(actions, {
    prompt = "Project tasks",
    format_item = function(action) return action.label end,
  }, function(action)
    if not action then return end
    if action.command then
      run_cmake(action.command)
    else
      local overseer = require "overseer"
      overseer.run_task({ name = action.label, search_params = { dir = cargo_root } }, function(task, err)
        if task then
          overseer.open { enter = false }
        else
          vim.notify(err or ("Could not start " .. action.label), vim.log.levels.ERROR)
        end
      end)
    end
  end)
end

return {
  {
    "Civitasv/cmake-tools.nvim",
    dependencies = { "stevearc/overseer.nvim" },
    cmd = vim.tbl_map(
      function(action) return action.command end,
      vim.list_extend(vim.list_extend({}, cmake_actions), cmake_preset_actions)
    ),
    opts = {
      cmake_executor = { name = "overseer" },
      cmake_runner = { name = "overseer" },
    },
    config = function(_, opts)
      local cmake = require "cmake-tools"
      local regenerate_on_save = cmake.create_regenerate_on_save_autocmd
      cmake.create_regenerate_on_save_autocmd = function()
        -- The template already manages configuration and the clangd database through its CLI.
        if not require("template_tasks").is_root(vim.uv.cwd()) then regenerate_on_save() end
      end
      cmake.setup(opts)
    end,
  },
  {
    "AstroNvim/astrocore",
    opts = {
      commands = { ProjectTasks = { project_tasks, desc = "Show project tasks" } },
      mappings = { n = { ["<Leader>Mp"] = { "<Cmd>ProjectTasks<CR>", desc = "Project tasks" } } },
    },
  },
}
