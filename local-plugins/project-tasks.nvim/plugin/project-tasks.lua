vim.api.nvim_create_user_command("ProjectTasks", function() require("project_tasks").open() end, {
  desc = "Show project tasks",
})

vim.api.nvim_create_user_command("ProjectCreate", function() require("project_tasks.generator").create() end, {
  desc = "Create a project from the CMake template",
})

vim.api.nvim_create_user_command(
  "ProjectTemplateInstall",
  function() require("project_tasks.generator").install() end,
  {
    desc = "Download the CMake template from GitHub",
  }
)
