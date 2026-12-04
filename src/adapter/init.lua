
--!nocheck
-- GUI/config adapter extracted with an explicit Core dependency.
return function(deps)
    local core = deps.core
    local adapter = (function()



local Advance = core
local Env = Advance.env
local fs = Env.fs



if not (Env and Env.capabilities and Env.capabilities.getgenv) then
	return nil
end



local function gui_thunk(): any
	return (getgenv().__advance_gui)()
end

local GUI_ROOT = "advance/configs"








local function rewrite_path(path: string): string
	local rest = path:gsub("^newvape/profiles/", "")
	rest = rest:gsub("%.txt$", ".json")
	
	
	if rest:find("%.gui%.json$") then
		return GUI_ROOT .. "/gui.json"
	end
	
	
	
	return GUI_ROOT .. "/" .. rest
end

local function legacy_profile_path(path: string): string?
	local rest = path:gsub("^newvape/profiles/", "")
	rest = rest:gsub("%.txt$", ".json")
	if rest:find("%.gui%.json$") then return nil end
	local name, place = rest:match("^(.-)(%d+)%.json$")
	if name and place then
		return ("%s/%s.json"):format(GUI_ROOT, name)
	end
	return nil
end





local g_env: any = getgenv()
if not g_env.__advance_config_mem then
	g_env.__advance_config_mem = {}
end
local mem_store: { [string]: string } = g_env.__advance_config_mem

local function fs_available()
	return Advance.env and Advance.env.capabilities
		and Advance.env.capabilities.writefile == true
		and Advance.env.capabilities.readfile == true
end





getgenv().isfile = function(path: string)
	local rp = rewrite_path(path)
	if mem_store[rp] or fs.isfile(rp) then return true end
	local legacy = legacy_profile_path(path)
	return legacy ~= nil and (mem_store[legacy] ~= nil or fs.isfile(legacy))
end

getgenv().readfile = function(path: string)
	local rp = rewrite_path(path)
	if mem_store[rp] then
		return mem_store[rp]
	end
	local ok, data = fs.read(rp)
	if ok then return data end
	local legacy = legacy_profile_path(path)
	if legacy then
		if mem_store[legacy] then return mem_store[legacy] end
		local legacy_ok, legacy_data = fs.read(legacy)
		if legacy_ok then return legacy_data end
	end
	error(("readfile: %s not found"):format(rp), 2)
end

getgenv().writefile = function(path: string, data: string)
	local rp = rewrite_path(path)
	mem_store[rp] = data
	if fs_available() then
		fs.makefolder(rp:match("^(.*)[/\\]") or GUI_ROOT)
		fs.write(rp, data)
	end
end

getgenv().delfile = function(path: string)
	local rp = rewrite_path(path)
	mem_store[rp] = nil
	if fs_available() then
		fs.delfile(rp)
	end
end

getgenv().makefolder = function(path: string)
	if fs_available() then
		fs.makefolder(rewrite_path(path))
	end
end

getgenv().isfolder = function(path: string)
	if fs_available() then
		return fs.isfolder(rewrite_path(path))
	end
	return true
end












local real_getcustomasset = getgenv().getcustomasset
getgenv().getcustomasset = nil
local vape = gui_thunk()
getgenv().getcustomasset = real_getcustomasset


Advance.notify.set_sink(Advance.notify, function(title, text, kind, duration)
	pcall(function()
		vape:CreateNotification(title, text, duration or 5, kind)
	end)
end)












if Advance.config then
	Advance.config.seed_presets(Advance.config)
end





local function is_in_match(): boolean
	
	return game.PlaceId ~= 6872265039
end

local lobby_load = not is_in_match()
local startup_gate: any = {
	active = not lobby_load,
	deferred = {},
	released = false,
}
function startup_gate.release()
	if startup_gate.released then return end
	startup_gate.released = true
	startup_gate.active = false
	for _, item in pairs(startup_gate.deferred) do
		if item.enabled and item.handler then
			task.spawn(item.handler, true)
		end
	end
	table.clear(startup_gate.deferred)
end
Advance.startup_gate = startup_gate

Advance.modules.mount(Advance.modules, Advance, vape)







if lobby_load then
	print("[Advance] lobby detected; loading saved modules in 5 seconds")
	task.wait(5)
else
	print("[Advance] in match; loading saved modules instantly")
end
pcall(function()
	vape:Load()
end)

if not lobby_load then
	local function release_after_five_seconds()
		task.delay(5, function()
			if startup_gate.active then startup_gate.release() end
		end)
	end
	local matchdodge = vape.Modules and vape.Modules.MatchDodge
	local options = matchdodge and matchdodge.Options
	local region = options and options.Region and options.Region.Value
	local action = options and options.Action and options.Action.Value
	if not matchdodge or not matchdodge.Enabled or region == "Any" or action == "Nothing" then
		release_after_five_seconds()
	end
end







local function autosave()
	pcall(function()
		if vape and vape.Loaded then
			vape:Save()
		end
	end)
end


task.spawn(function()
	task.wait(2)
	autosave()
end)


local closing = false
task.spawn(function()
	while not closing do
		task.wait(5)
		autosave()
	end
end)

pcall(function()
	game:BindToClose(function()
		closing = true
		autosave()
	end)
end)

return vape

    end)()
    return adapter
end
