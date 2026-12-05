
--!nocheck
-- Extracted module factory. Dependencies are supplied by the repository loader.
return function(deps)
    local helpers = deps.helpers
    local profiler = deps.profiler
    local env = deps.env
    local services = deps.services
    local notify = deps.notify
    local config = deps.config
    local store = deps.store
    local wallcheck = deps.wallcheck
    local entity = deps.entity
    local remotes = deps.remotes
    local hotbar = deps.hotbar
    local prediction = deps.prediction
    local draw = deps.draw
    local guidraw = deps.guidraw
    local icons = deps.icons
    local core = deps.core
    local module_killaura = (function()



local Helpers = helpers

return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
	local entity = Advance.entity
	local store = Advance.store
	local remotes = Advance.remotes
	local notify = Advance.notify
	local prediction = Advance.prediction
	local hotbar = Advance.hotbar
	local wallcheck = Advance.wallcheck

	local run_service = game:GetService("RunService")
	local input_service = game:GetService("UserInputService")
	local players_service = game:GetService("Players")
	local replicated_storage = game:GetService("ReplicatedStorage")

	local function is_tinker_kit(): boolean
		local player = players_service.LocalPlayer
		local kit = player and player:GetAttribute("PlayingAsKits")
		if type(kit) == "string" and string.lower(kit:split(",")[1] or kit) == "tinker" then return true end
		local snapshot = store:get()
		kit = snapshot and snapshot.game and snapshot.game.equipped_kit or ""
		return type(kit) == "string" and string.lower(kit) == "tinker"
	end

	local targets = handle:CreateTargets({
		Players = true,
		NPCs = false,
		Walls = false,
		Tooltip = "Which targets killaura attacks",
	})

	local swing_range = handle:CreateSlider({
		Name = "Swing range",
		Min = 1,
		Max = 28,
		Default = 28,
		Suffix = function()
			return "studs"
		end,
		Tooltip = "Candidate scan range must",
	})
	local attack_range = handle:CreateSlider({
		Name = "Attack range",
		Min = 1,
		Max = 20,
		Default = 14.4,
		Decimal = 5,
		Suffix = function()
			return "studs"
		end,
		Tooltip = "Distance at which a",
	})
	local max_angle = handle:CreateSlider({
		Name = "Max angle",
		Min = 1,
		Max = 360,
		Default = 360,
		Tooltip = "Maximum angle to the",
	})
	local angle_mode = handle:CreateDropdown({
		Name = "Angle mode",
		Default = "Character",
		List = { "Character", "Camera" },
		Tooltip = "Use character facing or camera look direction",
	})
	local hit_chance = handle:CreateSlider({
		Name = "Hit chance",
		Min = 1,
		Max = 100,
		Default = 100,
		Suffix = "%",
		Tooltip = "Chance each hit is",
	})
	local max_targets = handle:CreateSlider({
		Name = "Max targets",
		Min = 1,
		Max = 4,
		Default = 1,
		Tooltip = "How many targets to",
	})
	local target_mode = handle:CreateDropdown({
		Name = "Target mode",
		Default = "Distance",
		List = { "Distance", "Damage", "Health", "Angle", "Mouse" },
		Tooltip = "How to prioritize targets",
	})
	local mode = handle:CreateDropdown({
		Name = "Mode",
		Default = "Default",
		List = { "Default", "Improved", "Improved+", "Improved++", "Frosty" },
		Tooltip = "Default cooldown paced hits",
	})
	local swing_only = handle:CreateToggle({
		Name = "Swing only",
		Tooltip = "Only attacks while you",
	})
	local require_mouse = handle:CreateToggle({
		Name = "Require mouse down",
		Default = true,
		Tooltip = "Only attacks while holding",
	})
	local limit_to_items = handle:CreateToggle({
		Name = "Limit to items",
		Default = true,
		Tooltip = "Only attacks when a",
	})
	local trixie_confusion = handle:CreateToggle({
		Name = "Trixie confusion",
		Default = false,
		Tooltip = "Uses safe Void Walker warp and rewind movement around targets",
	})
	local trixie_mode = handle:CreateDropdown({
		Name = "Trixie mode",
		Default = "Static",
		List = { "Static", "Infinite", "Infinite Sync" },
		Tooltip = "Infinite Sync keeps the Warp destination inside Attack range",
	})
	local gui_check = handle:CreateToggle({
		Name = "GUI check",
		Default = true,
		Tooltip = "Pauses while the menu",
	})
	local attackable_check = handle:CreateToggle({
		Name = "Attackable check",
		Default = true,
		Tooltip = "Skips stunned frozen targets",
	})
	local charged_hits = handle:CreateToggle({
		Name = "Charged hits",
		Default = false,
		Tooltip = "Fires a chargeRatio 0",
	})
	local no_swing = handle:CreateToggle({
		Name = "No swing",
		Tooltip = "Sends hits without playing",
	})
	local cooldown_gate_setting = handle:CreateSlider({
		Name = "Cooldown gate",
		Min = 0,
		Max = 0.1,
		Default = 0.03,
		Decimal = 1000,
		Suffix = "s",
		Tooltip = "Fire when cooldown remaining",
	})
	local rate_cap_setting = handle:CreateSlider({
		Name = "Rate cap",
		Min = 0.05,
		Max = 0.5,
		Default = 0.2,
		Decimal = 1000,
		Suffix = "s",
		Tooltip = "Min seconds between require",
	})
	local burst_enabled = handle:CreateToggle({
		Name = "Burst",
		Default = false,
		Tooltip = "Adds extra burst require",
	})
	local burst_mode = handle:CreateDropdown({
		Name = "Burst mode",
		Default = "Both",
		List = { "Before", "After", "Both" },
		Tooltip = "Before extra remote before",
	})
	local burst_before_setting = handle:CreateSlider({
		Name = "Burst before",
		Min = 0.005,
		Max = 0.2,
		Default = 0.05,
		Decimal = 1000,
		Suffix = "s",
		Tooltip = "How early the burst",
	})
	local burst_after_setting = handle:CreateSlider({
		Name = "Burst after",
		Min = 0.005,
		Max = 0.2,
		Default = 0.05,
		Decimal = 1000,
		Suffix = "s",
		Tooltip = "How late the burst",
	})
	local burst_hit_delay_setting = handle:CreateSlider({
		Name = "Burst hit delay",
		Min = 1,
		Max = 10,
		Default = 2,
		Tooltip = "Fire the burst only",
	})

	
	
	
	
	
	
	
	
	
	local spam_enabled = handle:CreateToggle({
		Name = "Spam remotes",
		Default = true,
		Tooltip = "Improved only fires ONE",
	})
	local budget_setting = handle:CreateSlider({
		Name = "Request budget",
		Min = 60,
		Max = 300,
		Default = 300,
		Suffix = function()
			return "/min"
		end,
		Tooltip = "Hard cap on SwordHit",
	})
	local spam_cap_setting = handle:CreateSlider({
		Name = "Spam cap",
		Min = 10,
		Max = 280,
		Default = 90,
		Suffix = function()
			return "/min"
		end,
		Tooltip = "Hard cap for the",
	})
	local budget_burst_setting = handle:CreateSlider({
		Name = "Burst allowance",
		Min = 1,
		Max = 15,
		Default = 6,
		Tooltip = "Token bucket depth how",
	})
	local spam_gap_setting = handle:CreateSlider({
		Name = "Spam gap",
		Min = 0.02,
		Max = 1,
		Default = 0.05,
		Decimal = 100,
		Suffix = "s",
		Tooltip = "Minimum seconds between extra",
	})
	local cadence_lead_setting = handle:CreateSlider({
		Name = "Cadence lead",
		Min = 0,
		Max = 0.08,
		Default = 0,
		Decimal = 1000,
		Suffix = "s",
		Tooltip = "Shaves this many ms",
	})

	
	
	
	
	
	
	
	
	
	local swap_enabled = handle:CreateToggle({
		Name = "Projectile swap",
		Default = false,
		Tooltip = "Swap to a projectile",
	})
	local swap_mode = handle:CreateDropdown({
		Name = "Swap mode",
		Default = "Gaps",
		List = { "Gaps", "Always", "Frosty" },
		Tooltip = "Gaps only fire projectiles",
	})
	local swap_range = handle:CreateSlider({
		Name = "Projectile range",
		Min = 5,
		Max = 120,
		Default = 40,
		Suffix = function()
			return "studs"
		end,
		Tooltip = "Max distance to fire",
	})
	local swap_aim_part = handle:CreateDropdown({
		Name = "Projectile part",
		Default = "Dynamic",
		List = { "Dynamic", "RootPart", "Head" },
		Tooltip = "Which part of the",
	})
	local swap_rate = handle:CreateSlider({
		Name = "Projectile rate",
		Min = 0.05,
		Max = 2,
		Default = 0.35,
		Decimal = 1000,
		Suffix = "s",
		Tooltip = "Minimum seconds between projectile",
	})
	local blacklisted_projectiles = handle:CreateTextList({
		Name = "Blacklisted Projectiles",
		Default = { "telepearl", "gloop" },
		Tooltip = "Projectiles that are never",
	})
	local swap_back = handle:CreateToggle({
		Name = "Swap back",
		Default = true,
		Tooltip = "Return to your previous",
	})
	local swap_sounds = handle:CreateToggle({
		Name = "Sounds",
		Default = true,
		Tooltip = "Play the weapon s",
	})
	local swap_animations = handle:CreateToggle({
		Name = "Animations",
		Default = true,
		Tooltip = "Play the first person",
	})

	local connection: RBXScriptConnection? = nil
	
	local module_enabled = false
	
	local last_send = 0
	
	local burst_hit_count = 0
	
	local last_burst_tick = 0
	
	
	local last_spam_send = 0
	
	local spam_prev_hurt: { [any]: boolean } = {}
	
	local spam_last_probe: { [any]: number } = {}
	
	local SPAM_PROBE_TAIL = 0.08
	
	local debug_spam_seen = 0
	
	local debug_probe_hits = 0
	
	local debug_pairs = 0
	
	
	local debug_confirms = 0
	local debug_confirms_last = 0
	
	local swap_last_fire = 0
	local swap_last_equipped: any = nil
	
	
	
	local swap_next_fire: { [string]: number } = {}
	local sword_remote: any = nil
	
	
	local frame_sword: any = nil
	
	
	
	local damage_zap_conn: any = nil
	local last_confirmed: { [any]: number } = {}
	
	
	
	
	
	
	local confirm_interval: { [any]: number } = {}
	local prev_confirm: { [any]: number } = {}
	local DEFAULT_CONFIRM_GAP = 0.29

	
	
	
	
	
	local function hurt_opens(target: any): number
		local last = last_confirmed[target]
		if not last then
			return 0
		end
		local gap = confirm_interval[target]
		if not gap or gap < 0.05 then
			gap = DEFAULT_CONFIRM_GAP
		end
		return last + gap
	end

	
	
	
	
	
	
	
	local function target_in_hurt_live(ent: any): boolean
		local highlight = ent.character and ent.character:FindFirstChild("_DamageHighlight_")
		if not highlight then
			return false
		end
		local enabled = true
		pcall(function()
			enabled = highlight.Enabled == true
		end)
		return enabled
	end
	
	
	local send_time: { [any]: number } = {}
	local smoothed_rtt: { [any]: number } = {}
	local confirm_count: { [any]: number } = {}
	local send_count: { [any]: number } = {}
	
	
	
	local probe_send_time: { [any]: number } = {}
	
	local improved_plus_lead: { [any]: number } = {}
	
	
	local current_fire_target: any = nil

	
	
	
	
	
	
	
	
	
	
	local frosty_pending = false
	local frosty_target: any = nil
	local frosty_snowball_send: number = 0
	local frosty_flight: number = 0
	local frosty_expected_hit: number = 0
	local frosty_queued: any = nil
	
	local try_frosty_fire: ((any) -> ())? = nil

	local function is_frosty_active(): boolean
		return (mode.Value :: any) == "Frosty" or (swap_mode.Value :: any) == "Frosty"
	end
	
	
	
	
	
	
	

	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	
	

	local BUDGET_WINDOW = 60 
	local SPAM_TOKEN_FLOOR = 2 

	
	
	local budget_real_log: { number } = {}
	local budget_spam_log: { number } = {}
	local budget_real_head = 1
	local budget_spam_head = 1
	
	local budget_tokens = 0
	local budget_last_refill = 0
	
	local budget_denied = 0
	local budget_denied_spam = 0
	local budget_admitted_total = 0

	local function budget_capacity(): number
		return math.max(math.floor(budget_burst_setting.Value), 1)
	end

	local function budget_limit(): number
		return math.max(math.floor(budget_setting.Value), 1)
	end

	local function budget_spam_cap(): number
		return math.max(math.floor(spam_cap_setting.Value), 1)
	end

	local function budget_class_live(log: { number }, head: number): number
		return #log - head + 1
	end

	local function budget_refill(now: number)
		if budget_last_refill == 0 then
			budget_last_refill = now
			return
		end
		local rate = budget_limit() / BUDGET_WINDOW 
		local cap = budget_capacity()
		local next_tokens = budget_tokens + (now - budget_last_refill) * rate
		if next_tokens > cap then
			next_tokens = cap
		end
		if next_tokens < 0 then
			next_tokens = 0
		end
		budget_tokens = next_tokens
		budget_last_refill = now
	end

	local function budget_prune(log: { number }, head: number, now: number): number
		local n = #log
		local cutoff = now - BUDGET_WINDOW
		while head <= n and log[head] <= cutoff do
			head += 1
		end
		
		local live = #log - head + 1
		if head > 16 and head > live then
			for i = head, #log do
				log[i - head + 1] = log[i]
			end
			for i = #log - head + 2, #log do
				log[i] = nil
			end
			head = 1
		end
		return head
	end

	
	
	local function budget_admit(now: number, is_spam: boolean): boolean
		budget_refill(now)
		budget_real_head = budget_prune(budget_real_log, budget_real_head, now)
		budget_spam_head = budget_prune(budget_spam_log, budget_spam_head, now)
		local real_live = budget_class_live(budget_real_log, budget_real_head)
		local spam_live = budget_class_live(budget_spam_log, budget_spam_head)
		
		if real_live + spam_live >= budget_limit() then
			return false
		end
		if is_spam then
			
			if spam_live >= budget_spam_cap() then
				return false
			end
			
			if budget_tokens < SPAM_TOKEN_FLOOR then
				return false
			end
		elseif budget_tokens < 1 then
			return false
		end
		budget_tokens -= 1
		if is_spam then
			budget_spam_log[#budget_spam_log + 1] = now
		else
			budget_real_log[#budget_real_log + 1] = now
		end
		budget_admitted_total += 1
		return true
	end

	
	local function budget_reset()
		table.clear(budget_real_log)
		table.clear(budget_spam_log)
		budget_real_head = 1
		budget_spam_head = 1
		budget_tokens = budget_capacity()
		budget_last_refill = 0
		budget_denied = 0
		budget_denied_spam = 0
		budget_admitted_total = 0
	end

	
	
	
	local function budget_admit_pair(now: number): boolean
		budget_refill(now)
		budget_real_head = budget_prune(budget_real_log, budget_real_head, now)
		budget_spam_head = budget_prune(budget_spam_log, budget_spam_head, now)
		local combined = budget_class_live(budget_real_log, budget_real_head)
			+ budget_class_live(budget_spam_log, budget_spam_head)
		if combined + 2 > budget_limit() then
			return false
		end
		if budget_tokens < 2 then
			return false
		end
		budget_tokens -= 2
		budget_real_log[#budget_real_log + 1] = now
		budget_real_log[#budget_real_log + 1] = now
		budget_admitted_total += 2
		return true
	end

	
	
	
	
	
	local debug_last_print = 0
	local debug_sent = 0
	local debug_spam_sent = 0
	local debug_sent_window = 0
	local debug_window_start = tick()
	local debug_last_total = 0
	local debug_registered = 0

	local function dbg(msg: string)
		if tick() - debug_last_print < 0.25 then
			return
		end
		debug_last_print = tick()
		print("[Killaura] " .. msg)
	end

	
	
	local function dbg_f(fn: () -> string)
		if tick() - debug_last_print < 0.25 then
			return
		end
		debug_last_print = tick()
		print("[Killaura] " .. fn())
	end

	local debug_last_health = 0
	local debug_last_target_health = -1

	local function debug_rate_report()
		local now = tick()
		if now - debug_window_start < 1 then
			return
		end
		local sent = debug_sent - debug_last_total
		debug_last_total = debug_sent
		
		
		local regs = debug_confirms - debug_confirms_last
		debug_confirms_last = debug_confirms
		debug_window_start = now
		
		local hp = -1
		for _, e in entity.list do
			if e.is_local or not e.alive then
				continue
			end
			local hum = e.character and e.character:FindFirstChildOfClass("Humanoid")
			if hum then
				hp = hum.Health
				break
			end
		end
		local dmg = (debug_last_target_health >= 0 and hp >= 0) and (debug_last_target_health - hp) or -1
		debug_last_target_health = hp
		if sent > 0 then
			print(string.format("[Killaura][rate] sent %d in 1s (total %d, target_hp %.0f, dmg_1s %s)",
				sent, debug_sent, hp, dmg > 0 and string.format("%.0f", dmg) or "?"))
		end
		
		
		
		
		
		if (mode.Value :: any) == "Improved++" and spam_enabled.Enabled then
			print(string.format(
				"[Killaura][budget] %d real + %d spam / %d | regs %d/s | lead %.3f | charged=%s pairs %d | probes %d (landed %d), held %d (spam %d)",
				budget_class_live(budget_real_log, budget_real_head),
				budget_class_live(budget_spam_log, budget_spam_head),
				budget_limit(),
				regs,
				math.max(cadence_lead_setting.Value, 0),
				charged_hits.Enabled and "ON" or "off",
				debug_pairs,
				debug_spam_seen,
				debug_probe_hits,
				budget_denied,
				budget_denied_spam))
		end
	end

	local function is_sword_tool(tool: any): boolean
		if not tool then
			return false
		end
		
		local meta = remotes.item_meta and remotes.item_meta[tool.Name]
		if meta and meta.sword then
			return true
		end
		
		return (tool.Name:lower():find("sword") ~= nil)
	end

	
	
	
	
	local function find_sword_from_world(): any
		local lplr = players_service.LocalPlayer
		if not lplr then
			return nil
		end
		for _, parent in { lplr.Backpack, lplr.Character } do
			if not parent then
				continue
			end
			for _, tool in parent:GetChildren() do
				if is_sword_tool(tool) then
					return { tool = tool, toolType = "sword" }
				end
			end
		end
		return nil
	end

	local function get_sword(): any
		
		
		
		if frame_sword ~= nil then
			return frame_sword
		end
		local snapshot = store:get()
		if not snapshot then
			return nil
		end
		local resolved: any = nil
		if limit_to_items.Enabled then
			if snapshot.hand and snapshot.hand.toolType == "sword" then
				resolved = snapshot.hand
			end
		else
			
			
			local best = snapshot.tools and snapshot.tools.sword
			if best and best.tool then
				resolved = best
			else
				local hand = snapshot.hand
				if hand and hand.toolType == "sword" and hand.tool then
					resolved = hand
				else
					resolved = find_sword_from_world()
				end
			end
		end
		frame_sword = resolved
		return resolved
	end

	
	
	
	
	
	local last_equipped_sword: any = nil
	local function ensure_sword_equipped(sword_tool: any): boolean
		if last_equipped_sword == sword_tool then
			return true
		end
		local ok = Advance.hotbar and Advance.hotbar:switch_tool(sword_tool) or false
		if ok then
			last_equipped_sword = sword_tool
		end
		return ok
	end

	local function is_attackable(ent: any): boolean

		local Players = game:GetService("Players")
		local localPlayer = Players.LocalPlayer
		local character = localPlayer.Character
		if not ent or not ent.character or not ent.character.Parent or not ent.root or not ent.root.Parent
			or not ent.humanoid or ent.humanoid.Health <= 0 then
			return false
		end

		if not attackable_check.Enabled then
			return true
		end
		if not ent.alive then
			return false
		end

		local character = localPlayer.Character
		if not character then
			return false
		end

		if character:FindFirstChild("elk") then
			return false
		end
		local frozen = character:GetAttribute("Frozen") or character:GetAttribute("frozen")
		if frozen then
			return false
		end
		return true
	end

	
	
	local gui_blocked_at = 0
	local gui_blocked_cache = false

	local function can_swing(): boolean
		local lplr = players_service.LocalPlayer
		if not entity.is_alive or not lplr or not lplr.Character then
			return false
		end
		local stunned = lplr.Character:GetAttribute("StunnedUntilTime") or 0
		if stunned > workspace:GetServerTimeNow() then
			return false
		end
		if gui_check.Enabled then
			local now = tick()
			if now - gui_blocked_at >= 0.1 then
				gui_blocked_at = now
				gui_blocked_cache = false
				pcall(function()
					local app = remotes.knit and remotes.knit.Controllers
						and remotes.knit.Controllers.AppController
					local layers = app and app.UILayers
					if app and layers and app.isLayerOpen and app:isLayerOpen(layers.MAIN) then
						gui_blocked_cache = true
					end
				end)
			end
			if gui_blocked_cache then
				return false
			end
		end
		return true
	end

	
	
	

	
	
	
	
	
	local function dist_to(target: any, origin: Vector3, _f: any): number
		return Helpers.distance_sq(target.root_position, origin)
	end

	
	local function in_attack_range(target: any, origin: Vector3, f: any): boolean
		return dist_to(target, origin, f) <= (f.attack_range * f.attack_range)
	end

	local trixie_last_warp = 0
	local trixie_warp_target: any = nil
	local trixie_warp_started = 0
	local trixie_rewind_used = false
	local trixie_was_hidden = false

	local function trixie_ability_ready(ability_id: string): boolean
		local ability_controller = remotes.ability_controller
		if not ability_controller then return false end
		local ok, ready = pcall(function()
			return ability_controller:canUseAbility(ability_id, { disableBlockedAbilityAlert = true })
		end)
		return ok and ready == true
	end

	local function trixie_safe_warp_destination(root: BasePart, target: any): (Vector3?, Vector3?)
		local target_root = target.character and target.character.PrimaryPart
		if not target_root then return nil, nil end
		local from_target = root.Position - target_root.Position
		local horizontal_from_target = from_target * Vector3.new(1, 0, 1)
		if horizontal_from_target.Magnitude < 0.01 then return nil, nil end
		local current_side = horizontal_from_target.Unit
		local sync_mode = trixie_mode.Value == "Infinite Sync"
		local sync_limit = math.max(attack_range.Value - 0.25, 1)
		if sync_mode and sync_limit < 5 then return nil, nil end
		local opposite_distance = math.clamp(math.max(12, horizontal_from_target.Magnitude + 6), 12, 18)
		if sync_mode then
			opposite_distance = math.min(opposite_distance, sync_limit)
		end

		local desired = target_root.Position - current_side * opposite_distance
		local destination_ray = workspace:Raycast(
			desired + Vector3.new(0, 8, 0),
			Vector3.new(0, -32, 0),
			(function()
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = { players_service.LocalPlayer.Character, target.character }
				return params
    end)()
    return module_killaura
end
