---@module 'emojis.unicode'
--- `:Emojis unicode name|search|table|digraphs` -- the `chrisbra/unicode.vim`
--- replacement: `:UnicodeName`, `:UnicodeSearch`, `:UnicodeTable`,
--- `:Digraphs`. Dispatch target for `emojis.commands`' `unicode` action; see
--- that module for the `[unicode] [sub] [...]` argument shape.
---
--- The codepoint decode (`emojis.util.lib.utf8_decode`) and re-encode
--- (`emojis.core.patterns.encode`) this reuses were already emojis.nvim's
--- own UTF-8 machinery for the emoji tokenizer -- the "hard half" of
--- `:UnicodeName` the cross-feature report named. The name table
--- (`emojis.unicode.data`) and digraph list (`emojis.unicode.digraphs`) are
--- new: one fetched from the UCD once per machine, the other read straight
--- off Neovim's own `vim.fn.digraph_*`.

local notify = require("emojis.util.notify")
local patterns = require("emojis.core.patterns")
local data_mod = require("emojis.unicode.data")
local digraphs_mod = require("emojis.unicode.digraphs")

local M = {}

---The codepoint that starts at the cursor, nil past the end of the line. Read
---at the cursor's byte: `charidx` leaves composing characters (U+FE0F, accents)
---out of its count and `strcharpart` counts them, so an index from one handed
---to the other read a neighbour.
---@return string|nil
---@internal
local function char_under_cursor()
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2] -- 0-based byte col
  return line:match("^[^\128-\191][\128-\191]*", col + 1)
end

---The name emojis.nvim's own curated catalog has for `cp` (fast, needs no
---download), nil when it has none.
---@param cp integer
---@return string|nil
---@internal
local function curated_name(cp)
  local curated = require("emojis.config").get().names[cp]
  if not curated then
    return nil
  end
  -- ":white_check_mark:" -> "WHITE CHECK MARK", the Unicode-name shape,
  -- so a curated and a UCD-sourced result read the same way.
  return (curated:gsub("^:", ""):gsub(":$", ""):gsub("_", " "):upper())
end

---The name for `cp`, preferring the curated catalog over the full UCD table
---(only consulted -- and only downloaded -- when the curated table has
---nothing for this codepoint). Never waits: without cached UCD data this
---starts the background download and reports that as `err`.
---@param cp integer
---@return string|nil name, string|nil err  err is set only when the UCD
---        fallback was needed and failed; a curated hit never sets it
---@internal
local function resolve_name(cp)
  local curated = curated_name(cp)
  if curated then
    return curated
  end
  local data, err = data_mod.ensure()
  if not data then
    return nil, err
  end
  return data_mod.name_for(data, cp), nil
end

---Call `fn(name, err)` with the name of `cp`: at once for a curated or
---cached one, after the background download for the rest.
---@param cp integer
---@param fn fun(name: string|nil, err: string|nil)
---@return nil
---@internal
local function with_name(cp, fn)
  local curated = curated_name(cp)
  if curated then
    fn(curated)
    return
  end
  data_mod.load(function(data, err)
    if not data then
      fn(nil, err)
      return
    end
    fn(data_mod.name_for(data, cp))
  end)
end

---@class Emojis.Unicode.Info
---@field cp integer
---@field glyph string
---@field hex string    "U+00E9"
---@field dec string    "233"
---@field name string|nil
---@field name_err string|nil
---@field digraphs string[]
---@field html string    "&#xE9;"
---@field regex string   "\%u00E9" -- a Vim pattern matching this codepoint

---Everything about one codepoint, its name already resolved.
---@param cp integer
---@param name string|nil
---@param name_err string|nil
---@return Emojis.Unicode.Info
---@internal
local function build_info(cp, name, name_err)
  local glyph = patterns.encode(cp)
  return {
    cp = cp,
    glyph = glyph,
    hex = ("U+%04X"):format(cp),
    dec = tostring(cp),
    name = name,
    name_err = name_err,
    digraphs = digraphs_mod.for_char(glyph),
    html = ("&#x%X;"):format(cp),
    regex = ("\\%%u%04X"):format(cp),
  }
end

---Gather everything `:Emojis unicode name` reports about one codepoint.
---Never waits for the network: without cached UCD data, a name outside the
---curated catalog comes back as `name_err` ("still downloading") while the
---download runs in the background.
---@param cp integer
---@return Emojis.Unicode.Info
function M.info(cp)
  return build_info(cp, resolve_name(cp))
end

