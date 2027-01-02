---@module 'emojis.commands'
--- :Emojis user command — dispatch + tab completion, built on lib.nvim.bindings.usercmd.composer.
---
--- Parses `[action] [scope]`, validates them, and routes to the action handlers,
--- the picker, or the async cwd search. A Vim range overrides the scope keyword.
---
--- execute() is the unchanged dispatch engine: one composer route per literal
--- action reconstructs the `{fargs, range, line1, line2}` shape
--- nvim_create_user_command's callback always passed and forwards it here —
--- so validation (has(ACTIONS,...)/has(SCOPES,...), the NO_SCOPE bypass, cwd's
--- extra_globs tail) never had to be re-expressed in the route declarations.
--- This is why the scope arg stays a soft `STRING` (completion hint only, via
--- `values`), not a hard composer `enum`: execute() words the refusal of an
--- unknown scope itself. A word too many is refused by the route (`strict`), by
--- execute() or by `unicode.dispatch`, whichever knows how many are read.

local composer = require("lib.nvim.bindings.usercmd.composer")

local notify = require("emojis.util.notify")
local config = require("emojis.config")
local scope_m = require("emojis.core.scope")
local actions = require("emojis.actions")

local M = {}

---@type string[]
local ACTIONS =
  { "clear", "insert", "list", "count", "replace", "unreplace", "first", "next", "wrap", "overlay", "toggle", "unicode" }

---@type string[]
local SCOPES = { "word", "line", "visual", "%", "cwd" }

---@type table<string, boolean>  Actions that ignore the scope argument entirely.
--- `toggle` is scope-bypassing in the same sense as `overlay`: its second
--- positional is a checkbox set name, not a scope. Its *line* range still comes
--- from an explicit Vim range, defaulting to the cursor line — a checkbox
--- belongs to one line, and defaulting to the whole buffer would silently flip
--- every box in the file.
local NO_SCOPE = { insert = true, first = true, next = true, overlay = true, toggle = true, unicode = true }

---@type string[]  Second positional of `overlay` — a UI mode, not a scope.
local OVERLAY_MODES = { "grid", "grid_keys", "list" }

---@type string[]  Second positional of `unicode` — a sub-action, not a scope.
local UNICODE_SUBS = { "name", "search", "table", "digraphs" }

-- One line per value for lib.nvim's help float (`composer.help`), shown next to the completion
-- values of the second positional. Keys are exactly the values of the list they describe.

---@type table<string, string>  Per scope keyword.
local SCOPE_DESC = {
  word = "Word under the cursor",
  line = "Cursor line",
  visual = "Lines of the last visual selection",
  ["%"] = "Whole buffer",
  cwd = "Files below the cwd, via ripgrep (list, count, clear, replace)",
}

---@type table<string, string>  Per overlay mode.
local OVERLAY_DESC = {
  grid = "Move with the cursor keys, <CR> inserts",
  grid_keys = "The grid plus one hotkey per cell",
  list = "One emoji per row with its shortcode",
}

---@type table<string, string>  Per `unicode` sub-action.
local UNICODE_DESC = {
  name = "Describe the character under the cursor",
  search = "Find characters by name or code (! inserts the pick)",
  table = "List every character of the Unicode name table",
  digraphs = "List every digraph Neovim knows",
}

---@param list string[]
---@param v string
---@return boolean
---@internal
local function has(list, v)
  for i = 1, #list do
    if list[i] == v then
      return true
    end
  end
  return false
end

---@alias Emojis.NoScopeHandler fun(cmd_args: table)

