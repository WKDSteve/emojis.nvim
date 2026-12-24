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

local api = vim.api

local M = {}

---@class Emojis.InsertOrigin
---@field win integer
---@field buf integer
---@field row integer  1-based
---@field col integer  0-based byte column
---@field line string  the line as it stood
---@field done boolean|nil  insert mode goes on already, there is nothing left to resume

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
    api.nvim_create_autocmd("ModeChanged", {
      group = api.nvim_create_augroup("emojis_insert_mode", { clear = true }),
      pattern = "t:*",
      once = true,
      desc = "emojis.nvim: back to insert mode after a terminal picker",
      callback = vim.schedule_wrap(function()
        type_at(origin, col)
      end),
    })
    return
  end
  -- `startinsert` cannot stand behind the last character, only its `!` form does
  if col >= #api.nvim_get_current_line() then
    vim.cmd("startinsert!")
  else
    vim.cmd("startinsert")
  end
  pcall(api.nvim_win_set_cursor, origin.win, { origin.row, col })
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
  -- leaving insert mode takes the indent of a line nothing was typed in
  if origin.line:match("^%s+$") and api.nvim_get_current_line() == "" then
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
    group = api.nvim_create_augroup("emojis_insert_return", { clear = true }),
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
---@return boolean inserted
function M.at_cursor(glyph, origin)
  if type(glyph) ~= "string" or glyph == "" then
    return false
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
  if origin and not is_back(origin) then
    origin = nil
  end
  if origin then
    M.resume(origin)
    col = origin.col
  end
  local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  col = math.min(col, #line)

  -- ERR-01: a `nomodifiable`/`readonly` current buffer throws here; this
  -- function's contract is to return `false`, not raise (the cursor move two
  -- lines below is already pcall-wrapped for the same reason).
  local ok = pcall(api.nvim_buf_set_lines, buf, row - 1, row, false, { line:sub(1, col) .. glyph .. line:sub(col + 1) })
  if not ok then
    return false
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
