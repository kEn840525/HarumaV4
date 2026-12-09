--!nocheck
-- HarumaV4 loader v3
-- parallel fetch + teleport persistence + tolerant module load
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

log("loader v3 — parallel fetch + teleport queue")

local function url(path)
	FETCH_SEQ = FETCH_SEQ + 1
	return BASE_URL .. path .. "?cb=" .. tostring(os.time()) .. "_" .. FETCH_SEQ
end

local function is_good_source(src)
	return type(src) == "string" and #src > 0
		and src:sub(1, 3) ~= "404"
		and not src:find("<!DOCTYPE", 1, true)
end

-- 텔레포트 지속성: 최신 loader.lua를 큐에 적재 -> 다음 장소에서 자동 재실행 (체인 유지)
do
	local q = queue_on_teleport or (getgenv and getgenv().queue_on_teleport)
	if type(q) == "function" then
		task.spawn(function()
			local ok, src = pcall(function()
				return game:HttpGet(url("loader.lua"))
			end)
			if ok and is_good_source(src) then
				q(src)
				log("teleport persistence armed (auto re-execute after teleport)")
			else
				log("teleport queue fetch failed — persistence off this session")
			end
		end)
	else
		log("executor has no queue_on_teleport — persistence off (re-execute manually)")
	end
end

local function fetch_one(path)
	for attempt = 1, 2 do
		local ok, result = pcall(function()
			return game:HttpGet(url(path))
		end)
		if ok and is_good_source(result) then
			return result
		end
		if attempt == 1 then task.wait(0.15) end
	end
	warn("[HarumaV4] fetch failed: " .. path)
	return nil
end

-- 전부 동시 발사, 전부 끝날 때까지 대기. 반환: { [경로] = 소스 }
local function fetch_all(paths)
	local left = #paths
	local out = {}
	for _, p in ipairs(paths) do
		task.spawn(function()
			out[p] = fetch_one(p)
			left = left - 1
		end)
	end
	while left > 0 do
		task.wait(0.03)
	end
	return out
end

local function run_chunk(path, source)
	local chunk, cerr = loadstring(source)
	if not chunk then
		error("[HarumaV4] compile error in " .. path .. " | " .. tostring(cerr), 0)
	end
	return chunk()
end

local function run_factory(path, source, deps)
	local factory = run_chunk(path, source)
	if type(factory) ~= "function" then
		error("[HarumaV4] " .. path .. " did not return a factory function", 0)
	end
	return factory(deps)
end

-- 다운은 병렬, 실행은 이 순서 그대로 (의존성 보존)
local CORE = {
	{ key = "profiler",   path = "src/core/profiler.lua" },
	{ key = "env",        path = "src/core/env.lua" },
	{ key = "services",   path = "src/core/services.lua" },
	{ key = "notify",     path = "src/core/notify.lua" },
	{ key = "config",     path = "src/core/config.lua" },
	{ key = "store",      path = "src/core/store.lua" },
	{ key = "wallcheck",  path = "src/core/wallcheck.lua" },
	{ key = "entity",     path = "src/core/entity.lua" },
	{ key = "remotes",    path = "src/core/remotes.lua" },
	{ key = "hotbar",     path = "src/core/hotbar.lua" },
	{ key = "prediction", path = "src/core/prediction.lua" },
	{ key = "draw",       path = "src/core/draw.lua" },
	{ key = "guidraw",    path = "src/core/guidraw.lua" },
	{ key = "icons",      path = "src/core/icons.lua" },
	{ key = "core",       path = "src/core/core.lua" },
	{ key = "helpers",    path = "src/helpers/init.lua" },
}

local okInit, initErr = pcall(function()
	local deps = {}
	local t0 = os.clock()

	-- burst 1: core 16개 + 파이프라인 파일 5개 동시 다운
	local burst1 = {}
	for _, c in ipairs(CORE) do burst1[#burst1 + 1] = c.path end
	burst1[#burst1 + 1] = "manifest.lua"
	burst1[#burst1 + 1] = "src/modules/init.lua"
	burst1[#burst1 + 1] = "src/gui/main.lua"
	burst1[#burst1 + 1] = "src/adapter/init.lua"
	burst1[#burst1 + 1] = "src/runtime/init.lua"

	local src1 = fetch_all(burst1)

	-- core: 원래 빌드 순서 그대로 실행
	for _, c in ipairs(CORE) do
		local s = src1[c.path]
		if not s then
			error("[HarumaV4] core fetch failed: " .. c.path, 0)
		end
		deps[c.key] = run_factory(c.path, s, deps)
	end

	local manifest_src = src1["manifest.lua"]
	if not manifest_src then
		error("[HarumaV4] fetch failed: manifest.lua", 0)
	end
	local manifest = run_chunk("manifest.lua", manifest_src)
	if type(manifest) ~= "table" or type(manifest.modules) ~= "table" then
		error("[HarumaV4] manifest.lua is malformed (expected a .modules table)", 0)
	end
	deps.manifest = manifest

	-- burst 2: 모듈 52개 동시 다운
	local module_paths = {}
	for _, entry in ipairs(manifest.modules) do
		if type(entry) == "table" and type(entry.path) == "string" then
			module_paths[#module_paths + 1] = entry.path
		end
	end
	local module_src = fetch_all(module_paths)

	-- 관용 모듈 로드: 매니페스트 순서대로 실행, 깨진 건 스킵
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
		elseif not module_src[path] then
			warn("[HarumaV4] skipped module " .. name .. " (" .. path .. ") | fetch failed")
			skipped[#skipped + 1] = name
		else
			local ok_mod, result = pcall(run_factory, path, module_src[path], deps)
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

	local registry_src = src1["src/modules/init.lua"]
	if not registry_src then
		error("[HarumaV4] fetch failed: src/modules/init.lua", 0)
	end
	deps.module_registry = run_factory("src/modules/init.lua", registry_src, deps)

	local gui_src = src1["src/gui/main.lua"]
	if not gui_src then
		error("[HarumaV4] fetch failed: src/gui/main.lua", 0)
	end
	run_chunk("src/gui/main.lua", gui_src)
	local gui_entry = (getgenv and getgenv().__advance_gui) or nil
	if type(gui_entry) ~= "function" then
		error("[HarumaV4] gui loaded but __advance_gui missing", 0)
	end
	deps.gui_entry = gui_entry

	local adapter_src = src1["src/adapter/init.lua"]
	if not adapter_src then
		error("[HarumaV4] fetch failed: src/adapter/init.lua", 0)
	end
	deps.adapter = run_factory("src/adapter/init.lua", adapter_src, deps)

	local runtime_src = src1["src/runtime/init.lua"]
	if not runtime_src then
		error("[HarumaV4] fetch failed: src/runtime/init.lua", 0)
	end
	deps.runtime = run_factory("src/runtime/init.lua", runtime_src, deps)

	log("load complete in " .. string.format("%.2f", os.clock() - t0) .. "s")
	return deps.runtime
end)

if not okInit then
	log("load failed: " .. tostring(initErr))
	log("retry shortly — network hiccup or a file above failed")
end