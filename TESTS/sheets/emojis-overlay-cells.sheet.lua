-- Live check through a real terminal (engine "pty" of testing.nvim): the glyphs of `:Emojis overlay` take two cells
-- each in the grid, also those with a variation selector (⚠️, ⚙️), so no cell after them is shifted and the right border
-- of the float stands in one column (section 4 of ALL/manual-test-checklists/emojis.md, "two cells wide"). The list
-- (`:Emojis overlay list`) is checked the same way: each glyph two cells, the shortcode after it in one column, the
-- border straight. The look (font, how a terminal draws them) stays a person's: libvterm is not the terminal a person
-- uses.
return {
  id = "emojis.overlay-cells",
  title = "emojis.nvim: the overlay grid and list in a real terminal, every glyph two cells wide, the border straight",
  task = "emojis.nvim/manual-checklist-run",
  engine = "pty",
  sizes = { { rows = 24, cols = 80 } },
  requires = {
    { lua = [[pcall(require, "ui.kit")]], reason = "the overlay needs ui.nvim" },
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      vim.opt.shortmess:append("I")
      vim.cmd("enew")
      require("emojis").setup({ overlay = { frecency = false } })]],
      note = "the intro screen gone (a new buffer), so nothing stands behind the float; the configured order",
    },
    { keys = ":Emojis overlay<CR>" },
    { wait = "_G.floats() > 0" },
    {
      expect = [[(function()
        for _, w in ipairs(vim.api.nvim_list_wins()) do
          if vim.api.nvim_win_get_config(w).relative ~= "" then
            local p = vim.api.nvim_win_get_position(w)
            return p[1] == 9 and p[2] == 24
          end
        end
      end)()]],
      note = "the float (its border) starts at screen row 10, cell 25: the cells below count from there",
    },
    { see = "╭──────────── Emojis ", note = "the top of the border" },
    { cell = "\226\156\133    \226\157\140    \226\154\160\239\184\143    \240\159\144\155", row = 11, col = 28 },
    { cell = "\226\157\140", row = 11, col = 34, note = "the second glyph: two cells and four blanks after the first" },
    { cell = "\240\159\144\155", row = 11, col = 46, note = "after the warning sign (with its variation selector)" },
    { cell = "\240\159\148\165    \226\148\130", row = 11, col = 52, note = "the last glyph, then the border" },
    { cell = "\226\154\153\239\184\143    \226\148\130", row = 12, col = 52, note = "the gear (variation selector) too" },
    { cell = "\226\148\130", row = 13, col = 58, note = "the right border in one column, every row" },
    { cell = "\226\148\130", row = 14, col = 58 },
    { keys = "q" },
    { wait = "_G.floats() == 0" },

    -- the list: a glyph per row, two cells, the shortcode in one column (col 6), the border in col 26
    { keys = ":Emojis overlay list<CR>" },
    { wait = "_G.floats() > 0" },
    {
      expect = [[(function()
        for _, w in ipairs(vim.api.nvim_list_wins()) do
          if vim.api.nvim_win_get_config(w).relative ~= "" then
            local p = vim.api.nvim_win_get_position(w)
            return p[1] == 1 and p[2] == 0
          end
        end
      end)()]],
      note = "the float (its border) starts at screen row 2, cell 1: the cells below count from there",
    },
    { cell = "\226\156\133  :white_check_mark:", row = 3, col = 2, note = "the first row of the list" },
    { cell = ":white_check_mark:", row = 3, col = 6 },
    { cell = "\226\148\130", row = 3, col = 26 },
    { cell = "\226\157\140  :x:", row = 4, col = 2 },
    { cell = ":x:", row = 4, col = 6 },
    { cell = "\226\148\130", row = 4, col = 26 },
    { cell = "\226\154\160\239\184\143  :warning:", row = 5, col = 2, note = "with its variation selector" },
    { cell = ":warning:", row = 5, col = 6 },
    { cell = "\226\148\130", row = 5, col = 26 },
    { cell = "\240\159\144\155  :bug:", row = 6, col = 2 },
    { cell = ":bug:", row = 6, col = 6 },
    { cell = "\226\148\130", row = 6, col = 26 },
    { cell = "\226\154\153\239\184\143  :gear:", row = 12, col = 2, note = "the gear (variation selector) too" },
    { cell = ":gear:", row = 12, col = 6 },
    { cell = "\226\148\130", row = 12, col = 26 },
    { cell = "\240\159\142\137  :tada:", row = 22, col = 2, note = "the last row" },
    { cell = ":tada:", row = 22, col = 6 },
    { cell = "\226\148\130", row = 22, col = 26 },
    { keys = "<Esc>" },
    { wait = "_G.floats() == 0" },
  },
}
