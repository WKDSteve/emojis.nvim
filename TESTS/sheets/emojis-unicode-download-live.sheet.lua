-- Live sheet: the hand line of emojis.unicode-name ("once with the real network and the Unicode cache renamed away")
-- (task emojis.nvim/manual-checklist-run, section 9). The child's cache directory is a throwaway one, so it is empty:
-- `:Emojis unicode name` on a "ß" starts the real curl against www.unicode.org, the editor stays usable while the
-- file comes, and the official name appears by itself afterwards. The real file is not kept: the sandbox goes.
-- Runs only with `testing sheets run --live`; in the suite, without --live and under CI it is a reported skip
-- (testing.nvim docs/SHEETS.md, "Live sheets"). No live.env: the download needs no key, only the network.
return {
  id = "emojis.unicode-download-live",
  title = "emojis.nvim: with the real network the first :Emojis unicode name downloads the UCD and names a ß",
  task = "emojis.nvim/manual-checklist-run",
  engine = "rpc",
  sizes = { { rows = 24, cols = 80 } },
  live = {
    hosts = { "www.unicode.org" },
    programs = { "curl" },
    cost = "one GET of UnicodeData.txt (about 2 MB) from www.unicode.org, no key",
  },
  steps = {
    {
      lua = [[dofile(vim.fn.getcwd() .. "/TESTS/sheets/_helpers.lua")
      require("emojis").setup({})
      _G.set("ß")]],
      note = "no cached file in this child's stdpath, the cursor on a ß",
    },
    { expect = [[_G.ucd_mtime() == nil]], note = "the cache really is empty" },
    { keys = ":Emojis unicode name<CR>", note = "the first name outside the catalog" },
    { expect = [[_G.noted("downloading Unicode name data")]], note = "says it downloads" },
    {
      lua = [[vim.api.nvim_buf_set_lines(0, 1, 1, false, { "typed meanwhile" })]],
      note = "an edit while the download is under way",
    },
    {
      expect = [[_G.text():find("typed meanwhile", 1, true) ~= nil]],
      note = "the editor took it",
    },
    {
      wait = [[_G.noted("U+00DF  ß  LATIN SMALL LETTER SHARP S")]],
      timeout = 60000,
      note = "the official name from the real file, by itself",
    },
    { expect = [[_G.ucd_mtime() ~= nil]], note = "the file is cached" },
    { expect = [[vim.v.errmsg == ""]], note = "no Lua error on the way" },
  },
}
