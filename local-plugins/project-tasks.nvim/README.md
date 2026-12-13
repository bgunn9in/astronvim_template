# project-tasks.nvim

Select, build, run, test and debug a project in Neovim 0.12+. The plugin uses Overseer, supports Cargo workspaces and CMake Tools, and reads projects from the Gram CMake template. It installs no key mappings by itself. The [AstroNvim configuration](../../lua/plugins/project-tasks.lua) supplies the shortcuts below.

## Install with lazy.nvim

```lua
{
  name = "project-tasks.nvim",
  dir = "/path/to/project-tasks.nvim",
  event = { "BufReadPost", "BufNewFile" },
  cmd = {
    "ProjectCreate", "ProjectTemplateInstall", "ProjectTasks", "ProjectSelectConfig",
    "ProjectSelectBuildTarget", "ProjectSelectTarget", "ProjectSelectDebug", "ProjectBuild",
    "ProjectSelectProvider", "ProjectTests", "ProjectTestNearest", "ProjectTestLast",
    "ProjectTestFailed", "ProjectTestLastBuild", "ProjectExplorer", "ProjectRunConfig",
    "ProjectDependencies", "ProjectProfile", "ProjectCoverage", "ProjectHistory", "ProjectRepeat", "ProjectHealth",
    "ProjectRun", "ProjectDebug", "ProjectTest", "ProjectStop", "ProjectLog", "ProjectProblems",
  },
  dependencies = {
    { "stevearc/overseer.nvim", opts = {} },
    {
      "Civitasv/cmake-tools.nvim",
      dependencies = { "nvim-lua/plenary.nvim" },
      config = function(_, opts) require("project_tasks").setup_cmake_tools(opts) end,
    },
  },
}
```

Install CMake Tools only for ordinary CMake projects. Use the setup hook above so the plugin can track both the executor and the runner. For debugging, install nvim-dap and register the `codelldb` adapter. Trouble and Heirline are optional.

## Create a project

Run `:ProjectCreate` and choose **C++**, **Rust**, or **C++ + Rust**. The generator's interactive dialog then offers the target types for that choice. The same action appears in the task picker outside a project. With Git available, the plugin downloads a pinned revision of [gram-cmake-template](https://github.com/bgunn9in/gram-cmake-template) on first use and retains it under `stdpath("data")/project-tasks.nvim/cmake-template`. Run `:ProjectTemplateInstall` to download it before going offline. Project creation requires Python 3.10 or later on `PATH`.

## Commands

| Command | AstroNvim | Action |
| --- | --- | --- |
| `:ProjectTasks` | `Space M p` | Quick actions, original template tasks, CMake Tools or Cargo |
| `:ProjectSelectConfig` | `Space M b` | Configuration or preset |
| `:ProjectSelectBuildTarget` | `Space M B` | Build target or entire project |
| `:ProjectSelectTarget` | `F4` or `Space M l` | Executable for Run |
| `:ProjectSelectDebug` | `Space M d` | Follow the executable or pin a Gram profile |
| `:ProjectBuild` | `F8` | Build the selected target |
| `:ProjectRun` | `Space M R` | Build and run the executable once |
| `:ProjectDebug` | `F5` | Build, then launch CodeLLDB or continue an active session |
| `:ProjectTest` | `Space M T` | Run the template suite, CTest or Cargo tests |
| `:ProjectStop` | `Space M s` | Cancel a task and pending launch |
| `:ProjectLog` | | Show the task output |
| `:ProjectProblems` | `Space M e` | Project quickfix list with compiler and editor diagnostics |
| `:ProjectExplorer` | `Space M v` | Browse files and target dependencies |
| `:ProjectTests` | `Space M u` | List and debug individual tests |
| `:ProjectTestNearest` | `Space M n` | Run a nearby test |
| `:ProjectTestLast` | `Space M L` | Repeat the last individual test or debug session |
| `:ProjectTestFailed` | `Space M f` | Choose a failed test to retry |
| `:ProjectRunConfig` | `Space M C` | Edit session launch profiles |
| `:ProjectDependencies` | `Space M D` | Manage project dependencies |
| `:ProjectProfile` | `Space M P` | Measure elapsed time and peak resident memory |
| `:ProjectCoverage` | `Space M V` | Collect line coverage and browse missed lines |
| `:ProjectHistory` | `Space M h` | Inspect durations, results and logs |
| `:ProjectRepeat` | `Space M x` | Repeat the latest eligible action with current settings |
| `:ProjectHealth` | `Space M H` | Run `:checkhealth project_tasks` |
| `:ProjectSelectProvider` | | Switch between CMake and Cargo when both are present |
| `:ProjectTestLastBuild` | | Run CTest without rebuilding |

