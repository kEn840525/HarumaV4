--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local wallcheck = (function()



local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local WallCheck = {
	ready = true,
}





local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude




params.RespectCanCollide = true



local base_filter: { Instance } = {}
local base_dirty = true

local function mark_base_dirty()
	base_dirty = true
end

Players.PlayerAdded:Connect(function(player)
	mark_base_dirty()
	player.CharacterAdded:Connect(mark_base_dirty)
	player.CharacterRemoving:Connect(mark_base_dirty)
end)
Players.PlayerRemoving:Connect(mark_base_dirty)
for _, player in Players:GetPlayers() do
	player.CharacterAdded:Connect(mark_base_dirty)
	player.CharacterRemoving:Connect(mark_base_dirty)
end

local function rebuild_base()
	table.clear(base_filter)
	for _, player in Players:GetPlayers() do
		if player.Character and player.Character.Parent then
			base_filter[#base_filter + 1] = player.Character
		end
	end
	base_dirty = false
end

local function ensure_base()
	if base_dirty then
		rebuild_base()
	end
end

local filter_cache: { Instance } = {}




local function build_filter(extra: { Instance }?, hit: { Instance }?, ignore_chars: boolean)
	table.clear(filter_cache)
	if not ignore_chars then
		for _, inst in base_filter do
			filter_cache[#filter_cache + 1] = inst
		end
	end
	if extra then
		for _, inst in extra do
			if inst and inst.Parent then
				local dup = false
				for _, b in filter_cache do
					if b == inst then
						dup = true
						break
					end
				end
				if not dup then
					filter_cache[#filter_cache + 1] = inst
				end
			end
		end
	end
	if hit then
		for _, inst in hit do
			for i = #filter_cache, 1, -1 do
				if filter_cache[i] == inst then
					table.remove(filter_cache, i)
				end
			end
		end
	end
	params.FilterDescendantsInstances = filter_cache
end













function WallCheck.raycast(self: typeof(WallCheck), origin: Vector3, dir: Vector3, opts: any?): RaycastResult?
	local extra = opts and opts.extra or nil
	local hit = opts and opts.hit or nil
	local ignore_chars = (opts and opts.ignore_chars) == true
	ensure_base()

	build_filter(extra, hit, ignore_chars)
	local ok, result = pcall(Workspace.Raycast, Workspace, origin, dir, params)
	if ok then
		return result
	end
	
	
	rebuild_base()
	build_filter(extra, hit, ignore_chars)
	local ok2, result2 = pcall(Workspace.Raycast, Workspace, origin, dir, params)
	return ok2 and result2 or nil
end









local VISIBLE_THRESHOLD = 0.3



local CACHE_TTL = 0.125
local MOVE_INVALIDATE = 0.75




local function sample_points(box: any, origin: Vector3): { Vector3 }
	local center = box.center
	local top_y = box.max.Y
	local bot_y = box.min.Y

	
	local to_target = center - origin
	local dir_xz = Vector3.new(to_target.X, 0, to_target.Z)
	local dir = dir_xz.Magnitude > 0.001 and dir_xz.Unit or Vector3.new(1, 0, 0)
	local perp = Vector3.new(-dir.Z, 0, dir.X)
	local half_w = (box.max.X - box.min.X) * 0.5
	if half_w < 0.15 then
		half_w = 0.15
	end

	local mid_y = (top_y + bot_y) * 0.5
	local head_y = top_y - 0.05
	local feet_y = bot_y + 0.05

	local pts: { Vector3 } = {
		center,
		Vector3.new(center.X, head_y, center.Z),
		Vector3.new(center.X, mid_y + (top_y - mid_y) * 0.5, center.Z),
		Vector3.new(center.X, feet_y, center.Z),
		Vector3.new(center.X, mid_y, center.Z) + perp * half_w,
		Vector3.new(center.X, mid_y, center.Z) - perp * half_w,
		Vector3.new(center.X, head_y, center.Z) + perp * (half_w * 0.5),
	}
	return pts
end





local cache: any = setmetatable({}, { __mode = "k" })

local function cache_get(ent: any, origin: Vector3, now: number): (boolean, number)
	local c = cache[ent]
	if not c then
		return false, -1
	end
	if now - c.at > CACHE_TTL then
		return false, -1
	end
	local moved = (origin - c.origin).Magnitude
	if moved > MOVE_INVALIDATE then
		return false, -1
	end
	if c.box_age ~= ent.box_age then
		return false, -1
	end
	return true, c.fraction
end

local function cache_set(ent: any, origin: Vector3, fraction: number, now: number)
	cache[ent] = {
		at = now,
		origin = origin,
		fraction = fraction,
		box_age = ent.box_age,
	}
end








local function point_clear(self: typeof(WallCheck), origin: Vector3, point: Vector3, hit: { Instance }?): boolean
	local result = self:raycast(origin, point - origin, { hit = hit })
	if result == nil then
		return true
	end
	if not hit then
		return false
	end
	local inst = result.Instance
	for _, h in hit do
		if inst == h or (h and inst:IsDescendantOf(h)) then
			return true
		end
	end
	return false
end


function WallCheck.fraction(self: typeof(WallCheck), origin: Vector3, ent: any): number
	local now = os.clock()
	local hit_cache, cached_frac = cache_get(ent, origin, now)
	if hit_cache then
		return cached_frac
	end

	local box = ent.box
	if not box then
		return 0
	end

	
	
	local hit = ent.character and { ent.character } or nil

	
	if point_clear(self, origin, box.center, hit) then
		cache_set(ent, origin, 1, now)
		return 1
	end

	
	local pts = sample_points(box, origin)
	local clear_count = 0
	for i = 2, #pts do
		if point_clear(self, origin, pts[i], hit) then
			clear_count += 1
		end
	end
	local fraction = (clear_count + 0) / (#pts - 1)

	cache_set(ent, origin, fraction, now)
	return fraction
end


function WallCheck.clear(self: typeof(WallCheck), origin: Vector3, ent: any): boolean
	return self:fraction(origin, ent) >= VISIBLE_THRESHOLD
end


function WallCheck.visible(self: typeof(WallCheck), origin: Vector3, ent: any): boolean
	return self:clear(origin, ent)
end






function WallCheck.point(self: typeof(WallCheck), origin: Vector3, point: Vector3, ent: any): boolean
	return point_clear(self, origin, point, ent and ent.character and { ent.character } or nil)
end


function WallCheck.can_hit(self: typeof(WallCheck), origin: Vector3, point: Vector3, ent: any): boolean
	return self:point(origin, point, ent)
end


function WallCheck.flush(self: typeof(WallCheck))
	table.clear(cache)
	table.clear(filter_cache)
end



local _last_flush = 0
RunService.RenderStepped:Connect(function()
	local now = os.clock()
	if now - _last_flush > 30 then
		_last_flush = now
		WallCheck.flush(WallCheck)
	end
end)

return WallCheck

    end)()
    return wallcheck
end
