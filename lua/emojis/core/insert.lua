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
---@field row integer  1-based
---@field col integer  0-based byte column
---@field line string  the line as it stood
---@field done boolean|nil  insert mode goes on already, there is nothing left to resume
---@field waits_for integer|nil  the column to go on at once terminal mode is over

---Where the text goes on when a menu is opened from insert mode, nil in any
---other mode. The menu ends insert mode, and the cursor steps one character
---back with it: a glyph picked at the end of `abc` came out as `ab✅c`.
---@return Emojis.InsertOrigin|nil
function M.origin()
  if api.nvim_get_mode().mode:sub(1, 1) ~= "i" then
    return nil
  end
  local pos = api.nvim_win_get_cursor(0)
  return {
    win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(),
    row = pos[1],
    col = pos[2],
    line = api.nvim_get_current_line(),
  }
end

---@class Emojis.Place
---@field win integer
---@field buf integer
---@field release fun(): integer[]|nil  Where it is now; also ends the watch over it.

---The place a glyph picked later goes to: at the cursor, or with `after` behind
---the character under it. For a menu that stays open while another window is
---entered. Whoever takes one hands it to an insert or releases it.
---@param after? boolean
---@return Emojis.Place
function M.place(after)
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local pos = api.nvim_win_get_cursor(win)
  local col = math.min(pos[2], #api.nvim_get_current_line())
  if after then
    col = col + #vim.fn.matchstr(api.nvim_get_current_line():sub(col + 1), "^.")
  end
  return { win = win, buf = buf, release = hold(buf, { pos[1] - 1, col }) }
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

---Whether the window, buffer and line of `origin` are the current ones.
---@param origin Emojis.InsertOrigin
---@return boolean
---@internal
local function is_back(origin)
  return api.nvim_get_current_win() == origin.win
    and api.nvim_get_current_buf() == origin.buf
    and api.nvim_win_get_cursor(origin.win)[1] == origin.row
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

---Whether the end of insert mode has taken the indent of the line of `origin`: it
---does when nothing was typed in it.
---@param origin Emojis.InsertOrigin
---@return boolean
---@internal
local function lost_indent(origin)
  return origin.line:match("^%s+$") ~= nil and api.nvim_get_current_line() == ""
end

---The menu opened from `origin` was cancelled: insert mode goes on where it was.
---No-op without an origin, or when the user is somewhere else by now.
---@param origin Emojis.InsertOrigin|nil
---@return nil
function M.resume(origin)
  if not origin or origin.done or not is_back(origin) then
    return
  end
  origin.done = true
  if lost_indent(origin) then
    pcall(api.nvim_set_current_line, origin.line)
  end
  type_at(origin, math.min(origin.col, #api.nvim_get_current_line()))
end

---For a menu that does not say when it is cancelled: `resume` once the window of
---`origin` is entered again.
---@param origin Emojis.InsertOrigin|nil
---@return nil
function M.resume_on_return(origin)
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
        M.resume(origin)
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
  if origin and not is_back(origin) then
    origin = nil
  end
  local at = place and place.release()
  -- the line may have changed while the menu was open: then the place knows the column, not the origin
  local as_it_was = origin and (api.nvim_get_current_line() == origin.line or lost_indent(origin))
  if place and not as_it_was and not (origin and at and at[1] + 1 == origin.row) then
    if not put(glyph, place, at) then
      return false
    end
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
    M.resume(origin)
    col = (at and not as_it_was) and at[2] or origin.col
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
