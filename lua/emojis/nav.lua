---@module 'emojis.nav'
--- Cursor navigation to the first / next emoji in the buffer.
---
--- Moves the cursor instead of populating the quickfix list (see
--- `actions.list` for that). `next()` wraps around to the top of the buffer
--- if nothing is found below the cursor.

local api = vim.api

local notify = require("emojis.util.notify")
local patterns = require("emojis.core.patterns")

local M = {}

---@type integer  Hard ceiling on `count`: `scan()` walks the whole buffer per
--- step, so an unbounded `:Emojis next <n>` would spin the main loop for
--- minutes with no progress indication and no way to interrupt it (PRIN-25).
local MAX_COUNT = 1000

---Scan lines `[from_line, to_line]` (0-based, inclusive) for the first emoji
---at/after `from_col` (1-based byte column) on `from_line`.
---@param buf integer
---@param from_line integer
---@param from_col integer  1-based byte column on from_line
---@param to_line integer
---@return integer|nil line, integer|nil col  0-based line, 0-based byte col
---@internal
local function scan(buf, from_line, from_col, to_line)
  for l = from_line, to_line do
    local line = api.nvim_buf_get_lines(buf, l, l + 1, false)[1] or ""
    local from = (l == from_line) and from_col or 1
    local spans = patterns.spans(line)
    for i = 1, #spans do
      if spans[i][1] >= from then
        return l, spans[i][1] - 1
      end
    end
  end
  return nil
end

---Move the cursor to the emoji at/after `(start_line, start_col)`, optionally
---wrapping around to the buffer start if none is found.
---@param start_line integer  0-based
---@param start_col integer   1-based byte column
---@param wrap boolean
---@param quiet boolean|nil  # suppress the "no emoji found" notice: a counted
---       walk that runs out mid-way has already moved, so the notice would be
---       both wrong and repeated
---@return nil
---@internal
local function goto_emoji(start_line, start_col, wrap, quiet)
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  if not (api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(buf)) then
    return
  end
  local last = api.nvim_buf_line_count(buf) -- 1-based count

  local l, c = scan(buf, start_line, start_col, last - 1)
  if not l and wrap then
    l, c = scan(buf, 0, 1, start_line)
  end
  if not l then
    if not quiet then
      notify.info("no emoji found")
    end
    return
  end
  api.nvim_win_set_cursor(win, { l + 1, c })
end

---Move the cursor to the first emoji in the buffer (top to bottom).
---@return nil
function M.first()
  goto_emoji(0, 1, false)
end

---Move the cursor to the next emoji after the cursor, wrapping to the top of
---the buffer if none is found below.
---
--- `count` jumps that many emoji forward. Applied by stepping, not by
--- scanning for the Nth match: each step starts from where the previous one
--- landed, so the wrap-around stays correct at every one — a count that runs
--- past the last emoji continues from the top rather than giving up.
---
--- A step that finds nothing stops the walk instead of reporting "no emoji
--- found" once per remaining step.
---@param count integer|nil  defaults to 1
---@return nil
function M.next(count)
  local win = api.nvim_get_current_win()
  if not api.nvim_win_is_valid(win) then
    return
  end

  count = count or 1
  if type(count) ~= "number" or count ~= math.floor(count) or count < 1 then
    notify.warn(("invalid count %s; expected a positive integer"):format(tostring(count)))
    return
  end
  if count > MAX_COUNT then
    notify.warn(("count %d exceeds the max of %d; capping"):format(count, MAX_COUNT))
    count = MAX_COUNT
  end

  for i = 1, count do
    local before = api.nvim_win_get_cursor(win)
    local pos = before -- { 1-based row, 0-based col }
    goto_emoji(pos[1] - 1, pos[2] + 2, true, i > 1)
    local after = api.nvim_win_get_cursor(win)
    if after[1] == before[1] and after[2] == before[2] then
      break
    end
  end
end

return M
