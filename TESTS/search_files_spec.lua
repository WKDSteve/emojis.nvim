-- TESTS/search_files_spec.lua — which file cwd clear/replace changes, and which bytes of it.

return function(H)
  local eq = H.eq
  local search = require("emojis.search")
  require("emojis.config").setup({})

  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")

  ---@param name string
  ---@param bytes string
  ---@return string path
  local function put(name, bytes)
    local path = dir .. "/" .. name
    local fd = assert(io.open(path, "wb"))
    fd:write(bytes)
    fd:close()
    return path
  end
  ---@param path string
  ---@return string
  local function bytes_of(path)
    local fd = assert(io.open(path, "rb"))
    local bytes = fd:read("*a")
    fd:close()
    return bytes
  end
  ---@param path string
  local function clear(path)
    H.notices(function()
      search.apply_across_files("clear", { path .. ":1:x" }, function()
        return 1
      end)
    end)
  end

  -- the name is a name, not a pattern
  do
    local listed = put("note[12].md", "a 🚀 b\n")
    local other = put("note1.md", "keep 🚀 this\n")
    vim.cmd("edit " .. vim.fn.fnameescape(other))
    local buf = vim.api.nvim_get_current_buf()
    clear(listed)
    eq(bytes_of(other), "keep 🚀 this\n", "files: an open file whose name the listed one matches stays as it is")
    eq(bytes_of(listed), "a b\n", "files: the listed file is the one that changes")
    vim.api.nvim_buf_delete(buf, { force = true })
  end

  vim.fn.delete(dir, "rf")
end