---`M.info`, handed to `fn` once the name is known -- after the background
---download when the UCD data is not cached yet.
---@param cp integer
---@param fn fun(info: Emojis.Unicode.Info)
---@return nil
---@internal
local function with_info(cp, fn)
  with_name(cp, function(name, err)
    fn(build_info(cp, name, err))
  end)
end

---@type table<string, fun(info: Emojis.Unicode.Info): string>
local REGISTER_TYPES = {
  value = function(info)
    return info.dec
  end,
  hex = function(info)
    return info.hex
  end,
  name = function(info)
    return info.name or ""
  end,
  html = function(info)
    return info.html
  end,
  regex = function(info)
    return info.regex
  end,
  digraph = function(info)
    return info.digraphs[1] or ""
  end,
}

---@type number  Weight of a use that only looked a glyph up (see emojis.overlay.frecency).
local LOOKUP_WEIGHT = 0.5

---Count `glyph` as a use for the insert picker's ordering -- but only a glyph
---that belongs in an emoji picker: an emoji, or a character of the catalog
---(`names`, e.g. the text arrows). Looking up a `ß` or an `é` must not put it
---on top of the emoji list.
---@param glyph string
---@param cp integer
---@param weight? number
---@return nil
---@internal
local function record_use(glyph, cp, weight)
  local names = require("emojis.config").get().names
  if patterns.match_at(glyph, 1) or (type(names) == "table" and names[cp] ~= nil) then
    require("emojis.overlay.frecency").record(glyph, weight)
  end
end

---Report one character the way `:Emojis unicode name` does, optionally
---saving one representation (`reg_type`, default "name") into `reg`.
---@param info Emojis.Unicode.Info
---@param reg string|nil
---@param reg_type string|nil
---@return nil
---@internal
local function report(info, reg, reg_type)
  local msg = ("%s  %s  %s"):format(info.hex, info.glyph, info.name or "(name unknown)")
  if info.name_err then
    msg = msg .. ("  [name lookup unavailable: %s]"):format(info.name_err)
  end
  if #info.digraphs > 0 then
    msg = msg .. ("\ndigraph: %s"):format(table.concat(info.digraphs, ", "))
  end
  notify.info(msg)

  if reg and reg ~= "" then
    -- `vim.fn.setreg` only ever looks at `reg`'s first byte and raises E354
    -- ("Invalid register name"), uncaught, for anything outside its own
    -- accepted set -- so a plausible typo like `:Emojis unicode name %` or
    -- `... name .` (both read naturally as "this buffer"/"repeat", not as a
    -- register) crashes the whole command instead of reporting a clean
    -- error. Checked here, before the call, the same "degrade instead of
    -- crash" shape as ERR-22's config-scalar guards.
    if not reg:sub(1, 1):match('^[%w"%-_*+/=@]$') then
      notify.error(("invalid register name %q"):format(reg))
      return
    end

    -- The "=" register evaluates whatever was last written to it as live
    -- Vimscript the next time anything reads @= (<C-r>=, "=p, :put =, or any
    -- unrelated plugin calling getreg("=")) -- no keystroke or paste needed.
    -- `info.name` can come from the downloaded/cached UCD data (data.lua),
    -- which this plugin does not otherwise trust as anything other than
    -- display text, so it must never reach the expression register.
    if reg == "=" then
      notify.error('refusing to save into the "=" register (it evaluates its contents as Vimscript on read)')
      return
    end
    local getter = REGISTER_TYPES[(reg_type or "name"):lower()]
    if not getter then
      notify.error(("unknown register type %q. Valid: %s"):format(reg_type, table.concat(vim.tbl_keys(REGISTER_TYPES), ", ")))
      return
    end
    vim.fn.setreg(reg, getter(info))
    notify.info(("saved to register %q"):format(reg))
  end
end

---`:Emojis unicode name [reg [type]]` -- report the character under the
---cursor, optionally saving one representation (`type`, default "name")
---into register `reg`. A name that needs the UCD data while it is not
---cached yet is reported once the background download has finished; the
---editor stays usable meanwhile.
---@param reg string|nil  a register name ("a".."z", '"', etc.)
---@param reg_type string|nil  one of REGISTER_TYPES' keys
---@return nil
function M.name_at_cursor(reg, reg_type)
  local ch = char_under_cursor()
  if not ch then
    notify.info("no character under the cursor")
    return
  end

  local cp = require("emojis.util.lib").utf8_decode(ch, 1)
  if not cp then
    notify.error("could not decode the character under the cursor")
    return
  end

  -- Looking a glyph up is a weaker signal than inserting it: half a use for the picker's ordering.
  record_use(ch, cp, LOOKUP_WEIGHT)
  with_info(cp, function(info)
    report(info, reg, reg_type)
  end)
