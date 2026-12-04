--!nocheck
-- Shared helper table extracted from the original source.
return function(_deps)
    local helpers = (function()














type AttackPayload = {
	weapon: Instance,
	chargedAttack: { chargeRatio: number },
	entityInstance: Instance,
	validate: {
		raycast: {
			cameraPosition: { value: Vector3 },
			cursorDirection: { value: Vector3 },
		},
		targetPosition: { value: Vector3 },
		selfPosition: { value: Vector3 },
	},
	
	
	
	timeSinceSwingStart: number?,
}


local VALIDATED_SWORD_RANGE = 14.4


local VALIDATED_SWORD_REGION = 12.6








function forge_attack(
	weapon: Instance,
	target_character: Instance,
	origin: Vector3,
	target_position: Vector3,
	self_offset: number,
	charge_ratio: number,
	swing_start: number?,
	attack_range_override: number?
): AttackPayload
	local camera_position = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position or origin
	
	
	
	
	
	local camera_to_target = target_position - camera_position
	local cursor_dir = camera_to_target.Magnitude > 0.01 and camera_to_target.Unit or CFrame.lookAt(origin, target_position).LookVector
	
	
	
	
	local nudge = math.max(self_offset, 0)
	if attack_range_override then
		
		
		
		
		
		
		local extra = math.max(attack_range_override - VALIDATED_SWORD_RANGE, 0) + 0.05
		nudge = math.max(nudge, extra)
	end
	local self_position = origin + cursor_dir * nudge

	local payload: AttackPayload = {
		weapon = weapon,
		chargedAttack = { chargeRatio = charge_ratio },
		entityInstance = target_character,
		validate = {
			raycast = {
				cameraPosition = { value = camera_position },
				cursorDirection = { value = cursor_dir },
			},
			targetPosition = { value = target_position },
			selfPosition = { value = self_position },
		},
	}
	if swing_start and swing_start > 0 then
		payload.timeSinceSwingStart = workspace:GetServerTimeNow() - swing_start
	end
	return payload
end






function forged_distance(attack_distance: number, reach: number): number
	return math.min(attack_distance, VALIDATED_SWORD_RANGE + math.max(reach, 0))
end





function swing_delay_from_attack_speed(attack_speed: number): number
	
	return math.max(attack_speed or 0.29, 0.11)
end





local random = Random.new()


function roll_hit(chance: number): boolean
	return random:NextNumber(0, 100) <= chance
end


function jitter(amount: number): number
	return (random:NextNumber() - 0.5) * 2 * amount
end





local PALETTE = {
	Color3.fromRGB(255, 110, 110),
	Color3.fromRGB(110, 185, 255),
	Color3.fromRGB(110, 255, 155),
	Color3.fromRGB(255, 235, 120),
	Color3.fromRGB(255, 185, 255),
}



function team_color(ent: any): Color3
	local player = ent.player
	if player then
		local tc = player.TeamColor
		if tc and tc.Name ~= "Medium stone grey" and tc.Name ~= "White" then
			return tc.Color
		end
	end
	local team = tonumber(ent.team) or -1
	return PALETTE[(team % #PALETTE) + 1]
end


function should_apply(ent: any, targets: any): boolean
	if ent.is_local then
		return false
	end
	if ent.player and not targets.Players.Enabled then
		return false
	end
	if ent.is_npc and not targets.NPCs.Enabled then
		return false
	end
	return true
end


function angle_gate(facing: Vector3, to_target: Vector3, max_deg: number): boolean
	local f = facing.Magnitude > 0.01 and facing.Unit or Vector3.new(0, 0, -1)
	local t = to_target.Magnitude > 0.01 and to_target.Unit or f
	local dot = math.clamp(f:Dot(t), -1, 1)
	return math.acos(dot) <= math.rad(max_deg)
end


function grid_snap(pos: Vector3): Vector3
	return Vector3.new(
		math.round(pos.X / 3) * 3,
		math.round(pos.Y / 3) * 3,
		math.round(pos.Z / 3) * 3
	)
end







local function region_for_range(attack_range: number): number
	return VALIDATED_SWORD_REGION + math.max(attack_range - VALIDATED_SWORD_RANGE, 0)
end




function distance(a: Vector3, b: Vector3): number
	return (b - a).Magnitude
end



function distance_sq(a: Vector3, b: Vector3): number
	local dx = b.X - a.X
	local dy = b.Y - a.Y
	local dz = b.Z - a.Z
	return dx * dx + dy * dy + dz * dz
end

return {
	forge_attack = forge_attack,
	forged_distance = forged_distance,
	swing_delay_from_attack_speed = swing_delay_from_attack_speed,
	roll_hit = roll_hit,
	jitter = jitter,
	team_color = team_color,
	should_apply = should_apply,
	angle_gate = angle_gate,
	grid_snap = grid_snap,
	distance = distance,
	distance_sq = distance_sq,
	VALIDATED_SWORD_RANGE = VALIDATED_SWORD_RANGE,
	VALIDATED_SWORD_REGION = VALIDATED_SWORD_REGION,
	region_for_range = region_for_range,
}

    end)()
    return helpers
end
