--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local profiler = deps.profiler
    local guidraw = (function()



	local RunService = game:GetService("RunService")
	local CoreGui = game:GetService("CoreGui")
	local Players = game:GetService("Players")
local Profiler = profiler

	
	
	local function get_coregui()
		if cloneref then
			local ok, ref = pcall(cloneref, CoreGui)
			if ok and ref then
				return ref
			end
		end
		return CoreGui
	end

local GuiDraw = {
	ready = false,
	available = false,
	_pool = {} :: { [string]: { any } },
	_active = {} :: { any },
	_cursor = {} :: { [string]: number },
	_screen = nil :: ScreenGui?,
}


local KINDS = { "Square", "Line", "Text" }

local function new_frame(kind: string): any
	if kind == "Text" then
		return Instance.new("TextLabel")
	end
	return Instance.new("Frame")
end

local function acquire(kind: string): any
	local slot = GuiDraw._pool[kind]
	if not slot then
		slot = {}
		GuiDraw._pool[kind] = slot
		GuiDraw._cursor[kind] = 0
	end
	local cursor = GuiDraw._cursor[kind]
	cursor += 1
	GuiDraw._cursor[kind] = cursor
	local obj = slot[cursor]
	if not obj then
		obj = new_frame(kind)
		obj.Visible = false
		obj.BackgroundColor3 = Color3.new(1, 1, 1)
		obj.BackgroundTransparency = 1
		obj.BorderSizePixel = 0
		obj.Parent = GuiDraw._screen
		slot[cursor] = obj
	end
	return obj
end

local function flush()
	if #GuiDraw._active == 0 then
		return
	end
	for _, item in GuiDraw._active do
		item.Visible = false
	end
	table.clear(GuiDraw._active)
	for kind, _ in GuiDraw._pool do
		GuiDraw._cursor[kind] = 0
	end
end

RunService.RenderStepped:Connect(function()
	Profiler:measure("core.guidraw.flush", flush)
end)

local function submit(self: typeof(GuiDraw), kind: string, props: { [string]: any }): any?
	local frame = acquire(kind)
	if not frame then
		return nil
	end
	local pos: Vector2 = props.Position :: Vector2
	local size: Vector2 = props.Size :: Vector2

	if kind == "Square" then
		frame.BackgroundTransparency = props.Transparency or 0
		frame.BackgroundColor3 = props.Color or Color3.new(1, 1, 1)
		frame.Position = UDim2.fromOffset(math.round(pos.X), math.round(pos.Y))
		frame.Size = UDim2.fromOffset(math.max(math.round(size.X), 1), math.max(math.round(size.Y), 1))
	elseif kind == "Line" then
		
		local from: Vector2 = props.From
		local to: Vector2 = props.To
		local dx = to.X - from.X
		local dy = to.Y - from.Y
		local len = math.sqrt(dx * dx + dy * dy)
		if len < 1 then
			return nil
		end
		local angle = math.deg(math.atan2(dy, dx))
		frame.BackgroundTransparency = props.Transparency or 0
		frame.BackgroundColor3 = props.Color or Color3.new(1, 1, 1)
		frame.Rotation = angle
		frame.Position = UDim2.fromOffset(math.round(from.X), math.round(from.Y))
		frame.Size = UDim2.fromOffset(math.round(len), math.max(math.round(props.Thickness or 1), 1))
		frame.AnchorPoint = Vector2.new(0, 0.5)
	elseif kind == "Text" then
		frame.Text = props.Text or ""
		frame.TextColor3 = props.Color or Color3.new(1, 1, 1)
		frame.TextSize = props.Size or 14
		frame.BackgroundTransparency = 1
		frame.Position = UDim2.fromOffset(math.round(pos.X), math.round(pos.Y))
		frame.Size = UDim2.new(0, 200, 0, 20)
		frame.TextXAlignment = props.Align or Enum.TextXAlignment.Left
		frame.TextStrokeTransparency = 0.6
	end

	frame.Visible = true
	GuiDraw._active[#GuiDraw._active + 1] = frame
	return frame
end

function GuiDraw.start(self: typeof(GuiDraw))
	
	local ok, screen = pcall(function()
		return Instance.new("ScreenGui")
	end)
	if not ok or not screen then
		self.available = false
		return
	end
	local parent_ok = false
	
	
	screen.Name = "AdvanceGuiDraw"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 999
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Global
	screen.OnTopOfCoreBlur = true
	local lplr = Players.LocalPlayer
	local player_gui = lplr and lplr:FindFirstChild("PlayerGui")
	local targets = { player_gui, get_coregui() }
	for _, candidate in targets do
		if candidate then
			local ok_parent = pcall(function()
				screen.Parent = candidate
			end)
			if ok_parent then
				parent_ok = true
				break
			end
		end
	end
	if not parent_ok then
		pcall(function()
			screen:Destroy()
		end)
		self.available = false
		return
	end
	self._screen = screen

	for _, kind in KINDS do
		local slot = {}
		GuiDraw._pool[kind] = slot
		GuiDraw._cursor[kind] = 0
		for i = 1, 256 do
			local obj = new_frame(kind)
			obj.Visible = false
			obj.BackgroundColor3 = Color3.new(1, 1, 1)
			obj.BackgroundTransparency = 1
			obj.BorderSizePixel = 0
			obj.Parent = screen
			slot[i] = obj
		end
	end

	self.ready = true
	self.available = true
end

function GuiDraw.stop(self: typeof(GuiDraw))
	for _, slot in self._pool do
		for _, obj in slot do
			pcall(function()
				obj:Destroy()
			end)
		end
		table.clear(slot)
	end
	table.clear(self._pool)
	table.clear(self._active)
	if self._screen then
		pcall(function()
			self._screen:Destroy()
		end)
		self._screen = nil
	end
	self.ready = false
	self.available = false
end

GuiDraw.submit = submit

return GuiDraw

    end)()
    return guidraw
end
