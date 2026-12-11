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
            local optPlayers = handle:CreateToggle({
                Name = "Show players",
                Default = true,
                Tooltip = "Draw every player on the map",
            })
            local optRotate = handle:CreateToggle({
                Name = "Rotate with player",
                Default = true,
                Tooltip = "Keep the direction you are looking at the top of the map",
            })
            local optRes = handle:CreateToggle({
                Name = "Show resources",
                Default = true,
                Tooltip = "Draw diamond and emerald drops",
            })
            local optBeds = handle:CreateToggle({
                Name = "Show beds",
                Default = true,
                Tooltip = "Draw team beds",
            })
            local optTerr = handle:CreateToggle({
                Name = "Show terrain",
                Default = true,
                Tooltip = "Draw a faint outline of the map terrain",
            })
            local optCounts = handle:CreateToggle({
                Name = "Show gen counts",
                Default = true,
                Tooltip = "Show resource stacks and generator timers",
            })

            local teardown

            return function(enabled: boolean)
                if teardown then
                    pcall(teardown)
                    teardown = nil
                end
                if not enabled then return end

                ---------------------------------------------------------------
                -- services
                ---------------------------------------------------------------
                local RunService        = game:GetService("RunService")
                local Players           = game:GetService("Players")
                local CollectionService = game:GetService("CollectionService")
                local UserInputService  = game:GetService("UserInputService")

                local lp = Players.LocalPlayer

                ---------------------------------------------------------------
                -- constants
                ---------------------------------------------------------------
                local ROOT_SIZE   = 338
                local MIN_SIZE    = 180
                local HEADER_H    = 22

                local MAP_K       = 1 / math.sqrt(2)
                local TAU         = math.pi * 2
                local TURN_RATE   = 9
                local TURN_CAP    = math.rad(540)
                local K_RATE      = 10

                local COUNT_HZ    = 0.25
                local DROP_DEB    = 0.06
                local MAX_RETRIES = 3

                local DROP_CELL   = 4
                local GEN_SIDE    = 17
                local DROP_SIDE   = 6
                local BED_W       = 20
                local BED_H       = 27
                local CH_ME       = 20
                local CH_OTHER    = 14

                local ISLAND_R    = 40
                local ISLAND_N    = 128
                local TINT_TRANS  = 0.80
                local GRID_N      = 64

                ---------------------------------------------------------------
                -- colors
                ---------------------------------------------------------------
                local MAIN       = Color3.fromRGB(26, 25, 26)
                local MAIN_DARK  = Color3.fromRGB(18, 17, 18)
                local TEXT       = Color3.fromRGB(200, 200, 200)
                local TEXT_DIM   = Color3.fromRGB(140, 140, 140)
                local STROKE_COL = Color3.fromRGB(55, 54, 55)
                local COL_DIA    = Color3.fromRGB(105, 200, 255)
                local COL_EME    = Color3.fromRGB(75, 235, 145)
                local COL_UNK    = Color3.fromRGB(150, 150, 150)
                local COL_CD     = Color3.fromRGB(255, 214, 110)
                local PILL_BG    = Color3.fromRGB(8, 8, 10)
                local TERR_A     = Color3.fromRGB(30, 32, 38)
                local TERR_B     = Color3.fromRGB(45, 48, 56)
                local TERR_C     = Color3.fromRGB(60, 64, 74)

                local TEAM_COL = {
                    blue   = Color3.fromRGB(73, 180, 242),
                    orange = Color3.fromRGB(242, 142, 41),
                    pink   = Color3.fromRGB(255, 85, 255),
                    yellow = Color3.fromRGB(255, 255, 85),
                    red    = Color3.fromRGB(255, 80, 80),
                    green  = Color3.fromRGB(85, 220, 100),
                    aqua   = Color3.fromRGB(85, 220, 220),
                }

                ---------------------------------------------------------------
                -- math helpers
                ---------------------------------------------------------------
                local function darken(c, f)
                    return Color3.new(c.R * f, c.G * f, c.B * f)
                end

                local function deepen(c)
                    local h, s, v = c:ToHSV()
                    return Color3.fromHSV(h, math.min(1, s * 1.2 + 0.15), math.max(0.16, v * 0.58))
                end

                local function wrapPi(a)
                    a = a % TAU
                    if a > math.pi then a = a - TAU end
                    return a
                end

                local function matchTeamColor(c)
                    if typeof(c) ~= "Color3" then return nil end
                    local r, g, b = c.R * 255, c.G * 255, c.B * 255
                    for _, tc in pairs(TEAM_COL) do
                        if math.abs(r - tc.R * 255) <= 6
                            and math.abs(g - tc.G * 255) <= 6
                            and math.abs(b - tc.B * 255) <= 6 then
                            return tc
                        end
                    end
                    return nil
                end

                ---------------------------------------------------------------
                -- bed helpers
                ---------------------------------------------------------------
                local function normalizeBed(b)
                    if b:IsA("BasePart") then return b end
                    if b:IsA("Model") then
                        return b.PrimaryPart
                            or b:FindFirstChild("Head")
                            or b:FindFirstChildWhichIsA("BasePart", true)
                    end
                    return nil
                end

                local function bedTeamColor(b, part)
                    local team = nil
                    local ok1, t1 = pcall(function() return b:GetAttribute("Team") end)
                    if ok1 and t1 ~= nil then team = t1 end
                    if team == nil then
                        local ok2, t2 = pcall(function() return part:GetAttribute("Team") end)
                        if ok2 and t2 ~= nil then team = t2 end
                    end
                    if team ~= nil then
                        local key = tostring(team):lower()
                        if TEAM_COL[key] then return TEAM_COL[key] end
                    end
                    local nm = tostring(b.Name):lower()
                    for key, col in pairs(TEAM_COL) do
                        if nm:find(key, 1, true) then return col end
                    end
                    return matchTeamColor(part.Color) or COL_UNK
                end

                ---------------------------------------------------------------
                -- rotation state  (★ 휙휙 수정의 핵심부)
                ---------------------------------------------------------------
                local phi     = 0   -- raw camera angle
                local theta   = 0   -- smoothed map angle
                local rot     = 0   -- applied angle
                local kmap    = 1   -- 1 or MAP_K
                local sc      = 1   -- pixels per stud

                local worldCX, worldCZ, worldR = 336, 336, 260

                local function toMap(x, z)
                    local dx = (x - worldCX) * sc
                    local dz = (z - worldCZ) * sc
                    local c, s = math.cos(rot), math.sin(rot)
                    return dx * c - dz * s, dx * s + dz * c
                end

                local function rotDir(x, z)
                    local c, s = math.cos(rot), math.sin(rot)
                    return x * c - z * s, x * s + z * c
                end

                ---------------------------------------------------------------
                -- world view (map centre + radius from beds)
                ---------------------------------------------------------------
                local function computeWorldView()
                    for _ = 1, MAX_RETRIES do
                        local ok, cx, cz, r = pcall(function()
                            local beds = CollectionService:GetTagged("bed")
                            local sx, sz, n = 0, 0, 0
                            local pts = {}
                            for _, b in ipairs(beds) do
                                local p = normalizeBed(b)
                                if p then
                                    pts[#pts + 1] = p.Position
                                    sx = sx + p.Position.X
                                    sz = sz + p.Position.Z
                                    n = n + 1
                                end
                            end
                            if n == 0 then return nil end
                            local cx2, cz2 = sx / n, sz / n
                            local maxd = 0
                            for _, p in ipairs(pts) do
                                local dx, dz = p.X - cx2, p.Z - cz2
                                local d = math.sqrt(dx * dx + dz * dz)
                                if d > maxd then maxd = d end
                            end
                            return cx2, cz2, math.max(180, maxd * 1.26)
                        end)
                        if ok and cx then
                            worldCX, worldCZ, worldR = cx, cz, r
                            return
                        end
                        task.wait(0.5)
                    end
                end

                computeWorldView()

                ---------------------------------------------------------------
                -- gui
                ---------------------------------------------------------------
                local gui = Instance.new("ScreenGui")
                gui.Name = "h4_minimap"
                gui.ResetOnSpawn = false
                gui.IgnoreGuiInset = true
                gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
                gui.DisplayOrder = 5

                local okCore = pcall(function()
                    gui.Parent = game:GetService("CoreGui")
                end)
                if not okCore or not gui.Parent then
                    gui.Parent = lp:WaitForChild("PlayerGui")
                end

                local root = Instance.new("Frame")
                root.Name = "Minimap"
                root.Size = UDim2.fromOffset(ROOT_SIZE, ROOT_SIZE + HEADER_H)
                root.Position = UDim2.new(1, -(ROOT_SIZE + 16), 0.5, -(ROOT_SIZE + HEADER_H) * 0.5)
                root.BackgroundColor3 = MAIN
                root.BorderSizePixel = 0
                root.ClipsDescendants = true
                root.Active = true
                root.Parent = gui

                local rootCorner = Instance.new("UICorner")
                rootCorner.CornerRadius = UDim.new(0, 6)
                rootCorner.Parent = root

                local rootStroke = Instance.new("UIStroke")
                rootStroke.Color = STROKE_COL
                rootStroke.Thickness = 1
                rootStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                rootStroke.Parent = root

                local header = Instance.new("Frame")
                header.Name = "Header"
                header.Size = UDim2.new(1, 0, 0, HEADER_H)
                header.BackgroundColor3 = MAIN_DARK
                header.BorderSizePixel = 0
                header.ZIndex = 20
                header.Parent = root

                local headerLine = Instance.new("Frame")
                headerLine.Size = UDim2.new(1, 0, 0, 1)
                headerLine.Position = UDim2.new(0, 0, 1, -1)
                headerLine.BackgroundColor3 = STROKE_COL
                headerLine.BorderSizePixel = 0
                headerLine.ZIndex = 21
                headerLine.Parent = header

                local title = Instance.new("TextLabel")
                title.Size = UDim2.new(1, -16, 1, 0)
                title.Position = UDim2.new(0, 10, 0, 0)
                title.BackgroundTransparency = 1
                title.Font = Enum.Font.GothamBold
                title.TextSize = 11
                title.TextColor3 = TEXT_DIM
                title.TextXAlignment = Enum.TextXAlignment.Left
                title.Text = "MINIMAP"
                title.ZIndex = 22
                title.Parent = header

                local canvas = Instance.new("Frame")
                canvas.Name = "Canvas"
                canvas.Size = UDim2.new(1, 0, 1, -HEADER_H)
                canvas.Position = UDim2.new(0, 0, 0, HEADER_H)
                canvas.BackgroundColor3 = MAIN_DARK
                canvas.BorderSizePixel = 0
                canvas.ClipsDescendants = true
                canvas.ZIndex = 1
                canvas.Parent = root

                local canvasCorner = Instance.new("UICorner")
                canvasCorner.CornerRadius = UDim.new(0, 5)
                canvasCorner.Parent = canvas

                local function makeLayer(name, z)
                    local f = Instance.new("Frame")
                    f.Name = name
                    f.AnchorPoint = Vector2.new(0.5, 0.5)
                    f.Position = UDim2.fromScale(0.5, 0.5)
                    f.Size = UDim2.fromScale(1, 1)
                    f.BackgroundTransparency = 1
                    f.BorderSizePixel = 0
                    f.ClipsDescendants = false
                    f.ZIndex = z
                    f.Parent = canvas
                    return f
                end

                local terrainLayer = makeLayer("Terrain", 1)
                local baseLayer    = makeLayer("Base", 2)
                local bedLayer     = makeLayer("Beds", 3)
                local genLayer     = makeLayer("Gens", 4)
                local dropLayer    = makeLayer("Drops", 5)
                local hudLayer     = makeLayer("Hud", 10)

                ---------------------------------------------------------------
                -- layer transforms
                ---------------------------------------------------------------
                local function applyView(layer)
                    if not layer or not layer.Parent then return end
                    local cs = canvas.AbsoluteSize
                    local s = math.min(cs.X, cs.Y)
                    if s < 1 then s = 1 end
                    layer.AnchorPoint = Vector2.new(0.5, 0.5)
                    layer.Position = UDim2.fromScale(0.5, 0.5)
                    layer.Size = UDim2.fromOffset(s * kmap, s * kmap)
                    layer.Rotation = math.deg(rot)
                end

                local function applyTerrainView()
                    applyView(terrainLayer)
                end

                local function applyBaseView()
                    applyView(baseLayer)
                end

                ---------------------------------------------------------------
                -- icon builders
                ---------------------------------------------------------------
                local function shapeRhombus(kind, color, side, parent)
                    local holder = Instance.new("Frame")
                    holder.Name = "Rhombus"
                    holder.AnchorPoint = Vector2.new(0.5, 0.5)
                    holder.BackgroundTransparency = 1
                    holder.BorderSizePixel = 0
                    holder.Parent = parent

                    if kind == "emerald" then
                        holder.Size = UDim2.fromOffset(side, side * 0.68)
                        holder.ClipsDescendants = true
                    else
                        holder.Size = UDim2.fromOffset(side, side)
                        holder.ClipsDescendants = false
                    end

                    local q = side / math.sqrt(2)

                    local inner = Instance.new("Frame")
                    inner.AnchorPoint = Vector2.new(0.5, 0.5)
                    inner.Position = UDim2.fromScale(0.5, 0.5)
                    inner.Size = UDim2.fromOffset(q, q)
                    inner.BackgroundColor3 = color
                    inner.BorderSizePixel = 0
                    inner.Rotation = 45
                    inner.Parent = holder

                    local c = Instance.new("UICorner")
                    c.CornerRadius = UDim.new(0, 1)
                    c.Parent = inner

                    return holder
                end

                local function genIcon(color, sx, sy)
                    local holder = Instance.new("Frame")
                    holder.Name = "GenIcon"
                    holder.AnchorPoint = Vector2.new(0.5, 0.5)
                    holder.Size = UDim2.fromOffset(sx, sy)
                    holder.BackgroundTransparency = 1
                    holder.ZIndex = 4
                    holder.Parent = genLayer

                    local glow = Instance.new("Frame")
                    glow.Name = "Glow"
                    glow.AnchorPoint = Vector2.new(0.5, 0.5)
                    glow.Position = UDim2.fromScale(0.5, 0.5)
                    glow.Size = UDim2.fromScale(1.7, 1.7)
                    glow.BackgroundColor3 = color
                    glow.BackgroundTransparency = 0.78
                    glow.BorderSizePixel = 0
                    glow.Rotation = 45
                    glow.ZIndex = 4
                    glow.Parent = holder

                    local glowCorner = Instance.new("UICorner")
                    glowCorner.CornerRadius = UDim.new(0, 3)
                    glowCorner.Parent = glow

                    local dia = Instance.new("Frame")
                    dia.Name = "Dia"
                    dia.AnchorPoint = Vector2.new(0.5, 0.5)
                    dia.Position = UDim2.fromScale(0.5, 0.5)
                    dia.Size = UDim2.fromScale(0.72, 0.72)
                    dia.BackgroundColor3 = color
                    dia.BorderSizePixel = 0
                    dia.Rotation = 45
                    dia.ZIndex = 5
                    dia.Parent = holder

                    local diaCorner = Instance.new("UICorner")
                    diaCorner.CornerRadius = UDim.new(0, 2)
                    diaCorner.Parent = dia

                    local inner = Instance.new("Frame")
                    inner.Name = "Inner"
                    inner.AnchorPoint = Vector2.new(0.5, 0.5)
                    inner.Position = UDim2.fromScale(0.5, 0.5)
                    inner.Size = UDim2.fromScale(0.52, 0.52)
                    inner.BackgroundTransparency = 1
                    inner.BorderSizePixel = 0
                    inner.Rotation = 45
                    inner.ZIndex = 6
                    inner.Parent = holder

                    local innerStroke = Instance.new("UIStroke")
                    innerStroke.Color = Color3.fromRGB(255, 255, 255)
                    innerStroke.Thickness = 1
                    innerStroke.Transparency = 0.25
                    innerStroke.Parent = inner

                    local innerCorner = Instance.new("UICorner")
                    innerCorner.CornerRadius = UDim.new(0, 1)
                    innerCorner.Parent = inner

                    return holder
                end

                local function badge(textColor, w, h, ts, zIndex, parent)
                    local f = Instance.new("Frame")
                    f.Name = "Badge"
                    f.AnchorPoint = Vector2.new(0.5, 0.5)
                    f.Size = UDim2.fromOffset(w, h)
                    f.BackgroundColor3 = PILL_BG
                    f.BackgroundTransparency = 0.05
                    f.BorderSizePixel = 0
                    f.ZIndex = zIndex
                    f.Parent = parent

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(1, 0)
                    corner.Parent = f

                    local stroke = Instance.new("UIStroke")
                    stroke.Color = textColor
                    stroke.Thickness = 1.5
                    stroke.Transparency = 0.1
                    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    stroke.Parent = f

                    local lbl = Instance.new("TextLabel")
                    lbl.Size = UDim2.fromScale(1, 1)
                    lbl.BackgroundTransparency = 1
                    lbl.Font = Enum.Font.GothamBlack
                    lbl.TextSize = ts
                    lbl.TextColor3 = textColor
                    lbl.Text = ""
                    lbl.ZIndex = zIndex + 1
                    lbl.Parent = f

                    return f, lbl
                end

                local function bedIcon(color, sx, sy, deg)
                    local holder = Instance.new("Frame")
                    holder.Name = "BedIcon"
                    holder.AnchorPoint = Vector2.new(0.5, 0.5)
                    holder.Size = UDim2.fromOffset(sx, sy)
                    holder.BackgroundTransparency = 1
                    holder.BorderSizePixel = 0
                    holder.Rotation = deg
                    holder.ZIndex = 3
                    holder.Parent = bedLayer

                    local function part(name, px, py, w, h, col, rad)
                        local f = Instance.new("Frame")
                        f.Name = name
                        f.AnchorPoint = Vector2.new(0, 0)
                        f.Position = UDim2.fromScale(px, py)
                        f.Size = UDim2.fromScale(w, h)
                        f.BackgroundColor3 = col
                        f.BorderSizePixel = 0
                        f.ZIndex = 3
                        f.Parent = holder
                        if rad and rad > 0 then
                            local c = Instance.new("UICorner")
                            c.CornerRadius = UDim.new(0, rad)
                            c.Parent = f
                        end
                        return f
                    end

                    part("Head", 0, 0, 1, 0.20, darken(color, 0.52), 2)
                    part("Pillow", 0.13, 0.24, 0.74, 0.22, Color3.fromRGB(240, 240, 240), 2)
                    part("Blanket", 0, 0.50, 1, 0.50, darken(color, 0.80), 2)
                    part("Fold", 0, 0.50, 1, 0.045, Color3.fromRGB(245, 245, 245), 0)

                    return holder
                end

                ---------------------------------------------------------------
                -- terrain
                ---------------------------------------------------------------
                local buildGen = 0

                local function getWorldRoot()
                    local map = workspace:FindFirstChild("Map")
                    if not map then return nil end
                    local worlds = map:FindFirstChild("Worlds")
                    if not worlds then return nil end
                    local w = worlds:GetChildren()[1]
                    return w
                end

                local function rebuildTerrain()
                    buildGen = buildGen + 1
                    local job = buildGen

                    if terrainLayer then terrainLayer:ClearAllChildren() end
                    if not optTerr.Enabled then return end

                    local wroot = getWorldRoot()
                    if not wroot then return end

                    local N  = GRID_N
                    local cw = (2 * worldR) / N
                    local x0 = worldCX - worldR
                    local z0 = worldCZ - worldR

                    local cells = table.create(N * N, -math.huge)

                    local okScan = pcall(function()
                        local parts = wroot:GetDescendants()
                        for i = 1, #parts do
                            local p = parts[i]
                            if p:IsA("BasePart") and p.Transparency < 0.95 then
                                local sz = p.Size
                                if sz.X >= 1 and sz.Z >= 1 and sz.X <= 400 and sz.Z <= 400 then
                                    local cf = p.CFrame
                                    local minX, maxX = math.huge, -math.huge
                                    local minZ, maxZ = math.huge, -math.huge
                                    for _, ax in ipairs({ -0.5, 0.5 }) do
                                        for _, az in ipairs({ -0.5, 0.5 }) do
                                            local v = cf * Vector3.new(ax * sz.X, 0, az * sz.Z)
                                            if v.X < minX then minX = v.X end
                                            if v.X > maxX then maxX = v.X end
                                            if v.Z < minZ then minZ = v.Z end
                                            if v.Z > maxZ then maxZ = v.Z end
                                        end
                                    end

                                    local top = cf.Position.Y + sz.Y * 0.5
                                    local i0 = math.max(1, math.floor((minX - x0) / cw) + 1)
                                    local i1 = math.min(N, math.floor((maxX - x0) / cw) + 1)
                                    local k0 = math.max(1, math.floor((minZ - z0) / cw) + 1)
                                    local k1 = math.min(N, math.floor((maxZ - z0) / cw) + 1)

                                    for iz = k0, k1 do
                                        local row = (iz - 1) * N
                                        for ix = i0, i1 do
                                            local idx = row + ix
                                            if top > cells[idx] then cells[idx] = top end
                                        end
                                    end
                                end
                            end
                            if i % 400 == 0 then
                                task.wait()
                                if job ~= buildGen then return end
                            end
                        end
                    end)

                    if not okScan or job ~= buildGen then return end

                    local lo, hi = math.huge, -math.huge
                    for i = 1, N * N do
                        local v = cells[i]
                        if v > -math.huge then
                            if v < lo then lo = v end
                            if v > hi then hi = v end
                        end
                    end
                    if lo == math.huge then return end

                    local made = 0
                    for iz = 1, N do
                        local runStart, runCol = nil, nil
                        for ix = 1, N + 1 do
                            local col = nil
                            if ix <= N then
                                local v = cells[(iz - 1) * N + ix]
                                if v > -math.huge then
                                    local t = 0.5
                                    if hi > lo then t = (v - lo) / (hi - lo) end
                                    if t < 0.34 then col = TERR_A
                                    elseif t < 0.67 then col = TERR_B
                                    else col = TERR_C end
                                end
                            end

                            if col ~= runCol then
                                if runCol ~= nil and runStart ~= nil and terrainLayer.Parent then
                                    local w = ix - runStart
                                    local f = Instance.new("Frame")
                                    f.BorderSizePixel = 0
                                    f.BackgroundColor3 = runCol
                                    f.BackgroundTransparency = 0.30
                                    f.Size = UDim2.fromScale(w / N, 1 / N)
                                    f.Position = UDim2.fromScale((runStart - 1) / N, (iz - 1) / N)
                                    f.ZIndex = 1
                                    f.Parent = terrainLayer
                                    made = made + 1
                                end
                                runStart = ix
                                runCol = col
                            end
                        end
                        if made > 4000 then break end
                    end
                end

                ---------------------------------------------------------------
                -- island tint
                ---------------------------------------------------------------
                local islandParts = nil

                local function getIslandParts()
                    if islandParts then return islandParts end
                    local list = {}
                    local ok = pcall(function()
                        for _, obj in ipairs(workspace:GetDescendants()) do
                            if obj:IsA("BasePart") and obj.Transparency < 0.95 then
                                local sz = obj.Size
                                if sz.X >= 1.5 and sz.Z >= 1.5 and sz.X <= 150 and sz.Z <= 150 then
                                    local model = obj:FindFirstAncestorOfClass("Model")
                                    local plr = model and Players:GetPlayerFromCharacter(model)
                                    if not plr then
                                        list[#list + 1] = obj
                                    end
                                end
                            end
                        end
                    end)
                    if ok then islandParts = list end
                    return list
                end

                local function rebuildIslands(bedMarks)
                    if baseLayer then baseLayer:ClearAllChildren() end
                    if not bedMarks or #bedMarks == 0 then return end

                    local N  = ISLAND_N
                    local cw = (2 * worldR) / N
                    local x0 = worldCX - worldR
                    local z0 = worldCZ - worldR
                    local R2 = ISLAND_R * ISLAND_R

                    local cells = table.create(N * N, 0)
                    local parts = getIslandParts()

                    for pi = 1, #parts do
                        local p  = parts[pi]
                        local cf = p.CFrame
                        local sz = p.Size

                        local minX, maxX = math.huge, -math.huge
                        local minZ, maxZ = math.huge, -math.huge
                        for _, ax in ipairs({ -0.5, 0.5 }) do
                            for _, az in ipairs({ -0.5, 0.5 }) do
                                local v = cf * Vector3.new(ax * sz.X, 0, az * sz.Z)
                                if v.X < minX then minX = v.X end
                                if v.X > maxX then maxX = v.X end
                                if v.Z < minZ then minZ = v.Z end
                                if v.Z > maxZ then maxZ = v.Z end
                            end
                        end

                        local bi, bd = 0, math.huge
                        for i, bm in ipairs(bedMarks) do
                            local ax = math.max(minX - bm.pos.X, 0, bm.pos.X - maxX)
                            local az = math.max(minZ - bm.pos.Z, 0, bm.pos.Z - maxZ)
                            local d = ax * ax + az * az
                            if d < bd then bd = d; bi = i end
                        end

                        if bi > 0 and bd <= R2 then
                            local dy = cf.Position.Y - bedMarks[bi].pos.Y
                            if dy >= -40 and dy <= 45 then
                                local i0 = math.max(1, math.floor((minX - x0) / cw) + 1)
                                local i1 = math.min(N, math.floor((maxX - x0) / cw) + 1)
                                local k0 = math.max(1, math.floor((minZ - z0) / cw) + 1)
                                local k1 = math.min(N, math.floor((maxZ - z0) / cw) + 1)

                                for iz = k0, k1 do
                                    local row = (iz - 1) * N
                                    for ix = i0, i1 do
                                        local idx = row + ix
                                        if cells[idx] == 0 then cells[idx] = bi end
                                    end
                                end
                            end
                        end
                    end

                    for iz = 1, N do
                        local runStart, runId = nil, 0
                        for ix = 1, N + 1 do
                            local id = 0
                            if ix <= N then id = cells[(iz - 1) * N + ix] end

                            if id ~= runId then
                                if runId ~= 0 and runStart ~= nil and baseLayer.Parent then
                                    local w = ix - runStart
                                    local bm = bedMarks[runId]
                                    local f = Instance.new("Frame")
                                    f.BorderSizePixel = 0
                                    f.BackgroundColor3 = bm.color
                                    f.BackgroundTransparency = TINT_TRANS
                                    f.Size = UDim2.fromScale(w / N, 1 / N)
                                    f.Position = UDim2.fromScale((runStart - 1) / N, (iz - 1) / N)
                                    f.ZIndex = 2
                                    f.Parent = baseLayer
                                end
                                runStart = ix
                                runId = id
                            end
                        end
                    end
                end

                ---------------------------------------------------------------
                -- beds
                ---------------------------------------------------------------
                local bedMarks = {}
                local bedIcons = {}
                local bedSig   = ""

                local function collectBeds()
                    local out = {}
                    local ok, tagged = pcall(function()
                        return CollectionService:GetTagged("bed")
                    end)
                    if not ok or not tagged then return out end
                    for _, b in ipairs(tagged) do
                        local part = normalizeBed(b)
                        if part then
                            out[#out + 1] = {
                                obj   = b,
                                part  = part,
                                pos   = part.Position,
                                color = bedTeamColor(b, part),
                            }
                        end
                    end
                    return out
                end

                local function drawBeds()
                    if bedLayer then bedLayer:ClearAllChildren() end
                    bedIcons = {}
                    if not optBeds.Enabled then return end

                    for i, bm in ipairs(bedMarks) do
                        local f = bedIcon(bm.color, BED_W, BED_H, math.deg(rot))
                        bedIcons[i] = f
                    end
                end

                ---------------------------------------------------------------
                -- generators
                ---------------------------------------------------------------
                local gens      = {}
                local genIcons  = {}
                local genTimers = setmetatable({}, { __mode = "k" })

                local function genPart(g)
                    if g:IsA("BasePart") then return g end
                    return g.PrimaryPart or g:FindFirstChildWhichIsA("BasePart", true)
                end

                local function collectGens()
                    local out, seen = {}, {}
                    local function add(g)
                        if seen[g] then return end
                        seen[g] = true
                        local p = genPart(g)
                        if p then out[#out + 1] = { obj = g, part = p } end
                    end
                    for _, tag in ipairs({ "OreGenerator", "oreGenerator", "Generator", "TeamOreGenerator" }) do
                        local ok, list = pcall(function() return CollectionService:GetTagged(tag) end)
                        if ok and list then
                            for _, g in ipairs(list) do add(g) end
                        end
                    end
                    return out
                end

                local function genKind(gen)
                    local nm = tostring(gen.obj.Name):lower()
                    if nm:find("diamond", 1, true) then return "diamond", COL_DIA end
                    if nm:find("emerald", 1, true) then return "emerald", COL_EME end
                    if nm:find("iron", 1, true) then return nil end

                    local p = gen.part
                    if p then
                        local c = p.Color
                        local mx = math.max(c.R, c.G, c.B)
                        local mn = math.min(c.R, c.G, c.B)
                        if mx - mn < 0.10 then return nil end
                        if c.B >= c.G and c.B >= c.R then return "diamond", COL_DIA end
                        if c.G >= c.R and c.G >= c.B then return "emerald", COL_EME end
                    end
                    return nil
                end

                local function drawGens()
                    if genLayer then genLayer:ClearAllChildren() end
                    genIcons = {}
                    if not optRes.Enabled then return end

                    for i, g in ipairs(gens) do
                        local kind, color = genKind(g)
                        if kind then
                            local holder = genIcon(color, GEN_SIDE, GEN_SIDE)
                            local entry = { holder = holder }

                            if optCounts.Enabled then
                                local f, lbl = badge(COL_CD, 42, 17, 14, 8, genLayer)
                                entry.badge = f
                                entry.lbl   = lbl
                            end

                            genIcons[i] = entry
                        end
                    end
                end

                local function getGenCountdown(gen)
                    local part = gen.part
                    if not part or not part.Parent then return nil end

                    local ct  = genTimers[gen]
                    local now = os.clock()
                    if ct and ct.next and now < ct.next then
                        return ct.value
                    end

                    local value = nil
                    pcall(function()
                        local tree = part:FindFirstChild("RoactTree")
                        if not tree then return end
                        local app = tree:FindFirstChild("TeamOreGeneratorApp", true)
                        if not app then return end
                        local lbl = app:FindFirstChild("Countdown", true)
                            or app:FindFirstChild("Timer", true)
                        if not lbl or not lbl:IsA("TextLabel") then return end
                        local num = lbl.Text:match("%[([%d%.]+)%]") or lbl.Text:match("^(%d+)")
                        if num then value = tonumber(num) end
                    end)

                    genTimers[gen] = { next = now + 0.25, value = value }
                    return value
                end

                ---------------------------------------------------------------
                -- drops
                ---------------------------------------------------------------
                local dropIcons = {}
                local dropSig   = ""

                local function collectDropGroups()
                    local items, seen = {}, {}

                    local function addDrop(o)
                        if seen[o] then return end
                        seen[o] = true

                        local nm = tostring(o.Name):lower()
                        local kind = nil
                        if nm:find("diamond", 1, true) then kind = "diamond"
                        elseif nm:find("emerald", 1, true) then kind = "emerald" end
                        if not kind then return end

                        local pos = nil
                        if o:IsA("BasePart") then
                            pos = o.Position
                        elseif o:IsA("Model") then
                            local p = o.PrimaryPart or o:FindFirstChildWhichIsA("BasePart", true)
                            if p then pos = p.Position end
                        elseif o:IsA("Folder") then
                            for _, ch in ipairs(o:GetChildren()) do
                                if ch:IsA("BasePart") then
                                    pos = ch.Position
                                    break
                                elseif ch:IsA("Model") then
                                    local p = ch.PrimaryPart or ch:FindFirstChildWhichIsA("BasePart", true)
                                    if p then pos = p.Position; break end
                                end
                            end
                        end
                        if not pos then return end

                        local amt = o:GetAttribute("Amount")
                        if type(amt) ~= "number" or amt < 1 then amt = 1 end

                        items[#items + 1] = { kind = kind, pos = pos, amt = amt }
                    end

                    local folder = workspace:FindFirstChild("ItemDrops")
                    if folder then
                        for _, o in ipairs(folder:GetChildren()) do addDrop(o) end
                    end
                    local ok, tagged = pcall(function() return CollectionService:GetTagged("ItemDrop") end)
                    if ok and tagged then
                        for _, o in ipairs(tagged) do addDrop(o) end
                    end

                    local groups = {}
                    for _, it in ipairs(items) do
                        local gx  = math.floor(it.pos.X / DROP_CELL)
                        local gz  = math.floor(it.pos.Z / DROP_CELL)
                        local key = it.kind .. ":" .. gx .. ":" .. gz
                        local g   = groups[key]
                        if not g then
                            g = { kind = it.kind, n = 0, sx = 0, sz = 0, cnt = 0 }
                            groups[key] = g
                        end
                        g.n   = g.n + it.amt
                        g.sx  = g.sx + it.pos.X
                        g.sz  = g.sz + it.pos.Z
                        g.cnt = g.cnt + 1
                    end

                    return groups
                end

                local function drawDrops()
                    local groups = collectDropGroups()

                    local sigParts = {}
                    for key, g in pairs(groups) do
                        local cx = g.sx / g.cnt
                        local cz = g.sz / g.cnt
                        sigParts[#sigParts + 1] = string.format(
                            "%s=%d@%d,%d", key, g.n, math.floor(cx), math.floor(cz))
                    end
                    table.sort(sigParts)
                    local sig = table.concat(sigParts, ";")
                    if sig == dropSig then return end
                    dropSig = sig

                    for _, d in pairs(dropIcons) do
                        if d.holder then d.holder:Destroy() end
                        if d.badge then d.badge:Destroy() end
                    end
                    dropIcons = {}

                    if not (optRes.Enabled and optCounts.Enabled) then
                        if dropLayer then dropLayer:ClearAllChildren() end
                        return
                    end

                    for key, g in pairs(groups) do
                        local cx = g.sx / g.cnt
                        local cz = g.sz / g.cnt
                        local color = (g.kind == "diamond") and COL_DIA or COL_EME

                        local holder = shapeRhombus(g.kind, color, DROP_SIDE, dropLayer)
                        holder.ZIndex = 5

                        local entry = { holder = holder, wx = cx, wz = cz }

                        if g.n >= 2 then
                            local f, lbl = badge(color, 46, 18, 15, 7, dropLayer)
                            lbl.Text = "x" .. tostring(g.n)
                            entry.badge = f
                            entry.lbl   = lbl
                        end

                        dropIcons[key] = entry
                    end
                end

                ---------------------------------------------------------------
                -- player dots
                ---------------------------------------------------------------
                local dots = {}

                local function teamColorOf(plr)
                    local ok, teamName = pcall(function()
                        local t = plr.Team
                        return t and t.Name or nil
                    end)
                    if ok and teamName then
                        local c = TEAM_COL[tostring(teamName):lower()]
                        if c then return c end
                    end
                    return COL_UNK
                end

                local function ensureDot(plr)
                    local d = dots[plr]
                    if d and d.frame and d.frame.Parent then return d end

                    d = {}
                    local f = Instance.new("Frame")
                    f.Name = "Dot"
                    f.AnchorPoint = Vector2.new(0.5, 0.5)
                    f.BorderSizePixel = 0
                    f.ZIndex = 11
                    f.Visible = false
                    f.Parent = hudLayer

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(1, 0)
                    corner.Parent = f

                    local stroke = Instance.new("UIStroke")
                    stroke.Thickness = 1
                    stroke.Transparency = 0.45
                    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                    stroke.Parent = f

                    d.frame  = f
                    d.stroke = stroke
                    dots[plr] = d
                    return d
                end

                local function updatePlayers()
                    for plr, d in pairs(dots) do
                        if not plr.Parent or not optPlayers.Enabled then
                            if d.frame then d.frame:Destroy() end
                            dots[plr] = nil
                        end
                    end

                    if not optPlayers.Enabled then return end

                    for _, plr in ipairs(Players:GetPlayers()) do
                        local d    = ensureDot(plr)
                        local char = plr.Character
                        local hrp  = char and char:FindFirstChild("HumanoidRootPart")

                        if hrp then
                            local mx, mz = toMap(hrp.Position.X, hrp.Position.Z)
                            local isMe   = (plr == lp)
                            local col    = teamColorOf(plr)
                            if isMe then col = deepen(col) end

                            local sz = isMe and CH_ME or CH_OTHER
                            d.frame.Size = UDim2.fromOffset(sz, sz)
                            d.frame.Position = UDim2.new(0.5, mx, 0.5, mz)
                            d.frame.BackgroundColor3 = col
                            d.stroke.Color = isMe and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(0, 0, 0)
                            d.frame.Visible = true
                        else
                            d.frame.Visible = false
                        end
                    end
                end

                ---------------------------------------------------------------
                -- reposition
                ---------------------------------------------------------------
                local function repositionAll()
                    local deg = math.deg(rot)

                    for i, bm in ipairs(bedMarks) do
                        local f = bedIcons[i]
                        if f and f.Parent then
                            local mx, mz = toMap(bm.pos.X, bm.pos.Z)
                            f.Position = UDim2.new(0.5, mx, 0.5, mz)
                            f.Rotation = deg
                        end
                    end

                    for i, entry in pairs(genIcons) do
                        local g = gens[i]
                        if g and entry.holder and entry.holder.Parent then
                            local mx, mz = toMap(g.part.Position.X, g.part.Position.Z)
                            entry.holder.Position = UDim2.new(0.5, mx, 0.5, mz)
                            if entry.badge and entry.badge.Parent then
                                entry.badge.Position = UDim2.new(0.5, mx, 0.5, mz - 20)
                            end
                        end
                    end

                    for _, d in pairs(dropIcons) do
                        if d.holder and d.holder.Parent then
                            local mx, mz = toMap(d.wx, d.wz)
                            d.holder.Position = UDim2.new(0.5, mx, 0.5, mz)
                            if d.badge and d.badge.Parent then
                                d.badge.Position = UDim2.new(0.5, mx, 0.5, mz + 13)
                            end
                        end
                    end
                end

                local function layoutWorld()
                    local cs = canvas.AbsoluteSize
                    local s  = math.min(cs.X, cs.Y)
                    if s < 1 then s = 1 end
                    sc = (s * kmap) / (2 * worldR)

                    applyTerrainView()
                    applyBaseView()

                    drawBeds()
                    drawGens()
                    dropSig = ""
                    drawDrops()
                    updatePlayers()
                    repositionAll()
                end

                ---------------------------------------------------------------
                -- render
                ---------------------------------------------------------------
                local function on_render(dt)
                    local cam = workspace.CurrentCamera
                    if not cam then return end

                    local lv = cam.CFrame.LookVector
                    if math.abs(lv.X) > 1e-6 or math.abs(lv.Z) > 1e-6 then
                        phi = math.atan2(lv.X, lv.Z)
                    end

                    local wantRot = optRotate.Enabled

                    -- scale (1 or 0.7071)
                    local kt = wantRot and MAP_K or 1
                    local ka = 1 - math.exp(-K_RATE * dt)
                    kmap = kmap + (kt - kmap) * ka
                    if math.abs(kt - kmap) < 1e-4 then kmap = kt end

                    -- ★ 각도: 최단경로 + 속도상한
                    local target = 0
                    if wantRot then target = wrapPi(phi - math.pi) end

                    local d = wrapPi(target - theta)
                    local a = TURN_RATE * dt
                    if a > 1 then a = 1 end

                    local step = d * a
                    local cap  = TURN_CAP * dt
                    if step > cap then step = cap
                    elseif step < -cap then step = -cap end

                    theta = wrapPi(theta + step)
                    rot   = theta

                    local cs = canvas.AbsoluteSize
                    local s  = math.min(cs.X, cs.Y)
                    if s < 1 then s = 1 end
                    sc = (s * kmap) / (2 * worldR)

                    applyTerrainView()
                    applyBaseView()
                    repositionAll()
                end

                ---------------------------------------------------------------
                -- connections
                ---------------------------------------------------------------
                local conns = {}
                local function c(cn) conns[#conns + 1] = cn end

                local warned = 0
                c(RunService.Heartbeat:Connect(function(dt)
                    local ok, err = pcall(on_render, dt)
                    if not ok then
                        warned = warned + 1
                        if warned <= 3 then
                            warn("[minimap] render: " .. tostring(err))
                        end
                    end
                end))

                c(canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
                    local ok, err = pcall(layoutWorld)
                    if not ok then warn("[minimap] layout: " .. tostring(err)) end
                end))

                ---------------------------------------------------------------
                -- drag / resize
                ---------------------------------------------------------------
                local dragging, dragStart, dragPos

                c(header.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                        or input.UserInputType == Enum.UserInputType.Touch then
                        dragging  = true
                        dragStart = input.Position
                        dragPos   = root.Position
                    end
                end))

                c(UserInputService.InputChanged:Connect(function(input)
                    if not dragging then return end
                    if input.UserInputType == Enum.UserInputType.MouseMovement
                        or input.UserInputType == Enum.UserInputType.Touch then
                        local delta = input.Position - dragStart
                        root.Position = UDim2.new(
                            dragPos.X.Scale, dragPos.X.Offset + delta.X,
                            dragPos.Y.Scale, dragPos.Y.Offset + delta.Y)
                    end
                end))

                c(UserInputService.InputEnded:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                        or input.UserInputType == Enum.UserInputType.Touch then
                        dragging  = false
                        resizing  = false
                    end
                end))

                local grip = Instance.new("Frame")
                grip.Name = "Grip"
                grip.AnchorPoint = Vector2.new(1, 1)
                grip.Position = UDim2.fromScale(1, 1)
                grip.Size = UDim2.fromOffset(16, 16)
                grip.BackgroundTransparency = 1
                grip.ZIndex = 30
                grip.Parent = root

                local gripLbl = Instance.new("TextLabel")
                gripLbl.AnchorPoint = Vector2.new(1, 1)
                gripLbl.Position = UDim2.fromScale(1, 1)
                gripLbl.Size = UDim2.fromOffset(16, 16)
                gripLbl.BackgroundTransparency = 1
                gripLbl.Font = Enum.Font.GothamBlack
                gripLbl.TextSize = 12
                gripLbl.TextColor3 = STROKE_COL
                gripLbl.Text = "\u{25E2}"
                gripLbl.ZIndex = 31
                gripLbl.Parent = grip

                resizing = false
                local rsStart, rsSize

                c(grip.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                        or input.UserInputType == Enum.UserInputType.Touch then
                        resizing = true
                        rsStart  = input.Position
                        rsSize   = root.AbsoluteSize
                    end
                end))

                c(UserInputService.InputChanged:Connect(function(input)
                    if not resizing then return end
                    if input.UserInputType == Enum.UserInputType.MouseMovement
                        or input.UserInputType == Enum.UserInputType.Touch then
                        local delta = input.Position - rsStart
                        local w = math.max(MIN_SIZE, rsSize.X + delta.X)
                        local h = math.max(MIN_SIZE + HEADER_H, rsSize.Y + delta.Y)
                        root.Size = UDim2.fromOffset(w, h)
                    end
                end))

                ---------------------------------------------------------------
                -- loops
                ---------------------------------------------------------------
                local alive = true

                task.spawn(function()
                    while alive do
                        task.wait(1)
                        if not alive then break end

                        local ok, err = pcall(function()
                            local beds = collectBeds()
                            local sigParts = {}
                            for _, bm in ipairs(beds) do
                                sigParts[#sigParts + 1] = string.format("%s:%d:%d",
                                    tostring(bm.color), math.floor(bm.pos.X), math.floor(bm.pos.Z))
                            end
                            table.sort(sigParts)
                            local sig = table.concat(sigParts, "|")

                            if sig ~= bedSig then
                                bedSig    = sig
                                bedMarks  = beds
                                rebuildIslands(bedMarks)
                                drawBeds()
                                repositionAll()
                            end

                            updatePlayers()
                        end)
                        if not ok then warn("[minimap] bed loop: " .. tostring(err)) end
                    end
                end)

                task.spawn(function()
                    while alive do
                        task.wait(COUNT_HZ)
                        if not alive then break end

                        local ok, err = pcall(function()
                            gens = collectGens()
                            drawDrops()

                            for i, entry in pairs(genIcons) do
                                local g = gens[i]
                                if g and entry.lbl and entry.lbl.Parent then
                                    local cds = getGenCountdown(g)
                                    if cds and cds > 0 then
                                        entry.lbl.Text = string.format("%ds", math.floor(cds + 0.5))
                                        entry.lbl.Parent.Visible = true
                                    else
                                        entry.lbl.Parent.Visible = false
                                    end
                                end
                            end
                        end)
                        if not ok then warn("[minimap] gen loop: " .. tostring(err)) end
                    end
                end)

                ---------------------------------------------------------------
                -- boot
                ---------------------------------------------------------------
                layoutWorld()
                task.spawn(function()
                    task.wait(0.25)
                    rebuildTerrain()
                end)

                ---------------------------------------------------------------
                -- teardown
                ---------------------------------------------------------------
                teardown = function()
                    alive   = false
                    buildGen = buildGen + 1

                    for _, cn in ipairs(conns) do
                        pcall(function() cn:Disconnect() end)
                    end
                    conns = {}

                    dots     = {}
                    dropIcons = {}
                    genIcons  = {}
                    bedIcons  = {}

                    if gui then gui:Destroy() end
                    gui = nil
                end
            end
        end
    end)()

    return module_minimap
end
