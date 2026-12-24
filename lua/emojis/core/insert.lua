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

---Where the text goes on when a menu is opened from insert mode, nil in any
---other mode. The menu ends insert mode, and the cursor steps one character
---back with it: a glyph picked at the end of `abc` came out as `ab✅c`.
---@return Emojis.InsertOrigin|nil
function M.origin()
  if api.nvim_get_mode().mode:sub(1, 1) ~= "i" then
    return nil
  end
  local pos = api.nvim_win_get_cursor(0)
  return { win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf(), row = pos[1], col = pos[2] }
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
  local line = api.nvim_buf_get_lines(buf, row - 1, row, false)[1] or ""
  if origin and origin.win == win and origin.buf == buf and origin.row == row then
    col = origin.col
  end
  col = math.min(col, #line)

  -- ERR-01: a `nomodifiable`/`readonly` current buffer throws here; this
  -- function's contract is to return `false`, not raise (the cursor move two
  -- lines below is already pcall-wrapped for the same reason).
  local ok = pcall(api.nvim_buf_set_lines, buf, row - 1, row, false, { line:sub(1, col) .. glyph .. line:sub(col + 1) })
  if not ok then
    return false
  end
  pcall(api.nvim_win_set_cursor, win, { row, col + #glyph })

  require("emojis.overlay.frecency").record(glyph)

  return true
end

return M
