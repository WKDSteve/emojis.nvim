-- TESTS/frecency_spec.lua — the usage store behind the overlay's ordering.
--
-- overlay_spec.lua covers the ordering as the overlay sees it; this one covers
-- the store itself: where it lives, what it writes, the decay arithmetic, and
-- above all its degradation contract -- "a missing, unreadable, or corrupt
-- file degrades to 'no usage recorded yet' rather than erroring, because
-- losing a usage histogram must never break emoji insertion" (module doc).
--
-- Every case redirects the store into a temp file first. The temp path
-- TESTS/minimal_init.lua set is restored at the end, so whatever runs after
-- this one keeps writing there and never touches the developer's real history.

return function(H)
  local eq, ok = H.eq, H.ok
  local frecency = require("emojis.overlay.frecency")
  local config = require("emojis.config")

  config.setup({})

  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  local suite_path = frecency.path()
  local n = 0

  --- A fresh store file path (not created), and the store pointed at it.
  ---@param contents string|nil  written first, when given
  ---@return string path
  local function store_at(contents)
    n = n + 1
    local path = dir .. "/store" .. n .. ".json"
    if contents ~= nil then
      vim.fn.writefile({ contents }, path)
    end
    frecency.set_path(path)
    return path
  end

  local PICKS = { { "✅", "white_check_mark" }, { "🚀", "rocket" }, { "🔥", "fire" } }

  local function order_of(picks)
    local out = {}
    for i, entry in ipairs(frecency.sort(picks)) do
      out[i] = entry[1]
    end
    return table.concat(out)
  end

  -- ------------------------------------------------------------------- path
  -- The default location, on a module instance that minimal_init.lua has not redirected.
  do
    local real = package.loaded["emojis.overlay.frecency"]
    package.loaded["emojis.overlay.frecency"] = nil
    local fresh = require("emojis.overlay.frecency")
    local path = fresh.path()
    package.loaded["emojis.overlay.frecency"] = real

    ok(path:find(vim.fn.stdpath("data"), 1, true) == 1, "path: lives under stdpath('data')")
    ok(path:find("emojis.nvim", 1, true) ~= nil, "path: in the plugin's own directory")
    ok(path:match("frecency%.json$") ~= nil, "path: named frecency.json")
    eq(fresh.path(), path, "path: memoized")
  end

  -- ------------------------------------------------------------- persistence
  do
    local path = store_at(nil)
    eq(vim.fn.filereadable(path), 0, "record: no file before the first use")

    frecency.record("🚀")
    frecency.record("🚀")
    frecency.record("🔥")
    eq(vim.fn.filereadable(path), 1, "record: the store is written on the first use")

    local decoded = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
    eq(decoded["🚀"].count, 2, "record: repeated use increments the count")
    eq(decoded["🔥"].count, 1, "record: a second glyph gets its own entry")
    ok(decoded["🚀"].last >= os.time() - 60, "record: the timestamp is now")

    -- A new session reads it back: set_path drops the in-memory store, so the
    -- ordering below can only come from the file.
    frecency.set_path(path)
    eq(order_of(PICKS), "🚀🔥✅", "load: the store is read back from disk")
  end

  -- Nothing is recorded for a glyph that is not one.
  do
    local path = store_at(nil)
    frecency.record("")
    ---@diagnostic disable-next-line: param-type-mismatch
    frecency.record(nil)
    ---@diagnostic disable-next-line: param-type-mismatch
    frecency.record(42)
    eq(vim.fn.filereadable(path), 0, "record: a non-glyph is not recorded, and writes no file")
  end

  -- Opting out of frecency opts out of the disk write, too: a user who turns
  -- the feature off should not find a usage file in their data directory.
  do
    local path = store_at(nil)
    config.setup({ overlay = { frecency = false }, picker = { frecency = false } })
    frecency.record("🚀")
    eq(vim.fn.filereadable(path), 0, "record: both frecency options off writes nothing")
    config.setup({})
  end

  -- Either consumer keeps the recording on: the picker orders by it even when
  -- the overlay does not.
  do
    local path = store_at(nil)
    config.setup({ overlay = { frecency = false } })
    frecency.record("🚀")
    eq(vim.fn.filereadable(path), 1, "record: picker.frecency alone still records")
    config.setup({ picker = { frecency = false } })
    frecency.record("🔥")
    frecency.record("🔥")
    eq(order_of(PICKS), "🔥🚀✅", "record: overlay.frecency alone still records")
    config.setup({})
  end

  -- A weight scales one use: a lookup (0.5) ranks below an insertion (1).
  do
    store_at(nil)
    frecency.record("🔥", 0.5)
    frecency.record("🚀")
    eq(order_of(PICKS), "🚀🔥✅", "record: a lighter weight ranks below a full use")
    frecency.record("🔥", 0)
    eq(order_of(PICKS), "🔥🚀✅", "record: a non-positive weight counts as one full use")
  end

  -- With and without VS16 are one glyph: their uses add up, and used() lists
  -- the spelling recorded most, once.
  do
    store_at(nil)
    local warn, bare = "⚠️", "⚠"
    frecency.record(bare)
    frecency.record(warn)
    frecency.record(warn)
    frecency.record("🚀")
    frecency.record("🚀")
    local picks = { { "🚀", "rocket" }, { warn, "warning" } }
    eq(frecency.sort(picks)[1][1], warn, "key: both spellings count for the catalog's one")
    local used = frecency.used()
    eq(#used, 2, "used: one entry per glyph, not per spelling")
    eq(used[1], warn, "used: best score first, in the spelling recorded most")
    eq(frecency.key(warn), bare, "key: VS16 is stripped")
  end

  -- ------------------------------------------------------- degraded stores
  do
    store_at(nil) -- missing file
    eq(order_of(PICKS), "✅🚀🔥", "load: a missing store leaves the curated order")

    store_at("")
    eq(order_of(PICKS), "✅🚀🔥", "load: an empty store leaves the curated order")

    store_at("{ this is not json")
    eq(order_of(PICKS), "✅🚀🔥", "load: a corrupt store degrades instead of raising")

    store_at("[1, 2, 3]")
    eq(order_of(PICKS), "✅🚀🔥", "load: JSON that is not an object degrades too")

    -- Entry-level validation: only well-formed entries survive, so a
    -- hand-edited file cannot poison the scoring with nil arithmetic later.
    store_at('{"🚀": {"count": "many"}, "🔥": "nonsense", "⭐": {"count": 3, "last": 0}}')
    eq(order_of(PICKS), "✅🚀🔥", "load: malformed entries are dropped")
    eq(order_of({ { "⭐", "star" }, { "✅", "white_check_mark" } }), "⭐✅", "load: the well-formed entry survives")

    -- A missing `last` is accepted as "epoch", not as nil.
    store_at('{"🔥": {"count": 4}}')
    eq(order_of(PICKS), "🔥✅🚀", "load: an entry without a timestamp still scores")
  end

  -- -------------------------------------------------------------- scoring
  do
    local now = os.time()
    local day = 86400

    -- Count with exponential recency decay: three uses last year rank below
    -- one use today ...
    store_at(('{"🚀": {"count": 3, "last": %d}, "🔥": {"count": 1, "last": %d}}'):format(now - 365 * day, now))
    eq(order_of(PICKS), "🔥🚀✅", "score: a stale favourite decays below a fresh pick")

    -- ... but a long-standing favourite is not displaced by a single
    -- accidental pick (10 uses two weeks ago still outrank one use today).
    store_at(('{"🚀": {"count": 10, "last": %d}, "🔥": {"count": 1, "last": %d}}'):format(now - 14 * day, now))
    eq(order_of(PICKS), "🚀🔥✅", "score: recency does not erase a real favourite")

    -- Ties keep the curated order, which is what stops the grid from
    -- reshuffling under the cursor frame to frame.
    store_at(('{"🚀": {"count": 2, "last": %d}, "🔥": {"count": 2, "last": %d}}'):format(now, now))
    eq(order_of(PICKS), "🚀🔥✅", "score: equal scores fall back to the curated order")

    -- A timestamp in the future must not score above one from now (the age is
    -- clamped at 0 rather than inverting the decay).
    store_at(('{"🚀": {"count": 1, "last": %d}, "🔥": {"count": 1, "last": %d}}'):format(now + 10 * day, now))
    eq(order_of(PICKS), "🚀🔥✅", "score: a future timestamp does not out-score the present")
  end

  -- sort() only ever reorders: never adds, never drops, never mutates.
  do
    store_at('{"🔥": {"count": 5}}')
    local input = { { "✅", "white_check_mark" }, { "🚀", "rocket" }, { "🔥", "fire" } }
    local sorted = frecency.sort(input)
    eq(#sorted, 3, "sort: the entry count is preserved")
    eq(input[1][1], "✅", "sort: the input list is not reordered in place")
    eq(sorted[1], input[3], "sort: the entries themselves are passed through, not copied")
    eq(#frecency.sort({}), 0, "sort: an empty pick list stays empty")
  end

  -- --------------------------------------------------------------- reset
  do
    local path = store_at(nil)
    frecency.record("🚀")
    eq(order_of(PICKS), "🚀✅🔥", "reset: usage is recorded before the reset")
    frecency.reset()
    eq(order_of(PICKS), "✅🚀🔥", "reset: the in-memory store is cleared")
    eq(vim.json.decode(table.concat(vim.fn.readfile(path), "\n")) ~= nil, true, "reset: the cleared store is persisted")
    frecency.set_path(path)
    eq(order_of(PICKS), "✅🚀🔥", "reset: and stays cleared when read back")
  end

  -- --------------------------------------------- regression: unwritable store
  -- `save()` used to call `vim.fn.mkdir(parent, "p")` outside any pcall. When
  -- the parent cannot be created -- classically because the path already
  -- exists as a FILE -- that raised a raw E739 straight out of
  -- `frecency.record`, and therefore out of `core.insert.at_cursor`, i.e. out
  -- of every emoji insertion. Exactly what the module's own doc rules out:
  -- "losing a usage histogram must never break emoji insertion".
  do
    local blocker = dir .. "/blocker"
    vim.fn.writefile({ "not a directory" }, blocker)
    frecency.set_path(blocker .. "/nested/frecency.json")

    local recorded_ok = pcall(frecency.record, "🚀")
    eq(recorded_ok, true, "an unwritable store degrades instead of raising")

    -- And insertion itself stays unaffected.
    local buf = H.scratch()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "" })
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    local inserted_ok = pcall(require("emojis.core.insert").at_cursor, "🚀")
    eq(inserted_ok, true, "so an unwritable store no longer breaks emoji insertion")
    eq(vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1], "🚀", "and the glyph is in the buffer")
  end

  -- ------------------------------------------------------------ two editors
  do
    local path = store_at(nil)
    frecency.record("🚀")
    -- another Neovim records in between
    local other = vim.json.encode({ ["🚀"] = { count = 5, last = os.time() }, ["🔥"] = { count = 9, last = os.time() } })
    vim.fn.writefile({ other }, path)
    frecency.record("🚀")
    local store = vim.json.decode(table.concat(vim.fn.readfile(path)))
    eq(store["🔥"] and store["🔥"].count, 9, "record: the usage of another Neovim stays")
    eq(store["🚀"].count, 6, "record: and this one counts on from it")
  end

  -- a disk that is full must not take the usage recorded so far with it
  do
    local path = store_at(vim.json.encode({ ["🔥"] = { count = 9, last = 1 } }))
    local before = table.concat(vim.fn.readfile(path))
    local uv = vim.uv or vim.loop
    local real = uv.fs_write
    uv.fs_write = function()
      return nil, "ENOSPC: no space left on device", "ENOSPC"
    end
    pcall(frecency.record, "🚀")
    uv.fs_write = real
    eq(table.concat(vim.fn.readfile(path)), before, "save: a full disk leaves the file as it was")
    eq(#vim.fn.glob(path .. ".*", false, true), 0, "save: and nothing beside it")
  end

  -- ------------------------------------------------------ a broken store
  do
    local warned = {}
    local real_notify = package.loaded["emojis.util.notify"]
    package.loaded["emojis.util.notify"] = {
      info = function() end,
      error = function() end,
      warn = function(msg)
        warned[#warned + 1] = msg
      end,
    }
    local function bytes(path)
      local fd = assert(io.open(path, "rb"))
      local text = fd:read("*a")
      fd:close()
      return text
    end
    local function put(path, text)
      local fd = assert(io.open(path, "wb"))
      fd:write(text)
      fd:close()
    end

    -- two broken versions, one after the other: both survive
    local path = store_at(nil)
    put(path, "{ first")
    frecency.record("🚀")
    put(path, "{ second")
    frecency.record("🚀")
    eq(bytes(path .. ".corrupt"), "{ first", "broken: the first version is kept")
    eq(bytes(path .. ".corrupt.2"), "{ second", "broken: and so is the second")
    eq(vim.json.decode(bytes(path))["🚀"].count, 2, "broken: the usage of this session is saved")
    eq(#warned, 2, "broken: each copy is told")
    ok(warned[2]:find(path .. ".corrupt.2", 1, true) ~= nil, "broken: with the file that holds it")

    -- an entry the loader drops would be gone with the next write
    path = store_at(nil)
    local partly = '{"🔥": "nonsense", "⭐": {"count": 3, "last": 0}}'
    put(path, partly)
    frecency.record("⭐")
    eq(bytes(path .. ".corrupt"), partly, "broken: a store with a malformed entry is kept, too")
    eq(vim.json.decode(bytes(path))["⭐"].count, 4, "broken: its good entries go on")

    -- reset() replaces the file as well
    path = store_at(nil)
    put(path, "{ before the reset")
    frecency.reset()
    eq(bytes(path .. ".corrupt"), "{ before the reset", "reset: a broken store is kept")

    -- no copy, no write; told once
    local real_quarantine = package.loaded["lib.nvim.fs.quarantine"]
    package.loaded["lib.nvim.fs.quarantine"] = function(p)
      return p .. ".corrupt", false, "ENOSPC"
    end
    path = store_at(nil)
    put(path, "{ no room for a copy")
    warned = {}
    frecency.record("🚀")
    frecency.record("🚀")
    eq(bytes(path), "{ no room for a copy", "broken: without a copy the file stays")
    eq(#warned, 1, "broken: the refusal is told once")
    eq(order_of(PICKS), "🚀✅🔥", "broken: the usage still counts in this session")

    -- also beside entries of the file that are good
    path = store_at(nil)
    put(path, ('{"✅": 1, "🔥": {"count": 2, "last": %d}}'):format(os.time()))
    for _ = 1, 3 do
      frecency.record("🚀")
    end
    package.loaded["lib.nvim.fs.quarantine"] = real_quarantine
    eq(order_of(PICKS), "🚀🔥✅", "broken: three uses in this session outrank two in the file")

    -- a file that cannot be read is not a missing one
    path = store_at(nil)
    local good = '{"🔥": {"count": 9, "last": 1}}'
    put(path, good)
    warned = {}
    -- the module takes its reader when it is loaded
    local real_read = package.loaded["lib.nvim.fs.read"]
    local real_module = package.loaded["emojis.overlay.frecency"]
    package.loaded["lib.nvim.fs.read"] = function()
      return nil, "open failed: Permission denied"
    end
    package.loaded["emojis.overlay.frecency"] = nil
    local denied = require("emojis.overlay.frecency")
    package.loaded["lib.nvim.fs.read"] = real_read
    package.loaded["emojis.overlay.frecency"] = real_module
    denied.set_path(path)
    local recorded = pcall(function()
      denied.record("🚀")
      denied.record("🚀")
    end)
    package.loaded["emojis.util.notify"] = real_notify
    ok(recorded, "unreadable: recording does not raise")
    eq(bytes(path), good, "unreadable: the file stays as it is")
    eq(#warned, 1, "unreadable: which is told once")
  end

  frecency.set_path(suite_path)
  frecency.reset()
  vim.fn.delete(dir, "rf")
end
