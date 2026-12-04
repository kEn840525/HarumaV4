--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local profiler = deps.profiler
    local icons = (function()



local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Profiler = profiler

local Icons = {
	ready = false,
	available = false,
	_pool = {} :: { ImageLabel },
	_pool_size = 0,
	_cursor = 0,
	_requests = {} :: { IconRequest },
	_gui = nil :: ScreenGui?,
	_origin = nil :: Vector2?,
	_visible_count = 0,
}

local ICON_SIZE = 16





local function acquire(): ImageLabel?
	local cursor = Icons._cursor + 1
	if cursor > Icons._pool_size then
		return nil
	end
	Icons._cursor = cursor
	return Icons._pool[cursor]
end





local function flush()
	if #Icons._requests == 0 then
		for i = 1, Icons._visible_count do
			Icons._pool[i].Visible = false
		end
		Icons._visible_count = 0
		return
	end
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	
	
	
	local ox, oy = 0, 0
	if Icons._origin then
		ox, oy = Icons._origin.X, Icons._origin.Y
	end

	for _, request in Icons._requests do
		local label = acquire()
		if not label then
			break
		end
		if label.Image ~= request.asset then
			label.Image = request.asset
		end
		local size = request.size or ICON_SIZE
		label.Size = UDim2.fromOffset(size, size)
		label.Position = UDim2.fromOffset(request.position.x - ox, request.position.y - oy)
		label.Visible = true
		label.LayoutOrder = request.order
	end

	
	for i = Icons._cursor + 1, Icons._pool_size do
		Icons._pool[i].Visible = false
	end
	Icons._visible_count = Icons._cursor

	table.clear(Icons._requests)
	Icons._cursor = 0
end

RunService.RenderStepped:Connect(function()
	Profiler:measure("core.icons.flush", flush)
end)





function Icons.request(self: typeof(Icons), request: IconRequest)
	if not self.available then
		return
	end
	self._requests[#self._requests + 1] = request
end

function Icons.start(self: typeof(Icons))
	local gui = Instance.new("ScreenGui")
	gui.Name = "AdvanceIcons"
	gui.DisplayOrder = 9999998
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Global
	gui.ResetOnSpawn = false
	gui.Parent = Players.LocalPlayer.PlayerGui
	self._gui = gui
	self._origin = gui.AbsolutePosition

	local POOL = 64
	for i = 1, POOL do
		local label = Instance.new("ImageLabel")
		label.BackgroundTransparency = 1
		label.Visible = false
		label.Size = UDim2.fromOffset(ICON_SIZE, ICON_SIZE)
		label.Parent = gui
		self._pool[i] = label
	end
	self._pool_size = POOL

	self.available = true
	self.ready = true
end

function Icons.stop(self: typeof(Icons))
	if self._gui then
		self._gui:Destroy()
		self._gui = nil
	end
	table.clear(self._pool)
	table.clear(self._requests)
	self._pool_size = 0
	self.available = false
	self.ready = false
end

return Icons

    end)()
    return icons
end
