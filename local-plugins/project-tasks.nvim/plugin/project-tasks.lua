local actions = {
	ProjectSelectProvider = "provider",
	ProjectTests = "tests_tree",
	ProjectTestNearest = "nearest",
	ProjectTestLast = "last_test",
	ProjectTestFailed = "failed_tests",
	ProjectTestLastBuild = "test_last_build",
	ProjectRunConfig = "run_config",
	ProjectExplorer = "explorer",
	ProjectDependencies = "dependencies",
	ProjectProfile = "profile",
	ProjectCoverage = "coverage",
	ProjectHistory = "history",
	ProjectRepeat = "repeat_last",
	ProjectHealth = "health",
	ProjectTasks = "menu",
	ProjectSelectConfig = "select_config",
	ProjectSelectBuildTarget = "select_build",
	ProjectSelectTarget = "select_launch",
	ProjectSelectDebug = "select_debug",
	ProjectBuild = "build",
	ProjectRun = "run",
	ProjectDebug = "debug",
	ProjectTest = "test",
	ProjectStop = "stop",
	ProjectProblems = "problems",
	ProjectLog = "log",
}
for cmd, action in pairs(actions) do
	vim.api.nvim_create_user_command(cmd, function() require("project_tasks").action(action) end, { desc = cmd })
end
vim.api.nvim_create_user_command("ProjectCreate", function() require("project_tasks.generator").create() end, {
	desc = "Create a C++ or Rust project",
})
vim.api.nvim_create_user_command(
	"ProjectTemplateInstall",
	function() require("project_tasks.generator").install() end,
	{
		desc = "Download the CMake template from GitHub",
	}
)
local group = vim.api.nvim_create_augroup("ProjectTasks", { clear = true })
vim.api.nvim_create_autocmd(
	{ "BufEnter", "BufWritePost", "FocusGained", "DirChanged", "DiagnosticChanged", "TabEnter" },
	{
		group = group,
		callback = function(ev)
			local issues = require "project_tasks.problems"
			if ev.event == "DiagnosticChanged" or ev.event == "BufWritePost" or ev.event == "BufEnter" then
				issues.invalidate(ev.buf)
			end
			if ev.event == "FocusGained" or ev.event == "DirChanged" then issues.invalidate() end
			require("project_tasks").refresh(ev.event == "DiagnosticChanged")
		end,
	}
)
vim.api.nvim_create_autocmd("BufWipeout", {
	group = group,
	callback = function(ev)
		require("project_tasks.project").snapshots[ev.buf] = nil
		require("project_tasks.problems").invalidate(ev.buf)
	end,
})
require("project_tasks").refresh()
