-- src/modules/render/minimap.lua
-- HarumaV4 Minimap Module (Render Category)

return function(...)
	local outerArgs = {...}
	local isLoaded = false

	local function initMinimap(Advance, handle)
		if isLoaded then return end

		-- 1. Haruma mainapi 및 Render 카테고리 탐색
		local mainapi = shared.vape
		if not (mainapi and mainapi.Categories) then
			if type(Advance) == "table" and Advance.Categories then
				mainapi = Advance
			elseif type(outerArgs[1]) == "table" and outerArgs[1].Categories then
				mainapi = outerArgs[1]
			elseif type(outerArgs[1]) == "table" and outerArgs[1].gui and outerArgs[1].gui.Categories then
				mainapi = outerArgs[1].gui
			elseif type(outerArgs[1]) == "table" and outerArgs[1].main and outerArgs[1].main.Categories then
				mainapi = outerArgs[1].main
			end
		end

		if not (mainapi and mainapi.Categories and mainapi.Categories.Render) then
			return
		end

		local renderCat = mainapi.Categories.Render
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

		-- 3. 미니맵 UI 홀더 생성
		local targetParent = mainapi.gui or LocalPlayer:WaitForChild("PlayerGui")
		local mapGui = Instance.new("Frame")
		mapGui.Name = "HarumaMinimap"
		mapGui.Size = UDim2.fromOffset(170, 170)
		mapGui.Position = UDim2.new(1, -190, 0, 70)
		mapGui.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
		mapGui.BackgroundTransparency = 0.25
		mapGui.BorderSizePixel = 0
		mapGui.Visible = false
		mapGui.ClipsDescendants = true
		mapGui.Parent = targetParent

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = mapGui

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(60, 60, 75)
		stroke.Thickness = 1.5
		stroke.Parent = mapGui

		-- 헤더 타이틀 바
		local title = Instance.new("TextLabel")
		title.Name = "Title"
		title.Size = UDim2.new(1, 0, 0, 20)
		title.Position = UDim2.fromOffset(0, 4)
		title.BackgroundTransparency = 1
		title.Text = "MINIMAP"
		title.TextColor3 = Color3.fromRGB(200, 200, 200)
		title.TextSize = 11
		title.Font = Enum.Font.GothamBold
		title.Parent = mapGui

		-- 블립(Blip)들이 위치할 컨테이너
		local blipContainer = Instance.new("Frame")
		blipContainer.Name = "Blips"
		blipContainer.Size = UDim2.fromScale(1, 1)
		blipContainer.BackgroundTransparency = 1
		blipContainer.Parent = mapGui

		-- 중앙 내 위치 마커 (삼각형 형태 느낌의 화살표/점)
		local myMarker = Instance.new("Frame")
		myMarker.Name = "SelfMarker"
		myMarker.Size = UDim2.fromOffset(7, 7)
		myMarker.AnchorPoint = Vector2.new(0.5, 0.5)
		myMarker.Position = UDim2.fromScale(0.5, 0.5)
		myMarker.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		myMarker.BorderSizePixel = 0
		myMarker.ZIndex = 5
		myMarker.Parent = mapGui

		local myCorner = Instance.new("UICorner")
		myCorner.CornerRadius = UDim.new(1, 0)
		myCorner.Parent = myMarker

		-- 4. 드래그 이동 기능
		local dragging, dragStart, startPos
		mapGui.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				dragStart = input.Position
				startPos = mapGui.Position
				input.Changed:Connect(function()
					if input.UserInputState == Enum.UserInputState.End then
						dragging = false
					end
				end)
			end
		end)

		UserInputService.InputChanged:Connect(function(input)
			if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				local delta = input.Position - dragStart
				mapGui.Position = UDim2.new(
					startPos.X.Scale,
					startPos.X.Offset + delta.X,
					startPos.Y.Scale,
					startPos.Y.Offset + delta.Y
				)
			end
		end)

		-- 5. 캐시 및 오브젝트 감지
		local cachedBeds = {}
		local cachedGens = {}
		local blipPool = {}

		local function getBlip(id, color, size, shape)
			local blip = blipPool[id]
			if not blip then
				blip = Instance.new("Frame")
				blip.Name = tostring(id)
				blip.AnchorPoint = Vector2.new(0.5, 0.5)
				blip.BorderSizePixel = 0
				blip.ZIndex = 3

				local c = Instance.new("UICorner")
				c.CornerRadius = shape == "square" and UDim.new(0, 2) or UDim.new(1, 0)
				c.Parent = blip

				blip.Parent = blipContainer
				blipPool[id] = blip
			end
			blip.BackgroundColor3 = color
			blip.Size = UDim2.fromOffset(size, size)
			blip.Visible = true
			return blip
		end

		local function scanStaticObjects()
			table.clear(cachedBeds)
			table.clear(cachedGens)

			-- BedWars 침대 및 제네레이터 스캔
			for _, obj in ipairs(Workspace:GetDescendants()) do
				if not obj:IsA("BasePart") and not obj:IsA("Model") then continue end
				local name = obj.Name:lower()

				-- 침대 감지
				if name:find("bed") and not name:find("bedwars") then
					local part = obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart")
					if part then
						table.insert(cachedBeds, {Part = part, Name = obj.Name})
					end
				end

				-- 제네레이터 감지 (다이아몬드 / 에메랄드 / 철)
				if name:find("generator") or name:find("oregenerator") then
					local part = obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart")
					if part then
						local genType = "Iron"
						if name:find("diamond") then
							genType = "Diamond"
						elseif name:find("emerald") then
							genType = "Emerald"
						end
						table.insert(cachedGens, {Part = part, Type = genType})
					end
				end
			end
		end

		-- 6. GUI 모듈 등록
		local Minimap
		Minimap = renderCat:CreateModule({
			Name = "Minimap",
			Tooltip = "Displays a real-time radar for players, beds, and generators",
			Function = function(callback)
				mapGui.Visible = callback
				if callback then
					scanStaticObjects()

					-- 5초마다 전장 침대/제네레이터 정밀 재스캔
					local lastScan = tick()

					local connection
					connection = RunService.RenderStepped:Connect(function()
						if not Minimap.Enabled then
							connection:Disconnect()
							return
						end

						if tick() - lastScan > 5 then
							lastScan = tick()
							task.spawn(scanStaticObjects)
						end

						local myChar = LocalPlayer.Character
						local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
						if not myRoot then
							for _, b in pairs(blipPool) do b.Visible = false end
							return
						end

						local myPos = myRoot.Position
						local camCF = Camera.CFrame
						local rotateMap = Minimap.Options.RotateMap and Minimap.Options.RotateMap.Enabled

						-- 기준 회전각 (카메라 Y축 각도)
						local _, camYaw, _ = camCF:ToOrientation()
						local cosYaw = math.cos(-camYaw)
						local sinYaw = math.sin(-camYaw)

						local radarRadius = (mapGui.AbsoluteSize.X / 2) - 10
						local mapCenter = Vector2.new(mapGui.AbsoluteSize.X / 2, mapGui.AbsoluteSize.Y / 2)
						local zoom = Minimap.Options.Zoom and Minimap.Options.Zoom.Value or 1.2
						local scaleFactor = (radarRadius / 150) * zoom

						-- 모든 활성 블립 가시성 플래그 초기화
						local activeBlips = {}

						local function updateMarker(id, worldPos, color, size, shape)
							local offset = worldPos - myPos
							local dx = offset.X
							local dz = offset.Z

							if rotateMap then
								local rx = dx * cosYaw - dz * sinYaw
								local rz = dx * sinYaw + dz * cosYaw
								dx = rx
								dz = rz
							end

							local screenX = dx * scaleFactor
							local screenY = dz * scaleFactor
							local distFromCenter = math.sqrt(screenX * screenX + screenY * screenY)

							-- 미니맵 반경 밖이면 외곽선에 클램프
							if distFromCenter > radarRadius then
								local angle = math.atan2(screenY, screenX)
								screenX = math.cos(angle) * radarRadius
								screenY = math.sin(angle) * radarRadius
							end

							local blip = getBlip(id, color, size, shape)
							blip.Position = UDim2.fromOffset(mapCenter.X + screenX, mapCenter.Y + screenY)
							activeBlips[id] = true
						end

						-- A. 플레이어 렌더링
						if Minimap.Options.ShowPlayers and Minimap.Options.ShowPlayers.Enabled then
							for _, player in ipairs(Players:GetPlayers()) do
								if player == LocalPlayer then continue end
								local char = player.Character
								local root = char and char:FindFirstChild("HumanoidRootPart")
								local hum = char and char:FindFirstChildOfClass("Humanoid")
								if root and hum and hum.Health > 0 then
									local isTeammate = false
									if player.Team and LocalPlayer.Team and player.Team == LocalPlayer.Team then
										isTeammate = true
									end

									local color = isTeammate and Color3.fromRGB(50, 220, 50) or Color3.fromRGB(240, 50, 50)
									local blipSize = Minimap.Options.BlipSize and Minimap.Options.BlipSize.Value or 6
									updateMarker("p_" .. player.Name, root.Position, color, blipSize, "circle")
								end
							end
						end

						-- B. 침대 렌더링
						if Minimap.Options.ShowBeds and Minimap.Options.ShowBeds.Enabled then
							for idx, bedData in ipairs(cachedBeds) do
								if bedData.Part and bedData.Part.Parent then
									updateMarker("bed_" .. idx, bedData.Part.Position, Color3.fromRGB(255, 60, 180), 7, "square")
								end
							end
						end

						-- C. 제네레이터 렌더링
						if Minimap.Options.ShowGens and Minimap.Options.ShowGens.Enabled then
							for idx, genData in ipairs(cachedGens) do
								if genData.Part and genData.Part.Parent then
									local genColor = Color3.fromRGB(200, 200, 200)
									if genData.Type == "Diamond" then
										genColor = Color3.fromRGB(30, 200, 255)
									elseif genData.Type == "Emerald" then
										genColor = Color3.fromRGB(30, 255, 100)
									end
									updateMarker("gen_" .. idx, genData.Part.Position, genColor, 5, "square")
								end
							end
						end

						-- 갱신되지 않은 블립 비활성화
						for id, blip in pairs(blipPool) do
							if not activeBlips[id] then
								blip.Visible = false
							end
						end
					end)

					table.insert(Minimap.Connections, connection)
				else
					for _, b in pairs(blipPool) do
						b.Visible = false
					end
				end
			end
		})

		-- 7. 하위 옵션 컴포넌트 생성
		Minimap:CreateSlider({
			Name = "Zoom",
			Min = 0.5,
			Max = 2.5,
			Decimal = 10,
			Default = 1.2,
			Tooltip = "Minimap zoom factor"
		})

		Minimap:CreateSlider({
			Name = "BlipSize",
			Min = 4,
			Max = 10,
			Decimal = 1,
			Default = 6,
			Tooltip = "Size of player blips on radar"
		})

		Minimap:CreateToggle({
			Name = "RotateMap",
			Default = true,
			Tooltip = "Rotate the minimap based on camera yaw"
		})

		Minimap:CreateToggle({
			Name = "ShowPlayers",
			Default = true,
			Tooltip = "Show teammates and enemy players"
		})

		Minimap:CreateToggle({
			Name = "ShowBeds",
			Default = true,
			Tooltip = "Show bed locations on radar"
		})

		Minimap:CreateToggle({
			Name = "ShowGens",
			Default = true,
			Tooltip = "Show Diamond and Emerald generators"
		})
	end

	task.spawn(initMinimap, ...)
	return initMinimap
end
