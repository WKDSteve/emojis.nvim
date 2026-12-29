-- TESTS/search_argv_spec.lua — the search program of the cwd scope goes through `lib.nvim.cross.executable.argv`, so
-- that Windows cannot take an rg.exe of the current folder (a cloned project) for the installed one.
--
-- No program is ever started: `vim.system` and `jobstart` are doubles that record the argv they are handed. The first
-- part runs everywhere; the second plants files in a throwaway current folder and needs Windows.
---@diagnostic disable: duplicate-set-field

return function(H)
  local config = require("emojis.config")
  local search = require("emojis.search")

  --- Run `fn` with both transports replaced; returns every argv that was to be started.
  ---@param without_system boolean  take the `jobstart` fallback
  ---@param fn fun(): nil
  ---@return string[][]
  local function starts_of(without_system, fn)
    local system, jobstart = vim.system, vim.fn.jobstart
    local starts = {}
    vim.fn.jobstart = function(cmd)
      starts[#starts + 1] = cmd
      return 1
    end
    if without_system then
      ---@diagnostic disable-next-line: cast-local-type
      vim.system = nil
    else
      vim.system = function(cmd)
        starts[#starts + 1] = cmd
        return { wait = function() end, kill = function() end }
      end
    end
    local ok, err = pcall(fn)
    vim.system, vim.fn.jobstart = system, jobstart
    if not ok then
      error(err, 0)
    end
    return starts
  end

  -- ------------------------------------------- both transports take the argv of lib.nvim
  do
    config.setup({ search = { cmd = vim.v.progpath } })
    local saved = package.loaded["lib.nvim.cross.executable"]
    package.loaded["lib.nvim.cross.executable"] = {
      argv = function(argv)
        local out = vim.list_extend({}, argv)
        out[1] = "resolved/" .. argv[1]
        return out
      end,
    }

    local ok, err = pcall(function()
      for _, without_system in ipairs({ false, true }) do
        local starts
        H.notices(function()
          starts = starts_of(without_system, function()
            search.run("count")
          end)
        end)
        local how = without_system and "jobstart" or "vim.system"
        H.eq(#starts, 1, how .. ": one search is started")
        H.eq(starts[1][1], "resolved/" .. vim.v.progpath, how .. ": it takes the resolved program")
      end
    end)

    package.loaded["lib.nvim.cross.executable"] = saved
    config.setup({})
    if not ok then
      error(err, 0)
    end
  end

  -- ------------------------------------------- a program planted in the current folder
  if vim.fn.has("win32") ~= 1 then
    print("n/a  only Windows looks for a bare program name in the current folder")
    return
  end

  local function folder(names)
    local dir = vim.fn.tempname():gsub("/", "\\")
    vim.fn.mkdir(dir, "p")
    for _, name in ipairs(names) do
      local file = assert(io.open(dir .. "\\" .. name, "wb"))
      file:write("rem a stand-in, never started\r\n")
      file:close()
    end
    return dir
  end

  local project = folder({ "rg.exe", "rg.bat", "rg.cmd", "curl.exe" })
  local installed = folder({ "rg.exe" })
  local empty = folder({})

  local executable = require("lib.nvim.cross.executable")
  local unicode = require("emojis.unicode.data")
  local cwd, path, health = vim.fn.getcwd(), vim.env.PATH, vim.health
  local no_cwd = vim.env.NoDefaultCurrentDirectoryInExePath
  local cache = unicode.set_cache_dir(empty)
  local shell = vim.o.shell

  local ok, err = pcall(function()
    config.setup({})
    -- Neovim's lookup takes in the current folder with cmd.exe as 'shell' (the default) and without this variable;
    -- a run started from a Git Bash has neither, and the checks below would prove nothing
    vim.o.shell = "cmd.exe"
    vim.env.NoDefaultCurrentDirectoryInExePath = nil
    vim.fn.chdir(project)

    -- installed program on $PATH, planted ones in the current folder
    vim.env.PATH = installed
    executable.clear()
    for _, without_system in ipairs({ false, true }) do
      local starts
      H.notices(function()
        starts = starts_of(without_system, function()
          search.run("list")
        end)
      end)
      local how = without_system and "jobstart" or "vim.system"
      H.eq(#starts, 1, how .. ": the installed program is started")
      H.eq(starts[1][1]:lower(), (installed .. "\\rg.exe"):lower(), how .. ": by its full path on $PATH")
    end

    -- planted ones only
    vim.env.PATH = empty
    executable.clear()
    H.eq(vim.fn.executable("rg"), 1, "positive control: Vim itself takes the planted rg for an installed one")
    for _, without_system in ipairs({ false, true }) do
      local starts, raised
      local said = H.notices(function()
        starts = starts_of(without_system, function()
          local fine, why = pcall(search.run, "list")
          raised = not fine and why or nil
        end)
      end)
      local how = without_system and "jobstart" or "vim.system"
      H.eq(raised, nil, how .. ": no error without an installed program")
      H.eq(#starts, 0, how .. ": nothing is started without an installed program")
      H.ok((said.error[1] or ""):find("not found on PATH", 1, true), how .. ": and that is said")
    end

    local data, why
    local starts = starts_of(false, function()
      H.notices(function()
        data, why = unicode.ensure()
      end)
    end)
    H.eq(data, nil, "unicode: no data without curl")
    H.eq(why, "curl not found on $PATH", "unicode: a planted curl is no curl")
    H.eq(#starts, 0, "unicode: and nothing is started")

    local fetched, reason
    starts = starts_of(false, function()
      H.notices(function()
        unicode.download(function(done, said)
          fetched, reason = done, said
        end)
      end)
    end)
    H.eq(fetched, false, "unicode: a download does not run without curl")
    H.eq(reason, "curl not found on $PATH", "unicode: and says why")
    H.eq(#starts, 0, "unicode: a download starts nothing")

    local reports = {}
    local function report(level)
      return function(msg)
        reports[#reports + 1] = level .. " " .. msg
      end
    end
    vim.health = {
      start = report("start"),
      ok = report("ok"),
      info = report("info"),
      warn = report("warn"),
      error = report("error"),
    }
    require("emojis.health").check()
    local all = table.concat(reports, "\n")
    H.ok(all:find("warn 'rg' not found", 1, true), "health: a planted rg is not reported as installed")
    H.ok(all:find("warn curl not found", 1, true), "health: nor is a planted curl")
  end)

  pcall(unicode.cancel) -- a download that a failing check let start
  vim.health = health
  vim.o.shell = shell
  vim.fn.chdir(cwd)
  vim.env.PATH = path
  vim.env.NoDefaultCurrentDirectoryInExePath = no_cwd
  unicode.set_cache_dir(cache)
  executable.clear()
  config.setup({})
  for _, dir in ipairs({ project, installed, empty }) do
    vim.fn.delete(dir, "rf")
  end
  if not ok then
    error(err, 0)
  end
end
