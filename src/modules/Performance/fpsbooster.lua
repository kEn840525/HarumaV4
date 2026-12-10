--!nocheck
-- module_fpsbooster v2.1
-- FFlag 인젝터 내장. 별도 모듈/버튼/실행 없음. 토글 ON 즉시 적용, OFF 시 전부 복원.
-- 어두워짐 금지 목록 (절대 안 건드림): ColorCorrectionEffect / Ambient / OutdoorAmbient / EnvironmentDiffuseScale / Material
return function(deps)
	local helpers, profiler, env, services, notify, config, store, wallcheck,
		entity, remotes, hotbar, prediction, draw, guidraw, icons, core = ...

	local module_fpsbooster = (function()
		return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
			local modName = "FPSBooster"
			pcall(function()
				if handle and handle.Name then modName = tostring(handle.Name) end
			end)

			-- ══════════════ Level 2: GUI 등록만 (게임 접근 없음) ══════════════
			local blurOpt = handle:CreateSlider({
				Name = "Blur intensity",
				Min = 0, Max = 100, Default = 80, Decimal = 0,
				Tooltip = "0 = 원본 화질 / 100 = 최대 뭉개짐 + 최대 프레임. 텍스처·셰이더·해상도를 동시에 내림.",
			})
			local extremeOpt = handle:CreateToggle({
				Name = "Extreme mode",
				Default = true,
				Tooltip = "PBR 텍스처 제거 + 렌더 FFlag 추가 + 복셀 조명 갱신 정지. 최대 속도. 새로 놓은 블럭이 주변광을 못 받음.",
			})
			local adaptiveOpt = handle:CreateToggle({
				Name = "Adaptive quality",
				Default = true,
				Tooltip = "프레임이 낮으면 해상도를 더 내리고, 남으면 슬라이더 값까지만 되돌림.",
			})
			local statsOpt = handle:CreateToggle({
				Name = "Stats overlay",
				Default = true,
				Tooltip = "FPS / 프레임시간 / 핑 표시.",
			})
			local cosmeticsOpt = handle:CreateToggle({
				Name = "Hide other players' cosmetics",
				Default = true,
				Tooltip = "남의 모자/장식만 숨김. 게임 아이템·방어구·백팩은 보존. 감지 실패 시 아무것도 숨기지 않음.",
			})
			local skyOpt = handle:CreateToggle({
				Name = "Hide celestial bodies",
				Default = false,
				Tooltip = "해·달·별만 끔. 하늘 텍스처는 유지. 체감 효과 작음.",
			})

			-- ══════════════ 상태 (Level 2: 데이터 테이블만) ══════════════
			local NONE = "\0nil"
			local QL = nil

			local ST = {
				on = false, gen = 0,
				conns = {},
				overrides = setmetatable({}, { __mode = "k" }),
				pins = {},
				flagOld = {}, flagSeen = {},
				settingsOK = false,
				savedQ = nil, savedTex = nil, savedRes = nil, savedEager = nil,
				qNow = nil, texNow = nil, resNow = nil, baseRes = 1.0,
				blurLast = -1,
				focused = true, focusSaved = nil,
				extreme = true, adaptive = true, statsOn = true, cosmetics = true, sky = false,
				localChar = nil, charConns = {},
				cosParts = setmetatable({}, { __mode = "k" }),
				itemSet = nil,
				pend = {}, pendN = 0,
				capOld = nil, waterOld = nil, celestialOld = nil, netLagOld = nil,
				fps = 60, ms = 16.7, ping = 0,
				frames = 0, elapsed = 0, pollAcc = 0, hudAcc = 0,
				adaptiveLast = 0,
				statsGui = nil, statsLabel = nil,
				hb = nil,
			}
			local SV = {}

			-- ══════════════ 옵션 읽기 (GUI 객체만 읽음) ══════════════
			local function readNumber(t)
				if not t then return nil end
				local ok, v = pcall(function() return t.Value end)
				if ok and type(v) == "number" and v == v then return v end
				return nil
			end
			local function readBool(t)
				if not t then return nil end
				local ok, v = pcall(function() return t.Enabled end)
				if ok and type(v) == "boolean" then return v end
				local ok2, v2 = pcall(function() return t.Value end)
				if ok2 and type(v2) == "boolean" then return v2 end
				return nil
			end

			-- ══════════════ 서비스 (Level 3 시점에만 호출됨) ══════════════
			local function resolveServices()
				if SV.LP then return true end
				local function get(name)
					local ok, s = pcall(function() return game:GetService(name) end)
					if ok then return s end
					return nil
				end
				SV.Players = get("Players")
				SV.RunService = get("RunService")
				SV.UIS = get("UserInputService")
				SV.Stats = get("Stats")
				SV.Lighting = get("Lighting")
				SV.ReplicatedStorage = get("ReplicatedStorage")
				SV.W = workspace
				SV.LP = (SV.Players and SV.Players.LocalPlayer) or nil
				return SV.LP ~= nil
			end

			local function notifyMsg(kind, msg)
				if not notify then return end
				local fn = notify[kind]
				if type(fn) == "function" then pcall(fn, notify, modName, msg) end
			end

			-- ══════════════ settings() 실측 — 쓰고 → 되읽어서 → 확인 ══════════════
			local function probeSettings()
				ST.settingsOK = false
				if type(settings) ~= "function" then
					notifyMsg("warn", "settings() 미지원 — 화질/해상도 최적화 스킵")
					return false
				end
				local ok, r = pcall(function() return settings().Rendering end)
				if ok and r ~= nil then
					ST.settingsOK = true
				else
					notifyMsg("warn", "settings().Rendering 접근 불가 — 화질/해상도 최적화 스킵")
				end
				return ST.settingsOK
			end

			-- 쓰기 성공 + 되읽은 값이 같아야 true. 게임이 덮어쓰면 false → 다음 폴링에서 재시도.
			local function setR(prop, value)
				if not ST.settingsOK then return false end
				local ok = pcall(function() settings().Rendering[prop] = value end)
				if not ok then return false end
				local ok2, real = pcall(function() return settings().Rendering[prop] end)
				return ok2 and real == value
			end

			-- ══════════════ FFlag — 문자열만, 최초 1회 원본 저장 → 복원 ══════════════
			local function setFlag(name, value)
				if type(setfflag) ~= "function" then return false end
				if not ST.flagSeen[name] then
					ST.flagSeen[name] = true
					local old = nil
					if type(getfflag) == "function" then
						local ok, v = pcall(getfflag, name)
						if ok and v ~= nil then old = tostring(v) end
					end
					ST.flagOld[name] = old or false
				end
				return (pcall(setfflag, name, tostring(value))) == true
			end

			local function restoreFlags()
				if type(setfflag) == "function" then
					for name, old in pairs(ST.flagOld) do
						if old ~= false then pcall(setfflag, name, old) end
					end
				end
				table.clear(ST.flagOld)
				table.clear(ST.flagSeen)
			end

			-- ══════════════ override — 약한 키 (파괴된 인스턴스 자동 정리) ══════════════
			local function override(o, prop, v)
				if not o then return end
				local c = ST.overrides[o]
				if not c then
					c = {}
					ST.overrides[o] = c
				end
				if c[prop] == nil then
					local ok, old = pcall(function() return o[prop] end)
					if not ok then return end
					c[prop] = (old == nil) and NONE or old
				end
				pcall(function() o[prop] = v end)
			end

			-- pin = override + 게임이 되돌리면 재적용. 저장은 override가 최초 1회만 담당.
			local function pin(o, prop, v)
				override(o, prop, v)
				ST.pins[#ST.pins + 1] = { o = o, prop = prop, v = v }
			end

			local function repin()
				local pins = ST.pins
				for i = 1, #pins do
					local p = pins[i]
					local o = p.o
					if o and o.Parent then
						local ok, cur = pcall(function() return o[p.prop] end)
						if ok and cur ~= p.v then
							pcall(function() o[p.prop] = p.v end)
						end
					end
				end
			end

			-- ══════════════ 스캔 ══════════════
			-- ColorCorrectionEffect / Atmosphere / Sky 는 목록에 없음 → 게임 밝기 보정 보존
			-- 1 = Enabled=false / 2 = PBR 텍스처 비우기
			local ACT = {
				ParticleEmitter = 1, Trail = 1, Beam = 1, Smoke = 1, Fire = 1, Sparkles = 1,
				PointLight = 1, SpotLight = 1, SurfaceLight = 1,
				BloomEffect = 1, BlurEffect = 1, DepthOfFieldEffect = 1, SunRaysEffect = 1,
				Clouds = 1,
				SurfaceAppearance = 2,
			}

			local function visit(o)
				if not o or not ST.on then return end
				local a = ACT[o.ClassName]
				if a == nil then
					if o:IsA("BasePart") then
						if ST.localChar and o:IsDescendantOf(ST.localChar) then return end
						override(o, "CastShadow", false)
						local ok, r = pcall(function() return o.Reflectance end)
						if ok and type(r) == "number" and r > 0 then
							override(o, "Reflectance", 0)
						end
					end
					return
				end
				if ST.localChar and o:IsDescendantOf(ST.localChar) then return end
				if a == 1 then
					override(o, "Enabled", false)
				elseif a == 2 and ST.extreme then
					-- SurfaceAppearance 에는 Enabled 속성이 없음 → 텍스처 4종을 비움
					override(o, "ColorMap", "")
					override(o, "NormalMap", "")
					override(o, "RoughnessMap", "")
					override(o, "MetalnessMap", "")
				end
			end

			-- 3ms 예산으로 잘라 실행. 인덱스 기반 큐 (table.remove 시프트 제거).
			local function sweep(gen)
				if not resolveServices() then return end
				local clock = os.clock
				local q = { SV.W }
				local head, tail = 1, 1
				local nextChk = clock() + 0.003
				while head <= tail do
					if ST.gen ~= gen or not ST.on then return end
					local o = q[head]
					q[head] = nil
					head = head + 1
					local ok, kids = pcall(function() return o:GetChildren() end)
					if ok then
						for i = 1, #kids do
							local ch = kids[i]
							if ch ~= ST.localChar then
								visit(ch)
								tail = tail + 1
								q[tail] = ch
							end
						end
					end
					if clock() >= nextChk then
						task.wait()
						if ST.gen ~= gen or not ST.on then return end
						nextChk = clock() + 0.003
					end
				end
			end

			-- DescendantAdded 배칭 — 초당 수십 발화를 0.2초당 1회로
			local PEND_CAP = 8000
			local function queueVisit(o)
				if not ST.on or not o then return end
				local n = ST.pendN
				if n >= PEND_CAP then return end
				n = n + 1
				ST.pendN = n
				ST.pend[n] = o
			end
			local function drainPending()
				local n = ST.pendN
				if n == 0 then return end
				ST.pendN = 0
				local list = ST.pend
				for i = 1, n do
					local o = list[i]
					list[i] = nil
					if o and o.Parent then visit(o) end
				end
			end
			-- ══════════════ 화질 단계 (블러의 핵심) ══════════════
			local function getQL(i)
				if not QL then
					QL = {}
					for k = 1, 10 do
						local ok, v = pcall(function()
							return Enum.QualityLevel[string.format("Level%02d", k)]
						end)
						if ok and v ~= nil then QL[k] = v end
					end
				end
				return QL[i]
			end

			-- QualityLevel 은 실행기마다 Enum 일 수도 숫자일 수도 있음 (원본은 .Value 가정 → 에러)
			local function qNumber(q)
				if q == nil then return nil end
				local ok, n = pcall(function() return q.Value end)
				if ok and type(n) == "number" then return n end
				if type(q) == "number" then return q end
				return nil
			end

			local function applyRes(r)
				if not ST.settingsOK or not ST.focused then return end
				if type(r) ~= "number" or r ~= r then return end
				if r < 0.4 then r = 0.4 elseif r > 1.0 then r = 1.0 end
				r = math.floor(r * 20 + 0.5) / 20
				if ST.resNow == r then return end
				if setR("ResolutionScale", r) then ST.resNow = r end
			end

			-- 저장값 → 최저값 lerp. blur = 0 이면 원래 화질 그대로.
			local function applyBlur(v)
				if type(v) ~= "number" or v ~= v then return end
				if v < 0 then v = 0 elseif v > 100 then v = 100 end
				local t = v / 100

				-- ── 품질 (1..10) ──
				local qN = qNumber(ST.savedQ)
				local qi
				if qN ~= nil and qN >= 1 then
					qi = math.floor(qN + (1 - qN) * t + 0.5)
				else
					qi = math.floor(10 - 9 * t + 0.5)
				end
				if qi < 1 then qi = 1 elseif qi > 10 then qi = 10 end

				local qv = getQL(qi)
				if qv and ST.qNow ~= qv then
					if setR("QualityLevel", qv) then ST.qNow = qv end
				end

				-- ── 텍스처 (0..3) ──
				local sTex = ST.savedTex
				if type(sTex) ~= "number" then sTex = 3 end
				local tex = math.floor(sTex + (0 - sTex) * t + 0.5)
				if tex < 0 then tex = 0 elseif tex > 3 then tex = 3 end
				if ST.texNow ~= tex then
					if setR("TextureQuality", tex) then ST.texNow = tex end
				end

				-- ── 해상도 ──
				local sRes = ST.savedRes
				if type(sRes) ~= "number" then sRes = 1.0 end
				ST.baseRes = sRes + (0.4 - sRes) * t
				applyRes(ST.baseRes)

				-- ── 렌더 FFlag — 슬라이더 계산값과 똑같이 맞춰 blur=0 이면 원본 유지 ──
				setFlag("DFIntDebugFRMQualityLevelOverride", tostring(qi))
				setFlag("DFIntTextureQualityOverride", tostring(tex))
				if ST.extreme then
					local bias = math.floor(-10 * t + 0.5)
					setFlag("DFIntPerformanceControlTextureQualityBias", tostring(bias))
				end
			end

			-- ══════════════ FPS 캡 ══════════════
			local function applyFpsCap(on)
				if on then
					if type(setfpscap) ~= "function" then
						notifyMsg("warn", "setfpscap 미지원 — FPS 캡 해제 스킵")
						return
					end
					if ST.capOld == nil then
						local orig = 240
						if type(getfpscap) == "function" then
							local ok, v = pcall(getfpscap)
							if ok and type(v) == "number" and v > 0 then orig = v end
						end
						ST.capOld = orig
					end
					pcall(setfpscap, 9999)
					setFlag("DFIntTaskSchedulerTargetFps", "9999")
				else
					if ST.capOld ~= nil then
						pcall(setfpscap, ST.capOld)
						ST.capOld = nil
					end
				end
			end

			-- ══════════════ 물 — 투명도는 절대 안 건드림 (물이 사라지면 낙하 판정) ══════════════
			local function applyWater(on)
				local W = SV.W
				if not W then return end
				local T = W:FindFirstChildOfClass("Terrain")
				if on then
					if ST.waterOld ~= nil then return end
					if not T then return end
					ST.waterOld = {
						size = T.WaterWaveSize,
						speed = T.WaterWaveSpeed,
						ref = T.WaterReflectance,
					}
					pcall(function()
						T.WaterWaveSize = 0
						T.WaterWaveSpeed = 0
						T.WaterReflectance = 0
					end)
				elseif ST.waterOld ~= nil then
					local rec = ST.waterOld
					ST.waterOld = nil
					if T then
						pcall(function()
							T.WaterWaveSize = rec.size
							T.WaterWaveSpeed = rec.speed
							T.WaterReflectance = rec.ref
						end)
					end
				end
			end

			-- ══════════════ 천체만 끄기 (하늘 텍스처·Ambient 보존) ══════════════
			local function applyCelestial(on)
				local L = SV.Lighting
				if not L then return end
				if on then
					if ST.celestialOld == nil then
						local sky = L:FindFirstChildOfClass("Sky")
						if sky then
							-- 원본이 false 일 수 있으므로 or nil 금지, 테이블로 감싸서 구분
							ST.celestialOld = {
								sky = sky,
								shown = sky.CelestialBodiesShown,
								stars = sky.StarCount,
								sun = sky.SunAngularSize,
								moon = sky.MoonAngularSize,
							}
						else
							ST.celestialOld = { sky = nil }
						end
					end
					local rec = ST.celestialOld
					if rec.sky and rec.sky.Parent then
						pcall(function()
							rec.sky.CelestialBodiesShown = false
							rec.sky.StarCount = 0
							rec.sky.SunAngularSize = 0
							rec.sky.MoonAngularSize = 0
						end)
					end
				elseif ST.celestialOld ~= nil then
					local rec = ST.celestialOld
					ST.celestialOld = nil
					if rec.sky and rec.sky.Parent then
						pcall(function()
							rec.sky.CelestialBodiesShown = rec.shown
							rec.sky.StarCount = rec.stars
							rec.sky.SunAngularSize = rec.sun
							rec.sky.MoonAngularSize = rec.moon
						end)
					end
				end
			end

			-- ══════════════ 네트워크 — 핑은 못 줄임. 게임이 건드린 값만 0 으로 되돌림 ══════════════
			local function applyNetLag(on)
				if not ST.settingsOK then return end
				if on then
					local ok, cur = pcall(function() return settings().Network.IncomingReplicationLag end)
					if not ok or type(cur) ~= "number" then return end
					if ST.netLagOld == nil then ST.netLagOld = cur end
					if cur ~= 0 then
						pcall(function() settings().Network.IncomingReplicationLag = 0 end)
					end
				elseif ST.netLagOld ~= nil then
					local old = ST.netLagOld
					ST.netLagOld = nil
					if old ~= 0 then
						pcall(function() settings().Network.IncomingReplicationLag = old end)
					end
				end
			end

			-- ══════════════ 통계 오버레이 ══════════════
			local function buildStats()
				if ST.statsGui then return end
				local LP = SV.LP
				if not LP then return end
				local pg = LP:FindFirstChildOfClass("PlayerGui")
				if not pg then return end
				local sg = Instance.new("ScreenGui")
				sg.Name = "FPSBoosterStats"
				sg.ResetOnSpawn = false
				sg.DisplayOrder = 100
				sg.IgnoreGuiInset = true
				sg.Enabled = ST.statsOn
				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.fromOffset(320, 20)
				lbl.Position = UDim2.new(0.5, -160, 0, 6)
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
				sg.Parent = pg
				ST.statsGui = sg
				ST.statsLabel = lbl
			end

			local function destroyStats()
				local g = ST.statsGui
				ST.statsGui = nil
				ST.statsLabel = nil
				if g then pcall(function() g:Destroy() end) end
			end

			-- ══════════════ 어댑티브 — 상한은 슬라이더 목표값(baseRes) ══════════════
			local function tryAdaptive(now)
				if not (ST.on and ST.adaptive and ST.settingsOK and ST.focused) then return end
				if now - ST.adaptiveLast < 1.5 then return end
				local cur = ST.resNow
				if cur == nil then return end
				local cap = ST.baseRes
				if cap < 0.4 then cap = 0.4 elseif cap > 1.0 then cap = 1.0 end
				if ST.fps < 55 and cur > 0.4 then
					ST.adaptiveLast = now
					local r = cur - 0.05
					if r < 0.4 then r = 0.4 end
					applyRes(r)
				elseif ST.fps > 140 and cur < cap then
					ST.adaptiveLast = now
					local r = cur + 0.03
					if r > cap then r = cap end
					applyRes(r)
				end
			end

			-- ══════════════ 포커스 (창 비활성 시 저전력) ══════════════
			local function onFocusLost()
				if not ST.on then return end
				ST.focused = false
				if ST.settingsOK and ST.resNow and ST.resNow > 0.1 then
					-- 어댑티브 하한(0.4) 클램프를 우회해야 하므로 직접 씀
					local ok = pcall(function() settings().Rendering.ResolutionScale = 0.1 end)
					if ok then ST.resNow = 0.1 end
				end
			end

			local function onFocusGained()
				if not ST.on then return end
				ST.focused = true
				ST.focusSaved = nil
				ST.resNow = nil   -- applyRes 가 무시하지 않도록 초기화
				applyRes(ST.baseRes)
			end

			-- ══════════════ 타 플레이어 코스메틱 숨김 ══════════════
			local function getItemNames()
				if ST.itemSet ~= nil then return ST.itemSet end
				local set = {}
				local ok = pcall(function()
					local RS = SV.ReplicatedStorage
					if not RS then error("no RS") end
					local TS = RS:FindFirstChild("TS")
					if not TS then error("no TS") end
					local item = TS:FindFirstChild("item")
					if not item then error("no item") end
					local mod = item:FindFirstChild("item-meta")
					if not mod then error("no item-meta") end
					local meta = require(mod)
					if type(meta) ~= "table" then error("bad meta") end
					local fn = meta.getItemMeta
					if type(fn) ~= "function" then error("no getItemMeta") end
					-- getupvalue 는 (이름, 값) 두 개를 반환한다. 첫 값은 이름 문자열.
					local _, t = debug.getupvalue(fn, 1)
					if type(t) ~= "table" then error("bad upvalue") end
					for k in pairs(t) do
						if type(k) == "string" then set[k] = true end
					end
				end)
				if ok and next(set) ~= nil then
					ST.itemSet = set
				else
					ST.itemSet = false
				end
				return ST.itemSet
			end

			local function isGameItem(name)
				local set = getItemNames()
				if set == false then return true end   -- 감지 실패 → 아무것도 숨기지 않음
				return set[name] == true
			end

			local function hideCosPart(p)
				if not p or ST.cosParts[p] then return end
				ST.cosParts[p] = true
				override(p, "LocalTransparencyModifier", 1)
			end

			local function stripAccessory(c)
				if not (c and c:IsA("Accessory")) then return end
				if isGameItem(c.Name) then return end
				if c:GetAttribute("ArmorSlot") or c:GetAttribute("IsBackpack") or c:GetAttribute("NoArmorHide") then return end
				local desc = c:GetDescendants()
				for i = 1, #desc do
					local s = desc[i]
					if s:IsA("BasePart") then hideCosPart(s) end
				end
			end

			-- 코스메틱 토글을 런타임에 끄면 원래대로 되돌림
			local function restoreCosmetics()
				local list = {}
				for p in pairs(ST.cosParts) do list[#list + 1] = p end
				for i = 1, #list do
					local p = list[i]
					ST.cosParts[p] = nil
					local rec = ST.overrides[p]
					if rec and rec.LocalTransparencyModifier ~= nil then
						local old = rec.LocalTransparencyModifier
						if old == NONE then old = nil end
						pcall(function() p.LocalTransparencyModifier = old end)
						rec.LocalTransparencyModifier = nil
					end
				end
			end

			local function watchCharacter(char)
				if not char or ST.charConns[char] then return end
				if not ST.cosmetics then return end
				local kids = char:GetChildren()
				for i = 1, #kids do
					stripAccessory(kids[i])
				end
				ST.charConns[char] = char.ChildAdded:Connect(function(c)
					if ST.on and ST.cosmetics and c.Parent == char then
						stripAccessory(c)
					end
				end)
			end

			local function unwatchCharacter(char)
				local conn = ST.charConns[char]
				if conn then
					pcall(function() conn:Disconnect() end)
					ST.charConns[char] = nil
				end
			end

			local followed = {}
			local function followPlayer(plr)
				if not plr or plr == SV.LP or followed[plr] then return end
				followed[plr] = true
				ST.conns[#ST.conns + 1] = plr.CharacterAdded:Connect(function(c)
					if ST.on and ST.cosmetics then task.defer(watchCharacter, c) end
				end)
				ST.conns[#ST.conns + 1] = plr.CharacterRemoving:Connect(unwatchCharacter)
				ST.conns[#ST.conns + 1] = plr.Destroying:Connect(function()
					followed[plr] = nil
				end)
				if ST.cosmetics and plr.Character then watchCharacter(plr.Character) end
			end
			-- ══════════════ FFlag 목록 ══════════════
			-- ColorCorrectionEffect 를 죽이는 FFlagDisablePostFx 는 절대 안 넣음 (어두워짐의 상위 원인)
			local BASE_FLAGS = {
				{ "FIntRenderShadowIntensity", "0" },
				{ "FFlagFastGPULightCulling", "true" },
			}
			local EXTREME_FLAGS = {
				{ "FFlagDebugPauseVoxelizer", "true" },        -- 복셀 조명 재계산 정지 (CPU 병목 해소)
				{ "FIntRenderLocalLightUpdates", "0" },
				{ "FIntRenderLocalLightUpdatesMax", "1" },
			}

			local function applyFlagList(list)
				for i = 1, #list do
					local f = list[i]
					setFlag(f[1], f[2])
				end
			end

			local function restoreFlagList(list)
				if type(setfflag) == "function" then
					for i = 1, #list do
						local name = list[i][1]
						local old = ST.flagOld[name]
						if old ~= nil and old ~= false then
							pcall(setfflag, name, old)
						end
					end
				end
				for i = 1, #list do
					local name = list[i][1]
					ST.flagOld[name] = nil
					ST.flagSeen[name] = nil
				end
			end

			-- ══════════════ 메인 루프 ══════════════
			local function startLoop()
				if ST.hb then return end
				if not SV.RunService then return end
				if ST.statsOn then buildStats() end

				ST.hb = SV.RunService.Heartbeat:Connect(function(dt)
					ST.frames = ST.frames + 1
					ST.elapsed = ST.elapsed + dt
					ST.pollAcc = ST.pollAcc + dt

					-- ── 0.2초 폴링 ──
					if ST.pollAcc >= 0.2 then
						ST.pollAcc = 0

						local bv = readNumber(blurOpt)
						if bv ~= nil and bv ~= ST.blurLast then
							ST.blurLast = bv
							applyBlur(bv)
						end

						local ev = readBool(extremeOpt)
						if ev ~= nil and ev ~= ST.extreme then
							ST.extreme = ev
							if ev then
								applyFlagList(EXTREME_FLAGS)
							else
								restoreFlagList(EXTREME_FLAGS)
							end
							local b2 = readNumber(blurOpt)
							if b2 ~= nil then applyBlur(b2) end
						end

						local av = readBool(adaptiveOpt)
						if av ~= nil then ST.adaptive = av end

						local sv = readBool(statsOpt)
						if sv ~= nil and sv ~= ST.statsOn then
							ST.statsOn = sv
							if sv then
								if not ST.statsGui then buildStats() end
								if ST.statsGui then ST.statsGui.Enabled = true end
							elseif ST.statsGui then
								ST.statsGui.Enabled = false
							end
						end

						local cv = readBool(cosmeticsOpt)
						if cv ~= nil and cv ~= ST.cosmetics then
							ST.cosmetics = cv
							if cv then
								local plrs = SV.Players:GetPlayers()
								for i = 1, #plrs do
									local p = plrs[i]
									if p ~= SV.LP and p.Character then watchCharacter(p.Character) end
								end
							else
								restoreCosmetics()
							end
						end

						local kv = readBool(skyOpt)
						if kv ~= nil and kv ~= ST.sky then
							ST.sky = kv
							applyCelestial(kv)
						end

						repin()
						drainPending()
					end

					-- ── 0.5초 집계 ──
					if ST.elapsed >= 0.5 then
						local newFps = ST.frames / ST.elapsed
						ST.fps = ST.fps * 0.7 + newFps * 0.3
						ST.ms = (ST.elapsed / ST.frames) * 1000
						ST.frames = 0
						ST.elapsed = 0

						if ST.statsOn and ST.statsLabel then
							pcall(function()
								local item = SV.Stats.Network.ServerStatsItem["Data Ping"]
								if item then ST.ping = item:GetValue() end
							end)
							pcall(function()
								ST.statsLabel.Text = string.format("FPS %d | %.1fms | Ping %dms",
									math.floor(ST.fps + 0.5), ST.ms, math.floor(ST.ping + 0.5))
							end)
						end

						tryAdaptive(os.clock())
					end
				end)
			end

			local function stopLoop()
				local hb = ST.hb
				ST.hb = nil
				if hb then pcall(function() hb:Disconnect() end) end
			end

			-- ══════════════ 적용 ══════════════
			local function applyAll()
				if ST.on then return end
				if not resolveServices() then
					notifyMsg("warn", "서비스/플레이어 로드 실패 — 잠시 후 다시 시도하세요")
					return
				end

				ST.on = true
				ST.gen = ST.gen + 1
				local gen = ST.gen

				-- 옵션 초기값
				ST.blurLast = readNumber(blurOpt) or 80
				ST.extreme = readBool(extremeOpt) ~= false
				ST.adaptive = readBool(adaptiveOpt) ~= false
				ST.statsOn = readBool(statsOpt) ~= false
				ST.cosmetics = readBool(cosmeticsOpt) ~= false
				ST.sky = readBool(skyOpt) == true

				-- 원본 화질은 최초 1회만 저장 (두 번째 ON 이 낮아진 값을 원본으로 오인하지 않도록)
				probeSettings()
				if ST.settingsOK then
					if ST.savedQ == nil then
						local ok, v = pcall(function() return settings().Rendering.QualityLevel end)
						if ok then ST.savedQ = v end
					end
					if ST.savedTex == nil then
						local ok, v = pcall(function() return settings().Rendering.TextureQuality end)
						if ok and type(v) == "number" then ST.savedTex = v end
					end
					if ST.savedRes == nil then
						local ok, v = pcall(function() return settings().Rendering.ResolutionScale end)
						if ok and type(v) == "number" then ST.savedRes = v end
					end
				end

				-- 화질 / 캡 / 물 / 천체 / 네트워크
				applyBlur(ST.blurLast)
				applyFlagList(BASE_FLAGS)
				if ST.extreme then applyFlagList(EXTREME_FLAGS) end
				applyFpsCap(true)
				applyWater(true)
				applyCelestial(ST.sky)
				applyNetLag(true)

				-- 조명 고정 (Ambient / OutdoorAmbient / EnvironmentDiffuseScale 은 절대 안 건드림)
				local L = SV.Lighting
				if L then
					pin(L, "GlobalShadows", false)
					pin(L, "EnvironmentSpecularScale", 0)
				end

				-- 로컬 캐릭터 추적
				ST.localChar = SV.LP.Character
				ST.conns[#ST.conns + 1] = SV.LP.CharacterAdded:Connect(function(c) ST.localChar = c end)
				ST.conns[#ST.conns + 1] = SV.LP.CharacterRemoving:Connect(function() ST.localChar = nil end)

				-- 조명 자식 + 신규 인스턴스 감시 (0.2초 배칭)
				if L then
					local kids = L:GetChildren()
					for i = 1, #kids do visit(kids[i]) end
					ST.conns[#ST.conns + 1] = L.ChildAdded:Connect(queueVisit)
				end
				ST.conns[#ST.conns + 1] = SV.W.DescendantAdded:Connect(queueVisit)

				-- 포커스
				ST.focused = true
				ST.conns[#ST.conns + 1] = SV.UIS.WindowFocused:Connect(onFocusGained)
				ST.conns[#ST.conns + 1] = SV.UIS.WindowFocusReleased:Connect(onFocusLost)

				-- 코스메틱
				if ST.cosmetics then
					ST.conns[#ST.conns + 1] = SV.Players.PlayerAdded:Connect(followPlayer)
					local plrs = SV.Players:GetPlayers()
					for i = 1, #plrs do followPlayer(plrs[i]) end
				end

				startLoop()

				task.defer(function()
					if ST.gen ~= gen or not ST.on then return end
					task.spawn(sweep, gen)
				end)

				notifyMsg("info", "ON — FPS 최적화 적용")
			end

			-- ══════════════ 복원 ══════════════
			local function restoreAll()
				if not ST.on then
					destroyStats()
					return
				end

				-- visit / queueVisit 이 재적용하지 못하도록 먼저 끔
				ST.on = false
				ST.gen = ST.gen + 1

				stopLoop()

				for i = 1, #ST.conns do pcall(function() ST.conns[i]:Disconnect() end) end
				table.clear(ST.conns)
				table.clear(followed)

				-- 캐릭터 커넥션
				local chars = {}
				for c in pairs(ST.charConns) do chars[#chars + 1] = c end
				for i = 1, #chars do unwatchCharacter(chars[i]) end
				table.clear(ST.charConns)

				-- 코스메틱 복원 (override 복원보다 먼저)
				restoreCosmetics()

				-- override 복원 — 약한 참조라 키를 먼저 스냅샷
				local objs = {}
				for o in pairs(ST.overrides) do objs[#objs + 1] = o end
				for i = 1, #objs do
					local o = objs[i]
					local rec = ST.overrides[o]
					if rec then
						for prop, v in pairs(rec) do
							if v ~= NONE then
								pcall(function() o[prop] = v end)
							end
						end
					end
					ST.overrides[o] = nil
				end
				table.clear(ST.pins)

				applyWater(false)
				applyCelestial(false)
				applyNetLag(false)
				applyFpsCap(false)
				restoreFlags()

				-- 화질 복원
				if ST.settingsOK then
					pcall(function()
						if ST.savedQ ~= nil then settings().Rendering.QualityLevel = ST.savedQ end
						if ST.savedTex ~= nil then settings().Rendering.TextureQuality = ST.savedTex end
						if ST.savedRes ~= nil then settings().Rendering.ResolutionScale = ST.savedRes end
					end)
				end
				ST.savedQ = nil
				ST.savedTex = nil
				ST.savedRes = nil
				ST.qNow = nil
				ST.texNow = nil
				ST.resNow = nil
				ST.baseRes = 1.0
				ST.blurLast = -1
				ST.focused = true
				ST.focusSaved = nil
				ST.pendN = 0
				table.clear(ST.pend)

				destroyStats()
				notifyMsg("info", "OFF — 원본 그래픽 복원")
			end

			-- ══════════════ 반환 핸들러 ══════════════
			return function(enabled: boolean)
				if enabled then
					applyAll()
				else
					restoreAll()
				end
			end