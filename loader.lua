--!nocheck
-- HarumaV4 loader v2
-- order: core -> helpers -> manifest/modules -> registry -> gui -> adapter -> runtime
local REPO     = "kEn840525/HarumaV4"
local BRANCH   = "main"
local BASE_URL = "https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/"

local FETCH_SEQ = 0

local function log(msg)
	warn("[HarumaV4] " .. tostring(msg))
end

if not loadstring then
	log("no loadstring on this executor, aborting")
	return
end

log("loader v2 — cache bust enabled")

-- raw CDN은 URL 전체(쿼리 포함) 기준 캐시 -> 매번 새 쿼리 = 항상 최신 파일
local function url(path)
	FETCH_SEQ = FETCH_SEQ + 1
	return BASE_URL .. path .. "?cb=" .. tostring(os.time()) .. "_" .. FETCH_SEQ
end

local function fetch(path)
	local ok, result = pcall(function()
		return game:HttpGet(url(path))
	end)
	-- executors return the raw "404: Not Found" body instead of erroring, filter it out
	if not ok or type(result) ~= "string" or #result == 0
		or result:sub(1, 3) == "404"
		or result:find("<!DOCTYPE", 1, true) then
		return nil, "failed to fetch " .. path .. " (missing file or wrong case?)"
	end
	return result
end

local function compile(path, source)
	local chunk, cerr = loadstring(source)
	if not chunk then
		error("[HarumaV4] compile error in " .. path .. " | " .. tostring(cerr), 0)
	end
	return chunk
end

local function execute(path)
	local source, err = fetch(path)
	if not source then
		error("[HarumaV4] " .. tostring(err), 0)
	end
	return compile(path, source)()
end

local function create(path, deps)
	local factory = execute(path)
	if type(factory) ~= "function" then
		error("[HarumaV4] " .. path .. " did not return a factory function", 0)
	end
	return factory(deps)
end

local okInit, initErr = pcall(function()
	local deps = {}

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

	local manifest = execute("manifest.lua")
	if type(manifest) ~= "table" or type(manifest.modules) ~= "table" then
		error("[HarumaV4] manifest.lua is malformed (expected a .modules table)", 0)
	end
	deps.manifest = manifest

	-- tolerant module load: missing or broken files are skipped, not fatal
	deps.modules = {}
	local loaded_count, skipped = 0, {}
	for i, entry in ipairs(manifest.modules) do
		local ent  = (type(entry) == "table") and entry or nil
		local name = tostring((ent and ent.name) or ("#" .. i))
		local key  = ent and ent.key
		local path = ent and ent.path
		if type(key) ~= "string" or #key == 0 or type(path) ~= "string" or #path == 0 then
			warn("[HarumaV4] manifest entry #" .. i .. " (" .. name .. ") malformed, skipped")
			skipped[#skipped + 1] = name .. "(malformed entry)"
		elseif deps.modules[key] then
			warn("[HarumaV4] duplicate module key '" .. key .. "', skipped")
			skipped[#skipped + 1] = name .. "(dup key)"
		else
			local ok_mod, result = pcall(create, path, deps)
			if ok_mod and type(result) == "function" then
				deps.modules[key] = result
				loaded_count = loaded_count + 1
			else
				local why = ok_mod and "did not return a factory function" or tostring(result)
				warn("[HarumaV4] skipped module " .. name .. " (" .. path .. ") | " .. why)
				skipped[#skipped + 1] = name
			end
		end
	end
	if #skipped > 0 then
		log("modules: " .. loaded_count .. " loaded, " .. #skipped .. " SKIPPED -> " .. table.concat(skipped, ", "))
	else
		log("modules: " .. loaded_count .. " loaded, none skipped")
	end

	-- every factory registered before the gui mounts
	deps.module_registry = create("src/modules/init.lua", deps)

	-- gui stays one closure on purpose, keeps its internal upvalues intact
	local gui_src, gui_fetch_err = fetch("src/gui/main.lua")
	if not gui_src then
		error("[HarumaV4] " .. tostring(gui_fetch_err), 0)
	end
	local gui_chunk = compile("src/gui/main.lua", gui_src)
	gui_chunk()
	local gui_entry = (getgenv and getgenv().__advance_gui) or nil
	if type(gui_entry) ~= "function" then
		error("[HarumaV4] gui loaded but __advance_gui missing", 0)
	end
	deps.gui_entry = gui_entry

	deps.adapter = create("src/adapter/init.lua", deps)
	deps.runtime = create("src/runtime/init.lua", deps)

	log("load complete")
	return deps.runtime
end)

if not okInit then
	log("load failed: " .. tostring(initErr))
	log("retry shortly — network hiccup or a file above failed")
end