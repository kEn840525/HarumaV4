--!nocheck
-- Extracted module factory. Dependencies are supplied by the repository loader.
return function(deps)
local helpers    = deps.helpers
local profiler   = deps.profiler
local env        = deps.env
local services   = deps.services
local notify     = deps.notify
local config     = deps.config
local store      = deps.store
local wallcheck  = deps.wallcheck
local entity     = deps.entity
local remotes    = deps.remotes
local hotbar     = deps.hotbar
local prediction = deps.prediction
local draw       = deps.draw
local guidraw    = deps.guidraw
local icons      = deps.icons
local core       = deps.core

local module_aimassist = (function()
    local Helpers = helpers
    local body_parts = { "UpperTorso", "Torso", "HumanoidRootPart" }
    local head_parts = { "Head" }

    return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
        local run_service     = game:GetService("RunService")
        local input_service   = game:GetService("UserInputService")
        local players_service = game:GetService("Players")

        local targets = handle:CreateTargets({
            Players = true,
            NPCs = true,
            Walls = false,
            Invisible = false,
            Tooltip = "Target through walls / invisible",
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
            Suffix = " studs",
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

        local RENDER_STEP     = "hv4_aimassist_lock"
        local SEARCH_INTERVAL = 0.05
        local SMOOTH_RATE     = 55
        local SKIP_NEAR       = 1.0
        local MIN_DOT         = 0.9999

        local last_target    = nil
        local last_search_at = 0

        local function expAlpha(delta, rate)
            if not delta or delta <= 0 then delta = 1 / 60 end
            if delta > 0.2 then delta = 0.2 end
            return 1 - math.exp(-rate * delta)
        end

        local function is_focused_text()
            return input_service:GetFocusedTextBox() ~= nil
        end

        local function is_attacking()
            if input_service:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
                return true
            end
            if input_service.TouchEnabled and not input_service.MouseEnabled then
                local ok, touches = pcall(function() return input_service:GetTouches() end)
                if ok and touches and #touches > 0 then return true end
            end
            return false
        end

        local function get_aim_position(target)
            local character = target.character
            if character then
                local names = aim_part.Value == "Head" and head_parts or body_parts
                for _, name in ipairs(names) do
                    local part = character:FindFirstChild(name)
                    if part and part:IsA("BasePart") then
                        return part.Position
                    end
                end
            end
            return target.root_position
        end

        local function refresh_target(target)
            local character = target and target.character
            if not character then return false end
            if not character.Parent then return false end
            local hum = character:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health <= 0 then return false end
            local hrp = character:FindFirstChild("HumanoidRootPart")
            if hrp and hrp:IsA("BasePart") then
                target.root_position = hrp.Position
            end
            return true
        end

        local function is_valid_target(target)
            if not target or not target.root_position then return false end
            local character = target.character
            if not character then return true end
            if not character.Parent then return false end
            local hum = character:FindFirstChildOfClass("Humanoid")
            if hum and hum.Health <= 0 then return false end
            return true
        end

        local function is_own_team(target)
            if not team_check.Enabled then return false end
            local character = target and target.character
            if not character then return false end
            local player = players_service:GetPlayerFromCharacter(character)
            local lp = players_service.LocalPlayer
            if not player or not lp then return false end
            if player.Team == nil or lp.Team == nil then return false end
            return player.Team == lp.Team
        end

        local function search_single(players_flag, npcs_flag)
            if not entity then return nil end
            local ok, result = pcall(function()
                return entity:single({
                    range = distance.Value,
                    part = "RootPart",
                    flags = {
                        players = players_flag,
                        npcs = npcs_flag,
                        walls = (targets.Walls and targets.Walls.Enabled) == true,
                        invisible = (targets.Invisible and targets.Invisible.Enabled) == true,
                    },
                    sort = target_mode.Value or "Distance",
                })
            end)
            if ok then return result end
            return nil
        end

        local function run_search()
            local players_on = (targets.Players and targets.Players.Enabled) == true
            local npcs_on = (targets.NPCs and targets.NPCs.Enabled) == true
            if not players_on and not npcs_on then return nil end
            if players_on and npcs_on then
                if priority.Value == "NPCs" then
                    return search_single(false, true) or search_single(true, false)
                end
                return search_single(true, false) or search_single(false, true)
            end
            return search_single(players_on, npcs_on)
        end

        local function target_in_range(target)
            local lp = players_service.LocalPlayer
            local lp_char = lp and lp.Character
            local lp_hrp = lp_char and lp_char:FindFirstChild("HumanoidRootPart")
            if not lp_hrp or not lp_hrp:IsA("BasePart") then return true end
            return (target.root_position - lp_hrp.Position).Magnitude <= distance.Value
        end

        local function get_target()
            local now = os.clock()

            if last_target then
                if refresh_target(last_target) and target_in_range(last_target) then
                    return last_target
                end
                last_target = nil
            end

            if now - last_search_at < SEARCH_INTERVAL then
                return nil
            end
            last_search_at = now

            local target = run_search()
            if target and is_valid_target(target) and not is_own_team(target) then
                refresh_target(target)
                last_target = target
                return target
            end
            return nil
        end

        local ZERO2D = Vector3.new(1, 0, 1)

        local function evaluate(delta, camera, lp_hrp)
            if is_focused_text() then return false end

            if limit_to_items.Enabled then
                if not is_attacking() then return false end
                if store then
                    local ok, snap = pcall(function() return store:get() end)
                    if not ok or not snap or not snap.hand or snap.hand.toolType ~= "sword" then
                        return false
                    end
                end
            end

            local target = get_target()
            if not target then return false end

            local local_root = lp_hrp.Position
            local target_pos = target.root_position
            if not target_pos then return false end

            if max_angle.Value < 180 then
                local cam_look = camera.CFrame.LookVector * ZERO2D
                local to_target = (target_pos - local_root) * ZERO2D
                if cam_look.Magnitude > 0.001 and to_target.Magnitude > 0.001 then
                    if not Helpers.angle_gate(cam_look.Unit, to_target.Unit, max_angle.Value) then
                        return false
                    end
                end
            end

            local aim_pos = get_aim_position(target)
            if not aim_pos then return false end
            if (aim_pos - local_root).Magnitude <= SKIP_NEAR then return false end

            local shake_amt = shake.Value * 0.02
            local goal_pos = aim_pos
            if shake_amt > 0 then
                goal_pos = aim_pos + Vector3.new(
                    Helpers.jitter(shake_amt),
                    Helpers.jitter(shake_amt),
                    0
                )
            end

            if (goal_pos - camera.CFrame.p).Magnitude < 0.1 then return false end

            local alpha = expAlpha(delta, SMOOTH_RATE)

            local goal_cam = CFrame.lookAt(camera.CFrame.p, goal_pos)
            camera.CFrame = camera.CFrame:Lerp(goal_cam, alpha)

            local rot = lp_hrp.CFrame
            local flat = goal_pos - lp_hrp.Position
            flat = Vector3.new(flat.X, 0, flat.Z)
            if flat.Magnitude >= 0.05 then
                local facing = rot.LookVector
                facing = Vector3.new(facing.X, 0, facing.Z)
                local dot = 1
                if facing.Magnitude > 0.001 then
                    dot = facing.Unit:Dot(flat.Unit)
                end
                if dot < MIN_DOT then
                    local upright = CFrame.new(rot.Position)
                        * CFrame.lookAt(Vector3.new(0, 0, 0), flat.Unit)
                    lp_hrp.CFrame = rot:Lerp(upright, alpha)
                end
            end

            return true
        end

        local function on_render(delta)
            local camera = workspace.CurrentCamera
            if not camera then return end
            local lp = players_service.LocalPlayer
            if not lp then return end
            local lp_char = lp.Character
            if not lp_char then return end
            local lp_hum = lp_char:FindFirstChildOfClass("Humanoid")
            if not lp_hum or lp_hum.Health <= 0 then return end
            local lp_hrp = lp_char:FindFirstChild("HumanoidRootPart")
            if not lp_hrp or not lp_hrp:IsA("BasePart") then return end

            local aimed = evaluate(delta, camera, lp_hrp)
            if aimed then
                if lp_hum.AutoRotate then lp_hum.AutoRotate = false end
            else
                if not lp_hum.AutoRotate then lp_hum.AutoRotate = true end
            end
        end

        local render_conn = nil

        return function(enabled: boolean)
            pcall(function()
                run_service:UnbindFromRenderStep(RENDER_STEP)
            end)
            if render_conn then
                pcall(function() render_conn:Disconnect() end)
                render_conn = nil
            end

            last_target = nil
            last_search_at = 0

            local lp = players_service.LocalPlayer
            local lp_char = lp and lp.Character
            local lp_hum = lp_char and lp_char:FindFirstChildOfClass("Humanoid")
            if lp_hum and not lp_hum.AutoRotate then
                pcall(function() lp_hum.AutoRotate = true end)
            end

            if enabled then
                local ok_bind = pcall(function()
                    run_service:BindToRenderStep(
                        RENDER_STEP,
                        Enum.RenderPriority.Last.Value + 1,
                        on_render
                    )
                end)
                if not ok_bind then
                    render_conn = run_service.RenderStepped:Connect(on_render)
                end
            end
        end
    end
end)()

return module_aimassist
end
