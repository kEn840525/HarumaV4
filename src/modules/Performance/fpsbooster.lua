--!nocheck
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

    local module_fpsbooster = (function()
        return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
            -- ═══════════════════════════════════════════════════════════
            -- Level 2: GUI 옵션 등록만
            -- ═══════════════════════════════════════════════════════════
            local optCap = handle:CreateSlider({
                Name = "FPS cap",
                Min = 30, Max = 9999, Default = 9999, Decimal = 0,
                Suffix = " fps",
                Tooltip = "엔진 프레임 상한. 9999 = 제한 해제.",
            })
            local optQuality = handle:CreateSlider({
                Name = "Graphics quality",
                Min = 1, Max = 10, Default = 3, Decimal = 0,
                Suffix = "",
                Tooltip = "낮을수록 blurry. 1 = 최저 품질.",
            })
            local optTexture = handle:CreateSlider({
                Name = "Texture quality",
                Min = 1, Max = 10, Default = 3, Decimal = 0,
                Suffix = "",
                Tooltip = "텍스처 해상도. 낮을수록 흐려짐.",
            })
            local optShadows = handle:CreateToggle({
                Name = "Remove shadows", Default = true,
                Tooltip = "모든 BasePart의 그림자 제거.",
            })
            local optFog = handle:CreateToggle({
                Name = "Remove fog", Default = true,
                Tooltip = "Lighting 안개와 Atmosphere 밀도 제거.",
            })
            local optParticles = handle:CreateToggle({
                Name = "Remove particles", Default = true,
                Tooltip = "파티클/파이어/스모크/빔/트레일 끄기.",
            })
            local optMeshes = handle:CreateToggle({
                Name = "Simplify meshes", Default = true,
                Tooltip = "MeshPart를 Performance LOD로.",
            })
            local optWater = handle:CreateToggle({
                Name = "Still water", Default = true,
                Tooltip = "물결/반사만 제거. 투명도는 유지.",
            })
            local optTextures = handle:CreateToggle({
                Name = "Remove decals", Default = false,
                Tooltip = "데칼/Texture/SurfaceAppearance 제거. 지형이 밋밋해질 수 있음.",
            })
            local optCosmetics = handle:CreateToggle({
                Name = "Hide accessories", Default = false,
                Tooltip = "다른 플레이어 모자/날개 숨김. 내 캐릭터는 제외.",
            })
            local optCelestial = handle:CreateToggle({
                Name = "Hide celestial bodies", Default = false,
                Tooltip = "해/달/별만 숨김. 하늘 자체는 원본 유지.",
            })
            local optFlags = handle:CreateToggle({
                Name = "Engine FFlags", Default = true,
                Tooltip = "렌더링 FFlag 주입. OFF 시 즉시 원복.",
            })
            local optExtreme = handle:CreateToggle({
                Name = "Extreme FFlags", Default = false,
                Tooltip = "복셀 처리 일시정지. 시각 부작용 있을 수 있음.",
            })

            -- ═══════════════════════════════════════════════════════════
            -- Level 3: 런타임
            -- ═══════════════════════════════════════════════════════════
            local ST = {
                on = false,
                conns = {},
                saved = setmetatable({}, {__mode = "k"}),
                queue = {},
                qHead = 0, qTail = 0,
                flagList = {},
                warned = {},
                opt = {},
                settingsOK = false,
                qNow = nil, texNow = nil,
                origCap = nil,
                fflagAvailable = false,
                sweepThread = nil,
            }

            -- ───────── 유틸 ─────────
            local function warnOnce(key, msg)
                if ST.warned[key] then return end
                ST.warned[key] = true
                pcall(function()
                    if notify and type(notify.warn) == "function" then
                        notify.warn(msg)
                    elseif type(notify) == "function" then
                        notify(msg)
                    end
                end)
            end

            local function safeGenv()
                if type(getgenv) == "function" then
                    local ok, g = pcall(getgenv)
                    if ok and g then return g end
                end
                return _G
            end

            local function getFFlagSet()
                local g = safeGenv()
                local fn = rawget(g, "setfflag")
                if type(fn) == "function" then return fn end
                fn = rawget(_G, "setfflag")
                if type(fn) == "function" then return fn end
                return nil
            end

            local function getFFlagGet()
                local g = safeGenv()
                local fn = rawget(g, "getfflag")
                if type(fn) == "function" then return fn end
                fn = rawget(_G, "getfflag")
                if type(fn) == "function" then return fn end
                return nil
            end

            local function getFpsCapFn()
                local g = safeGenv()
                local fn = rawget(g, "setfpscap")
                if type(fn) == "function" then return fn end
                fn = rawget(_G, "setfpscap")
                if type(fn) == "function" then return fn end
                return nil
            end

            local function getFpsCapGet()
                local g = safeGenv()
                local fn = rawget(g, "getfpscap")
                if type(fn) == "function" then return fn end
                fn = rawget(_G, "getfpscap")
                if type(fn) == "function" then return fn end
                return nil
            end

            -- ───────── 속성 override / restore ─────────
            local function pin(inst, prop)
                local rec = ST.saved[inst]
                if not rec then
                    rec = {}
                    ST.saved[inst] = rec
                end
                if rec[prop] == nil then
                    local ok, v = pcall(function() return inst[prop] end)
                    if ok then rec[prop] = {orig = v} end
                end
            end

            local function override(inst, prop, value)
                if not inst or not prop then return false end
                pin(inst, prop)
                return (pcall(function() inst[prop] = value end))
            end

            local function restoreInst(inst)
                local rec = ST.saved[inst]
                if not rec then return end
                for prop, data in pairs(rec) do
                    pcall(function() inst[prop] = data.orig end)
                end
                ST.saved[inst] = nil
            end

            local function restoreAll()
                local list = {}
                for inst in pairs(ST.saved) do list[#list + 1] = inst end
                for i = 1, #list do restoreInst(list[i]) end
            end

            -- ───────── 옵션 readback ─────────
            local function readNum(opt, default)
                if not opt then return default end
                local ok, v = pcall(function() return opt.Value end)
                if ok and tonumber(v) then return tonumber(v) end
                return default
            end

            local function readBool(opt, default)
                if not opt then return default end
                local ok, v = pcall(function() return opt.Enabled end)
                if ok and type(v) == "boolean" then return v end
                return default
            end

            local function readOpt()
                ST.opt.fpsCap    = readNum(optCap, 9999)
                ST.opt.quality   = readNum(optQuality, 3)
                ST.opt.texture   = readNum(optTexture, 3)
                ST.opt.shadows   = readBool(optShadows, true)
                ST.opt.fog       = readBool(optFog, true)
                ST.opt.particles = readBool(optParticles, true)
                ST.opt.meshes    = readBool(optMeshes, true)
                ST.opt.water     = readBool(optWater, true)
                ST.opt.textures  = readBool(optTextures, false)
                ST.opt.cosmetics = readBool(optCosmetics, false)
                ST.opt.celestial = readBool(optCelestial, false)
                ST.opt.flags     = readBool(optFlags, true)
                ST.opt.extreme   = readBool(optExtreme, false)
            end

            -- ───────── settings().Rendering (쓰고 되읽어 검증) ─────────
            local QL_LADDER = {1, 2, 3, 4, 5, 6, 8, 10, 14, 18, 21}

            local function qNumber(v)
                local i = math.clamp(math.floor(tonumber(v) or 1), 1, #QL_LADDER)
                return QL_LADDER[i]
            end

            local function texNumber(v)
                local n = tonumber(v) or 1
                if n <= 3 then return 1
                elseif n <= 7 then return 2
                else return 3 end
            end

            local function probeRendering()
                local okS, S = pcall(function() return settings() end)
                if not okS or type(S) ~= "table" then return nil end
                local okR, R = pcall(function() return S.Rendering end)
                if not okR or type(R) ~= "table" then return nil end
                return R
            end

            local function writeRendering(R, key, value)
                if not R then return false end
                local okW = pcall(function() R[key] = value end)
                if not okW then return false end
                local okR, got = pcall(function() return R[key] end)
                if not okR then return false end
                return got == value
            end

            local function applySettings()
                local R = probeRendering()
                if not R then
                    warnOnce("settings", "FPSBooster: settings().Rendering 접근 실패 - 품질 슬라이더 무시됨.")
                    return
                end
                ST.settingsOK = true
                if ST.qNow == nil then
                    local ok, v = pcall(function() return R.QualityLevel end)
                    if ok then ST.qNow = v end
                end
                if ST.texNow == nil then
                    local ok, v = pcall(function() return R.TextureQuality end)
                    if ok then ST.texNow = v end
                end
                if not writeRendering(R, "QualityLevel", qNumber(ST.opt.quality)) then
                    warnOnce("ql", "FPSBooster: QualityLevel 쓰기 거부됨.")
                end
                if not writeRendering(R, "TextureQuality", texNumber(ST.opt.texture)) then
                    warnOnce("tq", "FPSBooster: TextureQuality 쓰기 거부됨.")
                end
            end

            local function restoreSettings()
                if not ST.settingsOK then return end
                local R = probeRendering()
                if R then
                    if ST.qNow ~= nil then
                        pcall(function() R.QualityLevel = ST.qNow end)
                    end
                    if ST.texNow ~= nil then
                        pcall(function() R.TextureQuality = ST.texNow end)
                    end
                end
                ST.qNow = nil
                ST.texNow = nil
                ST.settingsOK = false
            end

            -- ───────── FFlag 백업 / 복원 ─────────
            local BASE_FLAGS = {
                {name = "FIntRenderShadowIntensity", value = "0"},
                {name = "FFlagFastGPULightCulling", value = "true"},
            }
            local EXTREME_FLAGS = {
                {name = "FFlagDebugPauseVoxelizer", value = "true"},
                {name = "FIntRenderLocalLightUpdates", value = "0"},
                {name = "FIntRenderLocalLightUpdatesMax", value = "1"},
            }

            local function setFlag(name, value)
                local setter = getFFlagSet()
                if not setter then return false end
                local backed = false
                for i = 1, #ST.flagList do
                    if ST.flagList[i].name == name then backed = true break end
                end
                if not backed then
                    local getter = getFFlagGet()
                    local orig = nil
                    if getter then
                        local ok, v = pcall(getter, name)
                        if ok then orig = v end
                    end
                    ST.flagList[#ST.flagList + 1] = {name = name, orig = orig}
                end
                return (pcall(setter, name, tostring(value)))
            end

            local function applyFlags()
                if not ST.opt.flags then return end
                if not ST.fflagAvailable then
                    warnOnce("fflag", "FPSBooster: setfflag 미지원 executor - FFlag 주입 생략.")
                    return
                end
                for i = 1, #BASE_FLAGS do
                    setFlag(BASE_FLAGS[i].name, BASE_FLAGS[i].value)
                end
                if ST.opt.extreme then
                    for i = 1, #EXTREME_FLAGS do
                        setFlag(EXTREME_FLAGS[i].name, EXTREME_FLAGS[i].value)
                    end
                end
            end

            local function restoreFlagList()
                local setter = getFFlagSet()
                for i = #ST.flagList, 1, -1 do
                    local f = ST.flagList[i]
                    ST.flagList[i] = nil
                    if setter and f and f.orig ~= nil then
                        pcall(setter, f.name, tostring(f.orig))
                    end
                end
            end

            -- ───────── FPS 캡 ─────────
            local function applyFpsCap()
                local cap = math.clamp(math.floor(ST.opt.fpsCap or 9999), 30, 9999)
                local setter = getFpsCapFn()
                if setter then
                    local getter = getFpsCapGet()
                    if ST.origCap == nil and getter then
                        local ok, v = pcall(getter)
                        if ok and tonumber(v) then ST.origCap = tonumber(v) end
                    end
                    pcall(setter, cap)
                else
                    setFlag("DFIntTaskSchedulerTargetFps", tostring(cap))
                end
            end

            local function restoreFpsCap()
                if ST.origCap == nil then return end
                local setter = getFpsCapFn()
                if setter then pcall(setter, ST.origCap) end
                ST.origCap = nil
            end

            -- ───────── 인스턴스별 적용 ─────────
            local PART_CLASSES = {
                Part = true, MeshPart = true, UnionOperation = true,
                WedgePart = true, CornerWedgePart = true, SpawnLocation = true,
                TrussPart = true, Seat = true, VehicleSeat = true,
            }
            local FX_CLASSES = {
                ParticleEmitter = true, Fire = true, Smoke = true,
                Sparkles = true, Beam = true, Trail = true,
            }

            local function applyTo(inst)
                if not ST.on or not inst then return end
                local ok, cls = pcall(function() return inst.ClassName end)
                if not ok or type(cls) ~= "string" then return end

                if PART_CLASSES[cls] then
                    if ST.opt.shadows then
                        override(inst, "CastShadow", false)
                    end
                    if ST.opt.meshes and cls == "MeshPart" then
                        pcall(function()
                            override(inst, "RenderFidelity", Enum.RenderFidelity.Performance)
                        end)
                    end
                elseif cls == "SurfaceAppearance" then
                    if ST.opt.textures then
                        override(inst, "ColorMap", "")
                        override(inst, "NormalMap", "")
                        override(inst, "RoughnessMap", "")
                        override(inst, "MetalnessMap", "")
                    end
                elseif FX_CLASSES[cls] then
                    if ST.opt.particles then
                        override(inst, "Enabled", false)
                    end
                elseif cls == "Decal" or cls == "Texture" then
                    if ST.opt.textures then
                        override(inst, "Transparency", 1)
                    end
                end
                -- PostEffect(ColorCorrectionEffect 등)는 절대 건드리지 않음.
            end

            -- ───────── Water / Lighting ─────────
            local function applyWater()
                if not ST.opt.water then return end
                local terrain = workspace:FindFirstChildOfClass("Terrain")
                if not terrain then return end
                override(terrain, "WaterWaveHeight", 0)
                override(terrain, "WaterWaveSize", 0)
                override(terrain, "WaterReflectance", 0)
                -- WaterTransparency는 유지.
            end

            local function applyLighting()
                local L = game:GetService("Lighting")
                if ST.opt.fog then
                    override(L, "FogEnd", 1e6)
                    override(L, "FogStart", 0)
                end
                for _, c in ipairs(L:GetChildren()) do
                    if c:IsA("Atmosphere") then
                        if ST.opt.fog then
                            override(c, "Density", 0)
                            override(c, "Haze", 0)
                        end
                    elseif c:IsA("Sky") then
                        if ST.opt.celestial then
                            override(c, "CelestialBodiesShown", false)
                            override(c, "StarCount", 0)
                        end
                    end
                end
                -- Ambient / OutdoorAmbient / EnvironmentDiffuseScale 절대 안 건드림.
            end

            -- ───────── 코스메틱 ─────────
            local function hideCosmetics(ch)
                if not ch or not ST.opt.cosmetics then return end
                for _, d in ipairs(ch:GetDescendants()) do
                    local ok, cls = pcall(function() return d.ClassName end)
                    if ok and cls == "Accessory" then
                        local h = d:FindFirstChild("Handle")
                        if h and h:IsA("BasePart") then
                            override(h, "Transparency", 1)
                        end
                    end
                end
            end

            -- ───────── 스윕 큐 (인덱스 기반 head/tail) ─────────
            local function enqueue(inst, depth)
                if not inst then return end
                ST.qTail = ST.qTail + 1
                ST.queue[ST.qTail] = {inst = inst, depth = depth or 0}
            end

            local function drainQueue(budget)
                local n = 0
                while ST.qHead < ST.qTail and n < budget do
                    ST.qHead = ST.qHead + 1
                    local item = ST.queue[ST.qHead]
                    ST.queue[ST.qHead] = nil
                    if item and item.inst then
                        applyTo(item.inst)
                        if item.depth < 5 then
                            local ok, kids = pcall(function() return item.inst:GetChildren() end)
                            if ok and kids then
                                for i = 1, #kids do
                                    enqueue(kids[i], item.depth + 1)
                                end
                            end
                        end
                    end
                    n = n + 1
                end
                if ST.qHead >= ST.qTail then
                    ST.queue = {}
                    ST.qHead = 0
                    ST.qTail = 0
                end
            end

            local function startSweep()
                ST.queue = {}
                ST.qHead = 0
                ST.qTail = 0
                enqueue(workspace, 0)
                ST.sweepThread = task.spawn(function()
                    while ST.on do
                        if ST.qHead >= ST.qTail then break end
                        drainQueue(300)
                        task.wait()
                    end
                end)
            end

            -- ───────── 훅 ─────────
            local function hookAdded()
                ST.conns[#ST.conns + 1] = workspace.DescendantAdded:Connect(function(inst)
                    if not ST.on then return end
                    applyTo(inst)
                end)
            end

            local function hookCosmetics()
                local Players = game:GetService("Players")
                local lp = Players.LocalPlayer

                local function watch(ch)
                    if not ch or not ST.on then return end
                    hideCosmetics(ch)
                    task.delay(0.3, function()
                        if ST.on then hideCosmetics(ch) end
                    end)
                end

                local function watchPlayer(plr)
                    if plr == lp then return end
                    if plr.Character then watch(plr.Character) end
                    ST.conns[#ST.conns + 1] = plr.CharacterAdded:Connect(watch)
                end

                for _, plr in ipairs(Players:GetPlayers()) do
                    watchPlayer(plr)
                end
                ST.conns[#ST.conns + 1] = Players.PlayerAdded:Connect(function(plr)
                    if not ST.on then return end
                    watchPlayer(plr)
                end)
            end

            -- ───────── 생명주기 ─────────
            local function unhookAll()
                for i = 1, #ST.conns do
                    pcall(function() ST.conns[i]:Disconnect() end)
                end
                ST.conns = {}
                if ST.sweepThread then
                    pcall(task.cancel, ST.sweepThread)
                    ST.sweepThread = nil
                end
            end

            local build, teardown

            build = function()
                if ST.on then return end
                ST.on = true
                ST.warned = {}
                ST.saved = setmetatable({}, {__mode = "k"})
                ST.flagList = {}
                ST.conns = {}
                ST.qNow = nil
                ST.texNow = nil
                ST.origCap = nil

                readOpt()
                ST.fflagAvailable = (getFFlagSet() ~= nil)

                applySettings()
                applyFpsCap()
                applyFlags()
                applyLighting()
                applyWater()
                hookAdded()
                hookCosmetics()
                startSweep()
            end

            teardown = function()
                if not ST.on then return end
                ST.on = false
                unhookAll()
                restoreAll()
                restoreSettings()
                restoreFlagList()
                restoreFpsCap()
                ST.saved = setmetatable({}, {__mode = "k"})
                ST.flagList = {}
                ST.opt = {}
            end

            return function(enabled: boolean)
                if enabled then build() else teardown() end
            end
        end
    end)()

    return module_fpsbooster
end
