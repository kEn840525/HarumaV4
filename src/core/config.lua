
--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local env = deps.env
    local config = (function()



local HttpService: any = game:GetService("HttpService")

local Config = {
	ready = false,
	place_id = game.PlaceId,
	root = "advance/configs",
	_env = nil :: typeof(env)?,
	_settings = {} :: { [string]: any },
	_save_timer = nil :: thread?,
}



local PRESETS: { [string]: any } = {}





local function sdk_path(self: typeof(Config)): string
	return ("%s/%d/_sdk.json"):format(self.root, self.place_id)
end

local function preset_path(self: typeof(Config), name: string): string
	return ("%s/%d/%s.json"):format(self.root, self.place_id, name)
end

local function ensure_dirs(self: typeof(Config))
	local fs = self._env and self._env.fs
	if not fs then
		return
	end
	fs.makefolder(self.root)
	fs.makefolder(("%s/%d"):format(self.root, self.place_id))
end





function Config.configure(self: typeof(Config), env: typeof(env))
	self._env = env
	ensure_dirs(self)
	self.ready = true
end


function Config.set_preset(self: typeof(Config), name: string, doc: any)
	PRESETS[name] = doc
end


function Config.seed_presets(self: typeof(Config))
	local fs = self._env and self._env.fs
	if not fs then
		return
	end
	ensure_dirs(self)
	for name, doc in PRESETS do
		local path = preset_path(self, name)
		if not fs.isfile(path) then
			local encoded: string = ""
			pcall(function()
				encoded = HttpService:JSONEncode(doc)
			end)
			if #encoded > 0 then
				fs.write(path, encoded)
			end
		end
	end
end



function Config.load_settings(self: typeof(Config))
	local fs = self._env and self._env.fs
	if not fs then
		return
	end
	local ok, data = fs.read(sdk_path(self))
	if not ok or not data then
		return
	end
	local decoded: any = nil
	pcall(function()
		decoded = HttpService:JSONDecode(data)
	end)
	if type(decoded) == "table" then
		self._settings = decoded
	end
end

function Config.save_settings(self: typeof(Config))
	local fs = self._env and self._env.fs
	if not fs then
		return
	end
	ensure_dirs(self)
	local encoded: string = ""
	pcall(function()
		encoded = HttpService:JSONEncode(self._settings)
	end)
	if #encoded > 0 then
		fs.write(sdk_path(self), encoded)
	end
end

function Config.get_setting(self: typeof(Config), key: string, fallback: any): any
	local value = self._settings[key]
	if value == nil then
		return fallback
	end
	return value
end

function Config.set_setting(self: typeof(Config), key: string, value: any)
	self._settings[key] = value
	
	if self._save_timer ~= nil then
		task.cancel(self._save_timer)
	end
	self._save_timer = task.delay(0.5, function()
		self._save_timer = nil
		self:save_settings()
	end)
end



function Config.start(self: typeof(Config))
	self:load_settings()
	self:seed_presets()
	self.ready = true
end

function Config.stop(self: typeof(Config))
	if self._save_timer ~= nil then
		task.cancel(self._save_timer)
		self._save_timer = nil
	end
	self:save_settings()
end

return Config

    end)()
    return config
end
