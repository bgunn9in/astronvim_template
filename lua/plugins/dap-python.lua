if vim.fn.has "win32" ~= 1 then return {} end

return {
  "mfussenegger/nvim-dap-python",
  optional = true,
  config = function(_, opts)
    -- nvim-dap-python treats Mason's debugpy-adapter.cmd as a Python interpreter.
    local mason = require("mason.settings").current.install_root_dir
    local python = vim.fs.joinpath(mason, "packages", "debugpy", "venv", "Scripts", "python.exe")
    require("dap-python").setup(python, opts)
  end,
}
