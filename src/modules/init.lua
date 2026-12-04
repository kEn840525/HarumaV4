--!nocheck
-- Registers every module listed in manifest.lua with Core.ModuleRegistry.
return function(deps)
	local core = deps.core
	local manifest = deps.manifest

	if type(manifest) ~= "table" or type(manifest.modules) ~= "table" then
		error("src/modules/init.lua: deps.manifest missing or malformed")
	end

	for _, entry in ipairs(manifest.modules) do
		local result = deps.modules[entry.key]
		if result ~= nil then
			core.modules.register(core.modules, entry.name, entry.category, result)
		else
			warn("[init] manifest entry has no loaded module: " .. tostring(entry.key))
		end
	end

	return core.modules
end
