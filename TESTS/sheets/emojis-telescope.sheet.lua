-- Live check: `:Emojis insert` with the default engine and telescope.nvim installed (task
-- emojis.nvim/testblatt-bindings-checkliste; section 4 of ALL/manual-test-checklists/emojis.md). CI checks telescope out
-- beside this repository, pinned as in cmdlog.nvim. fzf-lua with the real fzf: emojis-fzf.
return {
  id = "emojis.telescope",
  feature = "emojis.insert",
  title = "emojis.nvim: :Emojis insert in Telescope finds by a name fragment and inserts at the cursor",
  task = "emojis.nvim/manual-checklist-run",
  sizes = { { rows = 40, cols = 120 } },
  requires = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua").add_deps("telescope.nvim", "plenary.nvim")]],
      reason = "telescope.nvim and plenary.nvim are not beside this repository",
    },
    {
      lua = [[type(require("lib.nvim.pick").serves) == "function"]],
      reason = "this lib.nvim has no lib.nvim.pick.serves, the engine cannot be asked for",
    },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("emojis").setup({})
      local state = require("telescope.actions.state")
      _G.picker = function()
        local buf = vim.api.nvim_get_current_buf()
        return vim.bo[buf].filetype == "TelescopePrompt" and state.get_current_picker(buf) or nil
      end
      _G.results = function()
        local p = _G.picker()
        return p and p.manager and p.manager:num_results() or 0
      end
      _G.selected = function()
        local entry = _G.picker() and state.get_selected_entry()
        -- the row lib.nvim.pick made: its own value holds the shown text
        return entry and entry.display:match("^%S+  (%S+)")
      end
      vim.keymap.set({ "n", "i", "x" }, "<F2>", function() require("emojis").insert() end)
      _G.set("abcd")
      vim.api.nvim_win_set_cursor(0, { 1, 1 })]],
    },
    { input = ":Emojis insert<CR>" },
    { wait = [[_G.results() >= 60]], note = "the whole catalog" },

    { input = "warn" },
    { wait = [[_G.selected() == "warning"]], note = "a name fragment finds it" },
    { input = "<C-c>", note = "cancelled" },
    { wait = [[_G.picker() == nil]] },
    { expect = [[_G.text() == "abcd"]], note = "nothing inserted" },

    { lua = [[vim.api.nvim_win_set_cursor(0, { 1, 1 })]] },
    { input = ":Emojis insert<CR>" },
    { wait = [[_G.results() >= 60]] },
    { input = "bug" },
    { wait = [[_G.selected() == "bug"]], note = "another one" },
    { input = "<CR>" },
    { wait = [[_G.picker() == nil and _G.text() ~= "abcd"]], note = "the picker closes and the glyph is there" },
    { expect = [[_G.text() == "a🐛bcd"]], note = "inserted exactly at the cursor" },

    { lua = [[_G.set("abcd") vim.api.nvim_win_set_cursor(0, { 1, 1 })]] },
    { input = ":Emojis insert<CR><CR>", note = "<CR> before the list is there" },
    { wait = [[_G.picker() == nil]] },
    { steady = 200 },
    { expect = [[_G.text():find("🐛", 1, true) == nil]], note = "never the glyph of the last list" },

    {
      lua = [[vim.cmd("stopinsert") _G.set("ä漢") vim.api.nvim_win_set_cursor(0, { 1, 2 })]],
      note = "Normal mode, the cursor on the 漢",
    },
    { input = "<F2>" },
    { wait = [[_G.results() >= 60]] },
    { input = "white_check_mark" },
    { wait = [[_G.selected() == "white_check_mark"]] },
    { input = "<CR>" },
    { wait = [[_G.picker() == nil and _G.text() ~= "ä漢"]] },
    { steady = 100 },
    { expect = [[_G.text() == "ä✅漢"]] },

    {
      lua = [[vim.cmd("stopinsert") _G.set("ä漢") vim.api.nvim_win_set_cursor(0, { 1, 2 })]],
      note = "Visual mode: nothing is replaced",
    },
    { input = "v" },
    { wait = [[vim.fn.mode() == "v"]] },
    { input = "<F2>" },
    { wait = [[_G.results() >= 60]] },
    { input = "white_check_mark" },
    { wait = [[_G.selected() == "white_check_mark"]] },
    { input = "<CR>" },
    { wait = [[_G.picker() == nil and _G.text() ~= "ä漢"]] },
    { steady = 100 },
    { expect = [[_G.text() == "ä✅漢"]] },

    {
      lua = [[vim.cmd("stopinsert") _G.set("ä漢") vim.api.nvim_win_set_cursor(0, { 1, 2 })]],
      note = "Insert mode goes on behind the glyph",
    },
    { input = "i" },
    { wait = [[vim.fn.mode() == "i"]] },
    { input = "<F2>" },
    { wait = [[_G.results() >= 60]] },
    { input = "white_check_mark" },
    { wait = [[_G.selected() == "white_check_mark"]] },
    { input = "<CR>" },
    { wait = [[_G.picker() == nil and _G.text() ~= "ä漢"]] },
    { wait = [[vim.fn.mode() == "i"]] },
    { input = "X" },
    { wait = [[_G.text():find("X", 1, true) ~= nil]] },
    { steady = 100 },
    { expect = [[_G.text() == "ä✅X漢"]] },
    { input = "<Esc>" },
  },
}
