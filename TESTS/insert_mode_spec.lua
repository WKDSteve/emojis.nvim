-- TESTS/insert_mode_spec.lua — picker and overlay opened from insert mode.
--
-- Leaving insert mode moves the cursor one character back, and only a Neovim that is typed into does that: the
-- keys go to a child with an attached UI.

return function(H)
  local eq = H.eq
  local child = vim.fn.jobstart(
    { vim.v.progpath, "--embed", "--headless", "-n", "-i", "NONE", "-u", "NONE", "--cmd", "set rtp+=" .. vim.o.rtp },
    { rpc = true }
  )
  local function rpc(...)
    return vim.rpcrequest(child, ...)
  end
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
  vim.fn.jobstop(child)
end
