---@module 'emojis.health'
--- :checkhealth emojis provider.

local M = {}

---@return nil
function M.check()
  vim.health.start("emojis")

  -- `emojis.config` is built on lib.lua.config, so it cannot load without lib.nvim: exactly the machine
  -- whose report has to say so, and the rest of the report still has something to say. The defaults
  -- are the correct answer there, no setup() can have run.
  local ok_config, config = pcall(require, "emojis.config")
  local cfg = ok_config and config.get() or require("emojis.config.DEFAULTS")

  if vim.fn.has("nvim-0.11") == 1 then
    vim.health.ok("Neovim >= 0.11")
  else
    vim.health.warn("Neovim 0.11+ recommended", { "Upgrade Neovim to 0.11+" })
  end

  -- lib.nvim.notify/map (emojis.util.lib) stay soft — native fallback if
  -- absent — but lib.nvim.bindings.usercmd.composer is a hard dependency of the
  -- :Emojis command layer as of the composer migration, no fallback.
  if pcall(require, "lib.nvim.bindings.usercmd.composer") then
    vim.health.ok("lib.nvim.bindings.usercmd.composer available (:Emojis command layer)")
    if not pcall(require, "lib.nvim.buffer.hold") then
      vim.health.error(
        "lib.nvim.buffer.hold not found — this lib.nvim is too old, inserting a glyph will fail",
        { 'Update "WKDSteve/lib.nvim"' }
      )
    end
  else
    vim.health.error(
      ":Emojis will fail to register — lib.nvim.bindings.usercmd.composer not found",
      { 'Install "WKDSteve/lib.nvim"' }
    )
  end

  -- The overlay draws on ui.kit. Only the overlay needs it, so a
  -- missing ui.nvim degrades to "no overlay" rather than a broken plugin —
  -- hence warn, not error.
  if pcall(require, "ui.kit") then
    vim.health.ok("ui.kit available (:Emojis overlay)")
  else
    vim.health.warn(":Emojis overlay unavailable — ui.kit not found", { "Install WKDSteve/ui.nvim" })
  end

  if type(vim.ui) == "table" and type(vim.ui.select) == "function" then
    vim.health.ok("vim.ui.select is available (insert picker fallback)")
  else
    vim.health.warn("vim.ui.select unavailable — :Emojis insert will not work")
  end

  local has_telescope = pcall(require, "telescope.pickers")
  local has_fzf_lua = pcall(require, "fzf-lua")
  local engine = cfg.picker.engine
  -- "auto" follows the engine set in pickers.nvim, which may be none of the two above
  local followed
  local has_picker, picker = pcall(require, "emojis.picker")
  if engine == "auto" and has_picker then
    local first = picker.engines(engine)[1]
    local serves = require("lib.nvim.pick").serves
    if first ~= "telescope" and type(serves) == "function" and serves(first) then
      followed = first
    end
  end
  if followed then
    vim.health.ok(("insert picker uses %s (picker.engine = auto, as set in pickers.nvim)"):format(followed))
  elseif has_telescope then
    vim.health.ok("telescope.nvim found (picker.engine = " .. engine .. ")")
  elseif has_fzf_lua then
    vim.health.ok("fzf-lua found (picker.engine = " .. engine .. ")")
  else
    vim.health.info("neither telescope.nvim nor fzf-lua found — insert picker uses vim.ui.select")
  end
  if (has_telescope or has_fzf_lua) and engine ~= "select" then
    local has_pick, pick = pcall(require, "lib.nvim.pick")
    if not (has_pick and type(pick.serves) == "function") then
      vim.health.warn(
        "lib.nvim.pick.serves not found — this lib.nvim is too old for telescope.nvim and fzf-lua, "
          .. "insert picker uses vim.ui.select",
        { 'Update "WKDSteve/lib.nvim"' }
      )
    end
  end

  -- One usage store feeds both: switching off one of them leaves the recording on, which surprises a user who
  -- set `overlay.frecency = false` before `picker.frecency` existed.
  local overlay_frec = cfg.overlay.frecency == true
  local picker_frec = type(cfg.picker) == "table" and cfg.picker.frecency == true
  if overlay_frec ~= picker_frec then
    vim.health.info(
      -- in the message: `vim.health.info` takes no advice list, only `warn` and `error` do
      (
        "usage is still recorded (frecency.json): %s.frecency is on, %s.frecency is off, "
        .. "set both overlay.frecency and picker.frecency to false to stop the recording"
      ):format(picker_frec and "picker" or "overlay", picker_frec and "overlay" or "picker")
    )
  end

  local cmd = cfg.search.cmd
  local installed = require("emojis.util.installed")
  if installed(cmd) then
    vim.health.ok(("'%s' found on PATH (cwd scope: list/count/clear/replace)"):format(cmd))
  else
    vim.health.warn(("'%s' not found — :Emojis list/count/clear/replace cwd will not work"):format(cmd), { "install " .. cmd })
  end

  if type(vim.system) == "function" then
    vim.health.ok("vim.system available (async cwd search)")
  else
    vim.health.info("vim.system missing — falling back to jobstart for cwd search")
  end

  local unicode_data = require("emojis.unicode.data")
  if unicode_data.cached() then
    vim.health.ok("Unicode name data cached (:Emojis unicode name/search/table ready)")
  elseif installed("curl") then
    vim.health.info("Unicode name data not cached yet — downloaded on first :Emojis unicode name/search/table")
  else
    vim.health.warn(
      "curl not found — :Emojis unicode name/search/table will not resolve a name outside your own catalog",
      { "install curl, or pre-populate stdpath('cache') .. '/emojis/UnicodeData.txt' yourself" }
    )
  end

  if vim.g.loaded_emojis then
    vim.health.ok("plugin loaded (vim.g.loaded_emojis = " .. tostring(vim.g.loaded_emojis) .. ")")
  else
    vim.health.info("plugin guard not set (call require('emojis').setup())")
  end

  if pcall(require, "which-key") then
    vim.health.ok("which-key found (preset keymaps get labeled group)")
  else
    vim.health.info("which-key not installed (optional; only labels the preset's <leader>e group)")
  end

  if cfg.keymaps.preset then
    vim.health.ok("keymaps.preset enabled (<C-e>, <leader>ee, <leader>et, <leader>ec, <leader>el bound)")
  else
    vim.health.info("keymaps.preset disabled (default) — set keymaps.preset = true to opt in")
  end

  -- Purely informational: cascade_groups() is a data function with no hard
  -- dependency on cascade, so this never affects emojis.nvim's own health.
  if pcall(require, "cascade") then
    vim.health.info("cascade.nvim found — require('emojis').cascade_groups() can feed its cycle.groups")
  else
    vim.health.info(
      "cascade.nvim not found (optional) — :Emojis toggle still works on its own; "
        .. "see docs/configuration.md#cascadenvim-bridge to wire the two together"
    )
  end

  -- The declared external tools (docs/install.json): a pointer to
  -- `:Lib deps show`, not a second report -- the checks above already say
  -- more per tool. Silent when lib.nvim.deps is absent (an older lib.nvim).
  local ok_deps, deps_health = pcall(require, "lib.nvim.deps.health")
  if ok_deps and type(deps_health.pointer_for) == "function" then
    vim.health.start("emojis: declared tools (lib.nvim.deps)")
    deps_health.pointer_for("emojis.nvim")
  end

  -- Guarded for the same reason the lib.nvim check above exists: without
  -- lib.nvim this require throws, and `:checkhealth` would abort right here --
  -- on exactly the machine whose report says the dependency is missing, so the
  -- user would never get to read the diagnosis they came for.
  local ok_composer, composer = pcall(require, "lib.nvim.bindings.usercmd.composer")
  if ok_composer then
    composer.checkhealth(cfg.command)
  end
end

return M
