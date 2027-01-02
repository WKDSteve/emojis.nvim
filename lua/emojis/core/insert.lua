---@module 'emojis.core.insert'
--- Insert a glyph at the cursor and record the use for frecency.
---
--- Extracted from `emojis.picker` so the insert picker and the overlay share one
--- implementation. That sharing is the point: both entry points must feed the
--- same usage histogram, otherwise the overlay's frecency ordering would only
--- reflect overlay picks and would rank a glyph the user inserts constantly via
--- telescope as "never used".
---
--- Recording is deliberately tied to insertion rather than to the UI layer, so
--- any future entry point gets it for free.

local hold = require("lib.nvim.buffer.hold")
local notify = require("emojis.util.notify")

local api = vim.api

local M = {}

---@class Emojis.InsertOrigin
---@field win integer
---@field buf integer
---@field row integer  1-based; with a place brought up to date by `is_back`
---@field col integer  0-based byte column; likewise
---@field line string  the line as it stood
---@field wins table<integer, true>|nil  the windows there were: none of them is the menu's
---@field done boolean|nil  insert mode goes on already, there is nothing left to resume
---@field waits_for integer|nil  the column to go on at once terminal mode is over

---The cursor of the current window, and the byte column the text goes at: behind the last character `<C-o>` has the
---cursor one back, the mark of the end of insert mode has the column then.
---@return integer[] pos
---@return integer col
---@internal
local function cursor()
  local pos = api.nvim_win_get_cursor(0)
  if api.nvim_get_mode().mode == "niI" then
    local left = api.nvim_buf_get_mark(0, "^")
    if left[1] == pos[1] and left[2] == #api.nvim_get_current_line() then
      return pos, left[2]
    end
  end
  return pos, pos[2]
end

---Where the text goes on when a menu is opened from insert mode, nil in any
---other mode. The menu ends insert mode, and the cursor steps one character
---back with it: a glyph picked at the end of `abc` came out as `ab✅c`.
---@return Emojis.InsertOrigin|nil
function M.origin()
  -- "niI" is the one normal mode command of `<C-o>`, typed in insert mode
  local mode = api.nvim_get_mode().mode
  if mode:sub(1, 1) ~= "i" and mode ~= "niI" then
    return nil
  end
  local pos, col = cursor()
  local wins = {}
  for _, win in ipairs(api.nvim_list_wins()) do
    wins[win] = true
  end
  return {
    wins = wins,
    win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(),
    row = pos[1],
    col = col,
    line = api.nvim_get_current_line(),
  }
end

---@class Emojis.Place
---@field win integer
---@field buf integer
---@field where fun(): integer[]|nil  Where it is now, after `release` where it was then; nil when it is gone.
---@field release fun(): integer[]|nil  Where it is now; also ends the watch over it.
---@field hold fun(at: integer[])  It is at `at` now: watch over that, or after `release` only remember it.

