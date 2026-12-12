local M = {}

-- Bloop exports one target per Gradle source set. Missing or partial exports
-- leave the existing workspace detection in charge.
function M.needs_metals(path)
  local module, source_set = path:match("^(.*)/src/([^/]+)/java/")
  local root = module and vim.fs.root(module, { { "gradlew", "settings.gradle", "settings.gradle.kts" } })
  if not root or not vim.uv.fs_stat(root .. "/.bloop") then
    return nil
  end

  local target = vim.fs.basename(module) .. (source_set == "main" and "" or "-" .. source_set)
  local visited = {}
  local function visit(name)
    assert(type(name) == "string" and not name:find("/", 1, true))
    if visited[name] then
      return false
    end
    visited[name] = true
    local file = vim.fs.joinpath(root, ".bloop", name .. ".json")
    local project = vim.json.decode(table.concat(vim.fn.readfile(file), "\n")).project
    assert(project.name == name and type(project.dependencies) == "table")
    if name == target then
      assert(vim.tbl_contains(project.sources, module .. "/src/" .. source_set .. "/java"))
    end
    if type(project.scala) == "table" then
      return true
    end
    for _, dependency in ipairs(project.dependencies) do
      if visit(dependency) then
        return true
      end
    end
    return false
  end

  local ok, needed = pcall(visit, target)
  if ok then
    return needed
  end
end

return M
