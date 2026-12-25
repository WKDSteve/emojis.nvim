---@module 'emojis.picker'
--- Insert an emoji at the cursor — telescope/fzf-lua if available, else vim.ui.select.
---
--- telescope.nvim and fzf-lua are optional soft dependencies for a live-search
--- picker over the full catalog (`config.picker.engine`), opened through
--- `lib.nvim.pick`; `vim.ui.select` is the built-in fallback and always works.
--- With `"auto"` the engine set in pickers.nvim goes first, snacks included.

local notify = require("emojis.util.notify")
local config = require("emojis.config")
local insert = require("emojis.core.insert")

local M = {}

---Insert `icon` where the picker was opened. When another window or buffer is
---current by now, nothing is inserted and a message names the glyph. The shared
---helper also records the use for the overlay's frecency ordering.
---@param icon string
---@param origin Emojis.InsertOrigin|nil
---@param place Emojis.Place
---@return nil
---@internal
local function insert_where_asked(icon, origin, place)
  if vim.api.nvim_get_current_win() ~= place.win or vim.api.nvim_get_current_buf() ~= place.buf then
    place.release()
    insert.ended(origin)
    notify.warn(("the place the glyph was picked for is gone, nothing inserted: %s"):format(icon))
    return
  end
  insert.at_cursor(icon, origin, place)
end

---@type string  Search terms shown for a glyph that only usage put in the list.
local USED_TERMS = "used recent zuletzt verwendet benutzt"

---The text a pick is shown as: glyph and label, then its search terms after a
---`·`, so a match on a German word is visible as such.
---@param entry Emojis.Config.PickEntry
---@return string
---@internal
local function display_of(entry)
  local terms = entry[4] or entry[3]
  if type(terms) == "string" and terms ~= "" then
    return entry[1] .. "  " .. entry[2] .. "  · " .. terms
  end
  return entry[1] .. "  " .. entry[2]
end

---The text an engine matches the prompt against: label plus search terms.
---@param entry Emojis.Config.PickEntry
---@return string
---@internal
local function ordinal_of(entry)
  local terms = entry[3]
  if type(terms) == "string" and terms ~= "" then
    return entry[2] .. " " .. terms
  end
  return entry[2]
end

---@type string  Search terms shown for a glyph that only the current buffer put in the list.
local BUFFER_TERMS = "buffer file in text datei im text"

---@type integer  Lines of the buffer the heuristic reads at most (from the top).
local BUFFER_SCAN_LINES = 3000

---@type number  Bonus of a glyph that occurs once in the buffer; each further occurrence adds BUFFER_BONUS_STEP.
local BUFFER_BONUS_FIRST = 0.25

---@type number
local BUFFER_BONUS_STEP = 0.1

---@type number  The cap: less than one real insertion (1), so the user's own usage keeps the upper hand.
local BUFFER_BONUS_MAX = 0.75

