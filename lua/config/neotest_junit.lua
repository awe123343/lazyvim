local lib = require("neotest.lib")
local adapter = { name = "junit" }
local init_script = vim.fs.joinpath(vim.fn.stdpath("config"), "gradle/neotest.gradle")
local builds = { { "build.gradle", "build.gradle.kts", "pom.xml" } }

function adapter.root(path)
  return vim.fs.root(path, { { "gradlew", "settings.gradle", "settings.gradle.kts", "mvnw" } })
    or vim.fs.root(path, builds)
end

function adapter.filter_dir(name)
  return name ~= "build" and name ~= "target" and name ~= "out" and name:sub(1, 1) ~= "."
end

function adapter.is_test_file(path)
  return path:find("/src/test/") ~= nil
    and (vim.endswith(path, ".java") or vim.endswith(path, ".kt"))
    and vim.fs.root(path, builds) ~= nil
end

local queries = {
  java = [[
    (class_declaration (modifiers)? @modifiers name: (identifier) @namespace.name
      (superclass (_) @base)?) @namespace.definition
    ((method_declaration
      (modifiers [(marker_annotation) (annotation)] @annotation)
      name: (identifier) @test.name) @test.definition
      (#match? @annotation "^[@]([a-zA-Z0-9_.]+[.])?(Test|ParameterizedTest|RepeatedTest|TestFactory)([(]|$)"))
  ]],
  kt = [[
    (class_declaration (modifiers)? @modifiers (type_identifier) @namespace.name
      (delegation_specifier (constructor_invocation (user_type) @base))?) @namespace.definition
    ((function_declaration
      (modifiers (annotation) @annotation)
      (simple_identifier) @test.name) @test.definition
      (#match? @annotation "^[@]([a-zA-Z0-9_.]+[.])?(Test|ParameterizedTest|RepeatedTest|TestFactory)([(]|$)"))
  ]],
}

local function position(path, source, nodes)
  local kind = nodes["test.name"] and "test" or "namespace"
  local function text(key)
    return nodes[key] and vim.treesitter.get_node_text(nodes[key], source)
  end
  return {
    path = path,
    type = kind,
    name = text(kind .. ".name"),
    range = { nodes[kind .. ".definition"]:range() },
    abstract = (text("modifiers") or ""):match("%f[%a]abstract%f[%A]") ~= nil,
    base = (text("base") or ""):match("^[%w_.$]+"),
  }
end

function adapter.discover_positions(path)
  local source = lib.files.read(path)
  local module = assert(path:match("^(.*)/src/test/"))
  local package_name = source:match("^%s*package%s+([%w_.]+)") or source:match("\n%s*package%s+([%w_.]+)")
  local package_prefix = package_name and package_name .. "." or ""
  local imports, subclasses = {}, {}
  for name in ("\n" .. source):gmatch("\n%s*import%s+([%w_.$]+)") do
    imports[name:match("[^.]+$") or name] = name
  end
  local tree = lib.treesitter.parse_positions_from_string(path, source, queries[path:match("%.(%w+)$")], {
    require_namespaces = true,
    nested_tests = true,
    -- Neotest prunes classes with no declared tests, including concrete contract implementations.
    build_position = function(...)
      local pos = position(...)
      if pos.base then
        local base = pos.base
        subclasses[package_prefix .. pos.name] = {
          base = imports[base] or (base:find(".", 1, true) and base or package_prefix .. base),
          abstract = pos.abstract,
        }
      end
      return pos
    end,
  })
  tree:data().subclasses = subclasses
  tree:data().module = module
  for _, node in tree:iter_nodes() do
    local pos = node:data()
    if pos.type == "namespace" then
      local parent = node:parent():data().class
      local prefix = parent and (parent .. "$") or package_prefix
      pos.class = prefix .. pos.name
      pos.module = module
    elseif pos.type == "test" then
      pos.class = node:parent():data().class
      pos.module = module
      pos.abstract = node:parent():data().abstract
      pos.method = pos.name:gsub("`", "")
    end
  end
  return tree
end

local function implementations(root)
  local parents, subclasses = {}, {}
  for _, file in root:iter() do
    for class, info in pairs(file.subclasses or {}) do
      local prefix = file.module .. ":"
      parents[prefix .. class] = { base = prefix .. info.base, class = class, abstract = info.abstract }
    end
  end
  for _, child in pairs(parents) do
    if not child.abstract then
      local base, seen = child.base, {}
      while base and not seen[base] do
        seen[base] = true
        subclasses[base] = subclasses[base] or {}
        table.insert(subclasses[base], child.class)
        base = parents[base] and parents[base].base
      end
    end
  end
  return subclasses
end

-- Resolve both directions of an abstract contract: selecting the contract runs
-- its implementations, selecting an implementation runs its inherited methods.
local function plan(tree)
  local modules, selected, owners = {}, {}, {}
  local target = tree:data()
  local by_method = target.type == "test"
  local function add(pos, class, id)
    local tests = modules[pos.module] or {}
    modules[pos.module] = tests
    tests[class] = tests[class] or {}
    tests[class][pos.method] = tests[class][pos.method] or { id = id }
  end

  for _, pos in tree:iter() do
    if pos.type == "test" then
      if pos.abstract then
        selected[pos.id] = true
        by_method = target.type ~= "dir"
      else
        add(pos, pos.class, pos.id)
      end
    elseif pos.type == "file" then
      for class, info in pairs(pos.subclasses or {}) do
        if not info.abstract then
          owners[pos.module .. ":" .. class] = pos.id
        end
      end
    elseif pos.type == "namespace" and pos.base and not pos.abstract then
      owners[pos.module .. ":" .. pos.class] = pos.id
    end
  end
  if not next(selected) and not next(owners) then
    return modules, by_method
  end

  local root = tree:root()
  local subclasses = implementations(root)
  for _, pos in root:iter() do
    if pos.type == "test" and pos.abstract then
      local prefix = pos.module .. ":"
      local classes = subclasses[prefix .. pos.class] or { pos.class }
      for _, class in ipairs(classes) do
        local id = selected[pos.id] and pos.id or owners[prefix .. class]
        if id then
          add(pos, class, id)
        end
      end
    end
  end
  return modules, by_method
end

-- A run owns one cancellation flag across all its module processes.
local function integrated(spec, context)
  local run = spec.context.run
  if run.stopped_output then
    return {
      result = function()
        return 130
      end,
      output = run.stopped_output,
    }
  end
  spec.strategy = require("neotest.config").strategies.integrated
  local process = require("neotest.client.strategies.integrated")(spec, context)
  local stop = process.stop
  process.stop = function()
    run.stopped_output = process.output
    stop()
  end
  return process
end

local function build(module, tests, by_method, run)
  local maven = require("config.intellij_lsp").detect_build_tool(vim.fs.root(module, builds)) == "maven"
  local wrapper = maven and "mvnw" or "gradlew"
  local root = vim.fs.root(module, wrapper)
  local exe = root and vim.fs.joinpath(root, wrapper) or (maven and "mvn" or "gradle")
  local command = { exe, "test" }
  local filters = {}
  for class, methods in pairs(tests) do
    if by_method then
      for method in pairs(methods) do
        table.insert(filters, class .. (maven and "#" or ".") .. method)
      end
    else
      table.insert(filters, class)
    end
  end
  table.sort(filters)
  if maven then
    table.insert(command, "-Dtest=" .. table.concat(filters, ","))
  else
    -- An unqualified root task also sends these filters to every subproject.
    if vim.fs.root(module, { { "settings.gradle", "settings.gradle.kts" } }) == module then
      command[2] = ":test"
    end
    table.insert(command, "--rerun")
    for _, filter in ipairs(filters) do
      vim.list_extend(command, { "--tests", filter })
    end
  end
  local ctx = { tests = tests, run = run }
  local spec = { command = command, cwd = module, context = ctx }
  if maven then
    ctx.reports = vim.fs.joinpath(module, "target/surefire-reports")
    ctx.sec, ctx.usec = vim.uv.gettimeofday()
  else
    vim.list_extend(command, { "--init-script", init_script })
    ctx.events = require("nio").fn.tempname()
    table.insert(command, "-Dnvim.junit.events=" .. ctx.events)
  end
  return spec
end

function adapter.build_spec(args)
  assert(args.strategy ~= "dap", "JUnit debugging is unavailable. Use <leader>tr to run the test.")
  local modules, by_method = plan(args.tree)
  local specs, run = {}, { results = {} }
  for module, tests in pairs(modules) do
    local spec = build(module, tests, by_method, run)
    if args.strategy == "integrated" then
      spec.strategy = integrated
    end
    table.insert(specs, spec)
  end
  assert(#specs > 0, "No JUnit tests found")
  return specs
end

local function surefire(class, ctx, record)
  local path = vim.fs.joinpath(ctx.reports, "TEST-" .. class .. ".xml")
  local stat = assert(vim.uv.fs_stat(path))
  local time = stat.mtime
  assert(time.sec > ctx.sec or (time.sec == ctx.sec and time.nsec >= ctx.usec * 1000), "Stale Surefire report")
  local suite = lib.xml.parse(lib.files.read(path)).testsuite
  local cases = suite.testcase or {}
  for _, case in ipairs(cases._attr and { cases } or cases) do
    local methods = ctx.tests[case._attr.classname or class]
    if methods then
      local failure = case.failure or case.error
      record(
        methods,
        case._attr.name,
        failure and "failed" or case.skipped and "skipped" or "passed",
        failure and failure._attr and failure._attr.message
      )
    end
  end
end

local statuses = { SUCCESS = "passed", FAILURE = "failed", SKIPPED = "skipped" }

local function gradle(ctx, record)
  for line in lib.files.read(ctx.events):gmatch("[^\n]+") do
    local class, name, status, message = unpack(vim.json.decode(line))
    if ctx.tests[class] then
      record(ctx.tests[class], name, assert(statuses[status]), message ~= vim.NIL and message or nil)
    elseif status == "FAILURE" then
      error("Unmatched Gradle failure: " .. name)
    end
  end
end

function adapter.results(spec, result)
  local ctx = spec.context
  local run = ctx.run
  local problem, failed

  local function save(test, status, message)
    test.seen = true
    local previous = run.results[test.id]
    if not previous or previous.status == "skipped" or status == "failed" then
      run.results[test.id] = { status = status, short = message, output = result.output }
    end
    failed = failed or status == "failed"
  end

  local function fail(methods, message)
    for _, test in pairs(methods) do
      save(test, "failed", message)
    end
  end

  local function record(methods, name, status, message)
    -- A partial run can prove failure, but one passing repetition cannot prove success.
    if run.stopped_output and status ~= "failed" then
      return
    end
    local method = name:gsub("%b()[%[%]%d]*$", "")
    local test = methods[name] or methods[method] or methods[(name:gsub("%[%d+%]$", ""))]
    if test then
      save(test, status, message)
    elseif status == "failed" then
      -- A lifecycle failure (e.g. @AfterAll) applies to the whole class.
      fail(methods, message or name)
    end
  end

  if ctx.events then
    local ok, err = pcall(gradle, ctx, record)
    vim.uv.fs_unlink(ctx.events)
    if not ok and not run.stopped_output then
      problem = tostring(err)
    end
  else
    -- Surefire may group @Nested cases in the enclosing class's report.
    local reports = {}
    for class in pairs(ctx.tests) do
      local outer = class:match("^([^$]+)%$")
      reports[class] = true
      if outer then
        reports[outer] = true
      end
    end
    for class in pairs(reports) do
      local ok, err = pcall(surefire, class, ctx, record)
      if not ok then
        for _, test in pairs(ctx.tests[class] or {}) do
          test.report_error = tostring(err)
        end
      end
    end
  end

  if not run.stopped_output and result.code ~= 0 and not failed then
    problem = problem or "JUnit process exited with code " .. tostring(result.code)
  end
  for class, methods in pairs(ctx.tests) do
    for name, test in pairs(methods) do
      if problem or not test.seen then
        local message = problem or test.report_error or "No matching JUnit result for " .. class .. "." .. name
        save(test, run.stopped_output and "skipped" or "failed", run.stopped_output and "Cancelled" or message)
      end
    end
  end
  -- Neotest fills absent positions across the whole tree after each module.
  return vim.tbl_extend("force", {}, run.results)
end

return adapter
