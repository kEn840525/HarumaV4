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
		-- ═══ 자동 동작 파라미터 ═══
		local AUTO_LEAD = 0.08
		local AUTO_V_MULT = 0.85
		local AUTO_SEARCH_HZ = 480
		local AUTO_RECHECK = 0.1
		local AUTO_HYSTERESIS = 0.7
		local AUTO_DAMAGE_LOCK = 2
		local AUTO_PEEK_HOLD = 0.5
		local AUTO_RELEASE_HOLD = 0.25
		return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
			local entity = Advance.entity
			local store = Advance.store
			local wallcheck_svc = Advance.wallcheck
			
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
			})
			local smooth_opt = handle:CreateSlider({
				Name = "Smoothing", Min = 0, Max = 100, Default = 30,
				Tooltip = "0 = 초고속 스냅, 100 = 느린 추적",
			})
			local shake = handle:CreateSlider({ Name = "Shake", Min = 0, Max = 100, Default = 0 })
			local team_check = handle:CreateToggle({ Name = "Team check", Default = true })
			-- ═══ STATE ═══
			local RENDER_STEP = "hv4_aimassist_lock"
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
			local opts_cache = {
				range = 0, part = "RootPart", origin = nil,
				flags = { players = true, npcs = true, walls = false, invisible = true },
				sort = "Distance",
			}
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
				if not entity then return nil end
				local f = opts_cache.flags
				f.players = players_flag
				f.npcs = npcs_flag
				f.walls = (targets.Walls and targets.Walls.Enabled) == true
				f.invisible = not ((targets.Invisible and targets.Invisible.Enabled) == true)
				opts_cache.range = distance.Value
				opts_cache.origin = local_root
				opts_cache.sort = "Distance"
				local result = entity:single(opts_cache)
				if result and is_own_team(result) then return nil end
				return result
			end

			-- API 마비 시 자동 구동되는 초고성능 독립 스캐너 (Bulletproof Fallback)
			local function get_fallback_target(cam, local_root)
				local best_target = nil
				local best_score = 1e9
				local max_dist = distance.Value
				local lp = Players.LocalPlayer

				for _, p in ipairs(Players:GetPlayers()) do
					if p == lp then continue end
					local ch = p.Character
					if not ch then continue end

					local hum = ch:FindFirstChildOfClass("Humanoid")
					if not hum or hum.Health <= 0 then continue end
					local hrp = ch:FindFirstChild("HumanoidRootPart")
					if not hrp then continue end

					-- 팀 조건 검증
					if team_check.Enabled then
						if p.Team == lp.Team then continue end
						local their_attr = team_key(p:GetAttribute("Team"))
						local my_attr = team_key(lp:GetAttribute("Team"))
						if their_attr and my_attr and their_attr == my_attr then continue end
					end

					local pos = hrp.Position
					local dist = (pos - local_root).Magnitude
					if dist > max_dist then continue end

					local cam_pos = cam.CFrame.Position
					local cam_look = cam.CFrame.LookVector
					local to_t = pos - cam_pos
					local angle = 0
					if to_t.Magnitude > 0.5 then
						local dot = math.clamp(cam_look:Dot(to_t.Unit), -1, 1)
						angle = math.acos(dot)
					end

					if max_angle.Value < 180 and angle > math.rad(max_angle.Value) then
						continue
					end

					if wallcheck_svc then
						local ok, vis = pcall(function()
							return wallcheck_svc:point(cam_pos, pos, { character = ch })
						end)
						if ok and not vis then continue end
					end

					local score = (dist / max_dist) + (angle / math.pi) * 1.5
					if score < best_score then
						best_score = score
						best_target = {
							character = ch,
							root_position = pos,
							health = hum.Health,
							max_health = hum.MaxHealth,
							velocity = hrp.AssemblyLinearVelocity,
							is_local = false
						}
					end
				end
				return best_target
			end

			local function should_switch(old, new, cam_pos, cam_look, origin)
				if not old then return true end
				if not is_valid_target(old) or is_own_team(old) then return true end
				if not new then return false end
				local old_score = smart_score(old, cam_pos, cam_look, origin)
				local new_score = smart_score(new, cam_pos, cam_look, origin)
				return new_score < old_score * AUTO_HYSTERESIS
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

			-- 타겟 선정 통합 제어기
			local function get_target(cam, local_root)
				-- 1순위: 하이브리드 인벤토리 무기 정밀 판별 게이트
				local is_holding_sword = false
				pcall(function()
					local lp = Players.LocalPlayer
					local ch = lp and lp.Character
					local item = ch and ch:FindFirstChild("HandInvItem")
					if item then
						local val = tostring(item.Value):lower()
						if val:find("sword") or val:find("blade") or val:find("katana") or val:find("scythe") or val:find("dagger") or val:find("hammer") or val:find("axe") then
							is_holding_sword = true
						end
					end
				end)

				-- 2순위: 구버전 Vape Store 스냅샷 보조 판별
				if not is_holding_sword then
					pcall(function()
						local snapshot = store and store:get()
						if snapshot and snapshot.hand and (snapshot.hand.toolType == "sword" or snapshot.hand.toolType == "axe") then
							is_holding_sword = true
						end
					end)
				end

				-- 3순위: 베드워즈 인벤토리 시스템 자체가 없는 타 게임/로비인 경우 무조건 게이트 패스
				if not is_holding_sword then
					local has_inv_system = false
					pcall(function()
						if Players.LocalPlayer.Character:FindFirstChild("HandInvItem") then
							has_inv_system = true
						end
					end)
					if not has_inv_system then
						is_holding_sword = true
					end
				end

				if not is_holding_sword then
					return nil
				end

				local now = os.clock()
				if last_target then
					if not is_valid_target(last_target) or is_own_team(last_target) then
						last_target = nil
						los_lost_at = nil
					end
				end
				if last_target then
					local h = last_target.health
					local prev = last_health[last_target]
					if prev and h < prev then
						damage_lock_until = now + AUTO_DAMAGE_LOCK
						damage_lock_target = last_target
					end
					last_health[last_target] = h
				end
				if damage_lock_target and now > damage_lock_until then
					damage_lock_target = nil
				end
				if last_target and now - last_los_check > 0.1 then
					last_los_check = now
					if not check_los(last_target, cam) then
						los_lost_at = los_lost_at or now
						if now - los_lost_at > AUTO_PEEK_HOLD then
							last_target = nil
							los_lost_at = nil
						end
					else
						los_lost_at = nil
					end
				end
				if damage_lock_target and now < damage_lock_until then
					return damage_lock_target
				end
				local interval = last_target and AUTO_RECHECK or (1 / AUTO_SEARCH_HZ)
				if last_target and now < next_search then return last_target end
				next_search = now + interval
				local cam_pos = cam and cam.CFrame.Position or nil
				local cam_look = cam and cam.CFrame.LookVector or nil
				local players_on = (targets.Players and targets.Players.Enabled) == true
				local npcs_on = (targets.NPCs and targets.NPCs.Enabled) == true
				
				local new_target = nil
				local ok_scan = false
				if entity then
					ok_scan, new_target = pcall(function()
						if players_on and npcs_on then
							return search_best(true, false, cam_pos, cam_look, local_root)
								or search_best(false, true, cam_pos, cam_look, local_root)
						elseif players_on or npcs_on then
							return search_best(players_on, npcs_on, cam_pos, cam_look, local_root)
						end
					end)
				end

				-- 프레임워크 스캐너 작동 불가 시 로컬 스캐너 즉각 보완 적용
				if not ok_scan or not new_target then
					new_target = get_fallback_target(cam, local_root)
				end

				if not new_target then return last_target end
				if last_target and new_target ~= last_target then
					if not should_switch(last_target, new_target, cam_pos, cam_look, local_root) then
						return last_target
					end
				end
				last_target = new_target
				return last_target
			end

			-- 예측: 리드+가속도 자동 내장
			local function predict_aim(target, base_pos)
				local sv = target.smooth_velocity or target.velocity
				if not sv then return base_pos end
				local lead = AUTO_LEAD
				local dx, dy, dz = sv.X * lead, sv.Y * lead, sv.Z * lead
				if target.acceleration then
					local a = target.acceleration
					local half = lead * lead * 0.5
					dx = dx + a.X * half
					dy = dy + a.Y * half
					dz = dz + a.Z * half
				end
				return base_pos + Vector3.new(dx, dy, dz)
			end

			-- 조준 적용 통합
			local function apply_aim(cam, goal_pos, delta)
				local cam_pos = cam.CFrame.Position
				local to_goal = goal_pos - cam_pos
				if to_goal.Magnitude < 0.1 then return end
				local target_look = to_goal.Unit
				local smoothing = math.clamp(smooth_opt.Value, 0, 100)
				local response = (101 - smoothing) / 100 * 30
				local alpha = 1 - math.exp(-response * delta)
				local max_deg = 200 + (100 - smoothing) * 25
				local max_step = math.rad(max_deg) * delta
				local cur_look = cam.CFrame.LookVector
				local dot = math.clamp(cur_look:Dot(target_look), -1, 1)
				local angle = math.acos(dot)
				if angle > max_step and angle > 0.001 then
					local t = max_step / angle
					local blended = cur_look:Lerp(target_look, t)
					if blended.Magnitude > 0.001 then
						target_look = blended.Unit
					end
				end
				local blended_y = target_look.Y * AUTO_V_MULT + cur_look.Y * (1 - AUTO_V_MULT)
				local horiz = Vector3.new(target_look.X, 0, target_look.Z)
				if horiz.Magnitude > 0.001 then
					horiz = horiz.Unit * math.sqrt(math.max(1 - blended_y * blended_y, 0))
					target_look = Vector3.new(horiz.X, blended_y, horiz.Z)
				end
				local goal_cf = CFrame.lookAt(cam_pos, cam_pos + target_look)
				if alpha >= 0.995 then
					cam.CFrame = goal_cf
				else
					cam.CFrame = cam.CFrame:Lerp(goal_cf, alpha)
				end
			end

			local function on_render(delta)
				local cam = workspace.CurrentCamera
				if not cam then return end
				
				-- 로컬 플레이어 생존 상태 검증
				local lp = Players.LocalPlayer
				local char = lp and lp.Character
				local hum = char and char:FindFirstChildOfClass("Humanoid")
				if not hum or hum.Health <= 0 then return end

				-- 마우스 좌클릭 입력 검증
				if not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
					last_aim_pos = nil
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
						aim = predict_aim(target, aim)
						if max_angle.Value < 180 then
							local to_h = (aim - local_root) * Vector3.new(1, 0, 1)
							local cam_h = cam.CFrame.LookVector * Vector3.new(1, 0, 1)
							local tmag = to_h.Magnitude
							local cmag = cam_h.Magnitude
							if tmag > 1 and cmag > 0.01 then
								local d = math.clamp((cam_h / cmag):Dot(to_h / tmag), -1, 1)
								if math.acos(d) > math.rad(max_angle.Value) then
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
					if last_aim_pos and (now - last_aim_time) < AUTO_RELEASE_HOLD then
						goal_pos = last_aim_pos
					else
						return
					end
				end
				apply_aim(cam, goal_pos, delta)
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
					if bound then
						log_state(true)
					else
						if notify and notify.error then notify.error(handle.Name, "Camera bind failed") end
					end
				else
					log_state(false)
				end
			end
		end
	end)()
	return module_aimassist
end
