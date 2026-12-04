-- Placeholder
--!nocheck
-- ADVANCE split-repository loader.
-- Replace USERNAME/REPOSITORY with the public GitHub repository path.
local BASE_URL = "https://raw.githubusercontent.com/USERNAME/REPOSITORY/main/"

local function fetch(path)
    local ok, result = pcall(function()
        return game:HttpGet(BASE_URL .. path)
    end)
    assert(ok and type(result) == "string", "Failed to download " .. path .. ": " .. tostring(result))
    return result
end

local function execute(path)
    local source = fetch(path)
    local chunk, err = loadstring(source)
    assert(chunk, "Compile failed for " .. path .. ": " .. tostring(err))
    return chunk()
end

local function create(path, deps)
    local factory = execute(path)
    assert(type(factory) == "function", "Expected factory from " .. path)
    return factory(deps)
end

local deps = {}
-- Core dependency order follows the original lexical construction order.
deps.profiler = create("src/core/profiler.lua", deps)
deps.env = create("src/core/env.lua", deps)
deps.services = create("src/core/services.lua", deps)
deps.notify = create("src/core/notify.lua", deps)
deps.config = create("src/core/config.lua", deps)
deps.store = create("src/core/store.lua", deps)
deps.wallcheck = create("src/core/wallcheck.lua", deps)
deps.entity = create("src/core/entity.lua", deps)
deps.remotes = create("src/core/remotes.lua", deps)
deps.hotbar = create("src/core/hotbar.lua", deps)
deps.prediction = create("src/core/prediction.lua", deps)
deps.draw = create("src/core/draw.lua", deps)
deps.guidraw = create("src/core/guidraw.lua", deps)
deps.icons = create("src/core/icons.lua", deps)
deps.core = create("src/core/core.lua", deps)

deps.helpers = create("src/helpers/init.lua", deps)

local manifest = execute("manifest.lua")
assert(type(manifest) == "table" and type(manifest.modules) == "table", "Invalid manifest")
deps.modules = {}
for _, entry in ipairs(manifest.modules) do
    deps.modules[entry.key] = create(entry.path, deps)
end

-- Register all 49 factories before mounting the GUI.
deps.module_registry = create("src/modules/init.lua", deps)

-- GUI source intentionally remains one closure to preserve its internal upvalues.
local gui_chunk, gui_err = loadstring(fetch("src/gui/main.lua"))
assert(gui_chunk, "GUI compile failed: " .. tostring(gui_err))
gui_chunk()

deps.adapter = create("src/adapter/init.lua", deps)
deps.runtime = create("src/runtime/init.lua", deps)
return deps.runtime
