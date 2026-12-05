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
local input_service = game:GetService("UserInputService")
local players_service = game:GetService("Players")
local replicated_storage = game:GetService("ReplicatedStorage")
local local_player = players_service.LocalPlayer
local WeaponSpacing: { [number]: number } = {
	[0.21] = 0.229,
	[0.25] = 0.249,
	[0.35] = 0.345,
	[0.4] = 0.341,
	[0.6] = 0.63,
}
local CD_CORRECTION = (0.017999999225139618 / 10) + 0.013412
local FURY_SCALE = 0.65
local FLAT = Vector3.new(1, 0, 1)
local TICK = 1 / 60
local TRIPLE_STEPS = { 0, 0.5, 1 }
return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
	local entity = Advance.entity
	local store = Advance.store
	local remotes = Advance.remotes
	local hotbar = Advance.hotbar
	local wallcheck = Advance.wallcheck
	local targets = handle:CreateTargets({
		Players = true,
		NPCs = false,
		Walls = false,
		Tooltip = "Which targets killaura attacks",
	})
	local hits_setting = handle:CreateSlider({
		Name = "Hits per 10s",
		Min = 30,
		Max = 38,
		Default = 36,
		Tooltip = "Requested swing rate. Server ticks auto-align; ghosts push the interval open, confirms close it",
	})
	local triple_mode = handle:CreateDropdown({
		Name = "Triple mode",
		Default = "Delta",
		List = { "Off", "Delta", "Charge" },
		Tooltip = "One swing = 3 damage packets. Delta varies lastSwingServerTimeDelta 0/0.5/1, Charge varies chargeRatio 0/0.5/1, Off = single hit",
	})
	local debug_log = handle:CreateToggle({
		Name = "Debug log",
		Default = false,
		Tooltip = "Prints every send, block reason, confirm and ghost to the console (F9)",
	})
	local swing_range = handle:CreateSlider({
		Name = "Swing range",
		Min = 1,
		Max = 40,
		Default = 28,
		Suffix = "studs",
		Tooltip = "Scan range for candidates",
	})
	local attack_range = handle:CreateSlider({
		Name = "Attack range",
		Min = 1,
		Max = 20,
		Default = 18,
		Decimal = 5,
		Suffix = "studs",
		Tooltip = "Distance a hit is sent at",
	})
	local max_angle = handle:CreateSlider({
		Name = "Max angle",
		Min = 1,
		Max = 360,
		Default = 360,
		Suffix = "deg",
		Tooltip = "Attacks only inside this camera angle, 360 ignores",
	})
	local max_targets = handle:CreateSlider({
		Name = "Max targets",
		Min = 1,
		Max = 5,
		Default = 3,
		Tooltip = "Targets cycled per attack window (1 in this build until entity:all is supported)",
	})
	local airhit_chance = handle:CreateSlider({
		Name = "Airhit chance",
		Min = 0,
		Max = 100,
		Default = 100,
		Suffix = "%",
		Tooltip = "Chance to send a hit while the target is airborne",
	})
	local target_mode = handle:CreateDropdown({
		Name = "Target mode",
		Default = "Distance",
		List = { "Distance", "Health" },
		Tooltip = "How to pick the first target",
	})
	local limit_to_items = handle:CreateToggle({
		Name = "Limit to items",
		Default = true,
		Tooltip = "Only attacks while a sword is held",
	})
	local require_mouse = handle:CreateToggle({
		Name = "Require mouse down",
		Default = false,
		Tooltip = "Only attacks while holding left click",
	})
	local gui_check = handle:CreateToggle({
		Name = "GUI check",
		Default = true,
		Tooltip = "Pauses while the menu is open",
	})
	local attackable_check = handle:CreateToggle({
		Name = "Attackable check",
		Default = true,
		Tooltip = "Pauses while you are stunned or mounted",
	})
	local no_swing = handle:CreateToggle({
		Name = "No swing",
		Default = false,
		Tooltip = "Sends hits without playing the swing",
	})
	local face_target = handle:CreateToggle({
		Name = "Face target",
		Default = false,
		Tooltip = "Turns your character toward the target",
	})
	local ghost_stats = handle:CreateToggle({
		Name = "Ghost hit stats",
		Default = false,
		Tooltip = "Prints the ghost ratio to the console every 5 seconds",
	})
	-- ---------- state ----------
	local attack_remote: any = nil
	local remote_next_try = 0
	local remote_dumped = false
	local retry_count = 0
	local sword_controller: any = nil
	local session = 0
	local last_send = 0
	local last_anim = 0
	local next_allowed = 0
	local confirm_streak = 0
	local ghost_total = 0
	local confirm_total = 0
	local sent_total = 0
	local fired_total = 0
	local stats_last_print = 0
	local scan_cache: { any } = {}
	local scan_at = 0
	local pending: { any } = {}
	local hit_rng = Random.new()
	local stamp_map = setmetatable({}, { __mode = "k" })
	local tick_floor = 17
	local tick_cur = 17
	local recent_char: any = nil
	local heart_conn: RBXScriptConnection? = nil
	local multi_path = ""
	local app_open_fn: any = nil
	local app_checked = false
	local swing_checked = false
	local meta_warned = false
	local last_block_print = 0
	local last_block_reason = ""
	local run_service = game:GetService("RunService")
	local function dbg(msg: string)
		if debug_log.Enabled then
			print("[Killaura][dbg] " .. msg)
		end
	end
	local function dbg_block(reason: string)
		if not debug_log.Enabled then
			return
		end
		local now = tick()
		if reason == last_block_reason and now - last_block_print < 2 then
			return
		end
		last_block_reason = reason
		last_block_print = now
		print("[Killaura][dbg] blocked: " .. reason)
	end
	local function is_sword_tool(tool: any): boolean
		if not tool then
			return false
		end
		local meta = remotes.item_meta and remotes.item_meta[tool.Name]
		if meta and meta.sword then
			return true
		end
		return tool.Name:lower():find("sword") ~= nil
	end
	local function item_meta_of(name: string): any
		local m = remotes.item_meta
		if not m and not meta_warned then
			meta_warned = true
			warn("[Killaura] item_meta missing - using default sword speed/range")
		end
		return m and m[name] or nil
	end
	local function find_sword(): any
		local snapshot = store:get()
		if limit_to_items.Enabled then
			local hand = snapshot and snapshot.hand
			if hand and hand.toolType == "sword" and hand.tool then
				return hand.tool
			end
			return nil
		end
		local lplr = players_service.LocalPlayer
		for _, parent in { lplr and lplr.Backpack, lplr and lplr.Character } do
			if parent then
				for _, tool in parent:GetChildren() do
					if is_sword_tool(tool) then
						return tool
					end
				end
			end
		end
		local hand = snapshot and snapshot.hand
		if hand and hand.toolType == "sword" and hand.tool then
			return hand.tool
		end
		return nil
	end
	local function scan_table_named(root: any, name: string): any
		local seen = {}
		local function walk(t: any, depth: number): any
			if depth > 4 or typeof(t) ~= "table" or seen[t] then
				return nil
			end
			seen[t] = true
			for k, v in t do
				if typeof(v) == "Instance" and v:IsA("RemoteEvent") then
					if tostring(k):lower() == name or v.Name:lower() == name then
						return v
					end
				elseif typeof(v) == "table" then
					local found = walk(v, depth + 1)
					if found then
						return found
					end
				end
			end
			return nil
		end
		return walk(root, 0)
	end
	local function try_exact_name(name: string): any
		if typeof(remotes) == "table" then
			local found = scan_table_named(remotes, name)
			if found then
				warn("[Killaura] " .. name .. " remote via deps: " .. found:GetFullName())
				return found
			end
		end
		for _, d in replicated_storage:GetDescendants() do
			if d:IsA("RemoteEvent") and d.Name:lower() == name then
				warn("[Killaura] " .. name .. " remote via ReplicatedStorage: " .. d:GetFullName())
				return d
			end
		end
		return nil
	end
	local function dump_controllers()
		remote_dumped = true
		pcall(function()
			local zap = replicated_storage:FindFirstChild("ZAP")
			if zap then
				local names = {}
				for _, d in zap:GetDescendants() do
					names[#names + 1] = d.Name .. "(" .. d.ClassName .. ")"
				end
				warn("[Killaura][dump] ZAP folder: " .. table.concat(names, ", "))
			else
				warn("[Killaura][dump] ZAP folder not found")
			end
		end)
		pcall(function()
			local total, combat = 0, 0
			local rnames = {}
			for _, d in replicated_storage:GetDescendants() do
				if d:IsA("RemoteEvent") then
					total += 1
					local n = d.Name:lower()
					if n:find("sword") or n:find("hit") or n:find("damage") or n:find("attack") then
						combat += 1
						if #rnames < 25 then
							rnames[#rnames + 1] = d.Name
						end
					end
				end
			end
			warn("[Killaura][dump] remotes " .. tostring(total) .. " total, combat-named "
				.. tostring(combat) .. ": " .. table.concat(rnames, ", "))
		end)
		pcall(function()
			local controllers = remotes.knit and remotes.knit.Controllers
			if typeof(controllers) ~= "table" then
				warn("[Killaura][dump] controllers table not accessible")
				return
			end
			local keys = {}
			for k in pairs(controllers) do
				keys[#keys + 1] = tostring(k)
			end
			table.sort(keys)
			warn("[Killaura][dump] controllers(" .. tostring(#keys) .. "): " .. table.concat(keys, ", "))
			for _, cname in keys do
				local ctrl = controllers[cname]
				if typeof(ctrl) == "table" then
					local fns = {}
					for fk, fv in pairs(ctrl) do
						if type(fv) == "function" then
							fns[#fns + 1] = tostring(fk) .. "()"
						end
					end
					table.sort(fns)
					if #fns > 0 then
						warn("[Killaura][ctrl] " .. cname .. ": " .. table.concat(fns, ", "))
					end
				end
			end
		end)
		warn("[Killaura] copy ALL [dump]/[ctrl] lines here - the real sword-hit sender is in one of them")
	end
	local function detect_remote(): any
		if attack_remote ~= nil then
			return attack_remote
		end
		local now = tick()
		if now < remote_next_try then
			return nil
		end
		remote_next_try = now + 2
		retry_count += 1
		local found = try_exact_name("attackentity") or try_exact_name("swordhit")
		if found then
			attack_remote = found
			return found
		end
		if not remote_dumped then
			dump_controllers()
		elseif retry_count % 8 == 0 then
			warn("[Killaura] still no plain remote - paste the [dump]/[ctrl] lines from above")
		end
		return nil
	end
	local function menu_open(): boolean
		if not app_checked then
			app_checked = true
			pcall(function()
				local controllers = remotes.knit and remotes.knit.Controllers
				if typeof(controllers) == "table" then
					for _, ctrl in controllers do
						if typeof(ctrl) == "table" and type(ctrl.isLayerOpen) == "function" and ctrl.UILayers then
							local layers = ctrl.UILayers
							app_open_fn = function()
								local main = layers.MAIN
								if main == nil then
									return false
								end
								return ctrl:isLayerOpen(main) == true
							end
							warn("[Killaura] GUI check: layer controller found (scan)")
							break
						end
					end
				end
				if not app_open_fn then
					warn("[Killaura] GUI check: no layer controller, check inactive")
				end
			end)
		end
		if app_open_fn then
			local ok, res = pcall(app_open_fn)
			return ok and res or false
		end
		return false
	end
	local function resolve_swing_controller()
		if swing_checked then
			return sword_controller
		end
		swing_checked = true
		pcall(function()
			local ctrl = remotes.knit and remotes.knit.Controllers and remotes.knit.Controllers.SwordController
			if ctrl and type(ctrl.playSwordEffect) == "function" then
				sword_controller = ctrl
				warn("[Killaura] swing anim: SwordController found")
			else
				warn("[Killaura] swing anim: not found, runs silent")
			end
		end)
		return sword_controller
	end
	local function ent_health(e: any): number
		local hum = e.character and e.character:FindFirstChildOfClass("Humanoid")
		return hum and hum.Health or math.huge
	end
	local function scan_targets(): { any }
		local now = tick()
		if now - scan_at < 0.033 and scan_cache ~= nil then
			return scan_cache
		end
		scan_at = now
		local flags = {
			players = (targets.Players and targets.Players.Enabled) == true,
			npcs = (targets.NPCs and targets.NPCs.Enabled) == true,
			walls = (targets.Walls and targets.Walls.Enabled) == true,
			invisible = true,
		}
		if multi_path ~= "single" then
			local ok, list = pcall(function()
				return entity:all({ range = swing_range.Value, part = "RootPart", flags = flags })
			end)
			if ok and type(list) == "table" and #list > 0 then
				if multi_path == "" then
					multi_path = "all"
					warn("[Killaura] target scan: entity:all")
				end
				scan_cache = list
				return list
			end
			multi_path = "single"
			warn("[Killaura] target scan: entity:all unavailable, fallback entity:single (Max targets = 1)")
		end
		local one = entity:single({ range = swing_range.Value, part = "RootPart", flags = flags })
		local list2 = {}
		if one then
			table.insert(list2, one)
		end
		scan_cache = list2
		return list2
	end
	local function angle_ok(target: any): boolean
		if max_angle.Value >= 360 then
			return true
		end
		local cam = workspace.CurrentCamera
		local lp = entity.local_entity and entity.local_entity.root_position
		local tp = target.root_position
		if not cam or not lp or not tp then
			return true
		end
		local look = cam.CFrame.LookVector * FLAT
		local to = (tp - lp) * FLAT
		if look.Magnitude < 0.001 or to.Magnitude < 0.001 then
			return true
		end
		return math.acos(math.clamp(look.Unit:Dot(to.Unit), -1, 1)) <= math.rad(max_angle.Value) / 2
	end
	local function get_fury(): number
		local ch = local_player and local_player.Character
		if ch and ch:GetAttribute("StatusEffect_fury_potion") then
			return FURY_SCALE
		end
		return 1
	end
	local function is_airborne(target: any): boolean
		local ch = target.character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and hum.FloorMaterial == Enum.Material.Air then
			return true
		end
		local root = ch and (ch.PrimaryPart or ch:FindFirstChild("HumanoidRootPart"))
		return root and math.abs(root.AssemblyLinearVelocity.Y) > 0.01 or false
	end
	local function send_hit(target: any, tool: any): boolean
		local remote = detect_remote()
		if not remote then
			dbg_block("attack remote not found yet")
			return false
		end
		local lp = entity.local_entity
		if not lp or not lp.root_position then
			dbg_block("local entity not ready")
			return false
		end
		local tp = target.root_position
		local hp = lp.root_position
		local d = tp - hp
		local dir = d.Magnitude > 0.001 and d.Unit or Vector3.new(0, -1, 0)
		local now_srv = workspace:GetServerTimeNow()
		local mode = triple_mode.Value
		local count = mode == "Off" and 1 or 3
		local fired = 0
		local last_err = ""
		for i = 1, count do
			local ratio = 0
			local delta = 0.5
			if mode == "Charge" then
				ratio = TRIPLE_STEPS[i]
			elseif mode == "Delta" then
				delta = TRIPLE_STEPS[i]
			end
			local ok, err = pcall(function()
				remote:FireServer({
					weapon = tool,
					chargedAttack = { chargeRatio = ratio },
					lastSwingServerTimeDelta = delta,
					entityInstance = target.character,
					validate = {
						raycast = { cameraPosition = { value = hp }, cursorDirection = { value = dir } },
						targetPosition = { value = tp },
						selfPosition = { value = hp },
					},
				})
			end)
			if ok then
				fired += 1
				dbg(string.format("send -> %s dist=%.1f mode=%s pkt%d ratio=%.1f delta=%.2f",
					target.character and target.character.Name or "?", d.Magnitude, mode, i, ratio, delta))
			else
				last_err = tostring(err)
			end
		end
		if fired == 0 then
			dbg("FireServer failed: " .. last_err)
			return false
		end
		fired_total += fired
		sent_total += 1
		last_send = now_srv
		local ping = local_player and local_player:GetNetworkPing() or 0.1
		pending[#pending + 1] = {
			char = target.character,
			srv = now_srv,
			life = math.max(1.5, ping * 2 + 0.3),
		}
		return true
	end
	-- FIFO confirm: oldest send gets the first plausible damage stamp
	local function poll_confirms(now_srv: number)
		local i = 1
		while i <= #pending do
			local entry = pending[i]
			local char = entry.char
			if not char or not char.Parent then
				table.remove(pending, i)
				continue
			end
			local stamp = char:GetAttribute("LastDamageTakenTime")
			if type(stamp) == "number" and stamp == stamp and stamp > (stamp_map[char] or 0) then
				stamp_map[char] = stamp
				local transit = stamp - entry.srv
				if transit >= 0 and transit < 2 then
					confirm_total += 1
					confirm_streak += 1
					dbg(string.format("CONFIRM transit=%.0fms (streak %d)", transit * 1000, confirm_streak))
					if confirm_streak >= 12 and tick_cur > tick_floor then
						tick_cur -= 1
						confirm_streak = 6
					end
					table.remove(pending, i)
					continue
				end
			elseif (now_srv - entry.srv) > entry.life then
				table.remove(pending, i)
				ghost_total += 1
				confirm_streak = 0
				dbg(string.format("GHOST - no server confirm in %.2fs (total %d)", entry.life, ghost_total))
				if tick_cur < 20 then
					tick_cur += 1
				end
				-- every packet ghosted with zero confirms = the address is probably dead; escalate automatically
				if ghost_total >= 6 and confirm_total == 0 and not remote_dumped then
					warn("[Killaura] 6 sends, 0 confirms - SwordHit may be unused on this version, dumping controllers")
					dump_controllers()
				end
				continue
			end
			i += 1
		end
	end
	local function on_heart(_dt: number)
		local now_srv = workspace:GetServerTimeNow()
		poll_confirms(now_srv)
		detect_remote()
		local blocked = false
		if not entity.is_alive then
			blocked = true
			dbg_block("dead")
		end
		if not blocked and require_mouse.Enabled and not input_service:IsMouseButtonPressed(0) then
			blocked = true
			dbg_block("mouse not held (Require mouse down)")
		end
		if not blocked and gui_check.Enabled and menu_open() then
			blocked = true
			dbg_block("menu open (GUI check)")
		end
		if not blocked and attackable_check.Enabled then
			local ch = local_player and local_player.Character
			if not ch then
				blocked = true
				dbg_block("no character")
			else
				local stunned = ch:GetAttribute("StunnedUntilTime") or 0
				if stunned > now_srv or ch:FindFirstChild("elk") then
					blocked = true
					dbg_block("stunned or mounted (Attackable check)")
				end
			end
		end
		local tool = not blocked and find_sword() or nil
		if not tool and not blocked then
			dbg_block("no sword held (Limit to items)")
		end
		if tool then
			local meta = item_meta_of(tool.Name)
			if meta and not meta.sword then
				tool = nil
				dbg_block("held item is not a sword")
			elseif not meta and not is_sword_tool(tool) then
				tool = nil
				dbg_block("held item is not a sword (name check)")
			end
		end
		if tool and entity.local_entity and entity.local_entity.root_position then
			local lp = entity.local_entity.root_position
			local meta = item_meta_of(tool.Name)
			local speed = (meta and meta.sword and meta.sword.attackSpeed) or 0.3
			local stock = math.abs(speed - 0.3) < 0.0001
			local fury = get_fury()
			local spacing = stock and (10 / hits_setting.Value) or (WeaponSpacing[speed] or speed + 0.03)
			spacing = spacing * fury
			local cadence = math.max(math.round(spacing / TICK), stock and 16 or 11)
			if tick_floor ~= cadence then
				tick_floor = cadence
				if tick_cur < cadence then
					tick_cur = cadence
				end
			end
			local cd = math.max(speed * fury - CD_CORRECTION, 0)
			local reach = (meta and meta.sword and meta.sword.attackRange) or 14.4
			local range_limit = math.min(attack_range.Value, reach + 3.2)
			local candidates = scan_targets()
			if #candidates == 0 then
				dbg_block("no target in swing range")
			end
			-- rotation: the char we hit last goes to the back of the pool
			table.sort(candidates, function(a, b)
				local ra = recent_char ~= nil and a.character == recent_char
				local rb = recent_char ~= nil and b.character == recent_char
				if ra ~= rb then
					return rb
				end
				if target_mode.Value == "Health" then
					return ent_health(a) < ent_health(b)
				end
				local da = a.root_position and (a.root_position - lp).Magnitude or math.huge
				local db = b.root_position and (b.root_position - lp).Magnitude or math.huge
				return da < db
			end)
			local pool = {}
			for i, t in candidates do
				if i > max_targets.Value then
					break
				end
				table.insert(pool, t)
			end
			local sends = 0
			local attacked_list = {}
			for _, target in pool do
				if target and target.root_position and target.character and target.character.Parent
					and (ent_health(target) > 0 or ent_health(target) == math.huge)
					and (target.root_position - lp).Magnitude <= range_limit
					and angle_ok(target) then
					attacked_list[#attacked_list + 1] = target
					if sends == 0 and #pending < 2 and now_srv >= next_allowed and now_srv >= last_send + cd then
						if not (is_airborne(target) and hit_rng:NextNumber(0, 100) > airhit_chance.Value) then
							if send_hit(target, tool) then
								next_allowed = now_srv + tick_cur * TICK
								recent_char = target.character
								sends += 1
							end
						end
					elseif sends == 0 and #pending >= 2 then
						dbg_block("waiting - 2 unconfirmed hits in flight (anti-ghost cap)")
					end
				end
			end
			if #attacked_list > 0 and not no_swing.Enabled then
				local ctrl = resolve_swing_controller()
				if ctrl and now_srv - last_anim >= math.max(tick_cur * TICK, 0.25) then
					last_anim = now_srv
					pcall(function()
						ctrl:playSwordEffect(meta, false)
					end)
				end
			end
			if face_target.Enabled and attacked_list[1] then
				local mychar = local_player and local_player.Character
				local root = mychar and (mychar.PrimaryPart or mychar:FindFirstChild("HumanoidRootPart"))
				local tp = attacked_list[1].root_position
				if root and tp then
					local flat = (tp - root.Position) * FLAT
					if flat.Magnitude > 0.001 then
						pcall(function()
							root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
						end)
					end
				end
			end
		end
		if ghost_stats.Enabled and sent_total > 0 and tick() - stats_last_print >= 5 then
			stats_last_print = tick()
			print(string.format(
				"[Killaura][stats] sent %d (x%.1f fired) confirm %d ghost %d (%d%%) | %d ticks (%.1f swings/10s)",
				sent_total, sent_total > 0 and fired_total / sent_total or 0,
				confirm_total, ghost_total,
				math.floor((ghost_total / sent_total) * 100),
				tick_cur, 10 / (tick_cur * TICK)))
		end
	end
	return function(enabled: boolean)
		session += 1
		if heart_conn then
			heart_conn:Disconnect()
			heart_conn = nil
		end
		table.clear(pending)
		next_allowed = 0
		if enabled then
			remote_next_try = 0
			detect_remote()
			resolve_swing_controller()
			menu_open()
			confirm_streak = 0
			tick_cur = tick_floor
			scan_at = 0
			heart_conn = run_service.Heartbeat:Connect(on_heart)
			warn("[Killaura] active - " .. tostring(hits_setting.Value) .. " swings/10s, triple=" .. tostring(triple_mode.Value)
				.. ", tick " .. tostring(tick_cur) .. " (ghost auto-brake on)")
		else
			confirm_streak = 0
			warn("[Killaura] off")
		end
	end
	end
    end)()
    return module_killaura
end
