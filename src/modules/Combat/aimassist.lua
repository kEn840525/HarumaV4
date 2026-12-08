--!nocheck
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
local body_parts = { "UpperTorso", "Torso", "HumanoidRootPart" }
local head_parts = { "Head" }
local SHAKE_SCALE = 0.01

return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
    local entity = Advance.entity
    local store = Advance.store
    local wallcheck_svc = Advance.wallcheck
    if not entity or not store then return nil end
    local RS = game:GetService("RunService")
    local UIS = game:GetService("UserInputService")
    local Players = game:GetService("Players")

    -- ═══ OPTIONS ═══
    local targets = handle:CreateTargets({
        Players = true, NPCs = true, Walls = false, Invisible = false,
    })
    local aim_part = handle:CreateDropdown({
        Name = "Aim part", Default = "Body", List = { "Body", "Head" },
    })
    local max_angle = handle:CreateSlider({
        Name = "Max angle", Min = 1, Max = 180, Default = 180, Suffix = "deg",
    })
    local distance = handle:CreateSlider({
        Name = "Distance", Min = 1, Max = 60, Default = 30, Suffix = "studs",
        Tooltip = "Max engagement range",
    })
    local origin_mode = handle:CreateDropdown({
        Name = "Range origin",
        Default = "Character",
        List = { "Character", "Camera" },
        Tooltip = "Character = HRP-to-HRP, Camera = from your camera",
    })
    local shake = handle:CreateSlider({ Name = "Shake", Min = 0, Max = 100, Default = 0 })
    local limit_to_items = handle:CreateToggle({ Name = "Limit to items", Default = true })
    local team_check = handle:CreateToggle({ Name = "Team check", Default = true })
    local priority = handle:CreateDropdown({
        Name = "Priority", Default = "Players", List = { "Players", "NPCs" },
    })
    local target_mode = handle:CreateDropdown({
        Name = "Target mode", Default = "Distance", List = { "Distance", "Mouse", "Smart" },
    })
    local search_hz = handle:CreateSlider({
        Name = "Search Hz", Min = 60, Max = 960, Default = 480, Decimal = 0,
        Tooltip = "Target re-scan rate. 480 is plenty for 240fps displays",
    })

    -- Smoothing
    local smoothing = handle:CreateSlider({
        Name = "Smoothing", Min = 0, Max = 100, Default = 70,
        Tooltip = "0 = hard snap, 100 = slow lerp",
    })
    local v_mult = handle:CreateSlider({
        Name = "Vertical sensitivity", Min = 0.3, Max = 1.0, Decimal = 100, Default = 0.7,
    })

    -- Prediction
    local lead_time = handle:CreateSlider({
        Name = "Lead time", Min = 0, Max = 0.5, Decimal = 100, Default = 0.1, Suffix = "s",
    })
    local use_accel = handle:CreateToggle({ Name = "Use acceleration", Default = true })

    -- Targeting
    local hysteresis = handle:CreateToggle({
        Name = "Target hysteresis", Default = true,
        Tooltip = "Hold target until new is clearly better",
    })
    local release_smooth = handle:CreateToggle({ Name = "Release smoothing", Default = true })
    local damage_lock = handle:CreateToggle({
        Name = "Damage lock", Default = true,
        Tooltip = "Stick to enemies you hit for 2s",
    })
    local peek_buffer = handle:CreateToggle({
        Name = "Peek buffer", Default = true,
        Tooltip = "Hold briefly after target leaves LOS",
    })

    -- Realism
    local angular_limit = handle:CreateToggle({ Name = "Angular speed limit", Default = false })
    local angular_speed = handle:CreateSlider({
        Name = "Max deg/s", Min = 100, Max = 2000, Default = 720,
    })
    local humanize = handle:CreateToggle({
        Name = "Humanize", Default = false,
        Tooltip = "Micro jitter + occasional frame skip",
    })
    local cam_offset = handle:CreateToggle({
        Name = "Camera offset fix", Default = true,
        Tooltip = "Angle gate uses camera position",
    })

    -- ═══ STATE ═══
    local RENDER_STEP = "hv4_aimassist_lock"
    local recheck_interval = 0.1
    local last_target = nil
    local next_search = 0
    local last_error_log = 0
    local last_enabled = false
    local aim_cache = nil
    local last_aim_pos = nil
    local last_aim_time = 0
    local last_health = {}
    local damage_lock_until = 0
    local damage_lock_target = nil
    local los_lost_at = nil
    local last_los_check = 0
    local last_los_result = true

    local opts_cache = {
        range = 0, part = "RootPart",
        origin = nil,
        flags = { players = true, npcs = true, walls = false, invisible = true },
        sort = "Distance",
    }

    local function get_search_interval()
        local hz = math.clamp(search_hz.Value, 60, 960)
        return 1 / hz
    end

    local function team_key(t)
        if t == nil then return nil end
        return tostring(t):lower()
    end

    local function is_own_team(target)
        if not team_check.Enabled then return false end
        local character = target and target.character
        if not character then return false end
        local player = Players:GetPlayerFromCharacter(character)
        if not player then return false end
        local lp = Players.LocalPlayer
        if not lp then return false end
        local their_attr = team_key(player:GetAttribute("Team"))
        local my_attr = team_key(lp:GetAttribute("Team"))
        if their_attr and my_attr then return their_attr == my_attr end
        if player.Team == nil or lp.Team == nil then return false end
        return player.Team == lp.Team
    end

    local function is_valid_target(target)
        if not target or not target.root_position then return false end
        if target.is_local then return false end
        local character = target.character
        if not character or not character.Parent then return false end
        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then return false end
        return true
    end

    local function get_aim_position(target)
        if aim_cache and aim_cache.target == target and aim_cache.mode == aim_part.Value
            and aim_cache.part and aim_cache.part.Parent then
            return aim_cache.part.Position
        end
        local character = target.character
        if not character then return target.root_position end
        local names = aim_part.Value == "Head" and head_parts or body_parts
        for _, name in ipairs(names) do
            local part = character:FindFirstChild(name)
            if part and part:IsA("BasePart") then
                aim_cache = { target = target, mode = aim_part.Value, part = part }
                return part.Position
            end
        end
        local hrp = character:FindFirstChild("HumanoidRootPart")
        if hrp and hrp:IsA("BasePart") then
            aim_cache = { target = target, mode = "hrp", part = hrp }
            return hrp.Position
        end
        return target.root_position
    end

    local function get_local_root()
        local lp = Players.LocalPlayer
        local ch = lp and lp.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        return hrp and hrp.Position
    end

    local function smart_score(ent, cam_pos, cam_look, origin)
        local score = 0
        local ref = origin or ent.root_position
        local dist = (ent.root_position - ref).Magnitude
        score = score + (dist / math.max(distance.Value, 1)) * 1.0
        if cam_pos and cam_look then
            local to_t = ent.root_position - cam_pos
            if to_t.Magnitude > 0.5 then
                local dot = math.clamp(cam_look:Dot(to_t.Unit), -1, 1)
                score = score + (math.acos(dot) / math.pi) * 1.5
            end
        end
        if ent.max_health and ent.max_health > 0 then
            score = score + (ent.health / ent.max_health) * 0.5
        end
        return score
    end

    local function search_best(players_flag, npcs_flag, cam_pos, cam_look, local_root)
        local f = opts_cache.flags
        f.players = players_flag
        f.npcs = npcs_flag
        f.walls = (targets.Walls and targets.Walls.Enabled) == true
        f.invisible = not ((targets.Invisible and targets.Invisible.Enabled) == true)
        opts_cache.range = distance.Value
        if origin_mode.Value == "Camera" and cam_pos then
            opts_cache.origin = cam_pos
        else
            opts_cache.origin = local_root
        end
        if target_mode.Value == "Smart" and local_root then
            opts_cache.sort = "Distance"
            local candidates = entity:query(opts_cache)
            local best, best_score = nil, math.huge
            local ref = opts_cache.origin or local_root
            for _, ent in ipairs(candidates) do
                if not is_own_team(ent) then
                    local s = smart_score(ent, cam_pos, cam_look, ref)
                    if s < best_score then best, best_score = ent, s end
                end
            end
            return best
        end
        opts_cache.sort = (target_mode.Value :: any) or "Distance"
        if opts_cache.sort == "Smart" then opts_cache.sort = "Distance" end
        local result = entity:single(opts_cache)
        if result and is_own_team(result) then return nil end
        return result
    end

    local function should_switch(old, new, cam_pos, cam_look, origin)
        if not old then return true end
        if not is_valid_target(old) then return true end
        if is_own_team(old) then return true end
        if not new then return false end
        local old_score = smart_score(old, cam_pos, cam_look, origin)
        local new_score = smart_score(new, cam_pos, cam_look, origin)
        return new_score < old_score * 0.7
    end

    local function check_los(target, cam)
        if not wallcheck_svc or not cam then return true end
        local aim = get_aim_position(target)
        if not aim then return true end
        local ok, result = pcall(function()
            return wallcheck_svc:point(cam.CFrame.Position, aim, target)
        end)
        return ok and result
    end

    local function get_target(cam, local_root)
        local snapshot = store:get()
        if not snapshot then return nil end
        if limit_to_items.Enabled and (not snapshot.hand or snapshot.hand.toolType ~= "sword") then
            return nil
        end
        local now = os.clock()

        if last_target then
            if not is_valid_target(last_target) or is_own_team(last_target) then
                last_target = nil
                los_lost_at = nil
            end
        end

        if last_target and damage_lock.Enabled then
            local h = last_target.health
            local prev = last_health[last_target]
            if prev and h < prev then
                damage_lock_until = now + 2
                damage_lock_target = last_target
            end
            last_health[last_target] = h
        end
        if damage_lock_target and damage_lock.Enabled and now > damage_lock_until then
            damage_lock_target = nil
        end

        if peek_buffer.Enabled and last_target and now - last_los_check > 0.1 then
            last_los_check = now
            local has_los = check_los(last_target, cam)
            last_los_result = has_los
            if not has_los then
                los_lost_at = los_lost_at or now
                if now - los_lost_at > 0.5 then
                    last_target = nil
                    los_lost_at = nil
                end
            else
                los_lost_at = nil
            end
        end

        if damage_lock_target and damage_lock.Enabled and now < damage_lock_until then
            return damage_lock_target
        end

        local interval = last_target and recheck_interval or get_search_interval()
        if last_target and now < next_search then return last_target end
        next_search = now + interval

        local cam_pos = cam and cam.CFrame.Position or nil
        local cam_look = cam and cam.CFrame.LookVector or nil
        local players_on = (targets.Players and targets.Players.Enabled) == true
        local npcs_on = (targets.NPCs and targets.NPCs.Enabled) == true
        local new_target = nil
        if players_on and npcs_on then
            if priority.Value == "NPCs" then
                new_target = search_best(false, true, cam_pos, cam_look, local_root)
                    or search_best(true, false, cam_pos, cam_look, local_root)
            else
                new_target = search_best(true, false, cam_pos, cam_look, local_root)
                    or search_best(false, true, cam_pos, cam_look, local_root)
            end
        elseif players_on or npcs_on then
            new_target = search_best(players_on, npcs_on, cam_pos, cam_look, local_root)
        end

        if not new_target then return last_target end

        if last_target and hysteresis.Enabled and new_target ~= last_target then
            local ref = opts_cache.origin or local_root
            if not should_switch(last_target, new_target, cam_pos, cam_look, ref) then
                return last_target
            end
        end

        last_target = new_target
        return last_target
    end

    local function predict_aim(target, base_pos, lead)
        if lead <= 0.001 then return base_pos end
        local sv = target.smooth_velocity or target.velocity
        if not sv then return base_pos end
        local dx, dy, dz = sv.X * lead, sv.Y * lead, sv.Z * lead
        if use_accel.Enabled and target.acceleration then
            local a = target.acceleration
            local half = lead * lead * 0.5
            dx = dx + a.X * half
            dy = dy + a.Y * half
            dz = dz + a.Z * half
        end
        return base_pos + Vector3.new(dx, dy, dz)
    end

    local function apply_rotation(cam, goal_pos, delta)
        local cam_pos = cam.CFrame.Position
        local target_look = (goal_pos - cam_pos)
        if target_look.Magnitude < 0.1 then return end
        target_look = target_look.Unit
        local goal_cf = CFrame.lookAt(cam_pos, cam_pos + target_look)
        if angular_limit.Enabled then
            local cur_look = cam.CFrame.LookVector
            local dot = math.clamp(cur_look:Dot(target_look), -1, 1)
            local angle = math.acos(dot)
            local max_step = math.rad(angular_speed.Value) * delta
            if angle > max_step and angle > 0.001 then
                local t = max_step / angle
                local new_dir = cur_look:Lerp(target_look, t)
                if new_dir.Magnitude > 0.001 then
                    cam.CFrame = CFrame.lookAt(cam_pos, cam_pos + new_dir.Unit)
                    return
                end
            end
        end
        cam.CFrame = goal_cf
    end

    local function apply_smoothing(cam, goal_pos, delta, vmult)
        local cam_pos = cam.CFrame.Position
        local target_cf = CFrame.lookAt(cam_pos, goal_pos)
        if smoothing.Value <= 1 then
            cam.CFrame = target_cf
            return
        end
        local response = (101 - smoothing.Value) / 100 * 30
        local alpha = 1 - math.exp(-response * delta)
        local cur_cf = cam.CFrame
        if vmult < 1 then
            local cur_look = cur_cf.LookVector
            local tgt_look = target_cf.LookVector
            local blended_y = tgt_look.Y * vmult + cur_look.Y * (1 - vmult)
            local horiz = Vector3.new(tgt_look.X, 0, tgt_look.Z)
            if horiz.Magnitude > 0.001 then
                horiz = horiz.Unit * math.sqrt(math.max(1 - blended_y * blended_y, 0))
                tgt_look = Vector3.new(horiz.X, blended_y, horiz.Z)
                target_cf = CFrame.lookAt(cam_pos, cam_pos + tgt_look)
            end
        end
        cam.CFrame = cur_cf:Lerp(target_cf, alpha)
    end

    local function on_render(delta)
        local cam = workspace.CurrentCamera
        if not cam then return end
        local local_entity = entity.local_entity
        if not local_entity or not local_entity.is_alive then return end
        if limit_to_items.Enabled and not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            return
        end
        local local_root = get_local_root()
        if not local_root then return end

        local target = get_target(cam, local_root)
        local now = os.clock()

        local goal_pos = nil
        if target then
            local aim = get_aim_position(target)
            if aim then
                aim = predict_aim(target, aim, lead_time.Value)
                if max_angle.Value < 180 then
                    local ref_pos = cam_offset.Enabled and cam.CFrame.Position or local_root
                    local to_h = (aim - ref_pos) * Vector3.new(1, 0, 1)
                    local cam_h = cam.CFrame.LookVector * Vector3.new(1, 0, 1)
                    local tmag = to_h.Magnitude
                    local cmag = cam_h.Magnitude
                    if tmag > 1 and cmag > 0.01 then
                        local dot = math.clamp((cam_h / cmag):Dot(to_h / tmag), -1, 1)
                        if math.acos(dot) > math.rad(max_angle.Value) then
                            aim = nil
                        end
                    end
                end
                if aim then
                    local shake_amt = shake.Value * SHAKE_SCALE
                    if shake_amt > 0 then
                        aim = aim + Vector3.new(
                            Helpers.jitter(shake_amt),
                            Helpers.jitter(shake_amt),
                            0
                        )
                    end
                    goal_pos = aim
                    last_aim_pos = aim
                    last_aim_time = now
                end
            end
        end

        if not goal_pos then
            if release_smooth.Enabled and last_aim_pos and (now - last_aim_time) < 0.25 then
                goal_pos = last_aim_pos
            else
                return
            end
        end

        if humanize.Enabled then
            if math.random() < 0.05 then return end
            goal_pos = goal_pos + Vector3.new(
                (math.random() - 0.5) * 0.15,
                (math.random() - 0.5) * 0.15,
                0
            )
        end

        apply_smoothing(cam, goal_pos, delta, v_mult.Value)
        apply_rotation(cam, goal_pos, delta)
    end

    local function on_render_safe(delta)
        local ok, err = pcall(on_render, delta)
        if not ok then
            local now = os.clock()
            if now - last_error_log > 1 then
                last_error_log = now
                warn("[AimAssist] render error: " .. tostring(err))
            end
        end
    end

    local function log_state(active)
        if active == last_enabled then return end
        last_enabled = active
        if notify and notify.info then
            notify.info(handle.Name, active and "Active" or "Off")
        end
    end

    return function(enabled)
        pcall(function() RS:UnbindFromRenderStep(RENDER_STEP) end)
        last_target = nil
        next_search = 0
        aim_cache = nil
        last_aim_pos = nil
        last_aim_time = 0
        damage_lock_until = 0
        damage_lock_target = nil
        los_lost_at = nil
        last_los_check = 0
        last_health = {}
        if enabled then
            local priorities = { 2001, 2000, 1999, 1998, 1997, 500, 400, 300 }
            local bound = false
            for _, p in ipairs(priorities) do
                local ok = pcall(function()
                    RS:BindToRenderStep(RENDER_STEP, p, on_render_safe)
                end)
                if ok then bound = true break end
            end
            if bound then log_state(true)
            else if notify and notify.error then notify.error(handle.Name, "Camera bind failed") end end
        else
            log_state(false)
        end
    end
end
    end)()
    return module_aimassist
end