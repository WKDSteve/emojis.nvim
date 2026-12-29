---@module 'emojis.util.installed'
--- Whether a program can be started by `name`. `vim.fn.executable` alone takes a file of the current folder for an
--- installed program on Windows, which `emojis.util.start_argv` then refuses to start
--- (`lib.nvim.cross.executable.installed`). With an older lib.nvim, or without it, the answer is Vim's.

---@param name string
---@return boolean
return function(name)
  local ok, executable = pcall(require, "lib.nvim.cross.executable")
  if ok and type(executable.installed) == "function" then
    return executable.installed(name)
  end
  return vim.fn.executable(name) == 1
end