---Actions that ignore the scope token; each reads its own second positional.
---@type table<string, Emojis.NoScopeHandler>
---@internal
local NO_SCOPE_HANDLERS = {
  insert = function()
    require("emojis.picker").insert()
  end,
  toggle = function(cmd_args)
    -- Range wins, else the cursor line (scope.resolve applies that precedence).
    local target, err = scope_m.resolve("line", cmd_args.range, cmd_args.line1, cmd_args.line2)
    if not target then
      notify.error("scope error: " .. tostring(err))
      return
    end
    -- `!` means "the other direction" here: `checkbox.toggle` has always
    -- taken a `dir`, but only the Lua API could reach the backward one.
    actions.checkbox("toggle", target, cmd_args.fargs[2], cmd_args.bang and -1 or 1)
  end,
  overlay = function(cmd_args)
    -- The second positional is a mode here, not a scope; `nil` means "use the
    -- configured default". Scope validation was skipped for NO_SCOPE actions,
    -- so `cmd_args.fargs[2]` is still raw.
    require("emojis.overlay").open(cmd_args.fargs[2] and cmd_args.fargs[2]:lower() or nil)
  end,
  unicode = function(cmd_args)
    require("emojis.unicode").dispatch(cmd_args.fargs, cmd_args.bang)
  end,
  first = function()
    require("emojis.nav").first()
  end,
  next = function(cmd_args)
    -- `:Emojis next 3` jumps three emoji forward. A positional rather than a
    -- command count: `:3Emojis next` would be an address (line 3), which is
    -- not what "three emoji onward" means.
    require("emojis.nav").next(tonumber(cmd_args.fargs[2]))
  end,
}

---Actions that work on a resolved scope target (a line range, the buffer, ...).
---@type table<string, fun(target: table)>
---@internal
local SCOPED_HANDLERS = {
  clear = function(target)
    actions.edit("clear", target)
  end,
  replace = function(target)
    actions.edit("replace", target)
  end,
  unreplace = function(target)
    actions.edit("unreplace", target)
  end,
  wrap = function(target)
    actions.edit("wrap", target)
  end,
  list = function(target)
    actions.list(target)
  end,
  count = function(target)
    actions.count(target)
  end,
}

