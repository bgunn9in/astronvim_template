if vim.fn.has "win32" ~= 1 then return {} end

return {
  "mrcjkb/rustaceanvim",
  optional = true,
  opts = function(_, opts)
    -- CodeLLDB finds its bundled liblldb; Mason no longer provides the share/lldb path.
    local executable = opts.dap.adapter.executable
    executable.args = { "--port", "${port}" }
    executable.detached = false
  end,
}