end

local match, open_table

---Case-insensitive substring match over the UCD name table plus emojis.nvim's
---own curated catalog. A `U+xxxx` / `0xNNNN` / plain decimal query looks up
---that one codepoint instead of scanning names. `done(results)` runs at once
---when the UCD data is cached (or not needed), else after the background
---download.
---@param query string
---@param done fun(results: Emojis.Unicode.Info[]|nil)  nil when it was refused, which is reported here
---@return nil
---@internal
local function find(query, done)
  local hex = query:match("^[uU]%+(%x+)$") or query:match("^0[xX](%x+)$")
  local cp_query = hex and tonumber(hex, 16) or (query:match("^%d+$") and tonumber(query))
  if cp_query then
    if cp_query > 0x10FFFF then
      notify.error(("%s is no Unicode code point (the last one is U+10FFFF)"):format(query))
      done(nil)
      return
    end
    with_info(cp_query, function(info)
      done({ info })
    end)
    return
  end

  data_mod.load(function(data, err)
    if not data then
      notify.error("unicode search: " .. tostring(err))
      done({})
      return
    end
    done(match(query, data))
  end)
end

---The search proper over loaded data, sorted by codepoint.
---@param query string
---@param data Emojis.Unicode.Data
---@return Emojis.Unicode.Info[]
---@internal
match = function(query, data)
  local needle = query:lower()
  local results, seen = {}, {}
  local MAX_RESULTS = 200
  -- A character of the catalog is a row of the UCD too: one result per character, not one per source.
  local function add(cp)
    if not seen[cp] then
      seen[cp] = true
      results[#results + 1] = M.info(cp)
    end
  end
  local cfg_names = require("emojis.config").get().names
  for cp, label in pairs(cfg_names) do
    if #results >= MAX_RESULTS then
      break
    end
    if label:lower():find(needle, 1, true) then
      add(cp)
    end
  end
  for i = 1, #data.list do
    if #results >= MAX_RESULTS then
      break
    end
    local entry = data.list[i]
    if entry.name:lower():find(needle, 1, true) then
      add(entry.cp)
    end
  end
  table.sort(results, function(a, b)
    return a.cp < b.cp
  end)
  return results
end

---`:Emojis unicode search[!] <query>` -- `query` is either a name substring
---or a `U+xxxx`/`0xNNNN`/decimal value. Without `!`, picking a result just
---reports it (like `name_at_cursor`); with `!`, picking one inserts its
---glyph at the cursor -- the same split `chrisbra/unicode.vim`'s own bang
---makes.
---@param query string
---@param insert boolean
---@return nil
function M.search(query, insert)
  if query == "" then
    notify.error("usage: :Emojis unicode search[!] <name substring | U+xxxx | 0xNNNN | decimal>")
    return
  end

  -- the names may have to be loaded first, and the list stays open while another window is entered
  local place = insert and require("emojis.core.insert").place(true) or nil

  find(query, function(results)
    if not results or #results == 0 then
      if place then
        place.release()
      end
      if results then
        notify.info(("no match for %q"):format(query))
      end
      return
    end

    vim.ui.select(results, {
      prompt = ("Unicode: %d match%s for %q"):format(#results, #results == 1 and "" or "es", query),
      format_item = function(info)
        return ("%s  %s  %s"):format(info.hex, info.glyph, info.name or "(name unknown)")
      end,
    }, function(choice)
      if not choice then
        if place then
          place.release()
        end
        return
      end
      if place then
        if require("emojis.core.insert").put_at(choice.glyph, place) then
          record_use(choice.glyph, choice.cp)
        end
      else
        record_use(choice.glyph, choice.cp, LOOKUP_WEIGHT)
        notify.info(("%s  %s  %s"):format(choice.hex, choice.glyph, choice.name or "(name unknown)"))
      end
    end)
  end)
end

---Show `lines` in a named scratch buffer, split-opened, through
---`lib.nvim.window.open_named_scratch`: a second call reuses the buffer (and
---its window, if it still has one) instead of colliding on the name, and
---refreshes its content.
---
---The buffer is found by its **exact** name. This used to be a local copy
---built on `vim.fn.bufnr(name)`, which is a file pattern: with no buffer named
---exactly "Digraphs", an open `notes/Digraphs.md` was a unique partial match,
---and that file was shown instead of the table. lib.nvim matches exactly since
---lib.nvim@dfa3821.
---@param name string
---@param lines string[]
---@return nil
---@internal
local function open_named_scratch(name, lines)
  local ok = pcall(require("lib.nvim.window.open_named_scratch"), name, lines, { modifiable = false })
  if not ok then
    notify.error(("could not open a window for %q (not enough room?)"):format(name))
  end
end

---Open a scratch buffer listing the full loaded name table, one line per
---character: "U+XXXX <glyph> NAME". Downloads the UCD data first if it is
---not cached yet (in the background, the table opens once it is there) --
---see `emojis.unicode.data`.
---@return nil
function M.table_open()
  data_mod.load(function(data, err)
    if not data then
      notify.error("unicode table: " .. tostring(err))
      return
    end
    open_table(data)
  end)
end

---The scratch buffer of `M.table_open`, over loaded data.
---@param data Emojis.Unicode.Data
---@return nil
---@internal
open_table = function(data)
  local sorted = {}
  for i = 1, #data.list do
    sorted[i] = data.list[i]
  end
  table.sort(sorted, function(a, b)
    return a.cp < b.cp
  end)

  -- strtrans(): a raw control-character codepoint (e.g. U+000A LINE FEED,
  -- a genuinely named UnicodeData.txt row, not an edge case) re-encodes to
  -- a literal "\n"/other control byte via patterns.encode -- embedding that
  -- unsanitized in a "line" string makes nvim_buf_set_lines reject the
  -- whole call ("replacement string item contains newlines"). strtrans
  -- renders it as a printable "^@"/"<0a>"-style placeholder instead, the
  -- same function vim-matchup's own status-line renderer uses for exactly
  -- this reason. U+0000, the first row of the real file, does not even get there: a NUL in a Lua string reaches
  -- vim.fn as a Blob and strtrans raises E976, so it gets the "^@" strtrans would have rendered.
  local lines = {}
  for i = 1, #sorted do
    local e = sorted[i]
    lines[i] = ("U+%04X  %s  %s"):format(e.cp, e.cp == 0 and "^@" or vim.fn.strtrans(patterns.encode(e.cp)), e.name)
  end

  open_named_scratch("Unicode Table", lines)
end

---Open a scratch buffer listing every digraph Neovim knows, one line per
---code: "e' -> é". Needs no download -- see `emojis.unicode.digraphs`.
---@return nil
function M.digraphs_open()
  local entries = digraphs_mod.list()
  local sorted = {}
  for i = 1, #entries do
    sorted[i] = entries[i]
  end
  table.sort(sorted, function(a, b)
    return a.code < b.code
  end)

  -- strtrans(): several of Neovim's built-in digraphs (RFC 1345) produce
  -- C0/C1 control characters (e.g. "NU" -> NUL, one maps to LINE FEED) --
  -- see table_open()'s identical comment for why this must not reach
  -- nvim_buf_set_lines raw.
  local lines = {}
  for i = 1, #sorted do
    lines[i] = ("%-3s -> %s"):format(sorted[i].code, vim.fn.strtrans(sorted[i].char))
  end

  open_named_scratch("Digraphs", lines)
end

---Dispatch target for `emojis.commands`' `unicode` action.
---@param fargs string[]  `{"unicode", sub, ...}`, exactly what `:Emojis`'s
---       own `execute()` passes as `cmd_args.fargs`
---@param bang boolean
---@return nil
function M.dispatch(fargs, bang)
  local sub = (fargs[2] or "name"):lower()
  -- `:Emojis unicode search! <query>`: the bang as the documented part of the word, beside `:Emojis! unicode search`.
  if sub == "search!" then
    sub, bang = "search", true
  end

  -- words each sub-action reads, `unicode` and the sub-action included; `search` takes the whole query
  local reads = ({ name = 4, table = 2, digraphs = 2 })[sub]
  if reads and #fargs > reads then
    notify.error(("unexpected argument: '%s'"):format(table.concat(fargs, " ", reads + 1)))
    return
  end

  if sub == "name" then
    M.name_at_cursor(fargs[3], fargs[4])
  elseif sub == "search" then
    local parts = {}
    for i = 3, #fargs do
      parts[#parts + 1] = fargs[i]
    end
    M.search(table.concat(parts, " "), bang)
  elseif sub == "table" then
    M.table_open()
  elseif sub == "digraphs" then
    M.digraphs_open()
  else
    notify.error(("unknown unicode sub-action %q. Valid: name, search, table, digraphs"):format(sub))
  end
end

return M