---Dispatch a parsed command invocation.
---@param cmd_args table  nvim_create_user_command argument table
---@return nil
---@internal
local function execute(cmd_args)
  local default_scope = config.get().default_scope
  local action = (cmd_args.fargs[1] or "clear"):lower()
  local scope = (cmd_args.fargs[2] or default_scope):lower()

  if not has(ACTIONS, action) then
    notify.error(("unknown action %q. Valid: %s"):format(action, table.concat(ACTIONS, ", ")))
    return
  end
  if not NO_SCOPE[action] and not has(SCOPES, scope) then
    notify.error(("unknown scope %q. Valid: %s"):format(scope, table.concat(SCOPES, ", ")))
    return
  end

  local no_scope = NO_SCOPE_HANDLERS[action]
  if no_scope then
    no_scope(cmd_args)
    return
  end
  -- A range wins over `cwd` as well: a marked block must never widen to the project.
  if scope == "cwd" and (cmd_args.range or 0) == 0 then
    local extra_globs = {}
    for i = 3, #cmd_args.fargs do
      extra_globs[#extra_globs + 1] = cmd_args.fargs[i]
    end
    -- `!` forces --no-ignore for this call only. Reaching ignored files used
    -- to mean flipping `search.no_ignore` in the config and reloading, for
    -- what is usually a one-off question.
    require("emojis.search").run(action, extra_globs, cmd_args.bang)
    return
  end
  -- Only a `cwd` search reads what follows the scope (its globs).
  if #cmd_args.fargs > 2 then
    local surplus = {}
    for i = 3, #cmd_args.fargs do
      surplus[#surplus + 1] = ("'%s'"):format(cmd_args.fargs[i])
    end
    notify.error(
      ("unexpected argument%s: %s (%s)"):format(
        #surplus > 1 and "s" or "",
        table.concat(surplus, ", "),
        scope == "cwd" and "a range wins over cwd, globs are not read" or "only `cwd` takes more, as globs"
      )
    )
    return
  end

  local target, err = scope_m.resolve(scope, cmd_args.range, cmd_args.line1, cmd_args.line2)
  if not target then
    notify.error("scope error: " .. tostring(err))
    return
  end
  SCOPED_HANDLERS[action](target)
end

---@type table<string, string>
local ACTION_DESC = {
  clear = "Remove emojis from the given scope",
  insert = "Open the insert picker",
  list = "List emojis found in the given scope",
  count = "Count emojis in the given scope",
  replace = "Replace emojis with :shortcode: placeholders in the given scope",
  unreplace = "Restore :shortcode: placeholders back to emojis in the given scope",
  first = "Jump to the first emoji in the buffer",
  next = "Jump to the next emoji in the buffer (wraps)",
  wrap = "Surround emojis with the configured marker in the given scope",
  overlay = "Open the quick-insert overlay (grid|grid_keys|list)",
  toggle = "Cycle the emoji checkbox on the cursor line (or the given range)",
  unicode = "Unicode toolkit: name (char under cursor) | search[!] <query> | table | digraphs",
}

---Reconstruct the {fargs, range, line1, line2} shape execute() expects from a
---composer ctx and dispatch — see the module doc for why forwarding to the
---unchanged execute() (rather than re-deriving its validation here) matters.
---@param action string
---@param ctx table
---@return nil
---@internal
local function forward(action, ctx)
  local fargs = { action }
  if ctx.pos[1] ~= nil then
    -- `fargs` mirrors nvim's own callback table, which is always strings.
    -- A typed positional (INT for `next`) arrives coerced, and `execute`
    -- lowercases fargs[2] to read it as a scope -- which raises on a number.
    fargs[#fargs + 1] = tostring(ctx.pos[1])
  end
  for _, v in ipairs(ctx.rest) do
    fargs[#fargs + 1] = v
  end
  execute({
    fargs = fargs,
    range = ctx.range.range,
    line1 = ctx.range.line1,
    line2 = ctx.range.line2,
    bang = ctx.bang,
  })
end

---@param action string
---@return table
---@internal
local function action_route(action)
  -- `overlay` is the one action whose second positional is a UI mode rather
  -- than a scope, so it advertises its own completion values.
  local arg
  if action == "overlay" then
    arg = {
      name = "mode",
      type = "STRING",
      values = OVERLAY_MODES,
      optional = true,
      desc = "Overlay layout (default: overlay.mode of the config)",
      enum_desc = OVERLAY_DESC,
    }
  elseif action == "unicode" then
    arg = {
      name = "sub",
      type = "STRING",
      values = UNICODE_SUBS,
      optional = true,
      desc = "Which lookup to run (default: name)",
      enum_desc = UNICODE_DESC,
    }
  elseif action == "next" then
    -- A jump count, not a scope.
    arg = { name = "count", type = "INT", optional = true }
  elseif action == "toggle" then
    -- Completion values are read at registration time from the *configured*
    -- sets, so a user-defined set completes just like a built-in one.
    arg = {
      name = "set",
      type = "STRING",
      values = config.checkbox_set_names(),
      optional = true,
      desc = "Checkbox set to cycle (default: checkbox.default_set)",
    }
  elseif not NO_SCOPE[action] then
    arg = {
      name = "scope",
      type = "STRING",
      values = SCOPES,
      optional = true,
      desc = "Where to act (default: default_scope; a range wins)",
      enum_desc = SCOPE_DESC,
    }
  end

  local strict = NO_SCOPE[action] and action ~= "unicode"

  return {
    path = { action },
    -- `insert` and `first` (NO_SCOPE without a branch above) declare no argument.
    args = { arg },
    -- These read one word at most. The scoped actions (a `cwd` search takes globs) and `unicode` (a
    -- query) read on and refuse on their own.
    strict = strict,
    -- `!` is "the alternate form of this action". The two it applies to are
    -- disjoint, so one bang carries both without ambiguity: on `toggle` it
    -- steps the checkbox backward, and on a `cwd`-scoped search it forces
    -- --no-ignore for that call.
    bang = true,
    desc = ACTION_DESC[action],
    run = function(ctx)
      forward(action, ctx)
    end,
  }
end

---Register the :Emojis command (name from cfg.command) via
---lib.nvim.bindings.usercmd.composer.
---@param cfg Emojis.Config
---@return nil
function M.register(cfg)
  local routes = {}
  for i = 1, #ACTIONS do
    routes[i] = action_route(ACTIONS[i])
  end

  composer.verb(cfg.command, {
    desc = "[emojis] :"
      .. cfg.command
      .. " [clear|insert|list|count|replace|unreplace|first|next|wrap|overlay|toggle|unicode]"
      .. " [word|line|visual|%|cwd]",
    range = true,
    default = function(ctx)
      forward("clear", ctx)
    end,
    routes = routes,
  })
end

return M