---How often each emoji occurs in the first BUFFER_SCAN_LINES lines of `buf`,
---per `frecency.key`, with the spelling seen first, and the keys in the order
---of their first occurrence (so ties rank the same way every time).
---
---Counted are emoji (`patterns.match_at`) and the catalog's other characters,
---those with a `names` entry outside the emoji ranges: the text arrows `→ ⇒ ↳`,
---`©`, `•`. Only positions holding one of their lead bytes are tried (0xC2,
---0xE2, 0xF0), so a long line of plain text costs one pattern search, not a
---match attempt per byte.
---@param buf integer
---@return table<string, integer> counts, table<string, string> glyphs, string[] order
function M.buffer_counts(buf)
  local counts, glyphs, order = {}, {}, {}
  if type(buf) ~= "number" or not vim.api.nvim_buf_is_valid(buf) then
    return counts, glyphs, order
  end
  local patterns = require("emojis.core.patterns")
  local key = require("emojis.overlay.frecency").key
  local names = config.get().names
  names = type(names) == "table" and names or {}
  local lines = vim.api.nvim_buf_get_lines(buf, 0, BUFFER_SCAN_LINES, false)
  for l = 1, #lines do
    local line = lines[l]
    local from = 1
    while true do
      local pos = line:find("[\194\226\240]", from)
      if not pos then
        break
      end
      local e = patterns.match_at(line, pos)
      if not e then
        -- Not an emoji: one 2-byte (0xC2) or 3-byte (0xE2) character of the catalog, or nothing.
        local last = pos + (line:byte(pos) == 194 and 1 or 2)
        local ok, cp = pcall(patterns.codepoint, line:sub(pos, last))
        if ok and cp and names[cp] then
          e = last
        end
      end
      if e then
        local glyph = line:sub(pos, e)
        local k = key(glyph)
        if not counts[k] then
          order[#order + 1] = k
          glyphs[k] = glyph
        end
        counts[k] = (counts[k] or 0) + 1
        from = e + 1
      else
        from = pos + 1
      end
    end
  end
  return counts, glyphs, order
end

---The label of a glyph that is not in `picks`: its `names` entry without the
---colons, else `fallback`.
---@param glyph string
---@param names table<integer, string>|nil
---@param fallback string
---@return string
---@internal
local function label_of(glyph, names, fallback)
  local ok, cp = pcall(require("emojis.core.patterns").codepoint, glyph)
  local name = ok and cp and type(names) == "table" and names[cp] or nil
  if type(name) == "string" then
    return (name:gsub("^:", ""):gsub(":$", ""))
  end
  return fallback
end

---The picks the picker shows, best first:
---  - `picker.frecency`: ordered by recorded usage, plus each used glyph
---    `picks` lacks (labelled from `names`, else "used");
---  - `picker.buffer_boost`: a glyph that occurs in `buf` gets a small bonus
---    (BUFFER_BONUS_*, below one real use), and one `picks` lacks joins the
---    list (labelled from `names`, else "in_buffer").
---A glyph from outside ranks by its score among the picks rather than jumping
---ahead of all of them; on a tie the picks come first, in their own order.
---With both options off, `picks` unchanged.
---@param picks Emojis.Config.PickEntry[]
---@param buf? integer  the buffer the glyph goes into (default: none, no bonus)
---@return Emojis.Config.PickEntry[]
function M.entries(picks, buf)
  local cfg = config.get()
  local picker_cfg = type(cfg.picker) == "table" and cfg.picker or {}
  local use_usage = picker_cfg.frecency == true
  local use_buffer = picker_cfg.buffer_boost == true and buf ~= nil
  if not (use_usage or use_buffer) then
    return picks
  end

  local frecency = require("emojis.overlay.frecency")
  local known = {}
  local out = {}
  for i = 1, #picks do
    known[frecency.key(picks[i][1])] = true
    out[i] = picks[i]
  end

  if use_usage then
    local used = frecency.used()
    for i = 1, #used do
      local k = frecency.key(used[i])
      if not known[k] then
        known[k] = true
        out[#out + 1] = { used[i], label_of(used[i], cfg.names, "used"), USED_TERMS }
      end
    end
  end

  local bonus = nil
  if use_buffer then
    bonus = {}
    local counts, glyphs, order = M.buffer_counts(buf --[[@as integer]])
    for _, k in ipairs(order) do
      local n = counts[k]
      bonus[k] = math.min(BUFFER_BONUS_MAX, BUFFER_BONUS_FIRST + BUFFER_BONUS_STEP * (n - 1))
      if not known[k] then
        known[k] = true
        out[#out + 1] = { glyphs[k], label_of(glyphs[k], cfg.names, "in_buffer"), BUFFER_TERMS }
      end
    end
  end

  return frecency.rank(out, bonus, use_usage)
end

---@type table<string, Lib.Pick.Engine[]>  `picker.engine` -> the engines asked for, in this order.
local ENGINES = {
  auto = { "telescope", "fzf-lua" },
  telescope = { "telescope" },
  ["fzf-lua"] = { "fzf-lua" },
}

---The engines to ask for with `picker.engine = engine`, best first; nil for `"select"`. With `"auto"` the engine set
---in pickers.nvim goes in front (`lib.nvim.pick.auto`; a lib.nvim without it keeps the order of this plugin). An
---engine set here is taken as it is.
---@param engine string
---@return Lib.Pick.Engine[]|nil
function M.engines(engine)
  local order = ENGINES[engine]
  if engine == "auto" then
    local has_pick, pick = pcall(require, "lib.nvim.pick")
    if has_pick and type(pick.auto) == "function" then
      return pick.auto(order)
    end
  end
  return order
end

---@type boolean  The message about an old lib.nvim was shown.
local told = false

---Open the list on one of `engines` (`lib.nvim.pick`). False when none of them
---is there, or when lib.nvim is too old to ask for one.
---@param picks Emojis.Config.PickEntry[]
---@param engines Lib.Pick.Engine[]
---@param origin Emojis.InsertOrigin|nil  Where it was called from: of this list, another one may open meanwhile.
---@return boolean
---@internal
local function try_engines(picks, engines, origin)
  local has_pick, pick = pcall(require, "lib.nvim.pick")
  if not (has_pick and type(pick.serves) == "function") then
    if not told and (pcall(require, "telescope.pickers") or pcall(require, "fzf-lua")) then
      told = true
      notify.warn("telescope and fzf-lua need lib.nvim.pick.serves, update lib.nvim (until then: vim.ui.select)")
    end
    return false
  end
  if not pick.serves(engines) then
    return false
  end

  local place = insert.place()
  local handle, reason = pick.list({
    engine = engines,
    title = "Insert emoji",
    items = picks,
    format = function(entry)
      return { { display_of(entry) } }
    end,
    text = ordinal_of,
    marks = false,
    on_select = function(entry)
      insert_where_asked(entry[1], origin, place)
    end,
    on_cancel = function()
      place.release()
      insert.ended(origin)
    end,
  })
  if handle then
    insert.resume_on_return(origin, place)
  else
    place.release()
    notify.error("the picker did not open: " .. tostring(reason))
    insert.resume(origin, place)
  end
  return true
end

---Fallback: `ui.kit.select` when installed, else the always-available
---`vim.ui.select`.
---@param picks Emojis.Config.PickEntry[]
---@param origin Emojis.InsertOrigin|nil  Where it was called from: of this menu, another one may open meanwhile.
---@return nil
---@internal
local function select_fallback(picks, origin)
  local items = {}
  for i = 1, #picks do
    items[i] = display_of(picks[i])
  end

  -- the menu stays open while another window is entered
  local place = insert.place()

  local function on_choice(idx)
    if not idx then
      place.release()
      insert.resume(origin, place)
      return
    end
    local entry = picks[idx]
    if entry then
      insert.at_cursor(entry[1], origin, place)
    end
  end

  local ok = pcall(function()
    require("ui.kit").select({
      items = items,
      title = "Insert emoji:",
      respect_override = true,
      on_select = function(_, idx)
        on_choice(idx)
      end,
      on_cancel = function()
        on_choice(nil)
      end,
    })
  end)
  if not ok then
    vim.ui.select(items, { prompt = "Insert emoji:" }, function(_, idx)
      on_choice(idx)
    end)
  end
  -- whatever replaced `vim.ui.select` may call back before its own window is gone
  insert.resume_on_return(origin, place)
end

---Open the insert picker at the cursor (telescope/fzf-lua per
---`config.picker.engine`, else vim.ui.select).
---@return nil
function M.insert()
  local origin = insert.origin()
  local picks = config.get().picks
  if type(picks) ~= "table" or #picks == 0 then
    notify.warn("no emojis configured for the picker")
    return
  end

  if not insert.can_insert() then
    return
  end

  picks = M.entries(picks, vim.api.nvim_get_current_buf())
  local engine = config.get().picker.engine

  local engines = M.engines(engine)
  if not (engines and try_engines(picks, engines, origin)) then
    select_fallback(picks, origin)
  end
end

return M