---The place a glyph picked later goes to: at the cursor, or with `after` behind
---the character under it. For a menu that stays open while another window is
---entered. Whoever takes one hands it to an insert or releases it.
---@param after? boolean
---@return Emojis.Place
function M.place(after)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local pos, col = cursor()
  col = math.min(col, #api.nvim_get_current_line())
  if after then
    col = col + #vim.fn.matchstr(api.nvim_get_current_line():sub(col + 1), "^.")
  end
  local last ---@type integer[]|nil
  local release = hold(buf, { pos[1] - 1, col }) ---@type (fun(): integer[]|nil)|nil
  local place = { win = win, buf = buf }
  function place.hold(at)
    last = at
    if release then
      release()
      release = hold(buf, at)
    end
  end
  function place.where()
    if release then
      last = release()
      -- `hold` answers once; a place that is lost stays lost
      release = last and hold(buf, last) or function() end
    end
    return last
  end
  function place.release()
    if not release then
      return nil
    end
    last = release()
    release = nil
    return last
  end
  return place
end

---Whether the current buffer takes a glyph at all, and a message when it does
---not. Asked before a menu opens, so nobody searches a glyph for nothing.
---@return boolean
function M.can_insert()
  if vim.bo.modifiable then
    return true
  end
  notify.warn("the buffer is not modifiable, no glyph can be inserted")
  return false
end

---@param why string
---@param glyph string
---@return false
---@internal
local function refused(why, glyph)
  notify.warn(("%s, nothing inserted: %s"):format(why, glyph))
  return false
end

---@type string
local GONE = "the place the glyph was picked for is gone"
---@type string
local FIXED = "the buffer is not modifiable"

---@param glyph string
---@param place Emojis.Place
---@param at integer[]|nil  what `place.release()` has said
---@return boolean inserted
---@internal
local function put(glyph, place, at)
  if not at or not pcall(api.nvim_buf_set_text, place.buf, at[1], at[2], at[1], at[2], { glyph }) then
    return refused(at and FIXED or GONE, glyph)
  end
  if api.nvim_win_is_valid(place.win) and api.nvim_win_get_buf(place.win) == place.buf then
    pcall(api.nvim_win_set_cursor, place.win, { at[1] + 1, at[2] + #glyph })
  end
  return true
end

---Insert `glyph` at `place`, whatever window is current by now; the focus stays.
---When the place is gone or the buffer is not modifiable, nothing is inserted and
---a message names the glyph.
---@param glyph string
---@param place Emojis.Place
---@return boolean inserted
function M.put_at(glyph, place)
  return put(glyph, place, place.release())
end

---Whether the end of insert mode has taken the indent of the line of `origin`: it
---does when nothing was typed in it.
---@param origin Emojis.InsertOrigin
---@return boolean
---@internal
local function lost_indent(origin)
  return origin.line:match("^%s+$") ~= nil and api.nvim_get_current_line() == ""
end

---Whether the window, buffer and line of `origin` are the current ones. The line
---is the one `place` is in by now, wherever it has moved to, and `origin` is
---brought up to date with it. When the place is gone, so is the line, also when
---another one with the same text stands there.
---@param origin Emojis.InsertOrigin
---@param place Emojis.Place|nil
---@return boolean
---@internal
local function is_back(origin, place)
  if api.nvim_get_current_win() ~= origin.win or api.nvim_get_current_buf() ~= origin.buf then
    return false
  end
  if place then
    local at = place.where()
    if at then
      origin.row = at[1] + 1
    end
    -- with the indent the text the place was in has gone: the column is the one of before
    if not lost_indent(origin) then
      if not at then
        return false
      end
      origin.col = at[2]
    end
  end
  return api.nvim_win_get_cursor(origin.win)[1] == origin.row
end

---Go on in insert mode with the cursor at byte `col` of the line of `origin`.
---@param origin Emojis.InsertOrigin
---@param col integer  0-based byte column
---@return nil
---@internal
local function type_at(origin, col)
  if not is_back(origin) then
    return
  end
  -- fzf-lua calls back while the terminal mode of its window is still on, and that
  -- ends the insert mode asked for here: ask once it is over
  if api.nvim_get_mode().mode == "t" then
    origin.waits_for = col
    api.nvim_create_autocmd("ModeChanged", {
      group = api.nvim_create_augroup("emojis_insert_mode", { clear = true }),
      pattern = "t:*",
      once = true,
      desc = "emojis.nvim: back to insert mode after a terminal picker",
      callback = vim.schedule_wrap(function()
        -- a glyph that was inserted meanwhile went on behind it already
        if origin.waits_for then
          type_at(origin, origin.waits_for)
        end
      end),
    })
    return
  end
  origin.waits_for = nil
  -- `startinsert` cannot stand behind the last character, only its `!` form does
  if col >= #api.nvim_get_current_line() then
    vim.cmd("startinsert!")
  else
    vim.cmd("startinsert")
  end
  pcall(api.nvim_win_set_cursor, origin.win, { origin.row, col })
end

---The menu opened from `origin` has ended. When the user is in another window by
---then, coming back later does not start insert mode. A window that came after
---the menu was opened may be the menu's own, which some close only after they
---have answered: `resume_on_return` waits for that.
---@param origin Emojis.InsertOrigin|nil
---@return nil
function M.ended(origin)
  local win = api.nvim_get_current_win()
  if origin and origin.wins and origin.wins[win] and win ~= origin.win then
    origin.done = true
  end
end

---The menu opened from `origin` was cancelled: insert mode goes on where it was.
---No-op without an origin, or when the user is somewhere else by now or the line
---is gone.
---@param origin Emojis.InsertOrigin|nil
---@param place Emojis.Place|nil  where the text goes on when it has changed meanwhile
---@return nil
function M.resume(origin, place)
  M.ended(origin)
  if not origin or origin.done or not is_back(origin, place) then
    return
  end
  origin.done = true
  if lost_indent(origin) and pcall(api.nvim_set_current_line, origin.line) and place then
    place.hold({ origin.row - 1, origin.col })
  end
  type_at(origin, math.min(origin.col, #api.nvim_get_current_line()))
end

---For a menu that does not say when it is cancelled: `resume` once the window of
---`origin` is entered again.
---@param origin Emojis.InsertOrigin|nil
---@param place Emojis.Place|nil  as for `resume`
---@return nil
function M.resume_on_return(origin, place)
  if not origin or origin.done then
    return
  end
  api.nvim_create_autocmd("WinEnter", {
    -- not cleared: another menu may still be open and have its own way back
    group = api.nvim_create_augroup("emojis_insert_return", { clear = false }),
    desc = "emojis.nvim: back to insert mode after the picker",
    callback = function()
      if origin.done or not api.nvim_win_is_valid(origin.win) then
        return true
      end
      if api.nvim_get_current_win() ~= origin.win then
        return
      end
      vim.schedule(function()
        M.resume(origin, place)
      end)
      return true
    end,
  })
end

---Insert `glyph` at the cursor position in the current buffer/window and count
---the use. No-op when the window or buffer went invalid (the overlay closes
---before inserting, so the target window is re-resolved at call time).
---@param glyph string
---@param origin Emojis.InsertOrigin|nil  from `M.origin`, asked before the menu opened
---@param place Emojis.Place|nil  from `M.place`, for a menu that stays open while another window is entered
---@return boolean inserted
function M.at_cursor(glyph, origin, place)
  if type(glyph) ~= "string" or glyph == "" then
    return false
  end
  local at = place and place.release()
  M.ended(origin)
  if origin and not is_back(origin, place) then
    origin = nil
  end
  if place and not origin then
    if not put(glyph, place, at) or not at then
      return false
    end
    -- the menu may close its window only now: typing goes on behind the glyph
    place.hold({ at[1], at[2] + #glyph })
    require("emojis.overlay.frecency").record(glyph)
    return true
  end

  local win = api.nvim_get_current_win()
  if not api.nvim_win_is_valid(win) then
    return false
  end
  local pos = api.nvim_win_get_cursor(win)
  local row, col = pos[1], pos[2]

  local buf = api.nvim_get_current_buf()
  if not api.nvim_buf_is_valid(buf) then
    return false
  end
  if origin then
    M.resume(origin, place)
    col = origin.col
  end
  local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  col = math.min(col, #line)

  -- ERR-01: a `nomodifiable`/`readonly` current buffer throws here; this
  -- function's contract is to return `false`, not raise (the cursor move two
  -- lines below is already pcall-wrapped for the same reason).
  local ok = pcall(api.nvim_buf_set_lines, buf, row - 1, row, false, { line:sub(1, col) .. glyph .. line:sub(col + 1) })
  if not ok then
    return refused(FIXED, glyph)
  end
  if origin then
    type_at(origin, col + #glyph)
  else
    pcall(api.nvim_win_set_cursor, win, { row, col + #glyph })
  end

  require("emojis.overlay.frecency").record(glyph)

  return true
end

return M
