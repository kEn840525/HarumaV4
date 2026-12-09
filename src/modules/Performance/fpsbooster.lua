--!nocheck
-- module_fpsbooster v1.0 — FPS 통합 부스터 (렌더·클라 그래픽만 조작, 게임 로직 무손상, 전부 복원)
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
	local module_fpsbooster = (function()
		local Players = game:GetService("Players")
		local RunService = game:GetService("RunService")
		local UIS = game:GetService("UserInputService")
		local Stats = game:GetService("Stats")
		local Lighting = game:GetService("Lighting")
		local RS = game:GetService("ReplicatedStorage")
		local W = workspace
		local LP = Players.LocalPlayer

		local FX_OFF = { ParticleEmitter = true, Trail = true, Beam = true, Smoke = true, Fire = true, Sparkles = true }

		local S = {
			enabled = false, gen = 0,
			overrides = {}, conns = {}, charConns = {}, pinKeys = {},
			settingsOK = nil, localChar = nil,
			baseBlur = 70, appliedTex = -1, appliedMesh = -1, appliedRes = -1, texTrail = nil,
			fpscapSaved = nil, fogSaved = nil, skySaved = nil, waterSaved = nil,
			qualitySaved = nil, terrainSaved = nil, eagerSaved = nil, netLagSaved = nil,
			diffuseSaved = nil, shadowSoftSaved = nil, windSaved = nil,
			savedTex = nil, savedMesh = nil, savedRes = nil,
			focusedResSaved = nil, windowFocused = true,
			fpsSmoothed = 60, frameMs = 16.7, pingVal = 0, framesWin = 0, timeWin = 0,
			statsGui = nil, statsLabel = nil,
			adaptiveOn = true, adaptiveLast = 0, statsOn = true,
			itemNames = nil, hbConn = nil,
		}

		return function(Advance: any, handle: ModuleHandle)
			local modName = "FPSBooster"
			pcall(function() if handle.Name then modName = tostring(handle.Name) end end)

			local blurOpt = handle:CreateSlider({
				Name = "Blur intensity", Min = 0, Max = 100, Default = 70, Decimal = 0,
				Tooltip = "텍스처+메시+해상도 블러. 드래그 즉시(해상도), 텍스처는 0.25s 지연. 0=선명, 100=엔진 최대",
			})
			local adaptiveOpt = handle:CreateToggle({
				Name = "Adaptive quality", Default = true,
				Tooltip = "55fps 미만 → 해상도 자동 하향(하한 0.4), 140fps 이상 → 상향(상한 1.0). 쿨다운 1.5s",
			})
			local statsOpt = handle:CreateToggle({
				Name = "Stats overlay", Default = true,
				Tooltip = "FPS/프레임시간/핑 오버레이",
			})

			-- ═══ 공용 ═══
			local function nmsg(kind, msg)
				if notify and notify[kind] then pcall(notify[kind], notify, modName, msg) end
			end
			local function readSlider(t)
				local ok, v = pcall(function() return t.Value end)
				if ok and type(v) == "number" then return v end
				return nil
			end
			local function readToggle(t)
				local ok, v = pcall(function() return t.Enabled end)
				if ok and v ~= nil then return v end
				local ok2, v2 = pcall(function() return t.Value end)
				if ok2 then return v2 end
				return nil
			end
			local function override(o, prop, v)
				local c = S.overrides[o]
				if not c then
					c = {}
					S.overrides[o] = c
					pcall(function()
						o.Destroying:Once(function() S.overrides[o] = nil end)
					end)
				end
				if c[prop] == nil then c[prop] = o[prop] end
				o[prop] = v
			end
			local function pin(o, prop, v)
				override(o, prop, v)
				S.pinKeys[o] = S.pinKeys[o] or {}
				if S.pinKeys[o][prop] then return end
				S.pinKeys[o][prop] = true
				table.insert(S.conns, o:GetPropertyChangedSignal(prop):Connect(function()
					if S.enabled and o[prop] ~= v and S.overrides[o] and S.overrides[o][prop] ~= nil then
						S.overrides[o][prop] = o[prop]
						o[prop] = v
					end
				end))
			end

			-- ═══ 아이템 판별 (item-meta 실측 기반 — 실패 시 숨기지 않음) ═══
			local function getItemNames()
				if S.itemNames ~= nil then return S.itemNames end
				local set = {}
				local ok = pcall(function()
					local meta = require(RS.TS.item["item-meta"])
					local t = debug.getupvalue(meta.getItemMeta, 1)
					for k in pairs(t) do set[tostring(k)] = true end
				end)
				if ok and next(set) ~= nil then
					S.itemNames = set
				else
					S.itemNames = false
				end
				return S.itemNames
			end
			local function isGameItem(name)
				local set = getItemNames()
				if set == false then return true end
				return set[name] == true
			end

			-- ═══ 스캔/스윕 (workspace 전역 — PostEffect·Atmosphere·Clouds 포함) ═══
			local function scan(o)
				if S.localChar and o:IsDescendantOf(S.localChar) then return end
				if FX_OFF[o.ClassName] and not (o.Parent and o.Parent.Name == "ProjectileTargeting") then
					override(o, "Enabled", false)
				end
				if o:IsA("Light") then
					override(o, "Enabled", false)
				elseif o:IsA("BasePart") and o.Reflectance > 0 then
					override(o, "Reflectance", 0)
				elseif o:IsA("SurfaceAppearance") then
					override(o, "Enabled", false)
				elseif o:IsA("Clouds") then
					override(o, "Enabled", false)
				elseif o:IsA("PostEffect") then
					override(o, "Enabled", false)
				elseif o:IsA("Atmosphere") then
					override(o, "Density", 0)
				end
			end
			local function sweep(gen)
				local t = os.clock()
				local q = { W }
				repeat
					local o = table.remove(q)
					for _, ch in ipairs(o:GetChildren()) do
						scan(ch)
						table.insert(q, ch)
						if os.clock() - t > 0.002 then
							task.wait()
							if S.gen ~= gen then return end
							t = os.clock()
						end
					end
				until #q == 0
				if S.gen == gen then
					pcall(function() collectgarbage("collect") end)
				end
			end

			-- ═══ 타 플레이어 코스메틱 숨김 (아이템·방어구·백팩 보존) ═══
			local function stripAccessory(c)
				if not (c and c:IsA("Accessory")) then return end
				if isGameItem(c.Name) then return end
				if c:GetAttribute("ArmorSlot") or c:GetAttribute("IsBackpack") or c:GetAttribute("NoArmorHide") then return end
				for _, s in ipairs(c:GetDescendants()) do
					if s:IsA("BasePart") then override(s, "LocalTransparencyModifier", 1) end
				end
			end
			local function watchCharacter(char)
				if not char or S.charConns[char] then return end
				for _, c in ipairs(char:GetChildren()) do stripAccessory(c) end
				S.charConns[char] = char.ChildAdded:Connect(function(c)
					task.defer(function()
						if S.enabled and c.Parent == char then stripAccessory(c) end
					end)
				end)
				pcall(function()
					char.Destroying:Once(function() S.charConns[char] = nil end)
				end)
			end
			local function unwatchCharacter(char)
				local conn = S.charConns[char]
				if conn then
					pcall(function() conn:Disconnect() end)
					S.charConns[char] = nil
				end
			end
			local function followPlayer(plr)
				if plr == LP then return end
				table.insert(S.conns, plr.CharacterAdded:Connect(function(c) watchCharacter(c) end))
				table.insert(S.conns, plr.CharacterRemoving:Connect(unwatchCharacter))
				if plr.Character then watchCharacter(plr.Character) end
			end

			-- ═══ settings() 래퍼 (미지원 실행기 안전 모드) ═══
			local function probeSettings()
				if S.settingsOK ~= nil then return S.settingsOK end
				local ok = pcall(function() return settings().Rendering.ResolutionScale end)
				S.settingsOK = ok
				if not ok then nmsg("warn", "settings() 미지원 — 해상도/텍스처/품질 최적화 스킵") end
				return S.settingsOK
			end
			local function applyResOnly(v)
				if not S.settingsOK then return end
				local res = math.floor((1.0 - (v / 100) * 0.6) * 20 + 0.5) / 20
				if res ~= S.appliedRes then
					local ok = pcall(function() settings().Rendering.ResolutionScale = res end)
					if ok then S.appliedRes = res end
				end
			end
			local function applyTextureOnly(v)
				if not S.settingsOK then return end
				local tex = math.floor(3 * (1 - v / 100) + 0.5)
				if tex < 0 then tex = 0 elseif tex > 3 then tex = 3 end
				if tex ~= S.appliedTex then
					local ok = pcall(function() settings().Rendering.TextureQuality = tex end)
					if ok then S.appliedTex = tex end
				end
				if tex ~= S.appliedMesh then
					local ok2 = pcall(function() settings().Rendering.MeshLOD = tex end)
					if ok2 then S.appliedMesh = tex end
				end
			end
			local function setBlur(v)
				applyResOnly(v)
				if S.texTrail then pcall(function() task.cancel(S.texTrail) end) end
				S.texTrail = task.delay(0.25, function()
					S.texTrail = nil
					applyTextureOnly(v)
				end)
			end

			-- ═══ FPS 캡 ═══
			local function applyFpsCap(on)
				if not setfpscap then
					if on then nmsg("warn", "setfpscap 미지원 — 외부 unlocker 필요") end
					return
				end
				if on then
					local orig = 240
					if getfpscap then
						local ok, r = pcall(getfpscap)
						if ok and type(r) == "number" and r > 0 then orig = r end
					end
					S.fpscapSaved = orig
					pcall(setfpscap, 9999)
				else
					pcall(setfpscap, S.fpscapSaved or 240)
					S.fpscapSaved = nil
				end
			end

			-- ═══ 안개 제거 (FogEnd=0 돎 제거 — 엔진 기본값 방식) ═══
			local function applyFog(on)
				if on then
					if not S.fogSaved then
						S.fogSaved = { End = Lighting.FogEnd, Start = Lighting.FogStart }
					end
					Lighting.FogEnd = 100000
					Lighting.FogStart = 0
				elseif S.fogSaved then
					Lighting.FogEnd = S.fogSaved.End
					Lighting.FogStart = S.fogSaved.Start
					S.fogSaved = nil
				end
			end

			-- ═══ 회색 하늘 ═══
			local function applyGraySky(on)
				if on then
					if S.skySaved then return end
					local sky = Lighting:FindFirstChildOfClass("Sky")
					S.skySaved = {
						sky = sky,
						ambient = Lighting.Ambient,
						outdoor = Lighting.OutdoorAmbient,
						props = sky and { CelestialBodiesShown = sky.CelestialBodiesShown, StarCount = sky.StarCount,
							SunAngularSize = sky.SunAngularSize, MoonAngularSize = sky.MoonAngularSize } or nil,
					}
					if sky then
						pcall(function()
							sky.CelestialBodiesShown = false
							sky.StarCount = 0
							sky.SunAngularSize = 0
							sky.MoonAngularSize = 0
						end)
					end
					Lighting.Ambient = Color3.fromRGB(100, 100, 100)
					Lighting.OutdoorAmbient = Color3.fromRGB(100, 100, 100)
				elseif S.skySaved then
					if S.skySaved.sky and S.skySaved.sky.Parent and S.skySaved.props then
						local sk, p = S.skySaved.sky, S.skySaved.props
						pcall(function()
							sk.CelestialBodiesShown = p.CelestialBodiesShown
							sk.StarCount = p.StarCount
							sk.SunAngularSize = p.SunAngularSize
							sk.MoonAngularSize = p.MoonAngularSize
						end)
					end
					Lighting.Ambient = S.skySaved.ambient
					Lighting.OutdoorAmbient = S.skySaved.outdoor
					S.skySaved = nil
				end
			end

			-- ═══ 오버레이/어댑티브 ═══
			local function buildStats()
				if S.statsGui then return end
				local pg = LP:FindFirstChildOfClass("PlayerGui")
				if not pg then return end
				local sg = Instance.new("ScreenGui")
				sg.Name = "FPSBoosterStats"
				sg.ResetOnSpawn = false
				sg.DisplayOrder = 100
				sg.IgnoreGuiInset = true
				sg.Parent = pg
				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.fromOffset(300, 20)
				lbl.Position = UDim2.new(0.5, -150, 0, 6)
				lbl.BackgroundColor3 = Color3.new(0, 0, 0)
				lbl.BackgroundTransparency = 0.45
				lbl.TextColor3 = Color3.fromRGB(180, 255, 180)
				lbl.TextSize = 13
				lbl.Font = Enum.Font.Code
				lbl.Text = "FPS ---"
				lbl.Parent = sg
				local c = Instance.new("UICorner")
				c.CornerRadius = UDim.new(0, 4)
				c.Parent = lbl
				S.statsGui = sg
				S.statsLabel = lbl
			end
			local function destroyStats()
				if S.statsGui then pcall(function() S.statsGui:Destroy() end) end
				S.statsGui = nil
				S.statsLabel = nil
			end
			local function tryAdaptive(now)
				if not (S.enabled and S.adaptiveOn and S.settingsOK) then return end
				if not S.windowFocused then return end
				if now - S.adaptiveLast < 1.5 then return end
				if S.fpsSmoothed < 55 and S.appliedRes > 0.4 then
					S.adaptiveLast = now
					local newRes = math.max(0.4, S.appliedRes - 0.05)
					local ok = pcall(function() settings().Rendering.ResolutionScale = newRes end)
					if ok then S.appliedRes = newRes end
				elseif S.fpsSmoothed > 140 and S.appliedRes < 1.0 and S.appliedRes > 0 then
					S.adaptiveLast = now
					local newRes = math.min(1.0, S.appliedRes + 0.03)
					local ok = pcall(function() settings().Rendering.ResolutionScale = newRes end)
					if ok then S.appliedRes = newRes end
				end
			end

			-- ═══ 포커스 (창 비활성 시 저전력, 복귀 복원) ═══
			local function onFocusLost()
				if not S.enabled then return end
				S.windowFocused = false
				if S.settingsOK and S.appliedRes > 0 then
					S.focusedResSaved = S.appliedRes
					pcall(function() settings().Rendering.ResolutionScale = 0.1 end)
				end
			end
			local function onFocusGained()
				if not S.enabled then return end
				S.windowFocused = true
				if S.focusedResSaved and S.settingsOK then
					pcall(function() settings().Rendering.ResolutionScale = S.focusedResSaved end)
					S.appliedRes = S.focusedResSaved
					S.focusedResSaved = nil
				end
			end

			-- ═══ 메인 루프 (옵션 폴링 + FPS 집계) ═══
			local function startLoop()
				if S.hbConn then return end
				buildStats()
				S.hbConn = RunService.Heartbeat:Connect(function(dt)
					local bv = readSlider(blurOpt)
					if bv and bv ~= S.baseBlur then
						S.baseBlur = bv
						setBlur(bv)
					end
					local av = readToggle(adaptiveOpt)
					if av ~= nil then S.adaptiveOn = av end
					local sv = readToggle(statsOpt)
					if sv ~= nil and sv ~= S.statsOn then
						S.statsOn = sv
						if S.statsGui then S.statsGui.Enabled = sv end
					end
					S.framesWin += 1
					S.timeWin += dt
					if S.timeWin >= 0.5 then
						local newFps = S.framesWin / S.timeWin
						S.fpsSmoothed = S.fpsSmoothed * 0.7 + newFps * 0.3
						S.frameMs = (S.timeWin / S.framesWin) * 1000
						S.framesWin = 0
						S.timeWin = 0
						pcall(function()
							local item = Stats.Network.ServerStatsItem["Data Ping"]
							if item then S.pingVal = item:GetValue() end
						end)
						if S.statsOn and not S.statsGui then buildStats() end
						if S.statsLabel then
							S.statsLabel.Text = string.format("FPS %d | %.1fms | Ping %dms",
								math.floor(S.fpsSmoothed), S.frameMs, math.floor(S.pingVal))
						end
						tryAdaptive(os.clock())
					end
				end)
			end

			-- ═══ 적용/복원 ═══
			local function applyAll()
				S.enabled = true
				S.gen += 1
				local gen = S.gen
				S.localChar = LP.Character
				table.insert(S.conns, LP.CharacterAdded:Connect(function(c) S.localChar = c end))
				table.insert(S.conns, LP.CharacterRemoving:Connect(function() S.localChar = nil end))
				probeSettings()
				if S.settingsOK then
					pcall(function()
						S.savedTex = settings().Rendering.TextureQuality
						S.savedMesh = settings().Rendering.MeshLOD
						S.savedRes = settings().Rendering.ResolutionScale
					end)
				end
				applyFpsCap(true)
				applyFog(true)
				applyGraySky(true)
				pin(Lighting, "GlobalShadows", false)
				pin(Lighting, "EnvironmentSpecularScale", 0)
				pcall(function() S.diffuseSaved = Lighting.EnvironmentDiffuseScale Lighting.EnvironmentDiffuseScale = 0 end)
				pcall(function() S.shadowSoftSaved = Lighting.ShadowSoftness Lighting.ShadowSoftness = 0 end)
				pcall(function() S.windSaved = W.GlobalWind W.GlobalWind = Vector3.zero end)
				if S.settingsOK then
					pcall(function()
						S.qualitySaved = settings().Rendering.QualityLevel
						settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
					end)
					pcall(function()
						S.terrainSaved = settings().Rendering.TerrainQuality
						settings().Rendering.TerrainQuality = 0
					end)
					pcall(function()
						S.eagerSaved = settings().Rendering.EagerBulkExecution
						settings().Rendering.EagerBulkExecution = true
					end)
					pcall(function()
						S.netLagSaved = settings().Network.IncomingReplicationLag
						settings().Network.IncomingReplicationLag = 0
					end)
				end
				local T = W:FindFirstChildOfClass("Terrain")
				if T then
					S.waterSaved = { Size = T.WaterWaveSize, Speed = T.WaterWaveSpeed,
						Ref = T.WaterReflectance, Trans = T.WaterTransparency }
					T.WaterWaveSize = 0
					T.WaterWaveSpeed = 0
					T.WaterReflectance = 0
					T.WaterTransparency = 1
				end
				for _, ch in ipairs(Lighting:GetChildren()) do scan(ch) end
				table.insert(S.conns, Lighting.ChildAdded:Connect(function(c)
					task.defer(function() if S.enabled then scan(c) end end)
				end))
				table.insert(S.conns, W.DescendantAdded:Connect(scan))
				table.insert(S.conns, Players.PlayerAdded:Connect(followPlayer))
				for _, plr in ipairs(Players:GetPlayers()) do followPlayer(plr) end
				table.insert(S.conns, UIS.WindowFocused:Connect(onFocusGained))
				table.insert(S.conns, UIS.WindowFocusReleased:Connect(onFocusLost))
				S.baseBlur = readSlider(blurOpt) or S.baseBlur
				applyResOnly(S.baseBlur)
				applyTextureOnly(S.baseBlur)
				startLoop()
				task.defer(function()
					if S.gen ~= gen then return end
					task.spawn(sweep, gen)
				end)
				nmsg("info", "ON — FPS 최적화 적용")
			end
			local function restoreAll()
				S.enabled = false
				S.gen += 1
				for _, c in ipairs(S.conns) do pcall(function() c:Disconnect() end) end
				table.clear(S.conns)
				for _, conn in pairs(S.charConns) do pcall(function() conn:Disconnect() end) end
				table.clear(S.charConns)
				table.clear(S.pinKeys)
				if S.focusedResSaved and S.settingsOK then
					pcall(function() settings().Rendering.ResolutionScale = S.focusedResSaved end)
					S.focusedResSaved = nil
				end
				for o, props in pairs(S.overrides) do
					if o.Parent then
						for prop, v in pairs(props) do
							pcall(function() o[prop] = v end)
						end
					end
				end
				table.clear(S.overrides)
				local T = W:FindFirstChildOfClass("Terrain")
				if T and S.waterSaved then
					pcall(function()
						T.WaterWaveSize = S.waterSaved.Size
						T.WaterWaveSpeed = S.waterSaved.Speed
						T.WaterReflectance = S.waterSaved.Ref
						T.WaterTransparency = S.waterSaved.Trans
					end)
					S.waterSaved = nil
				end
				if S.settingsOK then
					pcall(function()
						if S.savedTex ~= nil then settings().Rendering.TextureQuality = S.savedTex end
						if S.savedMesh ~= nil then settings().Rendering.MeshLOD = S.savedMesh end
						if S.savedRes ~= nil then settings().Rendering.ResolutionScale = S.savedRes end
						if S.qualitySaved ~= nil then settings().Rendering.QualityLevel = S.qualitySaved end
						if S.terrainSaved ~= nil then settings().Rendering.TerrainQuality = S.terrainSaved end
						if S.eagerSaved ~= nil then settings().Rendering.EagerBulkExecution = S.eagerSaved end
						if S.netLagSaved ~= nil then settings().Network.IncomingReplicationLag = S.netLagSaved end
					end)
				end
				S.savedTex = nil S.savedMesh = nil S.savedRes = nil
				S.qualitySaved = nil S.terrainSaved = nil S.eagerSaved = nil S.netLagSaved = nil
				S.appliedTex = -1 S.appliedMesh = -1 S.appliedRes = -1
				if S.texTrail then pcall(function() task.cancel(S.texTrail) end) S.texTrail = nil end
				pcall(function()
					if S.diffuseSaved ~= nil then Lighting.EnvironmentDiffuseScale = S.diffuseSaved end
					if S.shadowSoftSaved ~= nil then Lighting.ShadowSoftness = S.shadowSoftSaved end
				end)
				S.diffuseSaved = nil S.shadowSoftSaved = nil
				pcall(function() if S.windSaved then W.GlobalWind = S.windSaved end end)
				S.windSaved = nil
				applyFpsCap(false)
				applyFog(false)
				applyGraySky(false)
				if S.hbConn then S.hbConn:Disconnect() S.hbConn = nil end
				destroyStats()
				nmsg("info", "OFF — 원본 그래픽 복원")
			end

			return function(enabled)
				if enabled then applyAll() else restoreAll() end
			end
		end
	end)()
	return module_fpsbooster
end