The menu uses `vim.ui.select`. Use `:OverseerToggle` for the task list and `:OverseerTaskAction` to manage a task. AstroNvim routes F5 from native source buffers to the project. Python and unrelated files retain the normal DAP action. Use Shift+F5 to terminate debugging.

On Windows, CodeLLDB uses `terminal = "console"`. This mode has no stdin. Use `:ProjectRun` for interactive terminal input.

## How selections work

The current file takes precedence over the working directory. Task buffers remember their root. When both build systems are available, choose one in the picker and switch through the project menu. Local selection IDs live under `stdpath("state")/project-tasks.nvim/`. Builds save modified ordinary buffers inside the project. Nested Git checkouts are excluded unless declared as Cargo workspace members. A read-only edit aborts the operation. Only one operation runs per root.

- **Gram** takes precedence over nested manifests. The plugin reads enabled targets from `gram-project.json`, the current configuration from `build/active.json` and launch profiles from `.gram/debug.jsonc`. Select Core for Build, Application for Run and Test: cpp:Core for F5. Refresh test profiles from the debug picker if needed. This runs the template's Debug test discovery and can compile tests. After a successful build, applications use `build/gram-debug/<target>.path` and tests use the exact ID in `build/gram-tests/debug/catalog.json`. Rust test filters are preserved. Release and ASan require confirmation before switching to Debug for F5.
- **CMake** uses CMake Tools' working directory, targets, arguments and presets. Start Neovim at the project root and configure with `:CMakeGenerate`. A pending launch is discarded if the project or configuration changes. CMake Tools has one active project context.
- **Cargo** resolves workspace members on demand with `cargo metadata --no-deps --format-version 1`. Select a package or a package and binary pair. Debugging uses the executable from the matching Cargo artifact. Library-only packages support Build and Test. CMake and Cargo debug the selected application.

Only run tasks in trusted projects. Project scripts run during build and discovery. Gram debug profiles supply launch data, never arbitrary LLDB commands. Set `vim.g.project_tasks_rust_formatters = true` only for a trusted template to import its bundled `tools/gramgen/lldb_formatters.py`. On Windows, non-ASCII project roots can use a separate per-project source cache if the Neovim cache path is ASCII and no explicit Gram cache is configured.

## Project and test trees

Use Enter to expand a group or open a leaf, R to refresh, and q to close. In the project tree, b selects and builds a target. On executables, r selects and runs the program and d launches the debugger. Debugging an application from this tree resets the Gram F5 selection to follow that executable.

In the test tree, r runs one test, d debugs it and f offers failed tests. The test command preserves the current application and F5 selections. Nearest-test lookup uses Rust functions, GoogleTest names and source paths. Ambiguous matches open a picker. Refresh the tree after adding or renaming tests.

- Gram reads its Debug catalog. Discovery and test debugging may require a confirmed switch to Debug.
- Cargo builds test binaries for the workspace and asks each standard Rust test harness for its cases. Individual runs pass an exact test name, including the module path. Doctests and custom runners are outside this picker.
- CMake builds the default targets before discovery or testing. Register tests with CTest and build any targets excluded from the default build separately. Single-test execution uses CTest. Debugging launches the registered program with its working directory, arguments and environment. It does not reproduce CTest fixture setup or remote runners.

