-- TESTS/picker_engine_spec.lua — insert picker: engine selection.
--
-- picker_spec.lua covers the two `vim.ui.select` fallbacks. Here
-- `lib.nvim.pick` answers through its own stand-in, which is told what engines
-- are there: which one is asked for, what it is handed, and what happens with
-- the pick. The engines themselves are in the sheets emojis.telescope and
-- emojis.fzf.
---@diagnostic disable: duplicate-set-field

return function(H)
  local eq, ok = H.eq, H.ok
  local pick = require("lib.nvim.pick")
  local picker = require("emojis.picker")
  local config = require("emojis.config")

  local PICKS = { { "🚀", "rocket" }, { "🔥", "fire", "feuer brand" } }

  --- The picks in their own order: ranked by use, two glyphs inserted equally often swap places as soon as the second
  --- of the clock changes between them.
  ---@param engine string
  local function use_engine(engine)
    config.setup({ picks = PICKS, picker = { engine = engine, frecency = false } })
  end

  --- A scratch buffer with the cursor between "a" and "b", so an insertion is
  --- visible as an exact resulting line.
  local function target()
    local buf = H.scratch()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "ab" })
    vim.api.nvim_win_set_cursor(0, { 1, 1 })
    return buf
  end

  local function line_of(buf)
    return vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1]
  end

  --- `picker.insert()` with a `vim.ui.select` that answers with item `idx`.
  ---@param idx integer
  ---@param insert? fun()
  ---@return integer|nil offered  how many items it was shown, nil when it was not asked
  local function insert_with_select(idx, insert)
    local real, offered = vim.ui.select, nil
    vim.ui.select = function(items, _, on_choice)
      offered = #items
      on_choice(items[idx], idx)
    end
    local fine, err = pcall(insert or picker.insert)
    vim.ui.select = real
    assert(fine, err)
    return offered
  end

  -- ------------------------------------------------------------- no picks
  do
    config.setup({})
    config.get().picks = {}
    local said = H.notices(function()
      picker.insert()
    end)
    eq(said.warn[1], "no emojis configured for the picker", "insert: an empty catalog is reported")
    config.setup({})
  end

  -- --------------------------------------------- a lib.nvim without pick.serves
  -- It would hand the engine's name on without knowing it.
  do
    local serves = pick.serves
    pick.serves = nil
    package.loaded["emojis.picker"] = nil
    local fresh = require("emojis.picker")
    use_engine("auto")

    local buf = target()
    local offered
    local said = H.notices(function()
      offered = insert_with_select(2, fresh.insert)
    end)
    eq(offered, 2, "old lib.nvim: vim.ui.select gets the picks")
    eq(line_of(buf), "a🔥b", "old lib.nvim: and its choice is inserted")
    eq(#said.warn, 0, "old lib.nvim: not a word when neither telescope nor fzf-lua is there")

    package.loaded["fzf-lua"] = {}
    said = H.notices(function()
      insert_with_select(1, fresh.insert)
      insert_with_select(1, fresh.insert)
    end)
    package.loaded["fzf-lua"] = nil
    eq(#said.warn, 1, "old lib.nvim: one message, however often the picker opens")
    ok(said.warn[1]:find("lib.nvim.pick.serves, update lib.nvim", 1, true), "old lib.nvim: it says what is missing")

    use_engine("select")
    package.loaded["emojis.picker"] = nil
    fresh = require("emojis.picker")
    package.loaded["fzf-lua"] = {}
    said = H.notices(function()
      insert_with_select(1, fresh.insert)
    end)
    package.loaded["fzf-lua"] = nil
    eq(#said.warn, 0, 'old lib.nvim: engine "select" needs nothing of it')

    pick.serves = serves
    package.loaded["emojis.picker"] = picker
  end

  -- an engine cannot be asked for with an older lib.nvim: the rest needs it
  if type(pick.serves) ~= "function" then
    print("n/a  the engines of the picker: this lib.nvim has no pick.serves")
    config.setup({})
    return
  end

  --- Run `fn` with the stand-in, which has the engines of `state` (lib.nvim's names).
  ---@param state table<string, boolean|string>
  ---@param fn fun(fake: Lib.Pick.Fake)
  local function with_engines(state, fn)
    local fake = pick.testing.fake()
    fake:engines(state)
    local fine, err = pcall(fn, fake)
    fake:restore()
    assert(fine, err)
  end
  local BOTH = { telescope = true, ["fzf-lua"] = true }
  local NONE = { telescope = "not installed", ["fzf-lua"] = "not installed" }

  -- ------------------------------------------------------------- telescope
  with_engines(BOTH, function(fake)
    use_engine("telescope")
    local buf = target()
    picker.insert()
    eq(#fake.calls, 1, "telescope: one list")
    local opts = fake.calls[1].opts
    eq(fake.calls[1].op, "list", "telescope: ... of lib.nvim.pick")
    eq(opts.engine, "telescope", "telescope: on this engine")
    eq(#opts.items, 2, "telescope: gets the configured picks")
    eq(opts.title, "Insert emoji", "telescope: titled")
    eq(opts.marks, false, "telescope: one glyph, no marks")
    eq(opts.format(PICKS[1])[1][1], "🚀  rocket", "telescope: a row shows glyph + label")
    eq(opts.text(PICKS[1]), "rocket", "telescope: matched by label, so typing the name finds it")
    eq(opts.text(PICKS[2]), "fire feuer brand", "telescope: ... and by the search terms")
    eq(line_of(buf), "ab", "telescope: nothing is inserted by opening it")
    fake:pick(opts.items[1])
    eq(line_of(buf), "a🚀b", "telescope: the selected glyph lands at the cursor")
  end)

  with_engines(BOTH, function(fake)
    use_engine("telescope")
    local buf = target()
    picker.insert()
    fake:cancel()
    eq(line_of(buf), "ab", "telescope: a dismissed list inserts nothing")
  end)

  -- ---------------------------------------------------------------- fzf-lua
  with_engines(BOTH, function(fake)
    use_engine("fzf-lua")
    local buf = target()
    picker.insert()
    eq(fake.calls[1].opts.engine, "fzf-lua", "fzf-lua: on this engine, telescope or not")
    eq(fake.calls[1].opts.format(PICKS[2])[1][1], "🔥  fire  · feuer brand", "fzf-lua: shows glyph, label and terms")
    fake:pick(PICKS[2])
    eq(line_of(buf), "a🔥b", "fzf-lua: the glyph is inserted")
  end)

  -- ------------------------------------------------------------------ auto
  with_engines(BOTH, function(fake)
    use_engine("auto")
    picker.insert()
    eq(fake.calls[1].opts.engine, "telescope", "auto: telescope wins when both are installed")
    eq(#fake.calls, 1, "auto: fzf-lua is not consulted")
  end)

  with_engines({ telescope = "not installed", ["fzf-lua"] = true }, function(fake)
    use_engine("auto")
    local buf = target()
    picker.insert()
    eq(fake.calls[1].opts.engine, "fzf-lua", "auto: falls through to fzf-lua without telescope")
    fake:pick(PICKS[2])
    eq(line_of(buf), "a🔥b", "auto: ... and inserts through it")
  end)

  with_engines(NONE, function(fake)
    use_engine("auto")
    local buf = target()
    eq(insert_with_select(1), 2, "auto: vim.ui.select without either, snacks or not")
    eq(#fake.calls, 0, "auto: no list then")
    eq(line_of(buf), "a🚀b", "auto: ... and inserts through it")
  end)

  -- -------------------------------------------------- explicit engine misses
  -- `engine = "select"` must not reach an installed backend ...
  with_engines(BOTH, function(fake)
    use_engine("select")
    local buf = target()
    eq(insert_with_select(1), 2, "select: the fallback gets the configured picks")
    eq(#fake.calls, 0, "select: an installed telescope is deliberately skipped")
    eq(line_of(buf), "a🚀b", "select: inserted through vim.ui.select")
  end)

  -- ... and an engine that is named but not installed degrades to the
  -- fallback rather than doing nothing, or taking the other one.
  for engine, other in pairs({ telescope = "fzf-lua", ["fzf-lua"] = "telescope" }) do
    with_engines({ [engine] = "not installed", [other] = true }, function(fake)
      use_engine(engine)
      local buf = target()
      insert_with_select(2)
      eq(line_of(buf), "a🔥b", engine .. " requested but missing: falls back to vim.ui.select")
      eq(#fake.calls, 0, engine .. " requested but missing: " .. other .. " does not stand in")
    end)
  end

  -- ------------------------------------------------- the engine does not open
  do
    pick.register("emojis-broken", {
      serves = function()
        return true
      end,
      list = function()
        error("no window", 0)
      end,
    })
    use_engine("telescope")
    local buf, offered = target(), nil
    local said = H.notices(function()
      offered = insert_with_select(1)
    end)
    pick.unregister("emojis-broken")
    ok((said.error[1] or ""):find("the picker did not open: ", 1, true), "an engine that fails while it opens is reported")
    ok((said.error[1] or ""):find("no window", 1, true), "... with its reason")
    eq(offered, nil, "... and nothing else opens over it")
    eq(line_of(buf), "ab", "... nor is anything inserted")
  end

  -- ----------------------------------------------------- the place is gone
  -- The pick comes later: by then something else can be where it was asked for.
  for what, leave in pairs({
    ["another buffer"] = function(buf)
      vim.bo[buf].bufhidden = "hide"
      H.scratch()
    end,
    ["another window"] = function()
      vim.cmd("new")
    end,
  }) do
    with_engines(BOTH, function(fake)
      use_engine("telescope")
      local buf = target()
      picker.insert()
      leave(buf)
      local now = vim.api.nvim_get_current_buf()
      local said = H.notices(function()
        fake:pick(PICKS[1])
      end)
      eq(line_of(buf), "ab", what .. ": nothing is inserted where it was asked for")
      eq(line_of(now), "", what .. ": nor here")
      eq(said.warn[1], "the place the glyph was picked for is gone, nothing inserted: 🚀", what .. ": a message names it")
      vim.cmd("silent! only")
    end)
  end

  -- ------------------------------------- the line changes behind the list
  with_engines(BOTH, function(fake)
    use_engine("telescope")
    local marks = vim.api.nvim_create_namespace("lib.nvim.buffer.hold")
    local buf = target()
    picker.insert()
    vim.api.nvim_buf_set_text(buf, 0, 0, 0, 0, { "__" })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    fake:pick(PICKS[1])
    eq(line_of(buf), "__a🚀b", "line changed: the glyph goes to the place it was asked for, not to its old column")

    buf = target()
    picker.insert()
    vim.api.nvim_buf_set_lines(buf, 0, 1, false, { "another line" })
    local said = H.notices(function()
      fake:pick(PICKS[1])
    end)
    eq(line_of(buf), "another line", "line replaced: nothing is inserted")
    eq(said.warn[1], "the place the glyph was picked for is gone, nothing inserted: 🚀", "line replaced: said")

    buf = target()
    picker.insert()
    fake:cancel()
    eq(#vim.api.nvim_buf_get_extmarks(buf, marks, 0, -1, {}), 0, "a cancel leaves no mark")
  end)

  -- -------------------------------------------------- not a buffer to write in
  for _, engine in ipairs({ "telescope", "select" }) do
    with_engines(BOTH, function(fake)
      use_engine(engine)
      vim.bo[target()].modifiable = false
      local offered
      local said = H.notices(function()
        offered = insert_with_select(1)
      end)
      eq(#fake.calls, 0, engine .. ", not modifiable: no list")
      eq(offered, nil, engine .. ", not modifiable: no menu")
      eq(#said.warn, 1, engine .. ", not modifiable: said once")
      eq(said.warn[1], "the buffer is not modifiable, no glyph can be inserted", engine .. ", not modifiable: said")
    end)
  end
  with_engines(BOTH, function(fake)
    use_engine("telescope")
    local buf = target()
    picker.insert()
    vim.bo[buf].modifiable = false
    local said = H.notices(function()
      fake:pick(PICKS[1])
    end)
    eq(said.warn[1], "the buffer is not modifiable, nothing inserted: 🚀", "not modifiable by now: said")
  end)

  config.setup({})
end
