-- Keep paste local to this Neovim instance. OSC 52 reads can time out or
-- return a stale tmux buffer after the client changes.
local last = { {}, "v" }
local osc52 = require("vim.ui.clipboard.osc52").copy("+")

local function copy(lines, regtype)
  last = { lines, regtype }
  if not vim.env.TMUX or vim.fn.executable("tmux") == 0 then
    return osc52(lines)
  end

  -- tmux with set-clipboard=external only forwards its own clipboard writes.
  local output = vim.fn.system({ "tmux", "load-buffer", "-w", "-" }, lines)
  if vim.v.shell_error ~= 0 then
    vim.notify_once("tmux clipboard: " .. vim.trim(output), vim.log.levels.WARN)
    osc52(lines)
  end
end

local function paste()
  return last
end

vim.g.clipboard = {
  name = "Terminal clipboard",
  copy = { ["+"] = copy, ["*"] = copy },
  paste = { ["+"] = paste, ["*"] = paste },
}
vim.opt.clipboard = "unnamedplus"
