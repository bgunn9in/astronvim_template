return {
	{
		name = "project-tasks.nvim",
		dir = vim.fs.joinpath(vim.fn.stdpath "config", "local-plugins", "project-tasks.nvim"),
		event = { "BufReadPost", "BufNewFile" },
		cmd = {
			"ProjectCreate",
			"ProjectSelectProvider",
			"ProjectTests",
			"ProjectTestNearest",
			"ProjectTestLast",
			"ProjectTestFailed",
			"ProjectTestLastBuild",
			"ProjectRunConfig",
			"ProjectExplorer",
			"ProjectDependencies",
			"ProjectProfile",
			"ProjectCoverage",
			"ProjectHistory",
			"ProjectRepeat",
			"ProjectHealth",
			"ProjectTemplateInstall",
			"ProjectTasks",
			"ProjectSelectConfig",
			"ProjectSelectBuildTarget",
			"ProjectSelectTarget",
			"ProjectSelectDebug",
			"ProjectBuild",
			"ProjectRun",
			"ProjectDebug",
			"ProjectTest",
			"ProjectStop",
			"ProjectProblems",
			"ProjectLog",
		},
	},
	{
		"AstroNvim/astrocore",
		opts = function(_, opts)
			local n = opts.mappings.n
			n["<Leader>Mv"] = { "<Cmd>ProjectExplorer<CR>", desc = "Дерево проекта" }
			n["<Leader>Mu"] = { "<Cmd>ProjectTests<CR>", desc = "Дерево тестов" }
			n["<Leader>Mn"] = { "<Cmd>ProjectTestNearest<CR>", desc = "Тест под курсором" }
			n["<Leader>ML"] = { "<Cmd>ProjectTestLast<CR>", desc = "Последний тест" }
			n["<Leader>Mf"] = { "<Cmd>ProjectTestFailed<CR>", desc = "Упавшие тесты" }
			n["<Leader>MC"] = { "<Cmd>ProjectRunConfig<CR>", desc = "Профили запуска" }
			n["<Leader>MD"] = { "<Cmd>ProjectDependencies<CR>", desc = "Зависимости" }
			n["<Leader>MP"] = { "<Cmd>ProjectProfile<CR>", desc = "Время и память" }
			n["<Leader>MV"] = { "<Cmd>ProjectCoverage<CR>", desc = "Покрытие" }
			n["<Leader>Mh"] = { "<Cmd>ProjectHistory<CR>", desc = "История проекта" }
			n["<Leader>Mx"] = { "<Cmd>ProjectRepeat<CR>", desc = "Повторить действие" }
			n["<Leader>MH"] = { "<Cmd>ProjectHealth<CR>", desc = "Проверить окружение" }
			n["<Leader>Mp"] = { "<Cmd>ProjectTasks<CR>", desc = "Меню проекта" }
			n["<Leader>Mb"] = { "<Cmd>ProjectSelectConfig<CR>", desc = "Конфигурация проекта" }
			n["<Leader>MB"] = { "<Cmd>ProjectSelectBuildTarget<CR>", desc = "Цель сборки" }
			n["<Leader>Ml"] = { "<Cmd>ProjectSelectTarget<CR>", desc = "Приложение" }
			n["<Leader>Md"] = { "<Cmd>ProjectSelectDebug<CR>", desc = "Профиль отладки" }
			n["<F8>"] = { "<Cmd>ProjectBuild<CR>", desc = "Собрать проект" }
			n["<Leader>MR"] = { "<Cmd>ProjectRun<CR>", desc = "Собрать и запустить" }
			n["<F5>"] =
				{ function() require("project_tasks").f5() end, desc = "Отладить или продолжить" }
			n["<Leader>MT"] = { "<Cmd>ProjectTest<CR>", desc = "Тесты проекта" }
			n["<Leader>Ms"] = { "<Cmd>ProjectStop<CR>", desc = "Остановить задачу" }
			n["<Leader>Me"] = { "<Cmd>ProjectProblems<CR>", desc = "Проблемы проекта" }
			n["<F4>"] = n["<Leader>Ml"]
		end,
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
