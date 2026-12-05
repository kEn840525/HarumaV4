--!nocheck
-- HarumaV4 loader
-- order: core -> helpers -> manifest/modules -> registry -> gui -> adapter -> runtime
local REPO     = "kEn840525/HarumaV4"
local BRANCH   = "main"
local BASE_URL = "https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/"
-- file cache, cold start pulls ~70 files so this keeps restarts fast
-- bump the V number to force a full refresh, cache also self-expires after 1h
-- modules + manifest never touch the cache so overwritten files show up instantly
local CACHE_MARK = "--HV4_FILE_CACHE_V4"
local CACHE_TTL  = 3600
local CACHE_DIR  = "harumav4_cache"
local function log(msg)
	warn("[HarumaV4] " .. tostring(msg))
end
if not loadstring then
	log("no loadstring on this executor, aborting")
	return
end
local wf, rf, mkf
local fsOK = false
do
	local ok = pcall(function()
		writefile("hv4_probe.tmp", "1")
		delfile("hv4_probe.tmp")
	end)
	if ok then
		fsOK = true
		wf, rf, mkf = writefile, readfile, makefolder
		pcall(mkf, CACHE_DIR)
	end
end
local function cacheName(path)
	return CACHE_DIR .. "/" .. path:gsub("[^%w]", "_") .. ".lua"
end
local function fetch(path, no_cache)
	-- cache first: MARK + timestamp + body (skipped when no_cache)
	if fsOK and not no_cache then
		local ok, c = pcall(rf, cacheName(path))
		if ok and type(c) == "string" and c:sub(1, #CACHE_MARK) == CACHE_MARK then
			local rest = c:sub(#CACHE_MARK + 2)
			local tStr = rest:match("^(%d+)\n")
			if tStr and (os.time() - (tonumber(tStr) or 0)) < CACHE_TTL then
				local body = rest:sub(#tStr + 2)
				if #body > 0 and body:sub(1, 3) ~= "404" then
					return body
				end
			end
		end
	end
	local ok, result = pcall(function()
		return game:HttpGet(BASE_URL .. path)
	end)
	-- executors return the raw "404: Not Found" body instead of erroring, filter it out
	if not ok or type(result) ~= "string" or #result == 0
		or result:sub(1, 3) == "404"
		or result:find("<!DOCTYPE", 1, true) then
		return nil, "failed to fetch " .. path .. " (missing file or wrong case?)"
	end
	if fsOK and not no_cache then
		pcall(wf, cacheName(path), CACHE_MARK .. "\n" .. tostring(os.time()) .. "\n" .. result)
	end
	return result
end
local function execute(path, no_cache)
	local source, err = fetch(path, no_cache)
	if not source then
		error("[HarumaV4] " .. tostring(err), 0)
	end
	local chunk, cerr = loadstring(source)
	if not chunk then
		error("[HarumaV4] compile error in " .. path .. " | " .. tostring(cerr), 0)
	end
	return chunk()
end
local function create(path, deps, no_cache)
	local factory = execute(path, no_cache)
	if type(factory) ~= "function" then
		error("[HarumaV4] " .. path .. " did not return a factory function", 0)
	end
	return factory(deps)
end
local okInit, initErr = pcall(function()
	local deps = {}
	-- core, original build order
	deps.profiler   = create("src/core/profiler.lua",   deps)
	deps.env        = create("src/core/env.lua",        deps)
	deps.services   = create("src/core/services.lua",   deps)
	deps.notify     = create("src/core/notify.lua",     deps)
	deps.config     = create("src/core/config.lua",     deps)
	deps.store      = create("src/core/store.lua",      deps)
	deps.wallcheck  = create("src/core/wallcheck.lua",  deps)
	deps.entity     = create("src/core/entity.lua",     deps)
	deps.remotes    = create("src/core/remotes.lua",    deps)
	deps.hotbar     = create("src/core/hotbar.lua",     deps)
	deps.prediction = create("src/core/prediction.lua", deps)
	deps.draw       = create("src/core/draw.lua",       deps)
	deps.guidraw    = create("src/core/guidraw.lua",    deps)
	deps.icons      = create("src/core/icons.lua",      deps)
	deps.core       = create("src/core/core.lua",       deps)
	deps.helpers    = create("src/helpers/init.lua",    deps)
	-- modules + manifest are always fetched fresh so overwritten files show up instantly
	local manifest = execute("manifest.lua", true)
	if type(manifest) ~= "table" or type(manifest.modules) ~= "table" then
		error("[HarumaV4] manifest.lua is malformed (expected a .modules table)", 0)
	end
	-- tolerant module load: missing or broken files are skipped, not fatal
	deps.manifest = manifest
	deps.modules = {}
	for _, entry in ipairs(manifest.modules) do
		local ok_mod, result = pcall(create, entry.path, deps, true)
		if ok_mod and type(result) == "function" then
			deps.modules[entry.key] = result
		else
			local why = ok_mod and "did not return a factory function" or tostring(result)
			warn("[HarumaV4] skipped module " .. tostring(entry.name) .. " (" .. tostring(entry.path) .. ") | " .. why)
		end
	end
	-- every factory registered before the gui mounts
	deps.module_registry = create("src/modules/init.lua", deps)
	-- gui stays one closure on purpose, keeps its internal upvalues intact
	local gui_src = fetch("src/gui/main.lua")
	if not gui_src then
		error("[HarumaV4] failed to fetch src/gui/main.lua", 0)
	end
	local gui_chunk, gui_err = loadstring(gui_src)
	if not gui_chunk then
		error("[HarumaV4] gui compile error | " .. tostring(gui_err), 0)
	end
	gui_chunk()
	deps.adapter = create("src/adapter/init.lua", deps)
	deps.runtime = create("src/runtime/init.lua", deps)
	return deps.runtime
end)
if not okInit then
	log("load failed: " .. tostring(initErr))
	log("if the repo was pushed <5 min ago this is most likely raw cache, retry in a bit")
end
