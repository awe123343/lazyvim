local function run_all()
  local neotest = require("neotest")
  if vim.bo.filetype == "java" or vim.bo.filetype == "kotlin" then
    local junit = require("config.neotest_junit")
    local root = junit.root(vim.api.nvim_buf_get_name(0))
    if root then
      local cwd_root = junit.root(vim.uv.cwd())
      local owner
      for _, id in ipairs(neotest.state.adapter_ids()) do
        local dir = id:match("^junit:(.+)$")
        if dir and vim.fs.relpath(dir, root) and (not owner or #id > #owner) then
          owner = id
        end
      end
      local fallback = cwd_root and vim.fs.relpath(cwd_root, root) and cwd_root or root
      return neotest.run.run({ root, adapter = owner or "junit:" .. fallback })
    end
  end
  neotest.run.run(vim.uv.cwd())
end

return {
  {
    "nvim-neotest/neotest",
    keys = { { "<leader>tT", run_all, desc = "Run All Test Files (Neotest)" } },
    opts = {
      adapters = { ["config.neotest_junit"] = {} },
      run = {
        augment = function(tree, args)
          -- Multi-module specs share one Neotest process key, including runs from the summary.
          if tree:data().type == "dir" then
            for _, pos in tree:iter() do
              if pos.subclasses then
                args.concurrent = false
                break
              end
            end
          end
          return args
        end,
      },
    },
  },
}
