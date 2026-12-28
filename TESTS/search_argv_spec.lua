-- TESTS/search_argv_spec.lua — the search program of the cwd scope goes through `lib.nvim.cross.executable.argv`, so
-- that Windows cannot take an rg.exe of the current folder (a cloned project) for the installed one.

return function(H)
  require("emojis.config").setup({ search = { cmd = vim.v.progpath } })
  local saved_executable, system = package.loaded["lib.nvim.cross.executable"], vim.system
  package.loaded["lib.nvim.cross.executable"] = {
    argv = function(argv)
      local out = vim.list_extend({}, argv)
      out[1] = "resolved/" .. argv[1]
      return out
    end,
  }
  local started
  ---@diagnostic disable-next-line: duplicate-set-field
  vim.system = function(cmd)
    started = cmd[1]
    return { wait = function() end, kill = function() end }
  end

  local ok, err = pcall(function()
    require("emojis.search").run("count")
  end)

  vim.system = system
  package.loaded["lib.nvim.cross.executable"] = saved_executable
  require("emojis.config").setup({})
  if not ok then
    error(err, 0)
  end
  H.eq(started, "resolved/" .. vim.v.progpath, "the search takes the resolved program")
end
