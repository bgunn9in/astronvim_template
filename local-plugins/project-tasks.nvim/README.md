# project-tasks.nvim

`:ProjectTasks` opens a task picker for CMake, Cargo, and projects from the CMake template for Gram. The picker uses `vim.ui.select`. Overseer tracks tasks and shows their output with `:OverseerToggle`. `:OverseerTaskAction` manages individual tasks.

Use Neovim 0.12 or later and install Overseer. CMake projects also use CMake Tools. This example loads the plugin from a local directory with lazy.nvim.

```lua
{
  dir = "/path/to/project-tasks.nvim",
  cmd = { "ProjectTasks", "ProjectCreate", "ProjectTemplateInstall" },
  dependencies = {
    { "stevearc/overseer.nvim", opts = {} },
    {
      "Civitasv/cmake-tools.nvim",
      dependencies = { "nvim-lua/plenary.nvim" },
      opts = {
        cmake_executor = { name = "overseer" },
        cmake_runner = { name = "overseer" },
      },
      config = function(_, opts) require("project_tasks").setup_cmake_tools(opts) end,
    },
  },
}
```

Open ordinary CMake projects with the working directory set to their root. For Cargo and generated projects, the picker can find the project from the current file. Generated projects use the tasks in `.gram/tasks.jsonc` and run `tools/run.cmake` from the project root.

## Create a project

Run `:ProjectCreate` and choose **C++**, **Rust**, or **C++ + Rust**. The generator's interactive dialog then offers the target types for that choice. The same action appears in the task picker outside a project. With Git available, the plugin downloads a pinned revision of [gram-cmake-template](https://github.com/bgunn9in/gram-cmake-template) on first use and retains it under `stdpath("data")/project-tasks.nvim/cmake-template`. Run `:ProjectTemplateInstall` to download it before going offline. Project creation requires Python 3.10 or later on `PATH`.
