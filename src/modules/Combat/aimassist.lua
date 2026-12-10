-- src/modules/combat/aimassist.lua
-- HarumaV4 AimAssist Module (Melee Swing Only)

return function(...)
	local outerArgs = {...}
	local isLoaded = false

	local function initAimAssist(Advance, handle)
		if isLoaded then return end

		-- 1. Haruma mainapi 및 Combat 카테고리 탐색
		local mainapi = shared.vape
		if not (mainapi and mainapi.Categories) then
			if type(Advance) == "table" and Advance.Categories then
				mainapi = Advance
			elseif type(outerArgs[1]) == "table" and outerArgs[1].Categories then
				mainapi = outerArgs[1]
			elseif type(outerArgs[1]) == "table" and outerArgs[1].gui and outerArgs[1].gui.Categories then
				mainapi = outerArgs[1].gui
			end
		end

		if not (mainapi and mainapi.Categories and mainapi.Categories.Combat) then
			return
		end

		local combatCat = mainapi.Categories.Combat
		isLoaded = true

		-- 2. 필수 서비스 캐싱
		local Players = cloneref(game:GetService("Players"))
		local RunService = cloneref(game:GetService("RunService"))
		local UserInputService = cloneref(game:GetService("UserInputService"))
		local Workspace = cloneref(game:GetService("Workspace"))

		local LocalPlayer = Players.LocalPlayer
		local Camera = Workspace.CurrentCamera
		Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
			Camera = Workspace.CurrentCamera or Camera
		end)

		-- 3. 근접 무기 키워드 및 상태 판별 함수
		local meleeKeywords = {
			"sword", "blade", "dagger", "scythe", "hammer",
			"dao", "axe", "stick", "rageblade", "baton"
		}

		local function isHoldingMeleeTool()
			local char = LocalPlayer.Character
			if not (char and char.Parent) then return false end
			local tool = char:FindFirstChildOfClass("Tool")
			if not tool then return false end
			local name = tool.Name:lower()
			for _, kw in ipairs(meleeKeywords) do
				if name:find(kw) then return true end
			end
			return false
		end

		local function isSwingingMelee()
			if not isHoldingMeleeTool() then return false end

			-- 조건 A: 마우스 좌클릭 누름 상태
			if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
				return true
			end

			-- 조건 B: 캐릭터의 공격 휘두르기 애니메이션 재생 상태
			local char = LocalPlayer.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local animator = hum and hum:FindFirstChildOfClass("Animator")
			if animator then
				for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
					local anim = track.Animation
					local animName = tostring(anim and anim.Name or ""):lower()
					if animName:find("swing") or animName:find("attack") or animName:find("slash") or animName:find("sword") then
						return true
					end
				end
			end

			return false
		end

		-- 4. GUI 모듈 등록
		local AimAssist
		AimAssist = combatCat:CreateModule({
			Name = "AimAssist",
			Tooltip = "Smoothly aims at targets only when swinging melee weapons",
			Function = function(callback)
				if callback then
					RunService:BindToRenderStep("HarumaAimLock", Enum.RenderPriority.Camera.Value + 1, function(dt)
						-- 칼을 들고 휘두르는 중이 아니라면 에임 조준 완전 스킵
						if not isSwingingMelee() then return end

						local myChar = LocalPlayer.Character
						local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
						if not (myChar and myRoot) then return end

						local camCF = Camera.CFrame
						local camPos = camCF.Position
						local camLook = camCF.LookVector

						local bestTargetPart = nil
						local lowestMetric = math.huge

						-- 타겟 선별 루프
						for _, player in ipairs(Players:GetPlayers()) do
							if player == LocalPlayer then continue end

							-- 팀 체크
							if AimAssist.Options.TeamCheck and AimAssist.Options.TeamCheck.Enabled then
								if player.Team and LocalPlayer.Team and player.Team == LocalPlayer.Team then continue end
								if player.TeamColor and LocalPlayer.TeamColor and player.TeamColor == LocalPlayer.TeamColor then continue end
							end

							local targetChar = player.Character
							if not (targetChar and targetChar.Parent) then continue end

							local targetHum = targetChar:FindFirstChildOfClass("Humanoid")
							local targetRoot = targetChar:FindFirstChild("HumanoidRootPart")
							if not (targetHum and targetHum.Health > 0 and targetRoot) then continue end

							local dist = (targetRoot.Position - myRoot.Position).Magnitude
							local maxRange = AimAssist.Options.Range and AimAssist.Options.Range.Value or 16
							if dist > maxRange then continue end

							-- 각도(FOV) 체크
							local toTarget = (targetRoot.Position - camPos).Unit
							local dot = math.clamp(camLook:Dot(toTarget), -1, 1)
							local angleDeg = math.deg(math.acos(dot))
							local maxFOV = AimAssist.Options.FOV and AimAssist.Options.FOV.Value or 70

							if angleDeg > (maxFOV / 2) then continue end

							-- 벽 체크
							if AimAssist.Options.WallCheck and AimAssist.Options.WallCheck.Enabled then
								local rayParams = RaycastParams.new()
								rayParams.FilterType = Enum.RaycastFilterType.Exclude
								rayParams.FilterDescendantsInstances = {myChar, Camera}
								rayParams.IgnoreWater = true
								local rayResult = Workspace:Raycast(camPos, targetRoot.Position - camPos, rayParams)
								if rayResult and not rayResult.Instance:IsDescendantOf(targetChar) then
									continue
								end
							end

							-- 우선순위 판별 (Crosshair 각도 기준 또는 거리 기준)
							local priority = AimAssist.Options.Priority and AimAssist.Options.Priority.Value or "Crosshair"
							local metric = (priority == "Distance") and dist or angleDeg

							if metric < lowestMetric then
								lowestMetric = metric
								bestTargetPart = targetChar:FindFirstChild("Head") or targetRoot
							end
						end

						-- 조준 보간 (Smoothing Lerp)
						if bestTargetPart then
							local targetPos = bestTargetPart.Position
							local targetCF = CFrame.new(camPos, targetPos)
							local smooth = AimAssist.Options.Smoothness and AimAssist.Options.Smoothness.Value or 12
							local smoothFactor = math.clamp((1 / math.max(smooth, 1)) * (dt * 60), 0.02, 1)

							Camera.CFrame = camCF:Lerp(targetCF, smoothFactor)
						end
					end)
				else
					pcall(function()
						RunService:UnbindFromRenderStep("HarumaAimLock")
					end)
				end
			end
		})

		-- 5. 하위 컴포넌트 옵션 생성
		AimAssist:CreateSlider({
			Name = "Smoothness",
			Min = 1,
			Max = 25,
			Decimal = 1,
			Default = 10,
			Tooltip = "Higher value = smoother and natural aiming"
		})

		AimAssist:CreateSlider({
			Name = "FOV",
			Min = 30,
			Max = 160,
			Decimal = 1,
			Default = 65,
			Tooltip = "Maximum target angle from crosshair"
		})

		AimAssist:CreateSlider({
			Name = "Range",
			Min = 8,
			Max = 22,
			Decimal = 1,
			Default = 16,
			Tooltip = "Target acquisition range (studs)"
		})

		AimAssist:CreateDropdown({
			Name = "Priority",
			List = {"Crosshair", "Distance"},
			Default = "Crosshair",
			Tooltip = "Target selection priority"
		})

		AimAssist:CreateToggle({
			Name = "TeamCheck",
			Default = true,
			Tooltip = "Ignore teammates"
		})

		AimAssist:CreateToggle({
			Name = "WallCheck",
			Default = false,
			Tooltip = "Ignore targets hidden behind walls"
		})
	end

	task.spawn(initAimAssist, ...)
	return initAimAssist
end