## Run profiles and history

Choose an executable, use `:ProjectRunConfig` and save a JSON profile with `:wq`. For example, `{"name":"Local","args":["two words"],"cwd":".","env":{"DEMO":"test"}}` passes one argument. The working directory is relative to the project root. Profile variables extend the launch environment. Run, application debug and timing use the selected profile. Choose the default entry to deactivate it.

Profiles and history live only in memory. Each project keeps up to 30 operations with the last 1,200 lines of each log. Logs may contain anything a program prints. A repeat resolves the current settings and rebuilds when required. Repeating an individual test keeps its test ID and debug flag. Dependency changes and interactive setup tasks require a new selection.

## Dependencies and measurements

`:ProjectDependencies` offers Cargo tree/add/rm/update, vcpkg manifest operations, Conan 2 graph/install and FetchContent navigation. Install only the managers you use. For Conan, set up a profile first. FetchContent search reads declarations in source files without evaluating CMake. Insertion edits the root CMakeLists buffer. Check the location and revision before saving and configuring.

`:ProjectProfile` requires Python 3.10+ and measures the executable separately from compilation. History includes the whole operation. Peak memory is the program's peak working set on Windows. The measurement does not detect leaks.

`:ProjectCoverage` runs an instrumented Cargo workspace suite using the active Rust toolchain's LLVM tools (`rustup component add llvm-tools-preview`). For Windows C++ it runs CTest under Microsoft.CodeCoverage.Console from Visual Studio. Use a Debug build with PDBs and enable `/PROFILE` if needed. Mixed Gram projects offer a language choice. Select a file with Enter to see missed lines, then Enter to jump, or e to open the file. The report covers measured lines in project files only. JSON summaries are stored under `stdpath("cache")/project-tasks.nvim`.

## UI and diagnostics

Call `require("project_tasks").snapshot(bufnr)` for a cached view of the current selection. Listen for `User ProjectTasksChanged` to refresh a custom UI. See the [Heirline integration](../../lua/plugins/heirline.lua). Set `vim.g.project_tasks_panel = false` to hide the bundled panel.

ProjectProblems creates a quickfix history entry and opens Trouble if installed. Use Enter to jump, or `:cnext` and `:cprev`. Set `vim.g.project_tasks_trouble = false` to use the native window and `vim.g.project_tasks_auto_jump = false` to disable the first-error jump. The parser accepts MSVC, Clang/GCC, CMake, rustc and Cargo JSON messages. Check ProjectLog for linker and runtime errors without a source location.

## Tests

From the plugin directory run `nvim --headless -u NONE -i NONE -l tests/run.lua`. The suite creates temporary fixtures and uses a fake Overseer for cancellation and failure tests. For an end-to-end walkthrough with a compiler and debugger, see the [AstroNvim handbook](../../docs/astronvim-spravochnik.pdf), pages 8–15.

Run `nvim --headless -u NONE -i NONE -n -l tests/integration.lua` on Windows with Visual Studio 2022 C++, CMake, CTest and Cargo. Set `$env:LAZYROOT` to the directory containing plenary.nvim, cmake-tools.nvim and overseer.nvim. It defaults to the Neovim data directory under `lazy`. The [Windows workflow](../../.github/workflows/project-tasks.yml) checks out the revisions from lazy-lock.json. The tests create two CMake projects, a Cargo package and a workspace, deliberately fail tests, verify retries, and check cancellation, target selection, arguments and output.

Set `$env:PROJECT_TASKS_COVERAGE = "1"` before running the integration suite to also collect real MSVC and Rust coverage. This optional check requires both toolchains described above. The default workflow runs without the coverage collectors.
