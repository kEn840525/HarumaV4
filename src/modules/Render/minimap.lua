-- src/modules/render/minimap.lua
-- HarumaV4 BedWars Full Infrastructure Minimap Engine (Render Category)

return function(deps)
	return function(Advance, handle)
		-- 1. Haruma GUI 및 Render 카테고리 해석 (loader v3 및 mainapi 완벽 호환)
		local mainapi = shared.vape
		if not (mainapi and mainapi.Categories) then
			if type(Advance) == "table" and Advance.Categories then
				mainapi = Advance
			elseif type(deps) == "table" and deps.Categories then
				mainapi = deps
			elseif type(deps) == "table" and deps.gui and deps.gui.Categories then
				mainapi = deps.gui
			elseif type(deps) == "table" and deps.main and deps.main.Categories then
				mainapi = deps.main
			end
		end

		if not (mainapi and mainapi.Categories and mainapi.Categories.Render) then
			warn("[Haruma Minimap] Render category not found in mainapi.")
			return
		end

		local renderCat = mainapi.Categories.Render

		-- 2. 로블록스 필수 엔진 서비스 캐싱
		local Players = cloneref(game:GetService("Players"))
		local RunService = cloneref(game:GetService("RunService"))
		local UserInputService = cloneref(game:GetService("UserInputService"))
		local Workspace = cloneref(game:GetService("Workspace"))
		local TweenService = cloneref(game:GetService("TweenService"))

		local LocalPlayer = Players.LocalPlayer
		local Camera = Workspace.CurrentCamera
		Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
			Camera = Workspace.CurrentCamera or Camera
		end)

		-- 3. 베드와즈 팀 색상 매핑 테이블
		local teamColorMap = {
			["red"] = Color3.fromRGB(240, 60, 60),
			["blue"] = Color3.fromRGB(60, 130, 245),
			["green"] = Color3.fromRGB(60, 220, 80),
			["yellow"] = Color3.fromRGB(245, 220, 60),
			["cyan"] = Color3.fromRGB(50, 230, 230),
			["pink"] = Color3.fromRGB(245, 100, 200),
			["orange"] = Color3.fromRGB(245, 140, 40),
			["purple"] = Color3.fromRGB(160, 70, 240),
			["white"] = Color3.fromRGB(230, 230, 230)
		}

		local function resolveTeamColor(teamName)
			if not teamName then return Color3.fromRGB(200, 200, 200) end
			local lower = tostring(teamName):lower()
			for k, v in pairs(teamColorMap) do
				if lower:find(k) then return v end
			end
			return Color3.fromRGB(200, 200, 200)
		end

		-- 4. 미니맵 GUI 인스턴스 트리 생성 (Haruma Glassmorphism UI)
		local screenGui = mainapi.gui or LocalPlayer:WaitForChild("PlayerGui")
		local mapFrame = Instance.new("Frame")
		mapFrame.Name = "HarumaFullMinimap"
		mapFrame.Size = UDim2.fromOffset(210, 235)
		mapFrame.Position = UDim2.new(1, -225, 0, 75)
		mapFrame.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
		mapFrame.BackgroundTransparency = 0.2
		mapFrame.BorderSizePixel = 0
		mapFrame.ClipsDescendants = true
		mapFrame.Visible = false
		mapFrame.Parent = screenGui

		local mapCorner = Instance.new("UICorner")
		mapCorner.CornerRadius = UDim.new(0, 10)
		mapCorner.Parent = mapFrame

		local mapStroke = Instance.new("UIStroke")
		mapStroke.Color = Color3.fromRGB(50, 50, 65)
		mapStroke.Thickness = 1.2
		mapStroke.Parent = mapFrame

		-- 상단 헤더 바
		local header = Instance.new("Frame")
		header.Name = "Header"
		header.Size = UDim2.new(1, 0, 0, 24)
		header.BackgroundColor3 = Color3.fromRGB(22, 22, 30)
		header.BorderSizePixel = 0
		header.Parent = mapFrame

		local headerTitle = Instance.new("TextLabel")
		headerTitle.Name = "Title"
		headerTitle.Size = UDim2.new(1, -60, 1, 0)
		headerTitle.Position = UDim2.fromOffset(8, 0)
		headerTitle.BackgroundTransparency = 1
		headerTitle.Text = "BEDWARS RADAR"
		headerTitle.TextColor3 = Color3.fromRGB(220, 220, 235)
		headerTitle.TextSize = 10
		headerTitle.Font = Enum.Font.GothamBold
		headerTitle.TextXAlignment = Enum.TextXAlignment.Left
		headerTitle.Parent = header

		local coordsLabel = Instance.new("TextLabel")
		coordsLabel.Name = "Coords"
		coordsLabel.Size = UDim2.fromOffset(80, 24)
		coordsLabel.Position = UDim2.new(1, -85, 0, 0)
		coordsLabel.BackgroundTransparency = 1
		coordsLabel.Text = "0, 0"
		coordsLabel.TextColor3 = Color3.fromRGB(140, 140, 160)
		coordsLabel.TextSize = 9
		coordsLabel.Font = Enum.Font.Code
		coordsLabel.TextXAlignment = Enum.TextXAlignment.Right
		coordsLabel.Parent = header

		-- 레이더 디스플레이 뷰포트 영역 (정사각형 원형 클리핑 느낌)
		local radarCanvas = Instance.new("Frame")
		radarCanvas.Name = "RadarCanvas"
		radarCanvas.Size = UDim2.fromOffset(194, 194)
		radarCanvas.Position = UDim2.fromOffset(8, 30)
		radarCanvas.BackgroundColor3 = Color3.fromRGB(8, 8, 12)
		radarCanvas.BackgroundTransparency = 0.4
		radarCanvas.BorderSizePixel = 0
		radarCanvas.ClipsDescendants = true
		radarCanvas.Parent = mapFrame

		local canvasCorner = Instance.new("UICorner")
		canvasCorner.CornerRadius = UDim.new(0, 8)
		canvasCorner.Parent = radarCanvas

		local canvasStroke = Instance.new("UIStroke")
		canvasStroke.Color = Color3.fromRGB(35, 35, 45)
		canvasStroke.Thickness = 1
		canvasStroke.Parent = radarCanvas

		-- 지형 블록 그리드 타일 컨테이너
		local terrainContainer = Instance.new("Frame")
		terrainContainer.Name = "TerrainGrid"
		terrainContainer.Size = UDim2.fromScale(1, 1)
		terrainContainer.BackgroundTransparency = 1
		terrainContainer.Parent = radarCanvas

		-- 오브젝트 마커 레이어 (아이템, 침대, 제네레이터)
		local objectContainer = Instance.new("Frame")
		objectContainer.Name = "ObjectLayer"
		objectContainer.Size = UDim2.fromScale(1, 1)
		objectContainer.BackgroundTransparency = 1
		objectContainer.Parent = radarCanvas

		-- 플레이어 마커 레이어
		local playerContainer = Instance.new("Frame")
		playerContainer.Name = "PlayerLayer"
		playerContainer.Size = UDim2.fromScale(1, 1)
		playerContainer.BackgroundTransparency = 1
		playerContainer.Parent = radarCanvas

		-- 중앙 내 위치 마커 (헤딩 화살표 + 코어 닷)
		local selfBlip = Instance.new("Frame")
		selfBlip.Name = "SelfBlip"
		selfBlip.Size = UDim2.fromOffset(10, 10)
		selfBlip.AnchorPoint = Vector2.new(0.5, 0.5)
		selfBlip.Position = UDim2.fromScale(0.5, 0.5)
		selfBlip.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
		selfBlip.BorderSizePixel = 0
		selfBlip.ZIndex = 15
		selfBlip.Parent = radarCanvas

		local selfCorner = Instance.new("UICorner")
		selfCorner.CornerRadius = UDim.new(1, 0)
		selfCorner.Parent = selfBlip

		local selfHeading = Instance.new("Frame")
		selfHeading.Name = "Heading"
		selfHeading.Size = UDim2.fromOffset(2, 8)
		selfHeading.AnchorPoint = Vector2.new(0.5, 1)
		selfHeading.Position = UDim2.fromScale(0.5, 0)
		selfHeading.BackgroundColor3 = Color3.fromRGB(0, 230, 255)
		selfHeading.BorderSizePixel = 0
		selfHeading.Parent = selfBlip

		-- 드래그 앤 드롭 이동 구현
		local dragging, dragStart, startPos
		header.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				dragStart = input.Position
				startPos = mapFrame.Position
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
				mapFrame.Position = UDim2.new(
					startPos.X.Scale,
					startPos.X.Offset + delta.X,
					startPos.Y.Scale,
					startPos.Y.Offset + delta.Y
				)
			end
		end)

		-- 5. 지형 탑다운 레이캐스팅 엔진 (섬 윤곽 및 높낮이 스캔)
		local GRID_RES = 11 -- 11x11 = 121개 샘플링 포인트
		local terrainTiles = {}
		for gx = 1, GRID_RES do
			terrainTiles[gx] = {}
			for gz = 1, GRID_RES do
				local tile = Instance.new("Frame")
				tile.Name = "Tile_" .. gx .. "_" .. gz
				tile.BorderSizePixel = 0
				tile.AnchorPoint = Vector2.new(0.5, 0.5)
				tile.BackgroundColor3 = Color3.fromRGB(30, 45, 35)
				tile.Visible = false
				tile.Parent = terrainContainer
				terrainTiles[gx][gz] = tile
			end
		end

		-- 6. 캐시 풀 및 실시간 인프라 탐색 엔진
		local playerBlips = {}
		local bedMarkers = {}
		local genMarkers = {}
		local dropMarkers = {}

		local cachedBeds = {}
		local cachedGenerators = {}

		-- 베드와즈 침대 정밀 탐색 (팀명 파싱 및 생존 여부)
		local function scanBeds()
			table.clear(cachedBeds)
			for _, obj in ipairs(Workspace:GetDescendants()) do
				if obj:IsA("Model") or obj:IsA("BasePart") then
					local name = obj.Name:lower()
					if name:find("bed") and not name:find("bedwars") and not name:find("effect") then
						local part = obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart")
						if part then
							local teamName = "Unknown"
							local parentName = obj.Parent and obj.Parent.Name:lower() or ""
							for k, _ in pairs(teamColorMap) do
								if name:find(k) or parentName:find(k) then
									teamName = k
									break
								end
							end
							table.insert(cachedBeds, {
								Part = part,
								Team = teamName,
								Color = resolveTeamColor(teamName),
								Instance = obj
							})
						end
					end
				end
			end
		end

		-- 베드와즈 제네레이터 정밀 탐색 (RoactTree 타이머/티어 파싱 연동)
		local function scanGenerators()
			table.clear(cachedGenerators)
			for _, obj in ipairs(Workspace:GetDescendants()) do
				local name = obj.Name:lower()
				if name:find("generator") or name:find("oregenerator") then
					local part = obj:IsA("BasePart") and obj or obj:FindFirstChildWhichIsA("BasePart")
					if part then
						local genType = "Iron"
						local col = Color3.fromRGB(190, 190, 200)
						if name:find("diamond") then
							genType = "Diamond"
							col = Color3.fromRGB(40, 210, 255)
						elseif name:find("emerald") then
							genType = "Emerald"
							col = Color3.fromRGB(40, 255, 110)
						end

						table.insert(cachedGenerators, {
							Part = part,
							Type = genType,
							Color = col,
							Model = obj
						})
					end
				end
			end
		end

		-- 제네레이터의 Roact GUI 텍스트 레이블(카운트다운) 파싱
		local function parseGenTimer(model)
			local roact = model:FindFirstChild("RoactTree") or model:FindFirstChildWhichIsA("BillboardGui", true)
			if roact then
				for _, label in ipairs(roact:GetDescendants()) do
					if label:IsA("TextLabel") and label.Visible and label.Text ~= "" then
						local txt = label.Text
						if txt:find("%d") or txt:find("Tier") or txt:find("Sec") or txt:find("s") then
							return txt
						end
					end
				end
			end
			return nil
		end

		-- 마커 풀 관리 헬퍼 함수
		local function getPlayerBlip(p)
			if playerBlips[p] then return playerBlips[p] end

			local b = Instance.new("Frame")
			b.Name = "P_" .. p.Name
			b.Size = UDim2.fromOffset(16, 16)
			b.AnchorPoint = Vector2.new(0.5, 0.5)
			b.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
			b.BorderSizePixel = 0
			b.ZIndex = 12

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(1, 0)
			corner.Parent = b

			local stroke = Instance.new("UIStroke")
			stroke.Color = Color3.fromRGB(240, 50, 50)
			stroke.Thickness = 1.5
			stroke.Parent = b

			-- 아바타 헤드샷 썸네일
			local headshot = Instance.new("ImageLabel")
			headshot.Name = "Avatar"
			headshot.Size = UDim2.fromOffset(12, 12)
			headshot.AnchorPoint = Vector2.new(0.5, 0.5)
			headshot.Position = UDim2.fromScale(0.5, 0.5)
			headshot.BackgroundTransparency = 1
			headshot.Image = "rbxthumb://type=AvatarHeadShot&id=" .. p.UserId .. "&w=100&h=100"
			headshot.Parent = b

			local headCorner = Instance.new("UICorner")
			headCorner.CornerRadius = UDim.new(1, 0)
			headCorner.Parent = headshot

			-- 플레이어 시선 방향 표시 화살표
			local pointer = Instance.new("Frame")
			pointer.Name = "Pointer"
			pointer.Size = UDim2.fromOffset(2, 6)
			pointer.AnchorPoint = Vector2.new(0.5, 1)
			pointer.Position = UDim2.fromScale(0.5, 0)
			pointer.BackgroundColor3 = stroke.Color
			pointer.BorderSizePixel = 0
			pointer.Parent = b

			b.Parent = playerContainer
			playerBlips[p] = {Frame = b, Stroke = stroke, Pointer = pointer, Avatar = headshot}
			return playerBlips[p]
		end

		local function getGenericMarker(pool, id, parent, size, shape)
			if pool[id] then return pool[id] end
			local m = Instance.new("Frame")
			m.Name = tostring(id)
			m.Size = UDim2.fromOffset(size, size)
			m.AnchorPoint = Vector2.new(0.5, 0.5)
			m.BorderSizePixel = 0
			m.ZIndex = 8

			local c = Instance.new("UICorner")
			c.CornerRadius = shape == "square" and UDim.new(0, 3) or UDim.new(1, 0)
			c.Parent = m

			local label = Instance.new("TextLabel")
			label.Name = "Text"
			label.Size = UDim2.new(1, 40, 0, 10)
			label.Position = UDim2.new(0.5, -20, 1, 1)
			label.BackgroundTransparency = 1
			label.TextColor3 = Color3.fromRGB(240, 240, 240)
			label.TextSize = 8
			label.Font = Enum.Font.GothamBold
			label.Visible = false
			label.Parent = m

			m.Parent = parent
			pool[id] = {Frame = m, Label = label}
			return pool[id]
		end

		-- 7. Haruma Render 카테고리 모듈 선언
		local Minimap
		Minimap = renderCat:CreateModule({
			Name = "Minimap",
			Tooltip = "Full BedWars Radar: Terrain, Players, Beds, Gens & Item Drops",
			Function = function(callback)
				mapFrame.Visible = callback
				if callback then
					scanBeds()
					scanGenerators()

					local lastStaticScan = tick()
					local lastTerrainScan = 0

					local conn
					conn = RunService.RenderStepped:Connect(function()
						if not Minimap.Enabled then
							conn:Disconnect()
							return
						end

						local char = LocalPlayer.Character
						local root = char and char:FindFirstChild("HumanoidRootPart")
						if not (char and root) then
							return
						end

						local myPos = root.Position
						coordsLabel.Text = math.floor(myPos.X) .. ", " .. math.floor(myPos.Z)

						-- 6초마다 전장 침대 및 제네레이터 갱신
						if tick() - lastStaticScan > 6 then
							lastStaticScan = tick()
							task.spawn(scanBeds)
							task.spawn(scanGenerators)
						end

						-- 회전 및 거리 스케일 계산
						local rotateMap = Minimap.Options.RotateMap and Minimap.Options.RotateMap.Enabled
						local zoom = Minimap.Options.Zoom and Minimap.Options.Zoom.Value or 1.2
						local radarRange = Minimap.Options.Range and Minimap.Options.Range.Value or 220
						local centerPx = Vector2.new(radarCanvas.AbsoluteSize.X / 2, radarCanvas.AbsoluteSize.Y / 2)
						local radiusLimit = (radarCanvas.AbsoluteSize.X / 2) - 6

						local _, camYaw, _ = Camera.CFrame:ToOrientation()
						local cosYaw = math.cos(-camYaw)
						local sinYaw = math.sin(-camYaw)

						-- 월드 좌표를 미니맵 캔버스 오프셋으로 변환하는 프로젝션 함수
						local function project(worldPos)
							local diff = worldPos - myPos
							local dx = diff.X
							local dz = diff.Z

							if rotateMap then
								local rx = dx * cosYaw - dz * sinYaw
								local rz = dx * sinYaw + dz * cosYaw
								dx = rx
								dz = rz
							end

							local factor = (radiusLimit / radarRange) * zoom
							local sx = dx * factor
							local sy = dz * factor

							local dist = math.sqrt(sx * sx + sy * sy)
							local isClamped = false
							if dist > radiusLimit then
								local ang = math.atan2(sy, sx)
								sx = math.cos(ang) * radiusLimit
								sy = math.sin(ang) * radiusLimit
								isClamped = true
							end

							return centerPx.X + sx, centerPx.Y + sy, isClamped
						end

						-- A. 실시간 지형 레이캐스팅 렌더링
						local showTerrain = Minimap.Options.ShowTerrain and Minimap.Options.ShowTerrain.Enabled
						if showTerrain and tick() - lastTerrainScan > 0.15 then
							lastTerrainScan = tick()
							local step = (radarRange / GRID_RES) * 1.5
							local startX = -((GRID_RES - 1) / 2) * step
							local startZ = -((GRID_RES - 1) / 2) * step

							local rayParams = RaycastParams.new()
							rayParams.FilterType = Enum.RaycastFilterType.Exclude
							rayParams.FilterDescendantsInstances = {char, Camera}
							rayParams.IgnoreWater = false

							for ix = 1, GRID_RES do
								for iz = 1, GRID_RES do
									local samplePos = myPos + Vector3.new(startX + (ix - 1) * step, 25, startZ + (iz - 1) * step)
									local rayResult = Workspace:Raycast(samplePos, Vector3.new(0, -90, 0), rayParams)
									local tile = terrainTiles[ix][iz]

									if rayResult and rayResult.Instance then
										local px, py, clamped = project(rayResult.Position)
										if not clamped then
											tile.Position = UDim2.fromOffset(px, py)
											local tileSize = math.clamp((radiusLimit / GRID_RES) * zoom * 1.3, 4, 18)
											tile.Size = UDim2.fromOffset(tileSize, tileSize)

											-- 지질 높이에 따른 명암 계산
											local heightDiff = rayResult.Position.Y - myPos.Y
											local baseCol = rayResult.Instance.Color
											if heightDiff > 2 then
												tile.BackgroundColor3 = baseCol:Lerp(Color3.new(1, 1, 1), 0.25)
											elseif heightDiff < -4 then
												tile.BackgroundColor3 = baseCol:Lerp(Color3.new(0, 0, 0), 0.35)
											else
												tile.BackgroundColor3 = baseCol
											end
											tile.Visible = true
										else
											tile.Visible = false
										end
									else
										tile.Visible = false
									end
								end
							end
						elseif not showTerrain then
							for ix = 1, GRID_RES do
								for iz = 1, GRID_RES do
									terrainTiles[ix][iz].Visible = false
								end
							end
						end

						-- B. 플레이어 렌더링 (아바타, 방향 포인터, 팀색상)
						local showPlayers = Minimap.Options.ShowPlayers and Minimap.Options.ShowPlayers.Enabled
						local activePlayers = {}
						if showPlayers then
							for _, p in ipairs(Players:GetPlayers()) do
								if p == LocalPlayer then continue end
								local pChar = p.Character
								local pRoot = pChar and pChar:FindFirstChild("HumanoidRootPart")
								local pHum = pChar and pChar:FindFirstChildOfClass("Humanoid")

								if pRoot and pHum and pHum.Health > 0 then
									local blip = getPlayerBlip(p)
									local px, py, clamped = project(pRoot.Position)
									blip.Frame.Position = UDim2.fromOffset(px, py)
									blip.Frame.Visible = true

									local isTeammate = (p.Team and LocalPlayer.Team and p.Team == LocalPlayer.Team)
									local strokeCol = isTeammate and Color3.fromRGB(50, 225, 90) or Color3.fromRGB(240, 55, 55)
									blip.Stroke.Color = strokeCol
									blip.Pointer.BackgroundColor3 = strokeCol

									-- 플레이어의 시선 방향 회전 계산
									local look = pRoot.CFrame.LookVector
									local pYaw = math.atan2(look.X, look.Z)
									if rotateMap then
										pYaw = pYaw + camYaw
									end
									blip.Frame.Rotation = math.deg(pYaw)

									activePlayers[p] = true
								end
							end
						end

						for p, blip in pairs(playerBlips) do
							if not activePlayers[p] then
								blip.Frame.Visible = false
							end
						end

						-- C. 침대 렌더링 (생존 상태 실시간 검증)
						local showBeds = Minimap.Options.ShowBeds and Minimap.Options.ShowBeds.Enabled
						local activeBeds = {}
						if showBeds then
							for idx, bedData in ipairs(cachedBeds) do
								if bedData.Part and bedData.Part.Parent and bedData.Instance.Parent then
									local m = getGenericMarker(bedMarkers, "Bed_" .. idx, objectContainer, 11, "square")
									local px, py, _ = project(bedData.Part.Position)
									m.Frame.Position = UDim2.fromOffset(px, py)
									m.Frame.BackgroundColor3 = bedData.Color
									m.Label.Text = bedData.Team:upper()
									m.Label.Visible = true
									m.Frame.Visible = true
									activeBeds["Bed_" .. idx] = true
								end
							end
						end
						for id, m in pairs(bedMarkers) do
							if not activeBeds[id] then
								m.Frame.Visible = false
								m.Label.Visible = false
							end
						end

						-- D. 제네레이터 렌더링 (다이아/에메랄드 타이머 연동)
						local showGens = Minimap.Options.ShowGenerators and Minimap.Options.ShowGenerators.Enabled
						local activeGens = {}
						if showGens then
							for idx, genData in ipairs(cachedGenerators) do
								if genData.Part and genData.Part.Parent then
									local m = getGenericMarker(genMarkers, "Gen_" .. idx, objectContainer, 9, "square")
									local px, py, _ = project(genData.Part.Position)
									m.Frame.Position = UDim2.fromOffset(px, py)
									m.Frame.BackgroundColor3 = genData.Color

									local timerTxt = parseGenTimer(genData.Model)
									if timerTxt then
										m.Label.Text = timerTxt
										m.Label.TextColor3 = genData.Color
										m.Label.Visible = true
									else
										m.Label.Visible = false
									end

									m.Frame.Visible = true
									activeGens["Gen_" .. idx] = true
								end
							end
						end
						for id, m in pairs(genMarkers) do
							if not activeGens[id] then
								m.Frame.Visible = false
								m.Label.Visible = false
							end
						end

						-- E. 바닥 드랍 아이템(ItemDrops) 실시간 집계 렌더링
						local showDrops = Minimap.Options.ShowItemDrops and Minimap.Options.ShowItemDrops.Enabled
						local activeDrops = {}
						if showDrops then
							local itemDropsFolder = Workspace:FindFirstChild("ItemDrops")
							if itemDropsFolder then
								local dropClusters = {}

								for _, drop in ipairs(itemDropsFolder:GetChildren()) do
									local dPart = drop:IsA("BasePart") and drop or drop:FindFirstChildWhichIsA("BasePart")
									if dPart then
										local dPos = dPart.Position
										local dName = drop.Name:lower()
										local dType = nil
										local dCol = Color3.fromRGB(200, 200, 200)

										if dName:find("emerald") then
											dType = "Emerald"
											dCol = Color3.fromRGB(30, 255, 110)
										elseif dName:find("diamond") then
											dType = "Diamond"
											dCol = Color3.fromRGB(30, 210, 255)
										elseif dName:find("iron") then
											dType = "Iron"
											dCol = Color3.fromRGB(220, 220, 220)
										end

										if dType then
											-- 8스터드 반경 드랍 클러스터 병합
											local merged = false
											for _, cluster in ipairs(dropClusters) do
												if cluster.Type == dType and (cluster.Pos - dPos).Magnitude < 8 then
													cluster.Count = cluster.Count + 1
													merged = true
													break
												end
											end
											if not merged then
												table.insert(dropClusters, {
													Pos = dPos,
													Type = dType,
													Color = dCol,
													Count = 1
												})
											end
										end
									end
								end

								for cIdx, cluster in ipairs(dropClusters) do
									local minCount = Minimap.Options.DropMinCount and Minimap.Options.DropMinCount.Value or 1
									if cluster.Count >= minCount then
										local m = getGenericMarker(dropMarkers, "Drop_" .. cIdx, objectContainer, 6, "circle")
										local px, py, _ = project(cluster.Pos)
										m.Frame.Position = UDim2.fromOffset(px, py)
										m.Frame.BackgroundColor3 = cluster.Color
										m.Label.Text = cluster.Type:sub(1, 1) .. " x" .. cluster.Count
										m.Label.TextColor3 = cluster.Color
										m.Label.Visible = true
										m.Frame.Visible = true
										activeDrops["Drop_" .. cIdx] = true
									end
								end
							end
						end
						for id, m in pairs(dropMarkers) do
							if not activeDrops[id] then
								m.Frame.Visible = false
								m.Label.Visible = false
							end
						end

						-- 내 캐릭터 헤딩 각도 반영
						if rotateMap then
							selfBlip.Rotation = 0
						else
							local myLook = root.CFrame.LookVector
							local myYaw = math.atan2(myLook.X, myLook.Z)
							selfBlip.Rotation = math.deg(myYaw)
						end
					end)

					table.insert(Minimap.Connections, conn)
				else
					-- 모듈 비활성화 시 모든 인스턴스 렌더링 즉각 정지
					for _, b in pairs(playerBlips) do b.Frame.Visible = false end
					for _, m in pairs(bedMarkers) do m.Frame.Visible = false end
					for _, m in pairs(genMarkers) do m.Frame.Visible = false end
					for _, m in pairs(dropMarkers) do m.Frame.Visible = false end
					for gx = 1, GRID_RES do
						for gz = 1, GRID_RES do
							terrainTiles[gx][gz].Visible = false
						end
					end
				end
			end
		})

		-- 8. Haruma GUI 옵션 컴포넌트 생성 (정밀 컨트롤)
		Minimap:CreateSlider({
			Name = "Zoom",
			Min = 0.6,
			Max = 2.5,
			Decimal = 10,
			Default = 1.2,
			Tooltip = "Minimap display zoom ratio"
		})

		Minimap:CreateSlider({
			Name = "Range",
			Min = 100,
			Max = 400,
			Decimal = 1,
			Default = 220,
			Tooltip = "Radar detection range in studs"
		})

		Minimap:CreateToggle({
			Name = "RotateMap",
			Default = true,
			Tooltip = "Rotate the radar in sync with camera view"
		})

		Minimap:CreateToggle({
			Name = "ShowTerrain",
			Default = true,
			Tooltip = "Render topographic island mesh via downward raycasting"
		})

		Minimap:CreateToggle({
			Name = "ShowPlayers",
			Default = true,
			Tooltip = "Render enemy/teammate blips with avatar thumbnails and heading"
		})

		Minimap:CreateToggle({
			Name = "ShowBeds",
			Default = true,
			Tooltip = "Render live bed positions for all teams"
		})

		Minimap:CreateToggle({
			Name = "ShowGenerators",
			Default = true,
			Tooltip = "Render Diamond and Emerald generators with countdown timers"
		})

		Minimap:CreateToggle({
			Name = "ShowItemDrops",
			Default = true,
			Tooltip = "Display aggregated ground items (Iron, Diamond, Emerald)"
		})

		Minimap:CreateSlider({
			Name = "DropMinCount",
			Min = 1,
			Max = 10,
			Decimal = 1,
			Default = 1,
			Tooltip = "Minimum item count to show on minimap"
		})
	end
end
