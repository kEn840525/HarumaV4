--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local profiler = deps.profiler
    local draw = (function()



local RunService = game:GetService("RunService")
local Profiler = profiler
type DrawingPrimitive = any

local Draw = {
	ready = false,
	available = false,
	_pool = {} :: { [DrawableKind]: { DrawingPrimitive } },
	_active = {} :: { DrawObject },
	_cursor = {} :: { [DrawableKind]: number },
}





local function new_primitive(kind: DrawableKind): DrawingPrimitive?
	local ok, obj = pcall(Drawing.new, kind :: any)
	if ok then
		return obj
	end
	return nil
end

local function acquire(kind: DrawableKind): DrawingPrimitive?
	local slot = Draw._pool[kind]
	if not slot then
		slot = {}
		Draw._pool[kind] = slot
		Draw._cursor[kind] = 0
	end

	local cursor = Draw._cursor[kind]
	cursor += 1
	Draw._cursor[kind] = cursor
	local obj = slot[cursor]
	if not obj then
		
		
		
		obj = new_primitive(kind)
		if obj then
			slot[cursor] = obj
		end
	end
	return obj
end





local function flush()
	if #Draw._active == 0 then
		return
	end
	for _, item in Draw._active do
		item.object.Visible = false
	end
	table.clear(Draw._active)
	for kind, slot in Draw._pool do
		Draw._cursor[kind] = 0
	end
end

RunService.RenderStepped:Connect(function()
	Profiler:measure("core.draw.flush", flush)
end)





function Draw.submit(self: typeof(Draw), kind: DrawableKind, props: { [string]: any }): DrawingPrimitive?
	local object = acquire(kind)
	if not object then
		return nil
	end

	
	for key, value in props do
		object[key] = value
	end
	object.Visible = true

	self._active[#self._active + 1] = {
		kind = kind,
		object = object,
		active = true,
	}

	return object
end

function Draw.start(self: typeof(Draw))
	self.available = type(Drawing) == "table" or type(Drawing) == "userdata"
	if not self.available then
		return
	end

	
	local kinds: { DrawableKind } = { "Square", "Line", "Text", "Circle", "Triangle", "Quad" }
	local SLAB = 128
	for _, kind in kinds do
		local slot = {}
		Draw._pool[kind] = slot
		Draw._cursor[kind] = 0
		for i = 1, SLAB do
			local obj = new_primitive(kind)
			if obj then
				slot[i] = obj
			end
		end
	end

	self.ready = true
end

function Draw.stop(self: typeof(Draw))
	for _, slot in self._pool do
		for _, obj in slot do
			pcall(function()
				obj:Remove()
			end)
		end
		table.clear(slot)
	end
	table.clear(self._pool)
	table.clear(self._active)
	self.ready = false
end

return Draw

    end)()
    return draw
end
