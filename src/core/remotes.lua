--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local store = deps.store
    local remotes = (function()



local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Store = store

local Remotes = {
	ready = false,
	place_id = game.PlaceId,
	
	
	MATCH_PLACE = 6872274481,
	PRACTICE_PLACE = 8560631822,
	LOBBY_PLACE = 6872265039,
	knit = nil :: any,
	handler = nil :: any,     
	client = nil :: any,      
	item_meta = nil :: any,
	projectile_meta = nil :: any,
	kit_meta = nil :: any,
	sword_controller = nil :: any,
	projectile_controller = nil :: any,
	ability_controller = nil :: any,
	void_axe_controller = nil :: any,
	sprint_controller = nil :: any,
	bow_constants = nil :: any,
	store = nil :: any,       
	block_controller = nil :: any,
	block_placer = nil :: any,
	block_engine_remotes = nil :: any, 
	_block_placer_inst = nil :: any,   
	combat_constant = nil :: any,
	
	
	
	damage_zap = nil :: any,
	_store_connection = nil :: any,
}





local function wait_for_child_of_type(parent: Instance, className: string, timeout: number): Instance?
	local deadline = tick() + timeout
	repeat
		local found = parent:FindFirstChildOfClass(className)
		if found then
			return found
		end
		task.wait()
	until tick() > deadline
	return nil
end

local function resolve_knit(): (boolean, any)
	local lplr = Players.LocalPlayer
	if not lplr or not lplr.PlayerScripts then
		return false, "LocalPlayer/PlayerScripts unavailable"
	end
	local knit_module = lplr.PlayerScripts:FindFirstChild("TS")
		and lplr.PlayerScripts.TS:FindFirstChild("knit")
	if not knit_module then
		return false, "knit module not found (not a Knit game?)"
	end

	local knit_setup: any = nil
	local ok, err = pcall(function()
		knit_setup = require(knit_module).setup
	end)
	if not ok or typeof(knit_setup) ~= "function" then
		return false, "require(knit).setup failed: " .. tostring(err)
	end

	local knit = debug.getupvalue(knit_setup, 9)
	if type(knit) ~= "table" then
		
		local deadline = tick() + 10
		repeat
			task.wait()
			knit = debug.getupvalue(knit_setup, 9)
		until type(knit) == "table" or tick() > deadline
	end

	if type(knit) ~= "table" then
		return false, "Knit object not resolvable via upvalue 9"
	end
	return true, knit
end


local function resolve_flamework(id: string): any
	local ok, flamework = pcall(function()
		return require(ReplicatedStorage
			["rbxts_include"]["node_modules"]["@flamework"].core.out).Flamework
	end)
	if not ok or not flamework then
		return nil
	end
	local dep = nil
	pcall(function()
		dep = flamework.resolveDependency(id)
	end)
	return dep
end









local function resolve_client(): any
	local ok, client = pcall(function()
		local g = getgenv()
		if g.bedwars and g.bedwars.Client then
			return g.bedwars.Client
		end
		local remotes_module = ReplicatedStorage:FindFirstChild("TS")
			and ReplicatedStorage.TS:FindFirstChild("remotes")
		if not remotes_module then
			return nil
		end
		local default = require(remotes_module).default
		return default and default.Client
	end)
	if not ok then
		return nil
	end
	return client
end

local function resolve_handler(knit: any): (boolean, any)
	
	
	local ok, res = pcall(function()
		local g = getgenv()
		local bw = g.bedwars
		if bw and bw.Handler then
			return bw.Handler
		end
		return nil
	end)
	if ok and res ~= nil then
		return true, res
	end

	
	
	
	
	
	local client = resolve_client()
	if not client then
		return false, "Handler not resolvable"
	end

	local facade: any = {}
	local cache: { [string]: any } = {}
	facade.Client = client

	function facade:Get(remote_id: string, namespace: string?)
		local key = namespace and (namespace .. "/" .. remote_id) or remote_id
		local cached = cache[key]
		if cached then
			return cached
		end
		local success, remote = pcall(function()
			local target = client
			if namespace then
				local ns = target:GetNamespace(namespace)
				if not ns then
					return nil
				end
				target = ns
			end
			return target:Get(remote_id)
		end)
		local wrapper: any = {
			ID = remote_id,
			Namespace = namespace,
			Success = success,
			Remote = success and remote or nil,
		}
		setmetatable(wrapper, {
			__index = function(_, key)
				if key == "Fire" then
					return function(self: any, method: string?, ...)
						local r: any = self.Remote
						if not self.Success or not r then
							return nil
						end
						local call: any = method and r[method] or (r.SendToServer or r.CallServer)
						if call ~= nil and type(call) == "function" then
							local fn: any = call
							return fn(r, ...)
						end
						return nil
					end
				end
				return nil
			end,
		})
		cache[key] = wrapper
		return wrapper
	end

	return true, facade
end





local function resolve_item_meta(): any
	local ok, meta = pcall(function()
		local item_meta_module = ReplicatedStorage.TS.item["item-meta"]
		if not item_meta_module then
			return nil
		end
		return debug.getupvalue(require(item_meta_module).getItemMeta, 1)
	end)
	if not ok then
		return nil
	end
	return meta
end

local function resolve_projectile_meta(): any
	local ok, meta = pcall(function()
		local projectile_meta_module = ReplicatedStorage.TS.projectile["projectile-meta"]
		if not projectile_meta_module then
			return nil
		end
		return require(projectile_meta_module).ProjectileMeta
	end)
	if not ok then
		return nil
	end
	return meta
end

local function resolve_kit_meta(): any
	local ok, meta = pcall(function()
		local kit_meta_module = ReplicatedStorage.TS.games.bedwars.kit["bedwars-kit-meta"]
		if not kit_meta_module then
			return nil
		end
		local mod = require(kit_meta_module)
		return mod and (mod.BedwarsKitMeta or mod)
	end)
	if not ok then
		return nil
	end
	return meta
end



















local function find_best_sword(items: any, item_meta: any): InventoryItem?
	local best: InventoryItem? = nil
	local best_damage = 0
	for _, item in items do
		local meta = item and item_meta and item_meta[item.itemType]
		local sword = meta and meta.sword
		if sword then
			local damage = sword.damage or 0
			if damage > best_damage then
				best_damage = damage
				best = item
			end
		end
	end
	return best
end

local function find_best_tool(items: any, item_meta: any, break_type: string): InventoryItem?
	local best: InventoryItem? = nil
	local best_damage = 0
	for _, item in items do
		local meta = item and item_meta and item_meta[item.itemType]
		local break_block = meta and meta.breakBlock
		if break_block then
			local damage = break_block[break_type] or 0
			if damage > best_damage then
				best_damage = damage
				best = item
			end
		end
	end
	return best
end

local function hand_tool_type(item: any, item_meta: any): "sword" | "block" | "projectile" | "other" | "none"
	if not item then
		return "none"
	end
	local meta = item_meta and item_meta[item.itemType]
	if meta and meta.sword then
		return "sword"
	elseif meta and meta.block then
		return "block"
	elseif meta and meta.projectileSource then
		return "projectile"
	end
	return "other"
end

local function make_hand_slot(hand: any, item_meta: any): InventorySlot?
	if not hand then
		return nil
	end
	local slot: InventorySlot = {
		tool = hand.tool,
		toolType = hand_tool_type(hand, item_meta),
		amount = hand.amount or 0,
	}
	return slot
end

local function update_from_game(self: typeof(Remotes))
	local game_store = self.store
	if not game_store then
		return
	end
	local state: any = nil
	pcall(function()
		state = game_store:getState()
	end)
	if not state then
		return
	end

	local observed = state.Inventory and state.Inventory.observedInventory
	local inventory = observed and observed.inventory
	local items = inventory and inventory.items or {}
	local hand = inventory and inventory.hand
	local hand_slot = make_hand_slot(hand, self.item_meta)

	local tools: { [string]: InventoryItem? } = {}
	tools.sword = find_best_sword(items, self.item_meta)
	for _, break_type in { "stone", "wood", "wool" } do
		tools[break_type] = find_best_tool(items, self.item_meta, break_type)
	end

	local match_state = state.Game and state.Game.matchState or 0
	
	
	
	
	
	local kit = ""
	pcall(function()
		local attr = Players.LocalPlayer:GetAttribute("PlayingAsKits")
		if attr and #attr > 0 then
			
			kit = attr:split(",")[1]
		end
	end)
	if kit == "" then
		kit = state.Bedwars and state.Bedwars.kit or ""
	end
	local my_team = -1
	pcall(function()
		my_team = Players.LocalPlayer:GetAttribute("Team") or -1
	end)

	local snapshot: StoreSnapshot = {
		inventory = {
			items = items,
			armor = {},
			hand = hand_slot,
		},
		hand = hand_slot,
		tools = tools,
		inventories = self.store.inventories or {},
		game = {
			match_state = match_state,
			queue_type = "",
			equipped_kit = kit,
			my_team = my_team,
			in_match = match_state == 1 or match_state == 2,
		},
		ping = { incoming = 0, total = 0 },
	}

	Store.update(Store, snapshot)
end

function Remotes.start(self: typeof(Remotes))
	
	
	
	
	local ok_knit, knit = resolve_knit()
	if not ok_knit then
		return
	end
	self.knit = knit
	self.client = resolve_client()

	local ok_handler, handler = resolve_handler(knit)
	if ok_handler then
		self.handler = handler
	end

	self.item_meta = resolve_item_meta()
	self.projectile_meta = resolve_projectile_meta()
	self.kit_meta = resolve_kit_meta()

	local ok_sword = pcall(function()
		self.sword_controller = knit.Controllers.SwordController
	end)
	if not ok_sword then
		self.sword_controller = nil
	end

	local ok_sprint = pcall(function()
		self.sprint_controller = knit.Controllers.SprintController
	end)
	if not ok_sprint then
		self.sprint_controller = nil
	end

	local ok_projectile = pcall(function()
		self.projectile_controller = knit.Controllers.ProjectileController
	end)
	if not ok_projectile then
		self.projectile_controller = nil
	end

	task.spawn(function()
		task.wait(8)
		if self.ability_controller then return end
		for _ = 1, 8 do
			local ok, ability = pcall(function()
				return resolve_flamework("@easy-games/game-core:client/controllers/ability/ability-controller@AbilityController")
			end)
			if ok and ability then
				self.ability_controller = ability
				return
			end
			task.wait(1)
		end
	end)

	local ok_voidaxe = pcall(function()
		self.void_axe_controller = knit.Controllers.VoidAxeController
	end)
	if not ok_voidaxe then
		self.void_axe_controller = nil
	end

	local ok_bow = pcall(function()
		local pc = knit.Controllers.ProjectileController
		if pc and pc.enableBeam then
			self.bow_constants = debug.getupvalue(pc.enableBeam, 8)
		end
	end)

	local ok_store = pcall(function()
		local store_module = Players.LocalPlayer.PlayerScripts.TS.ui.store
		if store_module then
			self.store = require(store_module).ClientStore
		end
	end)

	task.spawn(function()
		task.wait(5)
		for _ = 1, 12 do
			if self.block_controller then return end
			local ok, engine = pcall(function()
				return require(ReplicatedStorage
					["rbxts_include"]["node_modules"]["@easy-games"]["block-engine"].out).BlockEngine
			end)
			if ok and engine then
				self.block_controller = engine
				return
			end
			task.wait(1)
		end
	end)

	
	
	
	task.spawn(function()
		for _ = 1, 12 do
			task.wait(1)
			if self.block_placer then return end
			local ok, placer = pcall(function()
				return require(ReplicatedStorage
					["rbxts_include"]["node_modules"]["@easy-games"]["block-engine"].out.client.placement["block-placer"]).BlockPlacer
			end)
			if ok and placer then
				self.block_placer = placer
				return
			end
		end
	end)

	
	
	
	
	local ok_ber = pcall(function()
		self.block_engine_remotes = require(ReplicatedStorage
			["rbxts_include"]["node_modules"]["@easy-games"]["block-engine"].out.shared.remotes).BlockEngineRemotes
	end)

	local ok_const = pcall(function()
		local cc = ReplicatedStorage.TS.combat["combat-constant"]
		if cc then
			self.combat_constant = require(cc).CombatConstant
		end
	end)

	
	
	
	local ok_zap = pcall(function()
		local net = Players.LocalPlayer.PlayerScripts.TS.lib.network
		if net then
			local lib = require(net)
			self.damage_zap = lib and lib.EntityDamageEventZap
		end
	end)
	if not ok_zap then
		self.damage_zap = nil
	end

	
	
	
	
	self.ready = self.handler ~= nil and self.sword_controller ~= nil

	
	if self.store then
		update_from_game(self)
		pcall(function()
			local changed: any = self.store.changed
			if changed ~= nil and changed.connect then
				local connect_fn: any = changed.connect
				self._store_connection = connect_fn(changed, function()
					update_from_game(self)
				end)
			end
		end)

		
		
		
		
		local last_kit_attr: any = nil
		local last_poll = 0
		task.spawn(function()
			while self.store ~= nil do
				local attr: any = nil
				pcall(function()
					attr = Players.LocalPlayer and Players.LocalPlayer:GetAttribute("PlayingAsKits")
				end)
				local now = tick()
				if attr ~= last_kit_attr or now - last_poll >= 2 then
					last_kit_attr = attr
					last_poll = now
					update_from_game(self)
				end
				task.wait(0.5)
			end
		end)
	end
end

function Remotes.stop(self: typeof(Remotes))
	if self._store_connection then
		pcall(function()
			self._store_connection:disconnect()
		end)
		self._store_connection = nil
	end
	self.knit = nil
	self.handler = nil
	self.client = nil
	self.item_meta = nil
	self.projectile_meta = nil
	self.kit_meta = nil
	self.sword_controller = nil
	self.projectile_controller = nil
	self.ability_controller = nil
	self.void_axe_controller = nil
	self.sprint_controller = nil
	self.bow_constants = nil
	self.store = nil
	self.block_controller = nil
	self.block_engine_remotes = nil
	self._block_placer_inst = nil
	self.combat_constant = nil
	self.damage_zap = nil
	self.ready = false
end










function Remotes.get_block_position(self: typeof(Remotes), pos: Vector3): Vector3?
	local be = self.block_controller
	if not be then
		return nil
	end
	local grid: Vector3? = nil
	pcall(function()
		grid = be:getBlockPosition(pos)
	end)
	return grid
end


function Remotes.get_block_at(self: typeof(Remotes), gridPos: Vector3): any
	local be = self.block_controller
	if not be then
		return nil
	end
	local block: any = nil
	pcall(function()
		block = be:getStore():getBlockAt(gridPos)
	end)
	return block
end



function Remotes.calculate_block_damage(self: typeof(Remotes), gridPos: Vector3): number
	local be = self.block_controller
	local lplr = Players.LocalPlayer
	if not be or not lplr then
		return 0
	end
	local dmg = 0
	pcall(function()
		dmg = be:calculateBlockDamage(lplr, { blockPosition = gridPos }) or 0
	end)
	return dmg
end




function Remotes.place_block(self: typeof(Remotes), gridPos: Vector3, blockType: string): boolean
	local placer_class = self.block_placer
	local be = self.block_controller
	if not placer_class or not be then
		return false
	end
	if not self._block_placer_inst then
		local ok_new = pcall(function()
			self._block_placer_inst = placer_class.new(be, blockType)
		end)
		if not ok_new or not self._block_placer_inst then
			return false
		end
	end
	local ok_res = pcall(function()
		self._block_placer_inst.blockType = blockType
		self._block_placer_inst:placeBlock(gridPos)
	end)
	return ok_res
end





function Remotes.damage_block(self: typeof(Remotes), gridPos: Vector3, hitPosition: Vector3): string?
	local ber = self.block_engine_remotes
	if not ber then
		return nil
	end
	local result: any = nil
	pcall(function()
		local remote = ber.Client:Get("DamageBlock")
		if remote then
			result = remote:CallServerAsync({
				blockRef = { blockPosition = gridPos },
				hitPosition = hitPosition,
				hitNormal = Vector3.FromNormalId(Enum.NormalId.Top),
			})
		end
	end)
	return result
end


function Remotes.aim_cannon(self: typeof(Remotes), gridPos: Vector3, lookVector: Vector3): boolean
	local h = self.handler
	if not h then
		return false
	end
	local ok = pcall(function()
		local r = h:Get("AimCannon")
		if r then
			r:Fire("SendToServer", { cannonBlockPos = gridPos, lookVector = lookVector })
		end
	end)
	return ok
end



function Remotes.launch_self(self: typeof(Remotes), gridPos: Vector3): any
	local h = self.handler
	if not h then
		return nil
	end
	local res: any = nil
	pcall(function()
		local r = h:Get("LaunchSelfFromCannon")
		if r then
			res = r:Fire("CallServer", { cannonBlockPos = gridPos })
		end
	end)
	return res
end

return Remotes

    end)()
    return remotes
end
