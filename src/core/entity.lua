--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local wallcheck = deps.wallcheck
    local profiler = deps.profiler
    local entity = (function()



type SortFn = (a: Entity, b: Entity) -> boolean

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local WallCheck = wallcheck
local Profiler = profiler

local EntityService = {
	ready = false,
	list = {},
	is_alive = false,
	_next_id = 1,
}
EntityService.list = {} :: { Entity }
EntityService.by_character = {} :: { [Model]: Entity }
EntityService.by_player = {} :: { [Player]: Entity }
EntityService._connections = {} :: { RBXScriptConnection }
EntityService.local_entity = nil :: Entity?
EntityService.is_alive = false
EntityService.ready = false



EntityService._event_listeners = {
	added = {} :: { (any) -> () },
	removed = {} :: { (any) -> () },
}
EntityService.Events = {
	EntityAdded = {
		Connect = function(_: any, fn: (any) -> ())
			table.insert(EntityService._event_listeners.added, fn)
			return {
				Disconnect = function()
					local idx = table.find(EntityService._event_listeners.added, fn)
					if idx then
						table.remove(EntityService._event_listeners.added, idx)
					end
				end,
			}
		end,
		Fire = function(_: any, ent: any)
			for _, fn in EntityService._event_listeners.added do
				pcall(fn, ent)
			end
		end,
	},
	EntityRemoved = {
		Connect = function(_: any, fn: (any) -> ())
			table.insert(EntityService._event_listeners.removed, fn)
			return {
				Disconnect = function()
					local idx = table.find(EntityService._event_listeners.removed, fn)
					if idx then
						table.remove(EntityService._event_listeners.removed, idx)
					end
				end,
			}
		end,
		Fire = function(_: any, ent: any)
			for _, fn in EntityService._event_listeners.removed do
				pcall(fn, ent)
			end
		end,
	},
}

local function fire_entity_added(ent: any)
	EntityService.Events.EntityAdded:Fire(ent)
end

local function fire_entity_removed(ent: any)
	EntityService.Events.EntityRemoved:Fire(ent)
end











local function compute_box(character: Model, root: BasePart): WorldBox
	local hip: number = 0
	local hum: Humanoid? = character:FindFirstChildOfClass("Humanoid")
	if hum then
		hip = hum.HipHeight or 0
	end

	local root_pos = root.Position
	local size = root.Size
	local feet_y = root_pos.Y - (hip + size.Y * 0.5)

	
	local top_y = root_pos.Y + (size.Y * 0.5)
	local farthest: BasePart? = nil
	for _, part in character:GetChildren() do
		if part:IsA("BasePart") and part.CanCollide and not part:IsDescendantOf(root) then
			local part_top = part.Position.Y + part.Size.Y * 0.5
			if part_top > top_y then
				top_y = part_top
				farthest = part
			end
		end
	end

	local half = size * 0.5
	local min = root_pos - Vector3.new(half.X, 0, half.Z)
	local max = root_pos + Vector3.new(half.X, 0, half.Z)
	local box: WorldBox = {
		min = Vector3.new(min.X, feet_y, min.Z),
		max = Vector3.new(max.X, top_y, max.Z),
		center = Vector3.new(root_pos.X, (feet_y + top_y) * 0.5, root_pos.Z),
	}
	return box
end





local function distance_sq(a: Vector3, b: Vector3): number
	local x = b.X - a.X
	local y = b.Y - a.Y
	local z = b.Z - a.Z
	return x * x + y * y + z * z
end

local function sort_distance(a: Entity, b: Entity): boolean
	local self = EntityService.local_entity
	if not self then
		return false
	end
	local a_position = a.root and a.root.Parent and a.root.Position or a.root_position
	local b_position = b.root and b.root.Parent and b.root.Position or b.root_position
	return distance_sq(a_position, self.root_position)
		< distance_sq(b_position, self.root_position)
end

local function sort_health(a: Entity, b: Entity): boolean
	return a.health < b.health
end

local function sort_damage(a: Entity, b: Entity): boolean
	local at = a.character:GetAttribute("LastDamageTakenTime") or 0
	local bt = b.character:GetAttribute("LastDamageTakenTime") or 0
	return at < bt
end

local function sort_angle(a: Entity, b: Entity): boolean
	local self_ent = EntityService.local_entity
	local local_root = self_ent and self_ent.root_position or Vector3.zero
	local primary = self_ent and self_ent.character.PrimaryPart
	local facing = primary and primary.CFrame.LookVector or Vector3.new(1, 0, 0)
	facing = (facing * Vector3.new(1, 0, 1)).Unit

	local a_vec = (a.root_position - local_root) * Vector3.new(1, 0, 1)
	local b_vec = (b.root_position - local_root) * Vector3.new(1, 0, 1)
	local a_angle = a_vec.Magnitude > 0 and math.acos(math.clamp(facing:Dot(a_vec.Unit), -1, 1)) or math.pi
	local b_angle = b_vec.Magnitude > 0 and math.acos(math.clamp(facing:Dot(b_vec.Unit), -1, 1)) or math.pi
	return a_angle < b_angle
end




local function sort_mouse(a: Entity, b: Entity): boolean
	local camera = workspace.CurrentCamera
	if not camera then
		return sort_distance(a, b)
	end
	local mouse = game:GetService("UserInputService"):GetMouseLocation()
	local function screen_px(ent: Entity): number
		local screen = camera:WorldToViewportPoint(ent.root_position)
		if screen.Z <= 0 then
			return math.huge
		end
		return (mouse - Vector2.new(screen.X, screen.Y)).Magnitude
	end
	return screen_px(a) < screen_px(b)
end

EntityService.sorts = {
	Distance = sort_distance,
	Damage = sort_damage,
	Health = sort_health,
	Angle = sort_angle,
	Mouse = sort_mouse,
} :: { [TargetSort]: SortFn }





local function default_targetable(ent: Entity): boolean
	if ent.is_npc then
		return true
	end
	if not ent.player then
		return false
	end
	if ent.player == Players.LocalPlayer then
		return false
	end
	local my_team = Players.LocalPlayer:GetAttribute("Team") or -1
	local their_team = ent.team
	return my_team ~= their_team
end





local function build_entity(character: Model, player: Player?): Entity?
	local root = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	local hum = character:FindFirstChildOfClass("Humanoid")
	local head = character:FindFirstChild("Head")
	if not root or not hum or not head then
		return nil
	end

	local is_local = player ~= nil and player == Players.LocalPlayer
	local ent: Entity = {
		id = EntityService._next_id,
		character = character,
		root = root,
		head = head,
		humanoid = hum,
		player = player,
		is_npc = player == nil,
		is_local = is_local,
		team = (player and player:GetAttribute("Team") or character:GetAttribute("Team") or -1) :: number,
		targetable = false,
		root_position = root.Position,
		velocity = root.AssemblyLinearVelocity,
		health = hum.Health,
		max_health = hum.MaxHealth,
		alive = hum.Health > 0,
		land_tick = tick(),
		smooth_velocity = root.AssemblyLinearVelocity,
		acceleration = Vector3.zero,
		in_air = false,
		ground_y = root.Position.Y,
		jump_impulse = math.sqrt(2 * workspace.Gravity * (hum.JumpHeight or 7)),
		holding_jump = false,
		_was_grounded = true,
		_last_land_clock = 0,
		_last_refresh_clock = os.clock(),
		_prev_velocity = root.AssemblyLinearVelocity,
		box = compute_box(character, root),
		box_age = os.clock(),
		box_dirty = true,
	}
	EntityService._next_id += 1
	return ent
end

local function add_entity(character: Model, player: Player?)
	if EntityService.by_character[character] then
		return
	end
	local ent: Entity? = build_entity(character, player)
	if not ent then
		return
	end
	local e: any = ent
	e.targetable = default_targetable(e)
	EntityService.by_character[character] = e
	EntityService.list[#EntityService.list + 1] = e
	if player then
		EntityService.by_player[player] = e
	end
	if e.is_local then
		EntityService.local_entity = e
		EntityService.is_alive = true
	end
	fire_entity_added(e)
end

local function remove_entity(character: Model)
	local ent = EntityService.by_character[character]
	if not ent then
		return
	end
	EntityService.by_character[character] = nil
	if ent.player then
		EntityService.by_player[ent.player] = nil
	end
	local idx = table.find(EntityService.list, ent)
	if idx then
		table.remove(EntityService.list, idx)
	end
	if ent.is_local then
		EntityService.local_entity = nil
		EntityService.is_alive = false
	end
	fire_entity_removed(ent)
end





local function refresh_entity(ent: Entity, now: number)
	local character = ent.character
	if not character.Parent then
		remove_entity(character)
		return
	end

	local root = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not root or not hum then
		return
	end

	ent.root = root
	ent.root_position = root.Position
	ent.velocity = root.AssemblyLinearVelocity
	ent.health = hum.Health
	ent.max_health = hum.MaxHealth
	ent.alive = hum.Health > 0

	
	
	
	
	
	
	
	
	local now = os.clock()
	local dt = math.max(now - ent._last_refresh_clock, 1 / 240)
	ent._last_refresh_clock = now
	local alpha = 1 - math.exp(-dt / 0.12)
	ent.smooth_velocity = ent.smooth_velocity:Lerp(ent.velocity, alpha)

	
	
	
	
	local accel = (ent.velocity - ent._prev_velocity) / dt
	local accel_alpha = 1 - math.exp(-dt / 0.35)
	ent.acceleration = ent.acceleration:Lerp(accel, accel_alpha)
	ent._prev_velocity = ent.velocity

	local grounded = hum.FloorMaterial ~= Enum.Material.Air
	ent.in_air = not grounded or math.abs(ent.velocity.Y) > 0.01
	if grounded then
		ent.ground_y = ent.root_position.Y
		if not ent._was_grounded then
			
			ent._last_land_clock = now
		end
		ent._was_grounded = true
		if math.abs(ent.velocity.Y) < 0.1 then
			ent.land_tick = tick()
		end
	else
		
		
		
		if ent._was_grounded then
			
			
			
			
			
			local nominal = math.sqrt(2 * workspace.Gravity * (hum.JumpHeight or 7))
			local measured = ent.velocity.Y + workspace.Gravity * dt
			if measured > 10 and measured < nominal * 1.5 then
				ent.jump_impulse = measured
			else
				ent.jump_impulse = nominal
			end
			ent.holding_jump = (now - ent._last_land_clock) < 0.15
		end
		ent._was_grounded = false
	end

	
	
	if ent.box_dirty or (now - ent.box_age) > 0.2 then
		ent.box = compute_box(character, root)
		ent.box_age = now
		ent.box_dirty = false
	end

	
	local team = (ent.player and ent.player:GetAttribute("Team") or character:GetAttribute("Team") or -1) :: number
	if team ~= ent.team then
		ent.team = team
		ent.targetable = default_targetable(ent)
	end
end

local _last_cache_refresh = 0
local _next_entity_refresh = 0
local ENTITY_REFRESH_INTERVAL = 1 / 60

local function on_render(delta: number)
	local now = os.clock()
	if now >= _next_entity_refresh then
		_next_entity_refresh = now + ENTITY_REFRESH_INTERVAL
		for _, ent in EntityService.list do
			Profiler:measure("core.entity.refresh", refresh_entity, ent, now)
		end
	end

	
	
	
	
	
	if now - _last_cache_refresh >= 1 then
		_last_cache_refresh = now
		local cs = game:GetService("CollectionService")
		for _, player in Players:GetPlayers() do
			if player ~= Players.LocalPlayer then
				local character = player.Character
				if character and character.Parent and not EntityService.by_character[character] then
					pcall(add_entity, character, player)
				end
			end
		end
		for _, instance in cs:GetTagged("entity") do
			if not EntityService.by_character[instance] then
				pcall(add_entity, instance, Players:GetPlayerFromCharacter(instance))
			end
		end
	end
end






	
	
	
	
	local function wall_clear(from: Vector3, ent: Entity): boolean
		return WallCheck:clear(from, ent)
	end

	
	
	local function is_invisible(ent: Entity): boolean
		if ent.character:FindFirstChildOfClass("ForceField") then
			return true
		end
		local head = ent.head
		return head ~= nil and head.LocalTransparencyModifier >= 1
	end

function EntityService.query(self: any, opts: {
	range: Studs,
	part: string,
	flags: EntityFlags,
	sort: TargetSort,
	limit: number?,
	origin: Vector3?,
}): { Entity }
	local origin = opts.origin or (self.local_entity and self.local_entity.root_position) or Vector3.zero
	local sort_fn = (self.sorts or {})[opts.sort] or sort_distance
	local candidates: { Entity } = {}
	local range_sq = opts.range * opts.range

	for _, ent in self.list do
		if ent.is_local or not ent.alive then
			continue
		end
		local root = ent.root
		local humanoid = ent.humanoid
		if not ent.character.Parent or not root or not root.Parent or not humanoid or humanoid.Health <= 0 then
			continue
		end
		local current_position = root.Position
		ent.root_position = current_position
		ent.health = humanoid.Health
		if ent.is_npc and not opts.flags.npcs then
			continue
		end
		if not ent.is_npc and not opts.flags.players then
			continue
		end
		if not ent.targetable then
			continue
		end
		if distance_sq(current_position, origin) > range_sq then
			continue
		end
		if opts.flags.walls and not wall_clear(origin, ent) then
			continue
		end
		if not opts.flags.invisible and is_invisible(ent) then
			continue
		end
		candidates[#candidates + 1] = ent
	end

	table.sort(candidates, sort_fn)
	if opts.limit and #candidates > opts.limit then
		local trimmed: { Entity } = {}
		for i = 1, opts.limit do
			trimmed[i] = candidates[i]
		end
		return trimmed
	end
	return candidates
end

function EntityService.single(self: any, opts: {
	range: Studs,
	part: string,
	flags: EntityFlags,
	sort: TargetSort,
	origin: Vector3?,
	limit: number?,
}): Entity?
	local best = self:query(opts)
	return best[1]
end


function EntityService.dirty_box(self: any, ent: Entity)
	ent.box_dirty = true
end





function EntityService.start(self: any)
	local cs = game:GetService("CollectionService")
	local lplr = Players.LocalPlayer

	
	
	
	
	local local_char = lplr.Character
	if local_char then
		local ent = build_entity(local_char, lplr)
		if ent then
			EntityService.by_character[local_char] = ent
			EntityService.list[#EntityService.list + 1] = ent
			EntityService.local_entity = ent
			EntityService.is_alive = true
		end
	end

	
	
	
	for _, player in Players:GetPlayers() do
		if player ~= lplr and player.Character then
			add_entity(player.Character, player)
		end
	end

	local player_connections: { [Player]: { RBXScriptConnection } } = {}

	local function connect_player(player: Player)
		if player == lplr then
			return
		end
		local conns: { RBXScriptConnection } = {}
		conns[#conns + 1] = player.CharacterAdded:Connect(function(character)
			add_entity(character, player)
			
			
			
			
			
			task.spawn(function()
				for i = 1, 60 do
					if not EntityService.by_character[character] then
						local ent = build_entity(character, player)
						if ent then
							add_entity(character, player)
							return
						end
						task.wait(0.1)
					else
						return
					end
				end
			end)
		end)
		conns[#conns + 1] = player.CharacterRemoving:Connect(function(character)
			remove_entity(character)
		end)
		conns[#conns + 1] = player:GetAttributeChangedSignal("Team"):Connect(function()
			local ent = EntityService.by_player[player]
			if ent then
				local team = player:GetAttribute("Team") or -1
				if team ~= ent.team then
					ent.team = team
					ent.targetable = default_targetable(ent)
				end
			end
		end)
		player_connections[player] = conns
	end

	for _, player in Players:GetPlayers() do
		connect_player(player)
	end

	local conns: { any } = self._connections

	local function connect(connection: any)
		conns[#conns + 1] = connection
	end

	connect(Players.PlayerAdded:Connect(connect_player))
	connect(Players.PlayerRemoving:Connect(function(player)
		if player_connections[player] then
			for _, c in player_connections[player] do
				c:Disconnect()
			end
			player_connections[player] = nil
		end
		local ent = EntityService.by_player[player]
		if ent then
			remove_entity(ent.character)
		end
	end))

	connect(cs:GetInstanceAddedSignal("entity"):Connect(function(instance)
		
		
		
		add_entity(instance, Players:GetPlayerFromCharacter(instance))
	end))
	connect(cs:GetInstanceRemovedSignal("entity"):Connect(remove_entity))

	
	
	for _, instance in cs:GetTagged("entity") do
		if not EntityService.by_character[instance] then
			add_entity(instance, Players:GetPlayerFromCharacter(instance))
		end
	end

	connect(lplr.CharacterAdded:Connect(function(character)
		local ent = build_entity(character, lplr)
		if ent then
			
			EntityService.by_character[character] = ent
			EntityService.list[#EntityService.list + 1] = ent
			EntityService.local_entity = ent
			EntityService.is_alive = true
			return
		end
		
		task.spawn(function()
			for i = 1, 60 do
				local ent2 = build_entity(character, lplr)
				if ent2 then
					EntityService.by_character[character] = ent2
					EntityService.list[#EntityService.list + 1] = ent2
					EntityService.local_entity = ent2
					EntityService.is_alive = true
					return
				end
				task.wait(0.1)
			end
		end)
	end))

	connect(lplr.CharacterRemoving:Connect(function(character)
		if character then
			remove_entity(character)
		end
		EntityService.local_entity = nil
		EntityService.is_alive = false
	end))

	connect(RunService.Heartbeat:Connect(function(delta)
		Profiler:measure("core.entity.render", on_render, delta)
	end))
	self.ready = true
end

function EntityService.stop(self: any)
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self.list)
	table.clear(self.by_character)
	table.clear(self.by_player)
	self.local_entity = nil
	self.is_alive = false
	self.ready = false
end

return (EntityService :: any) :: EntityService

    end)()
    return entity
end
