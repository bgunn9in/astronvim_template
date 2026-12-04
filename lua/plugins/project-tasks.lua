return {
  {
    name = "project-tasks.nvim",
    dir = vim.fs.joinpath(vim.fn.stdpath "config", "local-plugins", "project-tasks.nvim"),
    cmd = { "ProjectTasks", "ProjectCreate", "ProjectTemplateInstall" },
    keys = { { "<Leader>Mp", "<Cmd>ProjectTasks<CR>", desc = "Project tasks" } },
    dependencies = { "stevearc/overseer.nvim" },
  },
  {
    "Civitasv/cmake-tools.nvim",
    dependencies = { "stevearc/overseer.nvim" },
    cmd = {
      "CMakeGenerate",
      "CMakeBuild",
      "CMakeRun",
      "CMakeRunTest",
      "CMakeSelectBuildType",
      "CMakeSelectBuildTarget",
      "CMakeSelectLaunchTarget",
      "CMakeSelectConfigurePreset",
      "CMakeSelectBuildPreset",
      "CMakeSelectTestPreset",
    },
    opts = {
      cmake_executor = { name = "overseer" },
      cmake_runner = { name = "overseer" },
    },
    config = function(_, opts) require("project_tasks").setup_cmake_tools(opts) end,
  },
}
