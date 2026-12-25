-- TESTS/late_window_spec.lua — a menu stays open while another window is entered: the glyph goes where the menu was
-- opened, the focus stays, and nothing is inserted when that place is gone.
---@diagnostic disable: duplicate-set-field

return function(H)
  local eq, ok = H.eq, H.ok
  local api = vim.api
  local config = require("emojis.config")
  local kit = require("ui.kit")
  local home = api.nvim_get_current_win()
  local hidden, select, ui_select = vim.o.hidden, kit.select, vim.ui.select
  vim.o.hidden = true
  config.setup({
    picks = { { "✅", "check" } },
    picker = { engine = "select", frecency = false },
    overlay = { picks = { { "✅", "check" } }, frecency = false },
  })

  -- a menu as it is seen from here: the answer comes later
  local pick, cancel
  kit.select = function(o)
    pick = function()
      o.on_select(o.items[1], 1)
    end
    cancel = o.on_cancel
  end
  vim.ui.select = function(items, _, on_choice)
    pick = function()
      on_choice(items[1], 1)
    end
    cancel = function()
      on_choice(nil)
    end
  end

  local function feed(keys)
    api.nvim_feedkeys(vim.keycode(keys), "x", false)
  end

  local bufs, a, b = {}, nil, nil
  local function fresh()
    api.nvim_set_current_win(home)
    vim.cmd("silent! only!")
    a, b = { buf = api.nvim_create_buf(true, true) }, { buf = api.nvim_create_buf(true, true), win = home }
    vim.list_extend(bufs, { a.buf, b.buf })
    api.nvim_buf_set_lines(a.buf, 0, -1, false, { "a1", "a2", "a3" })
    api.nvim_buf_set_lines(b.buf, 0, -1, false, { "b1", "b2", "b3" })
    api.nvim_win_set_buf(home, b.buf)
    vim.cmd("split")
    a.win = api.nvim_get_current_win()
    api.nvim_win_set_buf(a.win, a.buf)
    api.nvim_win_set_cursor(a.win, { 2, 1 })
  end
  local function text(t)
    return table.concat(api.nvim_buf_get_lines(t.buf, 0, -1, false), "|")
  end
  local function marks()
    return #api.nvim_buf_get_extmarks(a.buf, api.nvim_create_namespace("lib.nvim.buffer.hold"), 0, -1, {})
  end

  local before_cursor = "a✅2"
  local ways = {
    picker = { ask = require("emojis").insert, want = before_cursor },
    ["overlay list"] = {
      ask = function()
        require("emojis").overlay("list")
      end,
      want = before_cursor,
    },
    -- the real float: left, entered again, answered
    ["overlay grid"] = {
      ask = function()
        require("emojis").overlay("grid")
        local float = api.nvim_get_current_win()
        pick = function()
          api.nvim_set_current_win(float)
          feed("<CR>")
        end
        cancel = function()
          api.nvim_set_current_win(float)
          feed("q")
        end
      end,
      want = before_cursor,
    },
    ["overlay hotkey"] = {
      ask = function()
        require("emojis").overlay("grid_keys")
        local float = api.nvim_get_current_win()
        pick = function()
          api.nvim_set_current_win(float)
          feed("a")
        end
        cancel = function()
          api.nvim_win_close(float, true)
        end
      end,
      want = before_cursor,
    },
    -- `p`-like: behind the character under the cursor
    ["unicode search!"] = {
      ask = function()
        require("emojis.unicode").search("U+2705", true)
      end,
      want = "a2✅",
    },
  }

  for what, way in pairs(ways) do
    ---@param before? fun()
    ---@return table said
    local function detour(before)
      fresh()
      local said = H.notices(function()
        way.ask()
        api.nvim_set_current_win(b.win)
        if before then
          before()
        end
        pick()
        vim.wait(1000, function()
          return not api.nvim_buf_is_valid(a.buf) or marks() == 0
        end, 5)
        vim.wait(20)
      end)
      eq(text(b), "b1|b2|b3", what .. ": the other buffer")
      eq(api.nvim_get_current_win(), b.win, what .. ": the focus stays")
      if api.nvim_buf_is_valid(a.buf) then
        eq(marks(), 0, what .. ": no mark is left")
      end
      return said
    end

    detour()
    eq(text(a), "a1|" .. way.want .. "|a3", what .. ": inserted where it was asked for")

    detour(function()
      api.nvim_buf_set_lines(a.buf, 0, 0, false, { "a0" })
      api.nvim_buf_set_text(a.buf, 2, 0, 2, 0, { "__" })
    end)
    eq(text(a), "a0|a1|__" .. way.want .. "|a3", what .. ": the place moves with the text")

    detour(function()
      api.nvim_win_close(a.win, true)
    end)
    eq(text(a), "a1|" .. way.want .. "|a3", what .. ": window closed, still in the buffer")

    for why, before in pairs({
      ["line deleted"] = function()
        api.nvim_buf_set_lines(a.buf, 1, 2, false, {})
      end,
      ["all replaced"] = function()
        api.nvim_buf_set_lines(a.buf, 0, -1, false, { "x", "y", "z" })
      end,
      ["not modifiable"] = function()
        vim.bo[a.buf].modifiable = false
      end,
      ["buffer closed"] = function()
        api.nvim_buf_delete(a.buf, { force = true })
      end,
    }) do
      local left
      local said = detour(function()
        before()
        left = api.nvim_buf_is_valid(a.buf) and text(a)
      end)
      eq(api.nvim_buf_is_valid(a.buf) and text(a), left, what .. ", " .. why .. ": nothing inserted")
      ok(
        said.warn[1] and said.warn[1]:find("nothing inserted: ✅", 1, true) ~= nil,
        what .. ", " .. why .. ": said, with the glyph"
      )
    end

    fresh()
    way.ask()
    ok(marks() > 0, what .. ": held")
    cancel()
    vim.wait(1000, function()
      return marks() == 0
    end, 5)
    eq(marks(), 0, what .. ": a cancel leaves no mark")
    eq(text(a), "a1|a2|a3", what .. ": and inserts nothing")
  end

  -- two menus at once: each answer goes where its own menu was opened, and to the insert mode it came from
  local insert = require("emojis.core.insert")
  local origin_of, at_cursor, came_from = insert.origin, insert.at_cursor, {}
  insert.origin = function()
    return { win = api.nvim_get_current_win() }
  end
  insert.at_cursor = function(glyph, origin, place)
    came_from[#came_from + 1] = origin.win
    return at_cursor(glyph, nil, place)
  end
  for what, ask in pairs({
    picker = require("emojis").insert,
    ["overlay list"] = function()
      require("emojis").overlay("list")
    end,
  }) do
    for _, first in ipairs({ true, false }) do
      local where = ("%s twice, the %s answered first"):format(what, first and "first" or "second")
      fresh()
      api.nvim_win_set_cursor(b.win, { 3, 0 })
      ask()
      local pick_a = pick
      api.nvim_set_current_win(b.win)
      ask()
      local pick_b = pick
      for _, answer in ipairs(first and { pick_a, pick_b } or { pick_b, pick_a }) do
        answer()
        vim.wait(30)
      end
      eq(came_from[1], first and a.win or b.win, where .. ": where it was called from")
      eq(came_from[2], first and b.win or a.win, where .. ": where the other one was called from")
      came_from = {}
      eq(text(a), "a1|a✅2|a3", where .. ": the first one's place")
      eq(text(b), "b1|b2|✅b3", where .. ": the second one's place")
    end
  end

  insert.origin, insert.at_cursor = origin_of, at_cursor

  -- the overlay asks before it opens, too
  for _, mode in ipairs({ "list", "grid" }) do
    fresh()
    vim.bo[a.buf].modifiable = false
    pick = nil
    local wins = #api.nvim_list_wins()
    local said = H.notices(function()
      require("emojis").overlay(mode)
    end)
    eq(pick, nil, mode .. ", not modifiable: no menu")
    eq(#api.nvim_list_wins(), wins, mode .. ", not modifiable: no window")
    eq(#said.warn, 1, mode .. ", not modifiable: said")
  end

  kit.select, vim.ui.select = select, ui_select
  api.nvim_set_current_win(home)
  vim.cmd("silent! only!")
  api.nvim_win_set_buf(home, api.nvim_create_buf(true, false))
  for _, buf in ipairs(bufs) do
    pcall(api.nvim_buf_delete, buf, { force = true })
  end
  vim.o.hidden = hidden
end
