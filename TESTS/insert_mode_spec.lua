-- TESTS/insert_mode_spec.lua — picker and overlay opened from insert mode.
--
-- Leaving insert mode moves the cursor one character back, and only a Neovim that is typed into does that: the
-- keys go to a child with an attached UI.

return function(H)
  local eq = H.eq
  local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "-n", "-i", "NONE", "-u", "NONE" }, { rpc = true })
  local function rpc(...)
    return vim.rpcrequest(child, ...)
  end
  -- Not as `--cmd "set rtp+=..."`: `:set` ends at the first space, and Neovim lives in `C:/Program Files` on Windows.
  rpc("nvim_set_option_value", "runtimepath", vim.o.runtimepath, {})
  rpc("nvim_ui_attach", 100, 30, {})
  rpc(
    "nvim_exec_lua",
    [[
      require("emojis").setup({ picker = { engine = "select", frecency = false }, overlay = { frecency = false } })
      vim.keymap.set("i", "<F2>", function() require("emojis").insert() end)
      vim.keymap.set("i", "<F3>", function() require("emojis").overlay("grid") end)
      vim.keymap.set("i", "<F4>", function() require("emojis").overlay("list") end)
    ]],
    {}
  )
  ---@param cond fun(): boolean
  local function wait(cond)
    vim.wait(5000, cond, 10)
  end
  local function line()
    return rpc("nvim_buf_get_lines", 0, 0, 1, false)[1]
  end

  for key, what in pairs({ ["<F2>"] = "picker", ["<F3>"] = "overlay grid", ["<F4>"] = "overlay list" }) do
    for _, case in ipairs({ { "abc", "", "abc" }, { "ab cd", "<Left><Left>", "ab " }, { "", "", "" } }) do
      rpc("nvim_command", "enew!")
      rpc("nvim_input", "i" .. case[1] .. case[2])
      wait(function()
        return line() == case[1] and rpc("nvim_win_get_cursor", 0)[2] == #case[3]
      end)
      rpc("nvim_input", key)
      wait(function()
        return #rpc("nvim_list_wins") > 1
      end)
      rpc("nvim_input", "<CR>")
      wait(function()
        return #rpc("nvim_list_wins") == 1 and line() ~= case[1]
      end)
      local got = line()
      eq(got:sub(1, #case[3]), case[3], what .. ": what stands before the cursor stays before the emoji")
      eq(got:sub(#got - (#case[1] - #case[3]) + 1), case[1]:sub(#case[3] + 1), what .. ": and the rest behind it")
      eq(#got > #case[1], true, what .. ": the emoji is in")
      rpc("nvim_input", "<Esc>")
      wait(function()
        return rpc("nvim_get_mode").mode == "n"
      end)
    end
  end

  -- The mode the menu was opened from goes on, and typing shows where: `X` is typed after a pick and after a cancel.
  rpc(
    "nvim_exec_lua",
    [[
      -- a picker that closes its window and says nothing when it is cancelled, like telescope, and one in a
      -- terminal that calls back while its mode is still on, like fzf-lua, or (`patient`) once it is over, like pickers.nvim
      function _G.foreign(menu_mode, patient)
        local pick = require("lib.nvim.pick")
        pick.register("foreign", { serves = function() return true end, list = function(opts)
          local buf = vim.api.nvim_create_buf(false, true)
          local win = vim.api.nvim_open_win(buf, true, { relative = "editor", row = 1, col = 1, width = 9, height = 3 })
          if menu_mode == "t" then
            vim.api.nvim_open_term(buf, {})
            vim.schedule(function() vim.cmd("startinsert") end)
          else
            vim.cmd("stopinsert")
          end
          vim.keymap.set(menu_mode, "<Esc>", function() vim.api.nvim_win_close(win, true) end, { buffer = buf })
          vim.keymap.set(menu_mode, "<CR>", function()
            vim.api.nvim_win_close(win, true)
            local function answer() opts.on_select(opts.items[1]) end
            if not patient then return answer() end
            vim.api.nvim_create_autocmd("ModeChanged", { pattern = "t:*", once = true, callback = vim.schedule_wrap(answer) })
          end, { buffer = buf })
          return { is_closed = function() return not vim.api.nvim_win_is_valid(win) end, close = function() end }
        end })
        local cfg = require("emojis.config").get().picker
        cfg.engine = "fzf-lua"
        require("emojis").insert()
        cfg.engine = "select"
        pick.unregister("foreign")
      end
      for lhs, open in pairs({
        ["<F2>"] = function() require("emojis").insert() end,
        ["<F3>"] = function() require("emojis").overlay("grid") end,
        ["<F4>"] = function() require("emojis").overlay("list") end,
        ["<F5>"] = function() _G.foreign("n") end,
        ["<F6>"] = function() _G.foreign("t") end,
        ["<F7>"] = function() _G.foreign("t", true) end,
      }) do
        vim.keymap.set({ "n", "i", "x" }, lhs, open)
      end
    ]],
    {}
  )
  local function mode()
    return rpc("nvim_get_mode").mode
  end
  -- a lib.nvim without `pick.serves` cannot be asked for an engine: no foreign picker with it
  local has_engines = type(require("lib.nvim.pick").serves) == "function"
  if not has_engines then
    print("n/a  a picker of another plugin, in a window and in a terminal: this lib.nvim has no pick.serves")
  end
  local menus = {
    ["<F2>"] = "picker",
    ["<F3>"] = "overlay grid",
    ["<F4>"] = "overlay list",
    ["<F5>"] = has_engines and "foreign picker" or nil,
    ["<F6>"] = has_engines and "terminal picker" or nil,
    ["<F7>"] = has_engines and "patient terminal picker" or nil,
  }
  for key, what in pairs(menus) do
    ---@param before string  what stands before the cursor
    ---@param after string  and behind it
    ---@param start "i"|"n"|"v"  from visual mode a menu goes back to normal mode
    ---@param answer string  the key that ends the menu
    ---@return string typed  the line after `X`, the glyph as `@`
    local function run(before, after, start, answer)
      rpc("nvim_command", "enew!")
      rpc("nvim_buf_set_lines", 0, 0, -1, false, { before .. after })
      if start == "i" then
        rpc("nvim_input", after == "" and "A" or "i")
        wait(function()
          return mode() == "i"
        end)
      end
      rpc("nvim_win_set_cursor", 0, { 1, #before })
      if start == "v" then
        rpc("nvim_input", "v")
        wait(function()
          return mode() == "v"
        end)
        start = "n"
      end
      rpc("nvim_input", key)
      wait(function()
        return #rpc("nvim_list_wins") > 1 and mode() == ((key == "<F6>" or key == "<F7>") and "t" or "n")
      end)
      rpc("nvim_input", answer)
      wait(function()
        return #rpc("nvim_list_wins") == 1 and (answer == "<Esc>" or line() ~= before .. after) and mode() == start
      end)
      eq(mode(), start, what .. ": " .. answer .. " goes back to mode " .. start)
      if mode() ~= "i" then
        return (line():gsub("✅", "@"))
      end
      rpc("nvim_input", "X")
      wait(function()
        return line():find("X", 1, true) ~= nil
      end)
      local got = line():gsub("✅", "@")
      rpc("nvim_input", "<Esc>")
      wait(function()
        return mode() == "n"
      end)
      return got
    end
    for _, text in ipairs({ { "abc", "" }, { "ab", "cd" }, { "", "" }, { "", "ab" }, { "ä漢", "字ö" }, { "x漢字", "" } }) do
      local before, after = text[1], text[2]
      local at = ("%s: at %s|%s"):format(what, before, after)
      eq(run(before, after, "i", "<CR>"), before .. "@X" .. after, at .. ", typing goes on behind the emoji")
      eq(run(before, after, "i", "<Esc>"), before .. "X" .. after, at .. ", after a cancel where it was")
    end
    eq(run("ab", "cd", "n", "<CR>"), "ab@cd", what .. ": from normal mode the emoji goes to the cursor")
    eq(run("ä漢", "字ö", "n", "<CR>"), "ä漢@字ö", what .. ": ... also between characters of several bytes")
    eq(run("ab", "cd", "n", "<Esc>"), "abcd", what .. ": from normal mode a cancel changes nothing")
    eq(run("ab", "cd", "v", "<CR>"), "ab@cd", what .. ": from visual mode the emoji goes to the cursor, nothing is replaced")
    eq(run("ä漢", "字ö", "v", "<CR>"), "ä漢@字ö", what .. ": ... also between characters of several bytes")
    eq(run("ab", "cd", "v", "<Esc>"), "abcd", what .. ": from visual mode a cancel changes nothing")
  end

  -- `<C-o>` is normal mode for one command, out of insert mode: typing goes on afterwards, also behind the last
  -- character, where that command has the cursor one character back
  for _, case in ipairs({ { "abc", "" }, { "ab", "cd" }, { "ä漢", "" }, { "", "" } }) do
    local before, after = case[1], case[2]
    for answer, glyph in pairs({ ["<CR>"] = "@", ["<Esc>"] = "" }) do
      rpc("nvim_command", "enew!")
      rpc("nvim_buf_set_lines", 0, 0, -1, false, { before .. after })
      rpc("nvim_input", after == "" and "A" or "i")
      wait(function()
        return mode() == "i"
      end)
      rpc("nvim_win_set_cursor", 0, { 1, #before })
      rpc("nvim_input", "<C-o>:Emojis insert<CR>")
      wait(function()
        return #rpc("nvim_list_wins") > 1 and mode() == "n"
      end)
      rpc("nvim_input", answer)
      wait(function()
        return #rpc("nvim_list_wins") == 1 and mode() == "i"
      end)
      local at = ("<C-o>:Emojis insert at %s|%s, %s"):format(before, after, answer)
      eq(mode(), "i", at .. ": insert mode goes on")
      rpc("nvim_input", "X")
      wait(function()
        return line():find("X", 1, true) ~= nil
      end)
      eq((line():gsub("✅", "@")), before .. glyph .. "X" .. after, at)
      rpc("nvim_input", "<Esc>")
      wait(function()
        return mode() == "n"
      end)
    end
  end

  -- the indent of a line nothing was typed in yet is kept
  for answer, want in pairs({ ["<CR>"] = "    ✅X", ["<Esc>"] = "    X" }) do
    rpc("nvim_command", "enew! | setlocal autoindent")
    rpc("nvim_buf_set_lines", 0, 0, -1, false, { "    a" })
    rpc("nvim_input", "o<F3>")
    wait(function()
      return #rpc("nvim_list_wins") > 1 and mode() == "n"
    end)
    rpc("nvim_input", answer)
    wait(function()
      return #rpc("nvim_list_wins") == 1 and mode() == "i"
    end)
    rpc("nvim_input", "X")
    wait(function()
      return rpc("nvim_buf_get_lines", 0, 1, 2, false)[1]:find("X", 1, true) ~= nil
    end)
    eq(rpc("nvim_buf_get_lines", 0, 1, 2, false)[1], want, "overlay grid: " .. answer .. " keeps the indent")
    rpc("nvim_input", "<Esc>")
    wait(function()
      return mode() == "n"
    end)
  end

  -- the text changes while the menu is open: the glyph and the typing go where the menu was opened, however far that has
  -- moved, and nowhere when that line is gone
  local GREW, ABOVE = { 0, 0, 0, 0, { "__" } }, { 0, 0, 0, 0, { "new", "" } }
  local GONE = { 0, 0, 1, 0, { "" } }
  local changes = {
    { "the line grew", { "ab" }, GREW, "<CR>", "__a@Xb" },
    { "the line grew", { "ab" }, GREW, "<Esc>", "__aXb" },
    { "a line came above", { "ab" }, ABOVE, "<CR>", "new|a@Xb" },
    { "a line came above", { "ab" }, ABOVE, "<Esc>", "new|aXb" },
    -- the line behind it stands there now, with the same text
    { "the line is gone", { "ab", "ab" }, GONE, "<CR>", "ab" },
    { "the line is gone", { "ab", "ab" }, GONE, "<Esc>", "ab" },
  }
  for key, what in pairs(menus) do
    for _, case in ipairs(changes) do
      local why, lines, change, answer, want = unpack(case)
      local buf
      local function text()
        return (table.concat(rpc("nvim_buf_get_lines", buf, 0, -1, false), "|"):gsub("✅", "@"))
      end
      rpc("nvim_command", "enew!")
      buf = rpc("nvim_get_current_buf")
      rpc("nvim_buf_set_lines", buf, 0, -1, false, lines)
      rpc("nvim_input", "i")
      wait(function()
        return mode() == "i"
      end)
      rpc("nvim_win_set_cursor", 0, { 1, 1 })
      rpc("nvim_input", key)
      wait(function()
        return #rpc("nvim_list_wins") > 1 and mode() == ((key == "<F6>" or key == "<F7>") and "t" or "n")
      end)
      rpc("nvim_buf_set_text", buf, unpack(change))
      rpc("nvim_input", answer)
      local typed = want:find("X", 1, true) ~= nil
      local at = ("%s, %s, %s"):format(what, why, answer)
      wait(function()
        return #rpc("nvim_list_wins") == 1 and mode() == (typed and "i" or "n")
      end)
      if typed then
        rpc("nvim_input", "X")
        wait(function()
          return text():find("X", 1, true) ~= nil
        end)
      else
        -- time for an answer that comes late
        vim.wait(50)
        eq(mode(), "n", at .. ": no typing in a line of another text")
      end
      eq(text(), want, at)
      rpc("nvim_input", "<Esc>")
      wait(function()
        return mode() == "n"
      end)
    end
  end

  -- the menu ends while another window is current: coming back later does not start insert mode. A menu that answers
  -- before it closes its own window is not another window.
  rpc(
    "nvim_exec_lua",
    [[
      -- `finish(answer, first)`: the menu closes its window and answers, or answers `first`
      local function menu(answers)
        local win = vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true,
          { relative = "editor", row = 1, col = 1, width = 9, height = 3 })
        vim.cmd("stopinsert")
        _G.finish = function(answer, first)
          if first then answers[answer]() end
          vim.api.nvim_win_close(win, true)
          if not first then answers[answer]() end
        end
        return win
      end
      vim.keymap.set("i", "<F8>", function()
        local kit = require("ui.kit")
        local select = kit.select
        kit.select = function(o)
          menu({ pick = function() o.on_select(o.items[1], 1) end, cancel = o.on_cancel })
        end
        require("emojis").insert()
        kit.select = select
      end)
      vim.keymap.set("i", "<F9>", function()
        local pick = require("lib.nvim.pick")
        pick.register("foreign", { serves = function() return true end, list = function(o)
          local win = menu({ pick = function() o.on_select(o.items[1]) end, cancel = function() o.on_cancel() end })
          return { is_closed = function() return not vim.api.nvim_win_is_valid(win) end, close = function() end }
        end })
        local cfg = require("emojis.config").get().picker
        cfg.engine = "fzf-lua"
        require("emojis").insert()
        cfg.engine = "select"
        pick.unregister("foreign")
      end)
    ]],
    {}
  )
  for key, what in pairs({ ["<F8>"] = "a menu", ["<F9>"] = has_engines and "an engine" or nil }) do
    for _, case in ipairs({
      -- answer, before its window closes, the user is elsewhere, the line, typed as X
      { "cancel", false, true, "ab" },
      -- a list of an engine is closed when it answers: the glyph is refused elsewhere
      { "pick", false, true, key == "<F9>" and "ab" or "a@b" },
      { "cancel", true, false, "aXb" },
      { "cancel", false, false, "aXb" },
      { "pick", true, false, "a@Xb", key == "<F9>" },
      { "pick", false, false, "a@Xb" },
    }) do
      local answer, first, elsewhere, want, skip = unpack(case)
      if not skip then
        local at = ("%s, %s%s%s"):format(
          what,
          answer,
          first and ", told before its window closes" or "",
          elsewhere and ", in another window" or ""
        )
        rpc("nvim_command", "silent! only! | enew! | split | enew!")
        local home, buf = rpc("nvim_get_current_win"), rpc("nvim_get_current_buf")
        local other = rpc("nvim_eval", "win_getid(winnr('j'))")
        rpc("nvim_buf_set_lines", buf, 0, -1, false, { "ab" })
        rpc("nvim_input", "i")
        wait(function()
          return mode() == "i"
        end)
        rpc("nvim_win_set_cursor", 0, { 1, 1 })
        rpc("nvim_input", key)
        wait(function()
          return #rpc("nvim_list_wins") == 3 and mode() == "n"
        end)
        if elsewhere then
          rpc("nvim_set_current_win", other)
        end
        rpc("nvim_exec_lua", "_G.finish(...)", { answer, first })
        vim.wait(50)
        if elsewhere then
          eq(rpc("nvim_get_current_win"), other, at .. ": the focus stays")
          eq(mode(), "n", at .. ": in normal mode")
          rpc("nvim_set_current_win", home)
          vim.wait(50)
          eq(mode(), "n", at .. ": back later, still in normal mode")
        else
          eq(rpc("nvim_get_current_win"), home, at .. ": back in the window")
          eq(mode(), "i", at .. ": insert mode goes on")
          rpc("nvim_input", "X")
          wait(function()
            return rpc("nvim_buf_get_lines", buf, 0, 1, false)[1]:find("X", 1, true) ~= nil
          end)
        end
        eq((rpc("nvim_buf_get_lines", buf, 0, 1, false)[1]:gsub("✅", "@")), want, at)
        rpc("nvim_input", "<Esc>")
        wait(function()
          return mode() == "n"
        end)
      end
    end
  end

  vim.fn.jobstop(child)
end
