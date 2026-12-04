--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local env = (function()



local Capabilities: ExecutorCapabilities = {
	full_debug = false,
	newcclosure = false,
	getcustomasset = false,
	getgenv = false,
	isfile = false,
	readfile = false,
	writefile = false,
	makefolder = false,
	listfiles = false,
	delfile = false,
	isfolder = false,
	identifyexecutor = false,
	getthreadidentity = false,
	setthreadidentity = false,
	cloneref = false,
	mousemoverel = false,
	checkcaller = false,
	isnetworkowner = false,
	queue_on_teleport = false,
	drawing = false,
	executor_name = "unknown",
}








local global: any = {}
pcall(function()
	global = getfenv(1) or {}
end)

if type(global) ~= "table" then
	global = {}
end

if type(global.getgenv) == "function" then
	local getgenv_fn: any = global.getgenv
	local g = getgenv_fn()
	if type(g) == "table" then
		
		local merged: any = {}
		for k, v in g do
			merged[k] = v
		end
		for k, v in global do
			merged[k] = v
		end
		global = merged
		Capabilities.getgenv = true
	end
end

if type(_G) == "table" then
	for k, v in (_G :: any) do
		if global[k] == nil then
			global[k] = v
		end
	end
end

local function probe(name: string): boolean
	return type(global[name]) == "function"
end

Capabilities.full_debug = probe("hookmetamethod") and probe("getproto") and probe("getconstants")
Capabilities.newcclosure = probe("newcclosure")
Capabilities.getcustomasset = probe("getcustomasset")
Capabilities.isfile = probe("isfile")
Capabilities.readfile = probe("readfile")
Capabilities.writefile = probe("writefile")
Capabilities.makefolder = probe("makefolder")
Capabilities.listfiles = probe("listfiles")
Capabilities.delfile = probe("delfile")
Capabilities.isfolder = probe("isfolder")
Capabilities.identifyexecutor = probe("identifyexecutor")
Capabilities.getthreadidentity = probe("getthreadidentity")
Capabilities.setthreadidentity = probe("setthreadidentity")
Capabilities.cloneref = probe("cloneref")
Capabilities.mousemoverel = probe("mousemoverel")
Capabilities.checkcaller = probe("checkcaller")
Capabilities.isnetworkowner = probe("isnetworkowner")
Capabilities.queue_on_teleport = probe("queue_on_teleport")
Capabilities.drawing = type(global.Drawing) == "table" or type(global.Drawing) == "userdata"

if Capabilities.identifyexecutor then
	pcall(function()
		local name = tostring(global.identifyexecutor())
		if type(name) == "string" and #name > 0 then
			Capabilities.executor_name = name
		end
	end)
end





local function fn(name: string)
	if type(global[name]) == "function" then
		return global[name]
	end
	return nil
end

local Env = {
	capabilities = Capabilities,

	
	getgenv = fn("getgenv"),
	isfile = fn("isfile"),
	readfile = fn("readfile"),
	writefile = fn("writefile"),
	makefolder = fn("makefolder"),
	listfiles = fn("listfiles"),
	delfile = fn("delfile"),
	isfolder = fn("isfolder"),
	getcustomasset = fn("getcustomasset"),
	identifyexecutor = fn("identifyexecutor"),
	setthreadidentity = fn("setthreadidentity"),
	getthreadidentity = fn("getthreadidentity"),
	hookmetamethod = fn("hookmetamethod"),
	newcclosure = fn("newcclosure"),
	mousemoverel = fn("mousemoverel"),
	checkcaller = fn("checkcaller"),
	isnetworkowner = fn("isnetworkowner"),
	queue_on_teleport = fn("queue_on_teleport"),
	cloneref = fn("cloneref"),
}

local function clone_ref(instance: Instance?): Instance?
	if Env.cloneref and instance then
		pcall(function()
			return Env.cloneref(instance)
		end)
	end
	return instance
end
Env.cloneref_safe = clone_ref





local function safe_read(path: string): (boolean, string?)
	if Capabilities.readfile then
		local ok, data = pcall(global.readfile, path)
		if ok and type(data) == "string" then
			return true, data
		end
	end
	return false, nil
end

local function safe_write(path: string, data: string): boolean
	if Capabilities.writefile then
		local ok = pcall(global.writefile, path, data)
		return ok == true
	end
	return false
end

local function safe_makefolder(path: string): boolean
	if Capabilities.makefolder then
		local ok = pcall(global.makefolder, path)
		return ok == true
	end
	return false
end

local function safe_isfolder(path: string): boolean
	if Capabilities.isfolder then
		local ok, res = pcall(global.isfolder, path)
		return ok == true and res == true
	end
	return false
end

local function safe_isfile(path: string): boolean
	if Capabilities.isfile then
		local ok, res = pcall(global.isfile, path)
		return ok == true and res == true
	end
	return false
end

local function safe_listfiles(path: string): { string }
	if Capabilities.listfiles then
		local ok, res = pcall(global.listfiles, path)
		if ok and type(res) == "table" then
			return res
		end
	end
	return {}
end

local function safe_delfile(path: string): boolean
	if Capabilities.delfile then
		local ok = pcall(global.delfile, path)
		return ok == true
	end
	return false
end

Env.fs = {
	read = safe_read,
	write = safe_write,
	makefolder = safe_makefolder,
	isfolder = safe_isfolder,
	isfile = safe_isfile,
	listfiles = safe_listfiles,
	delfile = safe_delfile,
}

return Env

    end)()
    return env
end
