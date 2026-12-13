local M = {}
function M.find(name)
	local found = vim.fn.exepath(name)
	if found ~= "" then return found end
	if name == "vcpkg" and vim.env.VCPKG_ROOT then
		local exe = vim.fn.exepath(vim.fs.joinpath(vim.env.VCPKG_ROOT, "vcpkg"))
		if exe ~= "" then return exe end
	end
	local suffix = ({
		vcpkg = "VC/vcpkg/vcpkg.exe",
		["Microsoft.CodeCoverage.Console"] = "Common7/IDE/Extensions/Microsoft/CodeCoverage.Console/Microsoft.CodeCoverage.Console.exe",
	})[name]
	if suffix and vim.fn.has "win32" == 1 then
		local base = vim.fs.normalize(vim.env.ProgramFiles or "C:/Program Files")
		return vim.fn.glob(base .. "/Microsoft Visual Studio/*/*/" .. suffix, false, true)[1]
	end
end
function M.python()
	if vim.fn.has "win32" == 1 then return M.find "python" or M.find "python3" end
	return M.find "python3" or M.find "python"
end
return M
