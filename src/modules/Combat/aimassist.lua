--!nocheck
-- src/modules/Combat/aimassist.lua
-- HarumaV4 Smooth AimAssist (Sword-Equipped & Swinging Attack Filter Edition)

local module = {}

function module.init(mainapi)
	local category = mainapi.Categories.Combat
	if not category then return end

	local Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local LocalPlayer = Players.LocalPlayer
	local Camera = workspace.CurrentCamera

	-- 설정 플래그 및 변수
	local aim_enabled = false
	local aim_smooth = { Value = 8 }
	local aim_fov = { Value = 120 }
	local aim_part = { Value = "RootPart" }
	local team_check = { Enabled = true }
	local wall_check = { Enabled = true }

	-- 메인 토글 등록
	local handle = category:CreateToggle({
		Name = "AimAssist",
		Function = function(callback)
			aim_enabled = callback
			if not callback then
				pcall(function()
					RunService:UnbindFromRenderStep("HarumaAimLock")
				end)
			end
		end
	})

	-- 하위 세부 옵션 컨트롤러 등록
	pcall(function()
		handle:CreateSlider({
			Name = "Smoothness",
			Min = 1,
			Max = 30,
			Default = 8,
			Function = function(val) aim_smooth.Value = val end
		})
		handle:CreateSlider({
			Name = "FOV",
			Min = 20,
			Max = 360,
			Default = 120,
			Function = function(val) aim_fov.Value = val end
		})
		handle:CreateDropdown({
			Name = "Target Part",
			Default = "RootPart",
			List = { "RootPart", "Head" },
			Function = function(val) aim_part.Value = val end
		})
		handle:CreateToggle({
			Name = "Team Check",
			Default = true,
			Function = function(val) team_check.Enabled = val end
		})
		handle:CreateToggle({
			Name = "Wall Check",
			Default = true,
			Function = function(val) wall_check.Enabled = val end
		})
	end)

	-- 실행기 고유 마우스 API 감지
	local mousemoverel = (syn and syn.mousemoverel) or mousemoverel or (Input and Input.MouseMove)

	-- 칼 장착 및 휘두르기(공격) 상태 판정 엔진
	local function isSwingingSword()
		local char = LocalPlayer.Character
		if not char then return false end

		-- 1. 현재 손에 든 도구(Tool) 감지
		local tool = char:FindFirstChildOfClass("Tool")
		if not tool then return false end

		-- 2. 도구 이름이 검, 칼, 낫, 단검, 도끼, 야구방망이 등의 근접 무기인지 확인
		local toolName = tool.Name:lower()
		local isMelee = toolName:find("sword") or toolName:find("blade") or toolName:find("dagger") or 
		                toolName:find("scythe") or toolName:find("hammer") or toolName:find("dao") or 
		                toolName:find("axe") or toolName:find("stick") or toolName:find("rageblade")

		if not isMelee then return false end

		-- 3. 휘두르는 중인지 확인 (마우스 왼쪽 클릭 중이거나, 캐릭터 공격 애니메이션 활성화 중일 때)
		local isClicking = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
		if isClicking then return true end

		-- 애니메이션 상태 기반 폴백 검증 (모바일 대응 및 예외 상황 방지)
		local hum = char:FindFirstChildOfClass("Humanoid")
		local animator = hum and hum:FindFirstChildOfClass("Animator")
		if animator then
			for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
				local animName = tostring(track.Animation and track.Animation.Name or ""):lower()
				if animName:find("swing") or animName:find("attack") or animName:find("slash") then
					return true
				end
			end
		end

		return false
	end

	-- 적군 여부 검사
	local function isEnemy(player)
		if not team_check.Enabled then return true end
		if not LocalPlayer.Team or not player.Team then return true end
		return LocalPlayer.Team ~= player.Team
	end

	-- 벽 관통 여부 검사 (Raycast)
	local function isVisible(targetPart)
		if not wall_check.Enabled then return true end
		Camera = workspace.CurrentCamera
		if not Camera then return true end

		local origin = Camera.CFrame.Position
		local dir = targetPart.Position - origin
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { LocalPlayer.Character, targetPart.Parent }
		params.IgnoreWater = true

		local hit = workspace:Raycast(origin, dir, params)
		return hit == nil
	end

	-- 최적 타겟 검색
	local function getClosestTarget()
		Camera = workspace.CurrentCamera
		if not Camera then return nil end

		local closest = nil
		local shortestDist = math.huge
		local mousePos = UserInputService:GetMouseLocation()

		for _, player in ipairs(Players:GetPlayers()) do
			if player ~= LocalPlayer and isEnemy(player) then
				local char = player.Character
				if char then
					local hum = char:FindFirstChildOfClass("Humanoid")
					local root = char:FindFirstChild("HumanoidRootPart")

					if hum and hum.Health > 0 and root then
						local targetPart = (aim_part.Value == "Head" and char:FindFirstChild("Head")) or root
						local screenPos, onScreen = Camera:WorldToViewportPoint(targetPart.Position)

						if onScreen and screenPos.Z > 0 then
							local dist = (Vector2.new(screenPos.X, screenPos.Y) - mousePos).Magnitude
							if dist <= aim_fov.Value and dist < shortestDist then
								if isVisible(targetPart) then
									shortestDist = dist
									closest = targetPart
								end
							end
						end
					end
				end
			end
		end

		return closest
	end

	-- 최고 우선순위 렌더링 스텝 바인딩
	RunService:BindToRenderStep("HarumaAimLock", Enum.RenderPriority.Camera.Value + 1, function()
		if not aim_enabled then return end

		-- [필터 적용] 손에 칼을 들고 휘두르는(공격하는) 상태가 아니면 절대로 자동 조준하지 않음
		if not isSwingingSword() then return end

		Camera = workspace.CurrentCamera
		if not Camera then return end

		local targetPart = getClosestTarget()
		if targetPart then
			local targetPos = targetPart.Position
			if targetPart.Name == "HumanoidRootPart" then
				targetPos = targetPos + Vector3.new(0, 0.4, 0)
			end

			local smooth = math.clamp(aim_smooth.Value or 8, 1, 30)

			if mousemoverel and UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter then
				-- Shift-Lock 상태: 마우스 델타 이동 제어
				local screenPos = Camera:WorldToViewportPoint(targetPos)
				local mousePos = UserInputService:GetMouseLocation()
				local deltaX = (screenPos.X - mousePos.X) / smooth
				local deltaY = (screenPos.Y - mousePos.Y) / smooth
				pcall(function() mousemoverel(deltaX, deltaY) end)
			else
				-- 일반 카메라 상태: CFrame 직접 회전 보간
				local camCF = Camera.CFrame
				local targetLook = (targetPos - camCF.Position).Unit
				local currentLook = camCF.LookVector
				local newLook = currentLook:Lerp(targetLook, 1 / smooth)
				Camera.CFrame = CFrame.new(camCF.Position, camCF.Position + newLook)
			end
		end
	end)

	return handle
end

return module
