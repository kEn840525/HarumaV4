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

    local module_minimap = (function()
        return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
            local Players          = game:GetService("Players")
            local Teams            = game:GetService("Teams")
            local RunService       = game:GetService("RunService")
            local UserInputService = game:GetService("UserInputService")
            local CollectionService= game:GetService("CollectionService")
            local Profiler         = profiler

            -- ═══════════════════════════════════════════════════
            -- 색
            -- ═══════════════════════════════════════════════════
            local MAIN       = Color3.fromRGB(26, 25, 26)
            local MAIN_LIGHT = Color3.fromRGB(38, 37, 38)
            local MAIN_DARK  = Color3.fromRGB(18, 17, 18)
            local TEXT       = Color3.fromRGB(200, 200, 200)
            local TEXT_DIM   = Color3.fromRGB(140, 140, 140)
            local STROKE_COL = Color3.fromRGB(55, 54, 55)
            local GUI_ACCENT = Color3.fromHSV(0.46, 0.96, 0.52)
            local COL_DIA    = Color3.fromRGB(90, 190, 255)
            local COL_EME    = Color3.fromRGB(60, 220, 120)
            local COL_IRON   = Color3.fromRGB(235, 235, 235)
            local TERR_A     = Color3.fromRGB(30, 32, 38)
            local TERR_B     = Color3.fromRGB(45, 48, 56)
            local TERR_C     = Color3.fromRGB(60, 64, 74)
            local MIN_SIZE   = 140
            local MAX_RETRIES= 3
            -- 회전 시 모서리 잘림 방지용 축소율
            local MAP_K      = 1 / math.sqrt(2)
            local TURN_RATE  = 14
            local COUNT_HZ   = 0.25
            local DROP_DEB   = 0.06

            -- ═══════════════════════════════════════════════════
            -- 상태
            -- ═══════════════════════════════════════════════════
            local conns          = {}
            local gui, root, canvas
            local terrainLayer, bedLayer, genLayer, dropLayer, hudLayer
            local pmark          = {}
            local bedMarks       = {}
            local dropFrames     = {}
            local terrainFrames  = {}
            local dropSig        = ""
            local gens           = {}
            local align          = nil
            local teamColorsG    = {}
            local bedColorByTeam = {}
            local gridN          = 64
            local cellY          = {}
            local terrainDirty   = true
            local terrainBusy    = false
            local buildGen       = 0
            local retries        = 0
            local refreshQueued  = false
            local currentDropFolder = nil
            local currentBlocksFolder = nil
            local lastClock      = os.clock()

            -- ═══════════════════════════════════════════════════
            -- 전방 선언
            -- ═══════════════════════════════════════════════════
            local updateDrops, updateBeds, refreshTerrain, drawGenIcons, updateGenLabels
            local refreshGenCounts, getGenCountdown, countStoredFor, queueRefresh
            local layoutWorld, applyTerrainView, updateViewRotation, queueGenRefresh

            local headerBtnList = {}
            local function syncHeaderButtons()
                for i = 1, #headerBtnList do
                    local e = headerBtnList[i]
                    if e.btn and e.btn.Parent then
                        e.btn.TextColor3 = e.ref.Enabled and GUI_ACCENT or TEXT_DIM
                    end
                end
            end

            -- ═══════════════════════════════════════════════════
            -- 옵션
            -- ═══════════════════════════════════════════════════
            local show_players = handle:CreateToggle({
                Name = "Show players",
                Default = true,
                Tooltip = "Team-colored dots + smooth V heading",
            })

            local rotate_map
            rotate_map = handle:CreateToggle({
                Name = "Rotate with player",
                Default = true,
                Tooltip = "Map turns so the direction you look is always up",
                Function = function()
                    if root and layoutWorld then layoutWorld() end
                end,
            })

            local show_resources = handle:CreateToggle({
                Name = "Show resources",
                Default = true,
                Tooltip = "Generators + stacked drops (xN)",
                Function = function()
                    syncHeaderButtons()
                    if root and updateDrops then updateDrops(true) end
                end,
            })

            local show_beds = handle:CreateToggle({
                Name = "Show beds",
                Default = true,
                Tooltip = "Bed icons per team",
                Function = function()
                    syncHeaderButtons()
                    if root and updateBeds then updateBeds() end
                end,
            })

            local show_terrain = handle:CreateToggle({
                Name = "Show terrain",
                Default = true,
                Tooltip = "Top-down structures (applied when toggled)",
                Function = function()
                    syncHeaderButtons()
                    if root and refreshTerrain then refreshTerrain(true) end
                end,
            })

            local show_counts
            show_counts = handle:CreateToggle({
                Name = "Show gen counts",
                Default = true,
                Tooltip = "Stored diamonds/emeralds as xN under generators (iron excluded)",
                Function = function()
                    syncHeaderButtons()
                    if not root then return end
                    if show_counts.Enabled and refreshGenCounts then refreshGenCounts() end
                    if drawGenIcons then drawGenIcons() end
                end,
            })

            -- ═══════════════════════════════════════════════════
            -- align 캐시
            -- ═══════════════════════════════════════════════════
            local function genvTab()
                local ok, g = pcall(function() return (getgenv and getgenv()) end)
                return ok and g or nil
            end

            local function loadAlign()
                local G = genvTab()
                if G and type(G.__MM_ALIGN) == "table" and G.__MM_ALIGN.job == game.JobId then
                    return G.__MM_ALIGN
                end
                return nil
            end

            local function saveAlign(a)
                local G = genvTab()
                if G then pcall(function() G.__MM_ALIGN = a end) end
            end

            -- ═══════════════════════════════════════════════════
            -- 좌표 변환 (뷰 회전 + 축소 반영)
            -- ═══════════════════════════════════════════════════
            local function toMap(x, z)
                local a = align
                if not a then return 0.5, 0.5 end
                local rx, rz = x - a.cx, z - a.cz
                local vct = a.vct or a.ct
                local vst = a.vst or a.st
                local nx = 0.5 + (rx * vct - rz * vst) / (2 * a.span)
                local ny = 0.5 + (rx * vst + rz * vct) / (2 * a.span)
                local k = a.k or 1
                return 0.5 + (nx - 0.5) * k, 0.5 + (ny - 0.5) * k
            end

            local function rotDir(x, z)
                local a = align
                if not a then return x, z end
                local vct = a.vct or a.ct
                local vst = a.vst or a.st
                return x * vct - z * vst, x * vst + z * vct
            end

            local function dropKey(x, z, name)
                for _, g in ipairs(gens) do
                    if math.abs(x - g.pos.X) < 8 and math.abs(z - g.pos.Z) < 8 then
                        return name .. "|G|" .. math.floor(g.pos.X + 0.5) .. "," .. math.floor(g.pos.Z + 0.5),
                               g.pos.X, g.pos.Z
                    end
                end
                return name .. "|" .. math.floor(x / 3 + 0.5) .. "," .. math.floor(z / 3 + 0.5), x, z
            end

            local function colorFor(pl)
                return bedColorByTeam[pl.Team] or teamColorsG[pl.Team] or Color3.new(1, 1, 1)
            end

            local function marker(color, wPx, hPx, shape, rotDeg, parent)
                local f = Instance.new("Frame")
                f.AnchorPoint = Vector2.new(0.5, 0.5)
                f.Size = UDim2.fromOffset(wPx, hPx or wPx)
                f.BackgroundColor3 = color
                f.BorderSizePixel = 0
                if shape == "circle" then
                    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = f
                elseif shape == "diamond" then
                    f.Rotation = 45
                elseif rotDeg then
                    f.Rotation = rotDeg
                end
                f.Parent = parent or canvas
                return f
            end

            local function place(f, sx, sy)
                f.Position = UDim2.fromScale(sx, sy)
                return f
            end

            local function ensureMark(pl)
                local m = pmark[pl]
                if m then return m end
                local isMe = pl == Players.LocalPlayer
                local ball = marker(colorFor(pl), isMe and 9 or 7, nil, "circle")
                ball.ZIndex = 8
                local s = Instance.new("UIStroke")
                s.Color = isMe and Color3.new(1, 1, 1) or Color3.new(0, 0, 0)
                s.Thickness = isMe and 1.6 or 1
                s.Parent = ball
                local v = Instance.new("Frame")
                v.AnchorPoint = Vector2.new(0.5, 0.5)
                v.Size = UDim2.fromOffset(14, 14)
                v.BackgroundTransparency = 1
                v.ZIndex = 9
                for _, cfg in ipairs({ { 45, 0.3 }, { -45, 0.7 } }) do
                    local bar = Instance.new("Frame")
                    bar.AnchorPoint = Vector2.new(0.5, 0.5)
                    bar.Size = UDim2.fromOffset(2, 7)
                    bar.Position = UDim2.fromScale(cfg[2], 0.42)
                    bar.Rotation = cfg[1]
                    bar.BackgroundColor3 = Color3.new(1, 1, 1)
                    bar.BorderSizePixel = 0
                    bar.Parent = v
                end
                v.Parent = canvas
                m = { ball = ball, v = v, rot = 0, lastFx = 0, lastFz = -1 }
                pmark[pl] = m
                return m
            end

            -- ═══════════════════════════════════════════════════
            -- 지형
            -- ═══════════════════════════════════════════════════
            local function terrainColor(y)
                if y < 40 then return TERR_A elseif y < 52 then return TERR_B end
                return TERR_C
            end

            local function collectStructuresAsync(job, cb)
                task.spawn(function()
                    local list = {}
                    local desc = workspace:GetDescendants()
                    for i = 1, #desc do
                        if job ~= buildGen then return end
                        local d = desc[i]
                        if d:IsA("BasePart") and d.Transparency < 0.9 then
                            local s, p = d.Size, d.Position
                            if s.X >= 2 and s.Z >= 2 and s.X <= 60 and s.Z <= 60 and p.Y > -50 and p.Y < 200 then
                                local n = d.Name
                                if n ~= "Bed" and n ~= "bed" then
                                    local mdl = d:FindFirstAncestorOfClass("Model")
                                    if not (mdl and Players:GetPlayerFromCharacter(mdl)) then
                                        list[#list + 1] = d
                                        if #list >= 8000 then break end
                                    end
                                end
                            end
                        end
                        if i % 500 == 0 then task.wait() end
                    end
                    if job ~= buildGen then return end
                    cb(list)
                end)
            end

            local function rasterize(list)
                table.clear(cellY)
                if not align then return end
                local a = align
                local cs = (2 * a.span) / gridN
                for _, part in ipairs(list) do
                    local p, s = part.Position, part.Size
                    local hx, hz = s.X * 0.5, s.Z * 0.5
                    local minx, maxx, minz, maxz = 1e9, -1e9, 1e9, -1e9
                    for _, ox in ipairs({ -hx, hx }) do
                        for _, oz in ipairs({ -hz, hz }) do
                            local x, z = p.X + ox - a.cx, p.Z + oz - a.cz
                            local rx, rz = x * a.ct - z * a.st, x * a.st + z * a.ct
                            if rx < minx then minx = rx end
                            if rx > maxx then maxx = rx end
                            if rz < minz then minz = rz end
                            if rz > maxz then maxz = rz end
                        end
                    end
                    local c0 = math.clamp(math.floor((minx + a.span) / cs) + 1, 1, gridN)
                    local c1 = math.clamp(math.floor((maxx + a.span) / cs) + 1, 1, gridN)
                    local r0 = math.clamp(math.floor((minz + a.span) / cs) + 1, 1, gridN)
                    local r1 = math.clamp(math.floor((maxz + a.span) / cs) + 1, 1, gridN)
                    local topY = p.Y + s.Y * 0.5
                    for r = r0, r1 do
                        local base = (r - 1) * gridN
                        for c = c0, c1 do
                            local i = base + c
                            if not cellY[i] or cellY[i] < topY then cellY[i] = topY end
                        end
                    end
                end
                terrainDirty = false
            end

            -- 지형 레이어는 회전/축소되는 컨테이너
            function applyTerrainView()
                if not terrainLayer then return end
                local a = align
                if not a then return end
                local k = a.k or 1
                terrainLayer.Size = UDim2.fromScale(k, k)
                terrainLayer.Position = UDim2.fromScale(0.5, 0.5)
                local rel = (a.phi or a.theta or 0) - (a.theta or 0)
                terrainLayer.Rotation = math.deg(rel)
            end

            local function drawTerrain()
                for _, f in ipairs(terrainFrames) do pcall(function() f:Destroy() end) end
                terrainFrames = {}
                applyTerrainView()
                if not show_terrain.Enabled or not terrainLayer or not align then return end
                if terrainDirty then return end
                for r = 1, gridN do
                    local base = (r - 1) * gridN
                    local c = 1
                    while c <= gridN do
                        if cellY[base + c] then
                            local c0 = c
                            local ymax = cellY[base + c]
                            while c <= gridN and cellY[base + c] do
                                if cellY[base + c] > ymax then ymax = cellY[base + c] end
                                c += 1
                            end
                            local len = c - c0
                            local f = Instance.new("Frame")
                            f.AnchorPoint = Vector2.new(0, 0)
                            f.Position = UDim2.fromScale((c0 - 1) / gridN, (r - 1) / gridN)
                            f.Size = UDim2.new(len / gridN, 1, 1 / gridN, 1)
                            f.BackgroundColor3 = terrainColor(ymax)
                            f.BorderSizePixel = 0
                            f.ZIndex = 1
                            f.Parent = terrainLayer
                            terrainFrames[#terrainFrames + 1] = f
                        else
                            c += 1
                        end
                    end
                end
            end

            function refreshTerrain(force)
                if not align then return end
                if not show_terrain.Enabled then
                    for i = 1, #terrainFrames do
                        pcall(function() terrainFrames[i]:Destroy() end)
                    end
                    terrainFrames = {}
                    terrainBusy = false
                    return
                end
                if terrainBusy then return end
                if not force and not terrainDirty and #terrainFrames > 0 then
                    drawTerrain()
                    return
                end
                local job = buildGen
                terrainBusy = true
                collectStructuresAsync(job, function(list)
                    if job ~= buildGen then terrainBusy = false return end
                    if not show_terrain.Enabled then terrainBusy = false return end
                    rasterize(list)
                    terrainBusy = false
                    drawTerrain()
                end)
            end

            -- ═══════════════════════════════════════════════════
            -- 제너레이터
            -- ═══════════════════════════════════════════════════
            local function getGenResource(gen)
                local id = gen:GetAttribute("Id")
                if type(id) ~= "string" or #id == 0 then return nil, nil end
                local d = id:match("^(diamond)_")
                if d then return "diamond", nil end
                local e = id:match("^(emerald)_")
                if e then return "emerald", nil end
                local owner = id:match("^(.-)_generator$")
                if owner then
                    return "iron", owner
                end
                return nil, nil
            end

            local function buildGeneratorList(extra)
                local list, seen = {}, {}
                local function process(gen)
                    if seen[gen] then return end
                    seen[gen] = true
                    if not gen:IsA("BasePart") then return end
                    local kind, owner = getGenResource(gen)
                    list[#list + 1] = {
                        part        = gen,
                        pos         = gen.Position,
                        kind        = kind or "?",
                        owner       = owner,
                        level       = gen:GetAttribute("GeneratorLevel") or 0,
                        confidence  = kind and "id" or nil,
                        countdown   = nil,
                        stored      = 0,
                        labelStored = nil,
                        labelCd     = nil,
                        icon        = nil,
                    }
                end
                for _, v in ipairs(CollectionService:GetTagged("Generator")) do process(v) end
                if extra then
                    for _, v in ipairs(extra) do process(v) end
                end
                return list
            end

            function countStoredFor(gen)
                local total = 0
                for _, v in ipairs(CollectionService:GetTagged("ItemDrop")) do
                    if v:IsA("BasePart") and v.Parent then
                        local off = v.Position - gen.pos
                        if Vector2.new(off.X, off.Z).Magnitude <= 6 and off.Y >= -12 and off.Y <= 4 then
                            local amt = v:GetAttribute("Amount")
                            total = total + ((type(amt) == "number" and amt) or 1)
                        end
                    end
                end
                return total
            end

            function refreshGenCounts()
                local tagList = CollectionService:GetTagged("ItemDrop")
                local positions = {}
                for i = 1, #tagList do
                    local v = tagList[i]
                    if v:IsA("BasePart") and v.Parent then
                        local amt = v:GetAttribute("Amount")
                        positions[i] = { pos = v.Position, amt = (type(amt) == "number" and amt) or 1 }
                    end
                end
                for i = 1, #gens do
                    local g = gens[i]
                    if g.kind == "iron" then
                        g.stored = 0
                    else
                        local total = 0
                        for j = 1, #positions do
                            local p = positions[j]
                            if p then
                                local off = p.pos - g.pos
                                if Vector2.new(off.X, off.Z).Magnitude <= 6 and off.Y >= -12 and off.Y <= 4 then
                                    total = total + p.amt
                                end
                            end
                        end
                        g.stored = total
                    end
                end
            end

            local genTimers = setmetatable({}, { __mode = "k" })
            local MISS_TTL = 5

            function getGenCountdown(gen)
                local entry = genTimers[gen.part]
                if entry == false then return nil end
                if type(entry) == "table" and entry.miss and (tick() - entry.miss) < MISS_TTL then
                    return nil
                end
                local label = type(entry) == "table" and entry.label or entry
                if not label or not label.Parent then
                    local app = gen.part:FindFirstChild("RoactTree")
                    app = app and app:FindFirstChild("TeamOreGeneratorApp")
                    label = app and (app:FindFirstChild("Countdown", true) or app:FindFirstChild("Timer", true))
                    if not label then
                        genTimers[gen.part] = { miss = tick() }
                        return nil
                    end
                    genTimers[gen.part] = label
                end
                local text = label and label.Text
                if type(text) ~= "string" then return nil end
                local sec = tonumber(text:match("%[([%d%.]+)%]") or text:match("^(%d+)"))
                return sec and math.ceil(sec)
            end

            local function inferGenKindsFallback(gs, teamCount)
                local expectE = 2
                local expectD = math.max(4, teamCount)
                local total = #gs
                if total < expectE + expectD then
                    expectE = math.max(1, math.floor(expectE * total / (expectE + expectD)))
                    expectD = math.max(0, total - expectE)
                end
                local alreadyE, alreadyD = 0, 0
                local unknown = {}
                for _, g in ipairs(gs) do
                    if g.kind == "emerald" then alreadyE = alreadyE + 1
                    elseif g.kind == "diamond" then alreadyD = alreadyD + 1
                    elseif g.kind == "?" then unknown[#unknown + 1] = g end
                end
                local needE = math.max(0, expectE - alreadyE)
                local needD = math.max(0, expectD - alreadyD)
                local ranked = {}
                for i, g in ipairs(unknown) do
                    local dx, dz = g.pos.X - align.cx, g.pos.Z - align.cz
                    ranked[i] = { g = g, d = dx * dx + dz * dz }
                end
                table.sort(ranked, function(a, b) return a.d < b.d end)
                local idx = 1
                for _ = 1, needE do
                    if ranked[idx] then ranked[idx].g.kind = "emerald"; ranked[idx].g.confidence = "fallback"; idx = idx + 1 end
                end
                for _ = 1, needD do
                    if ranked[idx] then ranked[idx].g.kind = "diamond"; ranked[idx].g.confidence = "fallback"; idx = idx + 1 end
                end
                for i = idx, #ranked do
                    ranked[i].g.kind = "iron"
                    ranked[i].g.confidence = "fallback"
                end
            end

            -- ═══════════════════════════════════════════════════
            -- 아이콘
            -- ═══════════════════════════════════════════════════
            local function genIcon(color, sx, sy)
                local outer = Instance.new("Frame")
                outer.AnchorPoint = Vector2.new(0.5, 0.5)
                outer.Size = UDim2.fromOffset(13, 13)
                outer.Position = UDim2.fromScale(sx, sy)
                outer.BackgroundColor3 = color
                outer.Rotation = 45
                outer.BorderSizePixel = 0
                outer.ZIndex = 3
                local glow = Instance.new("UIStroke")
                glow.Color = color; glow.Transparency = 0.55; glow.Thickness = 2
                glow.Parent = outer
                local inner = Instance.new("Frame")
                inner.AnchorPoint = Vector2.new(0.5, 0.5)
                inner.Size = UDim2.fromOffset(7, 7)
                inner.Position = UDim2.fromScale(0.5, 0.5)
                inner.BackgroundTransparency = 1
                local line = Instance.new("UIStroke")
                line.Color = Color3.new(1, 1, 1); line.Transparency = 0.15; line.Thickness = 1.4
                line.Parent = inner
                inner.Parent = outer
                outer.Parent = genLayer
                return outer
            end

            local function genLabel(sx, sy, color, anchorY, yOff)
                local t = Instance.new("TextLabel")
                t.AnchorPoint = Vector2.new(0.5, anchorY)
                t.Position = UDim2.new(sx, 0, sy, yOff)
                t.Size = UDim2.fromOffset(30, 10)
                t.BackgroundTransparency = 1
                t.Font = Enum.Font.SourceSansBold
                t.TextSize = 10
                t.TextColor3 = color
                t.TextStrokeColor3 = Color3.new(0, 0, 0)
                t.TextStrokeTransparency = 0.3
                t.Text = ""
                t.Visible = false
                t.ZIndex = 5
                t.Parent = genLayer
                return t
            end

            local function bedIcon(color, sx, sy, deg)
                local body = Instance.new("Frame")
                body.AnchorPoint = Vector2.new(0.5, 0.5)
                body.Size = UDim2.fromOffset(15, 20)
                body.Position = UDim2.fromScale(sx, sy)
                body.BackgroundColor3 = color
                body.Rotation = deg
                body.BorderSizePixel = 0
                body.ZIndex = 2
                local corner = Instance.new("UICorner"); corner.CornerRadius = UDim.new(0, 4); corner.Parent = body
                local st = Instance.new("UIStroke")
                st.Color = Color3.new(1, 1, 1); st.Transparency = 0.45; st.Thickness = 1.4
                st.Parent = body
                local pillow = Instance.new("Frame")
                pillow.AnchorPoint = Vector2.new(0.5, 0.5)
                pillow.Size = UDim2.new(0.72, 0, 0.22, 0)
                pillow.Position = UDim2.fromScale(0.5, 0.2)
                pillow.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.45)
                pillow.BorderSizePixel = 0
                local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0, 2); pc.Parent = pillow
                pillow.Parent = body
                body.Parent = bedLayer
                return body
            end

            local function clearGenLayer()
                if not genLayer then return end
                for _, ch in ipairs(genLayer:GetChildren()) do
                    pcall(function() ch:Destroy() end)
                end
            end

            function drawGenIcons()
                if not genLayer or not align then return end
                clearGenLayer()
                local showC = show_counts.Enabled
                for i = 1, #gens do
                    local g = gens[i]
                    local sx, sy = toMap(g.pos.X, g.pos.Z)
                    local color
                    if g.kind == "diamond" then
                        color = COL_DIA
                        g.icon = genIcon(COL_DIA, sx, sy)
                    elseif g.kind == "emerald" then
                        color = COL_EME
                        g.icon = genIcon(COL_EME, sx, sy)
                    elseif g.kind == "iron" then
                        color = (g.owner and teamColorsG_byName and teamColorsG_byName[g.owner]) or COL_IRON
                        g.icon = genIcon(color, sx, sy)
                    else
                        color = Color3.fromRGB(150, 150, 150)
                        g.icon = place(marker(color, 8, nil, "diamond", nil, genLayer), sx, sy)
                    end
                    if showC then
                        if g.kind == "iron" then
                            g.labelStored = nil
                        else
                            g.labelStored = genLabel(sx, sy, color, 0, 7)
                        end
                        g.labelCd = genLabel(sx, sy, TEXT_DIM, 1, -7)
                    else
                        g.labelStored, g.labelCd = nil, nil
                    end
                end
                updateGenLabels()
            end

            function updateGenLabels()
                for i = 1, #gens do
                    local g = gens[i]
                    local ls = g.labelStored
                    if ls and ls.Parent then
                        if g.kind ~= "iron" and g.stored and g.stored >= 1 then
                            local txt = "x" .. tostring(math.floor(g.stored))
                            if ls.Text ~= txt then ls.Text = txt end
                            if not ls.Visible then ls.Visible = true end
                        elseif ls.Visible then
                            ls.Visible = false
                        end
                    end
                    local lc = g.labelCd
                    if lc and lc.Parent then
                        if g.countdown and g.countdown > 0 then
                            local txt = tostring(g.countdown) .. "s"
                            if lc.Text ~= txt then lc.Text = txt end
                            if not lc.Visible then lc.Visible = true end
                        elseif lc.Visible then
                            lc.Visible = false
                        end
                    end
                end
            end

            -- 팀 이름 → 색 매핑 (원본 위치 유지 — 철 회색 의도)
            local teamColorsG_byName = {}
            local function rebuildTeamColorMap()
                teamColorsG_byName = {}
                for t, c in pairs(teamColorsG) do
                    teamColorsG_byName[t.Name:lower()] = c
                end
            end

            -- ═══════════════════════════════════════════════════
            -- 회전 레이아웃
            -- ═══════════════════════════════════════════════════
            function layoutWorld()
                local a = align
                if not a or not canvas then return end
                applyTerrainView()
                for i = 1, #bedMarks do
                    local bm = bedMarks[i]
                    if bm.body and bm.pos and bm.look then
                        local sx, sy = toMap(bm.pos.X, bm.pos.Z)
                        bm.body.Position = UDim2.fromScale(sx, sy)
                        local rx, rz = rotDir(bm.look.X, bm.look.Z)
                        bm.body.Rotation = math.deg(math.atan2(rx, -rz))
                    end
                end
                for i = 1, #gens do
                    local g = gens[i]
                    local sx, sy = toMap(g.pos.X, g.pos.Z)
                    if g.icon and g.icon.Parent then
                        g.icon.Position = UDim2.fromScale(sx, sy)
                    end
                    if g.labelStored and g.labelStored.Parent then
                        g.labelStored.Position = UDim2.new(sx, 0, sy, 7)
                    end
                    if g.labelCd and g.labelCd.Parent then
                        g.labelCd.Position = UDim2.new(sx, 0, sy, -7)
                    end
                end
                for _, e in pairs(dropFrames) do
                    if e.dot and e.x then
                        local sx, sy = toMap(e.x, e.z)
                        e.dot.Position = UDim2.fromScale(sx, sy)
                        if e.lbl then e.lbl.Position = UDim2.fromScale(sx, sy) end
                    end
                end
                local nd = hudLayer and hudLayer:FindFirstChild("NorthDot")
                if nd then
                    local nx, nz = rotDir(0, -1)
                    local rr = 0.46 * (a.k or 1)
                    nd.Position = UDim2.fromScale(0.5 + nx * rr, 0.5 + nz * rr)
                end
            end

            function updateViewRotation(dt)
                local a = align
                if not a or not a.theta then return end
                local rotating = rotate_map and rotate_map.Enabled
                local target = a.theta
                if rotating then
                    local cam = workspace.CurrentCamera
                    local look = cam and cam.CFrame.LookVector
                    if look then
                        local lx, lz = look.X, look.Z
                        if (lx * lx + lz * lz) > 1e-6 then
                            target = -math.pi * 0.5 - math.atan2(lz, lx)
                        end
                    end
                end
                local cur = a.phi
                if cur == nil then cur = target end
                local diff = ((target - cur + math.pi) % (math.pi * 2)) - math.pi
                local nextphi
                if math.abs(diff) < 0.0015 then
                    nextphi = target
                else
                    local alpha = 1 - math.exp(-TURN_RATE * dt)
                    nextphi = cur + diff * alpha
                end
                local newK = rotating and MAP_K or 1
                local changed = (a.phi ~= nextphi) or (a.k ~= newK)
                a.phi = nextphi
                a.vct = math.cos(nextphi)
                a.vst = math.sin(nextphi)
                a.k = newK
                if changed then layoutWorld() end
            end

            -- ═══════════════════════════════════════════════════
            -- 드롭 / 베드
            -- ═══════════════════════════════════════════════════
            local dropQueued    = false
            local terrainQueued = false
            local bedRescanQueued = false
            local genRefreshQueued = false

            function queueGenRefresh()
                if genRefreshQueued then return end
                genRefreshQueued = true
                task.delay(0.05, function()
                    genRefreshQueued = false
                    if not gui or not gui.Parent then return end
                    if not show_counts.Enabled then return end
                    pcall(refreshGenCounts)
                    pcall(updateGenLabels)
                end)
            end

            function updateDrops(force)
                if not dropLayer or not gui or not gui.Parent then return end
                if not show_resources.Enabled then
                    for k, e in pairs(dropFrames) do
                        if e.dot then pcall(function() e.dot:Destroy() end) end
                        if e.lbl then pcall(function() e.lbl:Destroy() end) end
                        dropFrames[k] = nil
                    end
                    dropSig = ""
                    return
                end
                local folder = workspace:FindFirstChild("ItemDrops")
                if not folder then
                    for k, e in pairs(dropFrames) do
                        if e.dot then pcall(function() e.dot:Destroy() end) end
                        if e.lbl then pcall(function() e.lbl:Destroy() end) end
                        dropFrames[k] = nil
                    end
                    return
                end
                local groups, order = {}, {}
                for _, d in ipairs(folder:GetChildren()) do
                    if d:IsA("BasePart") and d.Position.Y < 50000
                    and (d.Name == "diamond" or d.Name == "emerald") then
                        local key, gx, gz = dropKey(d.Position.X, d.Position.Z, d.Name)
                        if not groups[key] then
                            groups[key] = { name = d.Name, x = gx, z = gz, n = 0, key = key }
                            order[#order + 1] = groups[key]
                        end
                        groups[key].n = groups[key].n + 1
                    end
                end
                local seen = {}
                for i = 1, #order do
                    local gr = order[i]
                    seen[gr.key] = true
                    local sx, sy = toMap(gr.x, gr.z)
                    local color = gr.name == "diamond" and COL_DIA or COL_EME
                    local e = dropFrames[gr.key]
                    if not e then
                        local dot = marker(color, 5, 5, "diamond", nil, dropLayer)
                        e = { dot = dot, n = 0, lbl = nil, x = gr.x, z = gr.z }
                        dropFrames[gr.key] = e
                    end
                    e.x, e.z = gr.x, gr.z
                    e.dot.Position = UDim2.fromScale(sx, sy)
                    if gr.n >= 2 then
                        if not e.lbl then
                            local t = Instance.new("TextLabel")
                            t.AnchorPoint = Vector2.new(0.5, 0.5)
                            t.Size = UDim2.fromOffset(26, 12)
                            t.BackgroundTransparency = 1
                            t.Font = Enum.Font.SourceSansBold
                            t.TextSize = 11
                            t.TextColor3 = Color3.new(1, 1, 1)
                            t.TextStrokeTransparency = 0.4
                            t.ZIndex = 4
                            t.Parent = dropLayer
                            e.lbl = t
                        end
                        e.lbl.Position = UDim2.fromScale(sx, sy)
                        local txt = "x" .. gr.n
                        if e.lbl.Text ~= txt then e.lbl.Text = txt end
                        if not e.lbl.Visible then e.lbl.Visible = true end
                    elseif e.lbl and e.lbl.Visible then
                        e.lbl.Visible = false
                    end
                end
                for k, e in pairs(dropFrames) do
                    if not seen[k] then
                        if e.dot then pcall(function() e.dot:Destroy() end) end
                        if e.lbl then pcall(function() e.lbl:Destroy() end) end
                        dropFrames[k] = nil
                    end
                end
            end

            local function queueDropUpdate()
                if dropQueued then return end
                dropQueued = true
                task.delay(DROP_DEB, function()
                    dropQueued = false
                    if not gui or not gui.Parent then return end
                    updateDrops()
                end)
            end

            local function queueTerrainRefresh()
                if terrainQueued then return end
                terrainQueued = true
                task.delay(0.6, function()
                    terrainQueued = false
                    if not gui or not gui.Parent or not terrainLayer or not root then return end
                    terrainDirty = true
                    if show_terrain.Enabled then refreshTerrain(true) end
                end)
            end

            local function scanBedsNow()
                local beds = {}
                for _, d in ipairs(workspace:GetDescendants()) do
                    if d:IsA("BasePart") and d.Name == "Bed" and d.Parent and d.Parent.Name == "bed" then
                        beds[#beds + 1] = { part = d, pos = d.Position, color = d.Color, look = d.CFrame.LookVector }
                    end
                end
                return beds
            end

            local function teamFromAncestors(part, teamColors)
                local anc = part
                while anc and anc ~= workspace do
                    local n = (anc.Name or ""):lower()
                    for t in pairs(teamColors) do
                        local tn = t.Name:lower()
                        if n == tn or n == tn .. "bed" or n == tn .. "team" then return t end
                    end
                    anc = anc.Parent
                end
                return nil
            end

            local function assignBedTeams(beds, teamColors)
                for _, b in ipairs(beds) do
                    b.team = teamFromAncestors(b.part, teamColors)
                    if not b.team then
                        local best, bestT = 1e9, nil
                        for t, c in pairs(teamColors) do
                            local dc = (c.R - b.color.R)^2 + (c.G - b.color.G)^2 + (c.B - b.color.B)^2
                            if dc < best then best, bestT = dc, t end
                        end
                        b.team = bestT
                    end
                end
            end

            local function queueBedRescan()
                if bedRescanQueued then return end
                bedRescanQueued = true
                task.delay(0.5, function()
                    bedRescanQueued = false
                    if not gui or not gui.Parent or not bedLayer or not align then return end
                    local beds = scanBedsNow()
                    if #beds == 0 then return end
                    assignBedTeams(beds, teamColorsG)
                    bedColorByTeam = {}
                    for _, b in ipairs(beds) do
                        if b.team then bedColorByTeam[b.team] = b.color end
                    end
                    for i = 1, #bedMarks do
                        pcall(function() bedMarks[i].body:Destroy() end)
                    end
                    bedMarks = {}
                    for _, b in ipairs(beds) do
                        local sx, sy = toMap(b.pos.X, b.pos.Z)
                        local rx, rz = rotDir(b.look.X, b.look.Z)
                        local deg = math.deg(math.atan2(rx, -rz))
                        bedMarks[#bedMarks + 1] = {
                            part = b.part,
                            body = bedIcon(b.color, sx, sy, deg),
                            pos  = b.pos,
                            look = b.look,
                        }
                    end
                end)
            end

            function updateBeds()
                local dead = false
                for i = #bedMarks, 1, -1 do
                    local bm = bedMarks[i]
                    local alive = bm.part and bm.part:IsDescendantOf(workspace)
                    if bm.body then bm.body.Visible = alive and show_beds.Enabled end
                    if not alive then
                        dead = true
                        if bm.body then pcall(function() bm.body:Destroy() end) end
                        table.remove(bedMarks, i)
                    end
                end
                if dead then queueBedRescan() end
            end

            -- ═══════════════════════════════════════════════════
            -- 월드 스캔
            -- ═══════════════════════════════════════════════════
            local function scanWorldAsync(job, cb)
                task.spawn(function()
                    local beds = {}
                    local genParts = {}
                    local desc = workspace:GetDescendants()
                    for i = 1, #desc do
                        if job ~= buildGen then return end
                        local d = desc[i]
                        if d:IsA("BasePart") then
                            if d.Name == "Bed" and d.Parent and d.Parent.Name == "bed" then
                                beds[#beds + 1] = { part = d, pos = d.Position, color = d.Color, look = d.CFrame.LookVector }
                            elseif d.Name == "GeneratorAdornee" then
                                genParts[#genParts + 1] = d
                            end
                        end
                        if i % 500 == 0 then task.wait() end
                    end
                    if job ~= buildGen then return end
                    local gs = buildGeneratorList(genParts)
                    if job ~= buildGen then return end
                    cb(beds, gs)
                end)
            end

            -- ═══════════════════════════════════════════════════
            -- 렌더
            -- ═══════════════════════════════════════════════════
            local function on_render()
                if not root or not root.Parent or not align then return end
                local now = os.clock()
                local dt = now - lastClock
                lastClock = now
                if dt < 0 then dt = 0 elseif dt > 0.25 then dt = 0.25 end
                updateViewRotation(dt)

                local absX = math.max(root.AbsoluteSize.X, 1)
                local absY = math.max(root.AbsoluteSize.Y, 1)
                for _, pl in ipairs(Players:GetPlayers()) do
                    local m = pmark[pl]
                    local hrp = nil
                    if show_players.Enabled and pl.Team and pl.Team.Name ~= "Spectators" and pl.Character then
                        local hum = pl.Character:FindFirstChildOfClass("Humanoid")
                        if hum and hum.Health > 0 then
                            hrp = pl.Character:FindFirstChild("HumanoidRootPart")
                        end
                    end
                    if hrp then
                        m = ensureMark(pl)
                        local sx, sy = toMap(hrp.Position.X, hrp.Position.Z)
                        m.ball.Position = UDim2.fromScale(sx, sy)
                        m.ball.Visible = true
                        local v = hrp.AssemblyLinearVelocity
                        local vx, vz = v.X, v.Z
                        local fx, fz
                        if vx * vx + vz * vz < 4 then
                            fx, fz = m.lastFx, m.lastFz
                        else
                            local rfx, rfz = rotDir(vx, vz)
                            local mag = math.sqrt(rfx * rfx + rfz * rfz)
                            if mag > 1e-3 then
                                fx, fz = rfx / mag, rfz / mag
                                m.lastFx, m.lastFz = fx, fz
                            else
                                fx, fz = 0, -1
                            end
                        end
                        local px, py = fx * absX, fz * absY
                        local len = math.sqrt(px * px + py * py)
                        if len > 1e-3 then
                            local target = math.deg(math.atan2(px, -py))
                            local d = ((target - m.rot + 540) % 360) - 180
                            m.rot = m.rot + d * 0.35
                            m.v.Position = UDim2.fromScale(sx + 14 * fx / len, sy + 14 * fz / len)
                            m.v.Rotation = m.rot
                            m.v.Visible = true
                        end
                    elseif m then
                        m.ball.Visible = false
                        m.v.Visible = false
                    end
                end
            end

            -- ═══════════════════════════════════════════════════
            -- GUI
            -- ═══════════════════════════════════════════════════
            local function viewportSize()
                local cam = workspace.CurrentCamera
                return cam and cam.ViewportSize or Vector2.new(1920, 1080)
            end

            local function clampRoot()
                if not root or not root.Parent then return end
                local ap = root.AbsolutePosition
                local as = root.AbsoluteSize
                local vp = viewportSize()
                local nx = math.clamp(ap.X, 0, math.max(0, vp.X - as.X))
                local ny = math.clamp(ap.Y, 0, math.max(0, vp.Y - as.Y))
                if nx ~= ap.X or ny ~= ap.Y then
                    root.Position = UDim2.fromOffset(nx, ny)
                end
            end

            local function buildGui()
                local pg = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
                if not pg then return false end

                gui = Instance.new("ScreenGui")
                gui.Name = "VapeMinimap"
                gui.ResetOnSpawn = false
                gui.DisplayOrder = 50
                gui.IgnoreGuiInset = true
                gui.Parent = pg

                root = Instance.new("Frame")
                root.Size = UDim2.fromOffset(260, 260)
                root.Position = UDim2.new(0.72, 0, 0.12, 0)
                root.BackgroundColor3 = MAIN
                root.BackgroundTransparency = 0.08
                root.BorderSizePixel = 0
                root.Active = true
                root.Parent = gui
                local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(0, 5); rc.Parent = root
                local rs = Instance.new("UIStroke")
                rs.Color = STROKE_COL; rs.Thickness = 1; rs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                rs.Parent = root

                local header = Instance.new("Frame")
                header.Size = UDim2.new(1, 0, 0, 28)
                header.BackgroundColor3 = MAIN_DARK
                header.BorderSizePixel = 0
                header.Active = true
                header.Parent = root
                local hc = Instance.new("UICorner"); hc.CornerRadius = UDim.new(0, 5); hc.Parent = header
                local hfix = Instance.new("Frame")
                hfix.Size = UDim2.new(1, 0, 0, 5)
                hfix.Position = UDim2.new(0, 0, 1, -5)
                hfix.BackgroundColor3 = MAIN_DARK
                hfix.BorderSizePixel = 0
                hfix.Parent = header

                local accentBar = Instance.new("Frame")
                accentBar.Size = UDim2.fromOffset(2, 14)
                accentBar.Position = UDim2.fromOffset(8, 7)
                accentBar.BackgroundColor3 = GUI_ACCENT
                accentBar.BorderSizePixel = 0
                accentBar.Parent = header
                local abc = Instance.new("UICorner"); abc.CornerRadius = UDim.new(1, 0); abc.Parent = accentBar

                local titleLabel = Instance.new("TextLabel")
                titleLabel.Size = UDim2.new(1, -160, 1, 0)
                titleLabel.Position = UDim2.fromOffset(18, 0)
                titleLabel.BackgroundTransparency = 1
                titleLabel.Text = "Minimap"
                titleLabel.TextXAlignment = Enum.TextXAlignment.Left
                titleLabel.TextColor3 = TEXT
                titleLabel.TextSize = 13
                titleLabel.Font = Enum.Font.GothamSemibold
                titleLabel.Parent = header

                local divider = Instance.new("Frame")
                divider.Size = UDim2.new(1, 0, 0, 1)
                divider.Position = UDim2.new(0, 0, 1, -1)
                divider.BackgroundColor3 = STROKE_COL
                divider.BorderSizePixel = 0
                divider.Parent = header

                canvas = Instance.new("Frame")
                canvas.Size = UDim2.new(1, 0, 1, -28)
                canvas.Position = UDim2.fromOffset(0, 28)
                canvas.BackgroundTransparency = 1
                canvas.ClipsDescendants = true
                canvas.Parent = root

                local function makeLayer(z)
                    local f = Instance.new("Frame")
                    f.Size = UDim2.fromScale(1, 1)
                    f.BackgroundTransparency = 1
                    f.ZIndex = z
                    f.Parent = canvas
                    return f
                end

                -- 지형 레이어는 회전/축소 대상이라 중앙 정렬
                terrainLayer = Instance.new("Frame")
                terrainLayer.Name = "Terrain"
                terrainLayer.AnchorPoint = Vector2.new(0.5, 0.5)
                terrainLayer.Position = UDim2.fromScale(0.5, 0.5)
                terrainLayer.Size = UDim2.fromScale(1, 1)
                terrainLayer.BackgroundTransparency = 1
                terrainLayer.ZIndex = 1
                terrainLayer.Parent = canvas

                bedLayer     = makeLayer(2)
                genLayer     = makeLayer(3)
                dropLayer    = makeLayer(4)
                hudLayer     = makeLayer(10)

                local northDot = Instance.new("Frame")
                northDot.Name = "NorthDot"
                northDot.AnchorPoint = Vector2.new(0.5, 0.5)
                northDot.Size = UDim2.fromOffset(4, 4)
                northDot.BackgroundColor3 = GUI_ACCENT
                northDot.BorderSizePixel = 0
                northDot.ZIndex = 8
                northDot.Parent = hudLayer
                local ndc = Instance.new("UICorner"); ndc.CornerRadius = UDim.new(1, 0); ndc.Parent = northDot

                headerBtnList = {}
                local function makeHeaderToggle(offsetRight, label, ref)
                    local btn = Instance.new("TextButton")
                    btn.Size = UDim2.fromOffset(20, 20)
                    btn.Position = UDim2.new(1, offsetRight, 0, 4)
                    btn.BackgroundColor3 = MAIN_LIGHT
                    btn.BackgroundTransparency = 0.5
                    btn.BorderSizePixel = 0
                    btn.Text = label
                    btn.TextColor3 = ref.Enabled and GUI_ACCENT or TEXT_DIM
                    btn.TextSize = 9
                    btn.Font = Enum.Font.GothamBold
                    btn.AutoButtonColor = false
                    btn.ZIndex = 6
                    btn.Parent = header
                    local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 3); bc.Parent = btn
                    btn.MouseEnter:Connect(function()
                        btn.BackgroundTransparency = 0.2
                        if not ref.Enabled then btn.TextColor3 = TEXT end
                    end)
                    btn.MouseLeave:Connect(function()
                        btn.BackgroundTransparency = 0.5
                        btn.TextColor3 = ref.Enabled and GUI_ACCENT or TEXT_DIM
                    end)
                    btn.MouseButton1Click:Connect(function()
                        ref.Enabled = not ref.Enabled
                        if type(ref.Function) == "function" then
                            pcall(ref.Function)
                        end
                        syncHeaderButtons()
                    end)
                    headerBtnList[#headerBtnList + 1] = { btn = btn, ref = ref }
                    return btn
                end

                makeHeaderToggle(-26,  "T", show_terrain)
                makeHeaderToggle(-50,  "B", show_beds)
                makeHeaderToggle(-74,  "R", show_resources)
                makeHeaderToggle(-98,  "P", show_players)
                makeHeaderToggle(-122, "C", show_counts)

                local edgeHandles = {}
                local function makeHandle(edge, size, pos)
                    local b = Instance.new("TextButton")
                    b.Size = size; b.Position = pos
                    b.BackgroundTransparency = 1; b.BorderSizePixel = 0
                    b.Text = ""; b.AutoButtonColor = false; b.ZIndex = 20
                    b.Parent = root
                    edgeHandles[edge] = b
                end
                makeHandle("l",  UDim2.new(0, 6, 1, 0),   UDim2.new(0, 0, 0, 0))
                makeHandle("r",  UDim2.new(0, 6, 1, 0),   UDim2.new(1, -6, 0, 0))
                makeHandle("t",  UDim2.new(1, 0, 0, 6),   UDim2.new(0, 0, 0, 0))
                makeHandle("b",  UDim2.new(1, 0, 0, 6),   UDim2.new(0, 0, 1, -6))
                makeHandle("tl", UDim2.new(0, 10, 0, 10), UDim2.new(0, 0, 0, 0))
                makeHandle("tr", UDim2.new(0, 10, 0, 10), UDim2.new(1, -10, 0, 0))
                makeHandle("bl", UDim2.new(0, 10, 0, 10), UDim2.new(0, 0, 1, -10))
                makeHandle("br", UDim2.new(0, 10, 0, 10), UDim2.new(1, -10, 1, -10))

                local grip = Instance.new("TextButton")
                grip.Size = UDim2.fromOffset(14, 14)
                grip.Position = UDim2.new(1, -16, 1, -16)
                grip.BackgroundTransparency = 1; grip.BorderSizePixel = 0
                grip.Text = ""; grip.AutoButtonColor = false; grip.ZIndex = 21
                grip.Parent = root
                for dx = 0, 1 do
                    for dy = 0, 1 do
                        local dot = Instance.new("Frame")
                        dot.Size = UDim2.fromOffset(2, 2)
                        dot.Position = UDim2.fromOffset(3 + dx * 5, 3 + dy * 5)
                        dot.BackgroundColor3 = TEXT_DIM
                        dot.BorderSizePixel = 0; dot.ZIndex = 21
                        local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(1, 0); dc.Parent = dot
                        dot.Parent = grip
                    end
                end

                local dragging = false
                local dragStart, dragPos
                local resizeEdge = nil
                local rsStart, rsAbs, rsSize

                local function beginResize(edge, inputPos)
                    dragging = false
                    resizeEdge = edge
                    rsStart = inputPos
                    rsAbs = root.AbsolutePosition
                    rsSize = root.AbsoluteSize
                end

                local function isOverHeaderButton(pos)
                    for i = 1, #headerBtnList do
                        local b = headerBtnList[i].btn
                        if b and b.Parent then
                            local ap, as = b.AbsolutePosition, b.AbsoluteSize
                            if pos.X >= ap.X and pos.X <= ap.X + as.X
                            and pos.Y >= ap.Y and pos.Y <= ap.Y + as.Y then
                                return true
                            end
                        end
                    end
                    return false
                end

                conns[#conns + 1] = header.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.Touch then
                        if isOverHeaderButton(input.Position) then return end
                        resizeEdge = nil
                        dragging, dragStart, dragPos = true, input.Position, root.Position
                    end
                end)

                for edge, b in pairs(edgeHandles) do
                    conns[#conns + 1] = b.InputBegan:Connect(function(input)
                        if input.UserInputType == Enum.UserInputType.MouseButton1
                        or input.UserInputType == Enum.UserInputType.Touch then
                            beginResize(edge, input.Position)
                        end
                    end)
                end

                conns[#conns + 1] = grip.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.Touch then
                        beginResize("br", input.Position)
                    end
                end)

                conns[#conns + 1] = UserInputService.InputChanged:Connect(function(input)
                    if input.UserInputType ~= Enum.UserInputType.MouseMovement
                    and input.UserInputType ~= Enum.UserInputType.Touch then return end
                    if dragging then
                        local de = input.Position - dragStart
                        root.Position = UDim2.new(
                            dragPos.X.Scale, dragPos.X.Offset + de.X,
                            dragPos.Y.Scale, dragPos.Y.Offset + de.Y)
                        clampRoot()
                    end
                    if resizeEdge then
                        local dx = input.Position.X - rsStart.X
                        local dy = input.Position.Y - rsStart.Y
                        local w, h = rsSize.X, rsSize.Y
                        local x, y = rsAbs.X, rsAbs.Y
                        local e = resizeEdge
                        if e:find("r") then w = rsSize.X + dx end
                        if e:find("l") then w = rsSize.X - dx; x = rsAbs.X + dx end
                        if e:find("b") then h = rsSize.Y + dy end
                        if e:find("t") then h = rsSize.Y - dy; y = rsAbs.Y + dy end
                        if w < MIN_SIZE then if e:find("l") then x = x - (MIN_SIZE - w) end w = MIN_SIZE end
                        if h < MIN_SIZE then if e:find("t") then y = y - (MIN_SIZE - h) end h = MIN_SIZE end
                        root.Position = UDim2.fromOffset(x, y)
                        root.Size = UDim2.fromOffset(w, h)
                        clampRoot()
                    end
                end)

                conns[#conns + 1] = UserInputService.InputEnded:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.Touch then
                        dragging = false
                        resizeEdge = nil
                    end
                end)

                syncHeaderButtons()
                return true
            end

            -- ═══════════════════════════════════════════════════
            -- 폴더 훅
            -- ═══════════════════════════════════════════════════
            local function hookDropFolder(folder)
                if not folder or currentDropFolder == folder then return end
                currentDropFolder = folder
                conns[#conns + 1] = folder.ChildAdded:Connect(queueDropUpdate)
                conns[#conns + 1] = folder.ChildRemoved:Connect(queueDropUpdate)
                queueDropUpdate()
            end

            local function hookBlocksFolder(folder)
                if not folder or currentBlocksFolder == folder then return end
                currentBlocksFolder = folder
                conns[#conns + 1] = folder.ChildAdded:Connect(queueTerrainRefresh)
                conns[#conns + 1] = folder.ChildRemoved:Connect(queueTerrainRefresh)
                queueTerrainRefresh()
            end

            -- ═══════════════════════════════════════════════════
            -- teardown
            -- ═══════════════════════════════════════════════════
            local function teardown()
                buildGen = buildGen + 1
                for i = 1, #conns do pcall(function() conns[i]:Disconnect() end) end
                table.clear(conns)
                if gui then pcall(function() gui:Destroy() end) end
                gui, root, canvas = nil, nil, nil
                terrainLayer, bedLayer, genLayer, dropLayer, hudLayer = nil, nil, nil, nil, nil
                table.clear(pmark); table.clear(bedMarks)
                table.clear(dropFrames); table.clear(terrainFrames); table.clear(cellY)
                pmark, bedMarks, dropFrames, terrainFrames = {}, {}, {}, {}
                dropSig = ""
                terrainDirty = true
                terrainBusy = false
                dropQueued = false
                terrainQueued = false
                bedRescanQueued = false
                genRefreshQueued = false
                headerBtnList = {}
                currentDropFolder = nil
                currentBlocksFolder = nil
            end

            -- ═══════════════════════════════════════════════════
            -- build
            -- ═══════════════════════════════════════════════════
            local function build(isRetry)
                teardown()
                if not isRetry then retries = 0 end
                lastClock = os.clock()
                local job = buildGen

                scanWorldAsync(job, function(beds, gs)
                    if job ~= buildGen then return end

                    if #beds == 0 then
                        if retries < MAX_RETRIES then
                            retries = retries + 1
                            warn(("[Minimap] no beds found - retry %d/%d in 3s"):format(retries, MAX_RETRIES))
                            task.delay(3, function()
                                if job ~= buildGen then return end
                                build(true)
                            end)
                        else
                            warn("[Minimap] no beds found after retries - toggle again after match starts")
                        end
                        return
                    end

                    retries = 0
                    gens = gs

                    local teamColors = {}
                    local teamCount = 0
                    for _, t in ipairs(Teams:GetTeams()) do
                        pcall(function() teamColors[t] = t.TeamColor.Color end)
                        teamCount = teamCount + 1
                    end
                    teamColorsG = teamColors
                    rebuildTeamColorMap()
                    assignBedTeams(beds, teamColors)

                    local myTeam = Players.LocalPlayer.Team
                    local myBed = nil
                    bedColorByTeam = {}
                    for _, b in ipairs(beds) do
                        if b.team then bedColorByTeam[b.team] = b.color end
                        if myTeam and b.team == myTeam then myBed = b end
                    end

                    local minx, maxx, minz, maxz = 1e9, -1e9, 1e9, -1e9
                    for _, b in ipairs(beds) do
                        minx, maxx = math.min(minx, b.pos.X), math.max(maxx, b.pos.X)
                        minz, maxz = math.min(minz, b.pos.Z), math.max(maxz, b.pos.Z)
                    end
                    for _, g in ipairs(gens) do
                        minx, maxx = math.min(minx, g.pos.X), math.max(maxx, g.pos.X)
                        minz, maxz = math.min(minz, g.pos.Z), math.max(maxz, g.pos.Z)
                    end
                    local cx, cz = (minx + maxx) / 2, (minz + maxz) / 2

                    local theta
                    if myBed then
                        theta = math.atan2(myBed.pos.X - cx, myBed.pos.Z - cz)
                        saveAlign({ job = game.JobId, theta = theta, cx = cx, cz = cz })
                    else
                        local c = loadAlign()
                        if c then
                            theta, cx, cz = c.theta, c.cx, c.cz
                            warn("[Minimap] our bed destroyed - using cached alignment")
                        else
                            theta = 0
                            warn("[Minimap] cannot find our bed - north-up mode (re-toggle at match start)")
                        end
                    end
                    if not theta then theta = 0 end

                    align = {
                        theta = theta,
                        ct = math.cos(theta), st = math.sin(theta),
                        cx = cx, cz = cz, span = 1,
                        phi = nil,
                        vct = math.cos(theta), vst = math.sin(theta),
                        k = 1,
                    }

                    local a = align
                    local function acc(x, z)
                        local rx, rz = x - cx, z - cz
                        local ex = math.max(math.abs(rx * a.ct - rz * a.st), math.abs(rx * a.st + rz * a.ct))
                        if ex > a.span then a.span = ex end
                    end
                    for _, b in ipairs(beds) do acc(b.pos.X, b.pos.Z) end
                    for _, g in ipairs(gens) do acc(g.pos.X, g.pos.Z) end
                    a.span = a.span + 20

                    inferGenKindsFallback(gens, teamCount)
                    refreshGenCounts()
                    for i = 1, #gens do
                        gens[i].countdown = getGenCountdown(gens[i])
                    end

                    if job ~= buildGen then return end
                    if not buildGui() then return end

                    -- 뷰 회전 즉시 확정 (첫 프레임 튐 방지)
                    updateViewRotation(0.016)

                    drawGenIcons()
                    for _, b in ipairs(beds) do
                        local sx, sy = toMap(b.pos.X, b.pos.Z)
                        local rx, rz = rotDir(b.look.X, b.look.Z)
                        local deg = math.deg(math.atan2(rx, -rz))
                        bedMarks[#bedMarks + 1] = {
                            part = b.part,
                            body = bedIcon(b.color, sx, sy, deg),
                            pos  = b.pos,
                            look = b.look,
                        }
                    end
                    updateBeds()
                    updateDrops(true)
                    layoutWorld()

                    task.defer(function()
                        if job ~= buildGen then return end
                        refreshTerrain(true)
                    end)

                    hookDropFolder(workspace:FindFirstChild("ItemDrops"))
                    hookBlocksFolder(workspace:FindFirstChild("Blocks"))

                    conns[#conns + 1] = workspace.ChildAdded:Connect(function(ch)
                        if job ~= buildGen then return end
                        if ch.Name == "ItemDrops" then hookDropFolder(ch) end
                        if ch.Name == "Blocks" then hookBlocksFolder(ch) end
                    end)

                    conns[#conns + 1] = workspace.DescendantAdded:Connect(function(inst)
                        if job ~= buildGen then return end
                        if inst:IsA("BasePart") and inst.Name == "Bed" then
                            queueBedRescan()
                        end
                    end)

                    conns[#conns + 1] = Players.PlayerRemoving:Connect(function(pl)
                        local m = pmark[pl]
                        if m then
                            pmark[pl] = nil
                            pcall(function() m.ball:Destroy() end)
                            pcall(function() m.v:Destroy() end)
                        end
                    end)

                    -- 드롭 태그 신호 → 즉시 카운트 갱신
                    pcall(function()
                        conns[#conns + 1] = CollectionService:GetInstanceAddedSignal("ItemDrop"):Connect(queueGenRefresh)
                        conns[#conns + 1] = CollectionService:GetInstanceRemovedSignal("ItemDrop"):Connect(queueGenRefresh)
                    end)

                    if Profiler and Profiler.measure then
                        conns[#conns + 1] = RunService.Heartbeat:Connect(function()
                            if job ~= buildGen then return end
                            Profiler:measure("module.Minimap.render", on_render)
                        end)
                    else
                        conns[#conns + 1] = RunService.Heartbeat:Connect(function()
                            if job ~= buildGen then return end
                            on_render()
                        end)
                    end

                    task.spawn(function()
                        while job == buildGen and gui and gui.Parent do
                            task.wait(1)
                            if job ~= buildGen then break end
                            pcall(updateBeds)
                            for pl, m in pairs(pmark) do
                                pcall(function() m.ball.BackgroundColor3 = colorFor(pl) end)
                            end
                        end
                    end)

                    task.spawn(function()
                        while job == buildGen and gui and gui.Parent do
                            task.wait(COUNT_HZ)
                            if job ~= buildGen then break end
                            if show_counts.Enabled then
                                pcall(refreshGenCounts)
                                for i = 1, #gens do
                                    gens[i].countdown = getGenCountdown(gens[i])
                                end
                                pcall(updateGenLabels)
                            end
                        end
                    end)
                end)
            end

            return function(enabled: boolean)
                if enabled then build() else teardown() end
            end
        end
    end)()

    return module_minimap
end
