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
    local module_aimassist = (function()
local Helpers = helpers
-- BedWars hitbox part names, tried in order; falls back to the root position
local body_parts = { "UpperTorso", "Torso", "HumanoidRootPart" }
local head_parts = { "Head" }
return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
	local entity = Advance.entity
	local store = Advance.store
	local run_service = game:GetService("RunService")
	local input_service = game:GetService("UserInputService")
	local players_service = game:GetService("Players")
	local local_player = players_service.LocalPlayer
	local targets = handle:CreateTargets({
		Players = true,
		NPCs = true,
		Walls = false,
		Invisible = false,
		Tooltip = "Ignore invisible, behind walls",
	})
	local aim_part = handle:CreateDropdown({
		Name = "Aim part",
		Default = "Body",
		List = { "Body", "Head" },
		Tooltip = "Body hitbox or head area",
	})
	local max_angle = handle:CreateSlider({
		Name = "Max angle",
		Min = 1,
		Max = 360,
		Default = 180,
		Suffix = "deg",
		Tooltip = "Lock angle, 180+ locks everything",
	})
	local distance = handle:CreateSlider({
		Name = "Distance",
		Min = 1,
		Max = 30,
		Default = 15,
		Suffix = function()
			return "studs"
		end,
		Tooltip = "Maximum target distance",
	})
	local shake = handle:CreateSlider({
		Name = "Shake",
		Min = 0,
		Max = 100,
		Default = 0,
		Tooltip = "Random jitter to simulate",
	})
	local limit_to_items = handle:CreateToggle({
		Name = "Limit to items",
		Default = true,
		Tooltip = "On: sword swings only, off: always aim",
	})
	local team_check = handle:CreateToggle({
		Name = "Team check",
		Default = true,
		Tooltip = "Never aim at players on your own team",
	})
	local priority = handle:CreateDropdown({
		Name = "Priority",
		Default = "Players",
		List = { "Players", "NPCs" },
		Tooltip = "Which type to target first",
	})
	local target_mode = handle:CreateDropdown({
		Name = "Target mode",
		Default = "Distance",
		List = { "Distance", "Mouse" },
		Tooltip = "How to prioritize targets",
	})
	local RENDER_STEP = "hv4_aimassist_lock"
	local last_target: any = nil
	local next_search = 0
	local search_interval = 0.05
	local function get_aim_position(target: any): any
		local character = target.character
		if character then
			local names = aim_part.Value == "Head" and head_parts or body_parts
			for _, name in names do
				local part = character:FindFirstChild(name)
				if part and part:IsA("BasePart") then
					return part.Position
				end
			end
		end
		return target.root_position
	end
	local function is_valid_target(target: any): boolean
		if not target or not target.root_position then
			return false
		end
		local character = target.character
		if character and not character.Parent then
			return false
		end
		return true
	end
	local function is_own_team(target: any): boolean
		if not team_check.Enabled then
			return false
		end
		local character = target and target.character
		if not character then
			return false
		end
		local player = players_service:GetPlayerFromCharacter(character)
		if not player or not local_player then
			return false
		end
		if player.Team == nil or local_player.Team == nil then
			return false
		end
		return player.Team == local_player.Team
	end
	local function search_single(players_flag: boolean, npcs_flag: boolean): any
		local flags: EntityFlags = {
			players = players_flag,
			npcs = npcs_flag,
			walls = targets.Walls.Enabled == true,
			invisible = not ((targets.Invisible and targets.Invisible.Enabled) == true),
		}
		return entity:single({
			range = distance.Value,
			part = "RootPart",
			flags = flags,
			sort = (target_mode.Value :: any) or "Distance",
		})
	end
	local function get_target(): any
		local snapshot = store:get()
		if not snapshot then
			return nil
		end
		if limit_to_items.Enabled and (not snapshot.hand or snapshot.hand.toolType ~= "sword") then
			return nil
		end
		if last_target and tick() < next_search and is_valid_target(last_target) and not is_own_team(last_target) then
			return last_target
		end
		local players_on = (targets.Players and targets.Players.Enabled) == true
		local npcs_on = (targets.NPCs and targets.NPCs.Enabled) == true
		local target = nil
		if players_on and npcs_on then
			if priority.Value == "NPCs" then
				target = search_single(false, true)
				if not target then
					target = search_single(true, false)
				end
			else
				target = search_single(true, false)
				if not target then
					target = search_single(false, true)
				end
			end
		elseif players_on or npcs_on then
			target = search_single(players_on, npcs_on)
		end
		last_target = target
		next_search = tick() + search_interval
		if target and (not is_valid_target(target) or is_own_team(target)) then
			return nil
		end
		return target
	end
	local function on_render(delta: number)
		local camera = workspace.CurrentCamera
		if not camera or not entity.is_alive then
			return
		end
		if limit_to_items.Enabled and not input_service:IsMouseButtonPressed(0) then
			return
		end
		local target = get_target()
		if not target then
			return
		end
		local local_entity = entity.local_entity
		if not local_entity or not local_entity.root_position then
			return
		end
		local local_root: Vector3 = local_entity.root_position
		-- angle gate: under 180 aims inside this screen angle, 180+ always locks
		if max_angle.Value < 180 then
			local cam_look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
			local to_target = (target.root_position - local_root) * Vector3.new(1, 0, 1)
			if cam_look.Magnitude > 0 and to_target.Magnitude > 0 then
				if not Helpers.angle_gate(cam_look.Unit, to_target.Unit, max_angle.Value) then
					return
				end
			end
		end
		local aim_pos = get_aim_position(target)
		if not aim_pos then
			return
		end
		local jitter = Vector3.new(
			Helpers.jitter(shake.Value * delta),
			Helpers.jitter(shake.Value * delta),
			0
		)
		local goal_position = aim_pos + jitter
		local look_offset = goal_position - camera.CFrame.p
		if look_offset.Magnitude < 0.1 then
			return
		end
		-- hard snap: the camera is overwritten right before the frame is drawn
		camera.CFrame = CFrame.lookAt(camera.CFrame.p, goal_position)
	end
	local render_conn: RBXScriptConnection? = nil
	return function(enabled: boolean)
		pcall(function()
			run_service:UnbindFromRenderStep(RENDER_STEP)
		end)
		if render_conn then
			render_conn:Disconnect()
			render_conn = nil
		end
		last_target = nil
		next_search = 0
		if enabled then
			local ok_bind = pcall(function()
				run_service:BindToRenderStep(RENDER_STEP, Enum.RenderPriority.Last.Value + 1, on_render)
			end)
			if ok_bind then
				warn("[AimAssist] lock active (renderstep)")
			else
				render_conn = run_service.RenderStepped:Connect(on_render)
				warn("[AimAssist] lock active (renderstepped fallback)")
			end
		else
			warn("[AimAssist] off")
		end
	end
	end
    end)()
    return module_aimassist
end
