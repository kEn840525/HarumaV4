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

    local module_Minimap = (function()
        return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?

            local Players           = game:GetService("Players")
            local RunService        = game:GetService("RunService")
            local UserInputService  = game:GetService("UserInputService")
            local CollectionService = game:GetService("CollectionService")
            local Teams             = game:GetService("Teams")

            local LP = Players.LocalPlayer

            ------------------------------------------------------------------
            -- 상수
            ------------------------------------------------------------------
            local ROOT_SIZE   = 338
            local MIN_SIZE    = 180
            local HEADER_H    = 28
            local DRAG_TOP    = 8
            local TURN_RATE   = 7
            local COUNT_HZ    = 0.25
            local DROP_DEB    = 0.06
            local GEN_RETRY   = 5
            local RING_R      = 0.44
            local MAX_RETRIES = 3
            local DROP_CELL   = 4
            local GEN_SIDE    = 17
            local DROP_SIDE   = 6
            local BED_W       = 20
            local BED_H       = 27
            local CH_ME       = 20
            local CH_OTHER    = 14
            local ISLAND_R    = 40
            local TINT_TRANS  = 0.80
            local GRID_N      = 64
            local PAD_STUDS   = 26
            local SNAP_ANG    = 0.0015
            local MAP_FILL    = 0.92

            local C_MAIN      = Color3.fromRGB(26, 25, 26)
            local C_MAIN_DARK = Color3.fromRGB(18, 17, 18)
            local C_TEXT      = Color3.fromRGB(200, 200, 200)
            local C_STROKE    = Color3.fromRGB(55, 54, 55)
            local C_ACCENT    = Color3.fromHSV(0.46, 0.96, 0.52)
            local COL_DIA     = Color3.fromRGB(105, 200, 255)
            local COL_EME     = Color3.fromRGB(75, 235, 145)
            local COL_UNK     = Color3.fromRGB(150, 150, 150)
            local COL_CD      = Color3.fromRGB(255, 214, 110)
            local C_PILL      = Color3.fromRGB(8, 8, 10)
            local C_TERR_A    = Color3.fromRGB(30, 32, 38)
            local C_TERR_B    = Color3.fromRGB(45, 48, 56)
            local C_TERR_C    = Color3.fromRGB(60, 64, 74)

            local TEAM_RGB = {
                Blue   = Color3.fromRGB(73, 180, 242),
                Orange = Color3.fromRGB(242, 142, 41),
                Pink   = Color3.fromRGB(255, 85, 255),
                Yellow = Color3.fromRGB(255, 255, 85),
            }

            ------------------------------------------------------------------
            -- 상태
            ------------------------------------------------------------------
            local ST = {
                on        = false,
                busy      = false,
                rotate    = true,
                players   = true,
                res       = true,
                beds      = true,
                terrain   = true,
                counts    = true,
                lastCount = 0,
                lastDrop  = 0,
                lastGen   = 0,
            }

            local conns = {}
            local align = nil

            local screenGui
            local root, header, canvas, northDot, contentRoot
            local terrainLayer, baseLayer, bedLayer, genLayer, dropLayer, hudLayer

            local terrainGrid = {}
            local terrMinY, terrMaxY = 0, 1

            local genList     = {}
            local dropFrames  = {}
            local bedData     = {}
            local playerMarks = {}

            local loopConn   = nil
            local hookConn   = nil
            local buildToken = 0

            local DRAG = { active = false, start = Vector2.new(), pos = Vector2.new() }
            local RESIZE = nil

            local show_players, rotate_map, show_res, show_beds, show_terrain, show_counts

            ------------------------------------------------------------------
            -- 유틸
            ------------------------------------------------------------------
            local function addConn(c)
                if c then conns[#conns + 1] = c end
            end

            local function eachConn()
                for _, c in ipairs(conns) do
                    pcall(function() c:Disconnect() end)
                end
                table.clear(conns)
            end

            local function mkFrame(parent, name, color, z)
                local f = Instance.new("Frame")
                f.Name = name
                f.BorderSizePixel = 0
                f.BackgroundColor3 = color or C_MAIN
                f.ZIndex = z or 1
                f.Parent = parent
                return f
            end

            local function mkCorner(parent, r)
                local c = Instance.new("UICorner")
                c.CornerRadius = UDim.new(0, r or 6)
                c.Parent = parent
                return c
            end

            local function mkStroke(parent, color, thick, trans)
                local s = Instance.new("UIStroke")
                s.Color = color or C_STROKE
                s.Thickness = thick or 1
                s.Transparency = trans or 0
                s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                s.Parent = parent
                return s
            end

            local function deepen(c)
                local h, s, v = Color3.toHSV(c)
                return Color3.fromHSV(h, math.min(1, s * 1.12), v * 0.70)
            end

            local function teamColorByName(n)
                if type(n) == "string" and TEAM_RGB[n] then return TEAM_RGB[n] end
                return nil
            end

            local function makeRhombus(kind, color, side, parent, z)
                local holder = Instance.new("Frame")
                holder.AnchorPoint = Vector2.new(0.5, 0.5)
                holder.Size = UDim2.fromOffset(side * 2, side * 2)
                holder.BackgroundTransparency = 1
                holder.BorderSizePixel = 0
                holder.ZIndex = z or 5
                holder.Parent = parent

                local vis = side * math.sqrt(2)
                local outer = Instance.new("Frame")
                outer.AnchorPoint = Vector2.new(0.5, 0.5)
                outer.Position = UDim2.fromScale(0.5, 0.5)
                outer.BackgroundTransparency = 1
                outer.ClipsDescendants = true
                outer.BorderSizePixel = 0
                outer.ZIndex = z or 5
                if kind == "emerald" then
                    outer.Size = UDim2.fromOffset(vis, vis * 0.68)
                else
                    outer.Size = UDim2.fromOffset(vis, vis)
                end
                outer.Parent = holder

                local inner = Instance.new("Frame")
                inner.AnchorPoint = Vector2.new(0.5, 0.5)
                inner.Position = UDim2.fromScale(0.5, 0.5)
                inner.Size = UDim2.fromOffset(side, side)
                inner.Rotation = 45
                inner.BackgroundColor3 = color
                inner.BorderSizePixel = 0
                inner.ZIndex = z or 5
                inner.Parent = outer

                local glow = Instance.new("UIStroke")
                glow.Color = color
                glow.Thickness = 2.5
                glow.Transparency = 0.5
                glow.Parent = inner

                local core = Instance.new("Frame")
                core.AnchorPoint = Vector2.new(0.5, 0.5)
                core.Position = UDim2.fromScale(0.5, 0.5)
                core.Size = UDim2.fromScale(0.52, 0.52)
                core.BackgroundTransparency = 1
                core.BorderSizePixel = 0
                core.ZIndex = z or 5
                core.Parent = inner

                local edge = Instance.new("UIStroke")
                edge.Color = Color3.fromRGB(255, 255, 255)
                edge.Thickness = 1.6
                edge.Transparency = 0.1
                edge.Parent = core

                return holder
            end

            ------------------------------------------------------------------
            -- 좌표
            ------------------------------------------------------------------
            local function toMap(x, z)
                local a = align
                if not a then return 0.5, 0.5 end
                local rx, rz = x - a.cx, z - a.cz
                local u = rx * a.ct - rz * a.st
                local v = rx * a.st + rz * a.ct
                return 0.5 + u / (2 * a.span), 0.5 + v / (2 * a.span)
            end

            local function dirToMap(dx, dz)
                local a = align
                if not a then return dx, dz end
                return dx * a.ct - dz * a.st, dx * a.st + dz * a.ct
            end

            ------------------------------------------------------------------
            -- 정렬
            ------------------------------------------------------------------
            local function bedPos(b)
                if not b then return nil end
                if b:IsA("BasePart") then return b.Position end
                local p = b:FindFirstChild("Hitbox", true)
                    or b:FindFirstChildWhichIsA("BasePart", true)
                return p and p.Position or nil
            end

            local function bedTeam(b)
                if not b then return nil end
                local node = b
                for _ = 1, 5 do
                    if not node then break end
                    local t = node:GetAttribute("Team")
                    if type(t) == "string" and #t > 0 then return t end
                    local tf = node:FindFirstChild("Team")
                    if tf and tf:IsA("StringValue") then return tf.Value end
                    node = node.Parent
                end
                return nil
            end

            local function saveAlign()
                local a = align
                if not a then return end
                pcall(function()
                    getgenv().__MM_ALIGN = {
                        job = game.JobId, theta = a.theta,
                        cx = a.cx, cz = a.cz, span = a.span,
                    }
                end)
            end

            local function loadAlign()
                local ok, v = pcall(function() return getgenv().__MM_ALIGN end)
                if not ok or type(v) ~= "table" then return false end
                if v.job ~= game.JobId then return false end
                if type(v.theta) ~= "number" or type(v.cx) ~= "number" then return false end
                local th = v.theta
                align = {
                    theta = th, ct = math.cos(th), st = math.sin(th),
                    cx = v.cx, cz = v.cz, span = v.span or 200, rot = 0,
                }
                return true
            end

            local function computeAlign()
                local ok, beds = pcall(function() return CollectionService:GetTagged("bed") end)
                if not ok or not beds or #beds == 0 then return false end

                local cx, cz, n, pts = 0, 0, 0, {}
                for _, b in ipairs(beds) do
                    local p = bedPos(b)
                    if p then
                        pts[#pts + 1] = p
                        cx = cx + p.X
                        cz = cz + p.Z
                        n = n + 1
                    end
                end
                if n == 0 then return false end
                cx, cz = cx / n, cz / n

                local myTeam = LP.Team and LP.Team.Name or nil
                local myBed = nil
                for _, b in ipairs(beds) do
                    if bedTeam(b) == myTeam then
                        local p = bedPos(b)
                        if p then myBed = p break end
                    end
                end

                local theta = 0
                if myBed then
                    theta = math.atan2(myBed.X - cx, myBed.Z - cz)
                end

                local maxR = 0
                for _, p in ipairs(pts) do
                    local dx, dz = p.X - cx, p.Z - cz
                    local r = dx * dx + dz * dz
                    if r > maxR then maxR = r end
                end
                maxR = math.sqrt(maxR)

                local span = maxR + PAD_STUDS
                if span < 60 then span = 60 end

                align = {
                    theta = theta, ct = math.cos(theta), st = math.sin(theta),
                    cx = cx, cz = cz, span = span, rot = 0,
                }
                saveAlign()
                return true
            end

            ------------------------------------------------------------------
            -- contentRoot
            ------------------------------------------------------------------
            local function applyTransform()
                if not align or not contentRoot then return end
                contentRoot.Rotation = math.deg(align.rot or 0)
            end

            local function updateContentSize()
                if not root or not contentRoot then return end
                local w = root.AbsoluteSize.X
                local h = root.AbsoluteSize.Y - HEADER_H
                local side = math.min(w, h) * MAP_FILL
                if side < 40 then side = 40 end
                contentRoot.Size = UDim2.fromOffset(side, side)
            end

            local function updateViewRotation(dt)
                local a = align
                if not a then return end

                local target = 0
                if ST.rotate then
                    local cam = workspace.CurrentCamera
                    if cam then
                        local l = cam.CFrame.LookVector
                        local lx, lz = l.X, l.Z
                        if (lx * lx + lz * lz) > 1e-6 then
                            target = -math.pi * 0.5 - math.atan2(lz, lx) - a.theta
                        end
                    end
                end

                local cur  = a.rot or target
                local diff = ((target - cur + math.pi) % (math.pi * 2)) - math.pi
                local nxt
                if math.abs(diff) < SNAP_ANG then
                    nxt = target
                else
                    nxt = cur + diff * (1 - math.exp(-TURN_RATE * dt))
                end

                if math.abs(nxt - cur) < 1e-6 then return end
                a.rot = nxt
                applyTransform()
            end

            ------------------------------------------------------------------
            -- 월드
            ------------------------------------------------------------------
            local function currentWorld()
                local map = workspace:FindFirstChild("Map")
                if not map then return nil end
                local worlds = map:FindFirstChild("Worlds")
                if not worlds then return nil end
                local c = worlds:GetChildren()
                return c[1]
            end

            ------------------------------------------------------------------
            -- 지형
            ------------------------------------------------------------------
            local function rasterizeTerrain()
                table.clear(terrainGrid)
                terrMinY, terrMaxY = math.huge, -math.huge

                local a = align
                if not a then return end
                local world = currentWorld()
                if not world then return end
                local blocks = world:FindFirstChild("Blocks")
                if not blocks then return end

                local inv = 1 / (2 * a.span)
                for _, p in ipairs(blocks:GetChildren()) do
                    if p:IsA("BasePart") then
                        local pos, sz = p.Position, p.Size
                        local rx, rz = pos.X - a.cx, pos.Z - a.cz
                        local u = (rx * a.ct - rz * a.st) * inv + 0.5
                        local v = (rx * a.st + rz * a.ct) * inv + 0.5
                        local hu = (math.abs(sz.X) * math.abs(a.ct) + math.abs(sz.Z) * math.abs(a.st)) * inv
                        local hv = (math.abs(sz.X) * math.abs(a.st) + math.abs(sz.Z) * math.abs(a.ct)) * inv

                        local gx0 = math.floor((u - hu) * GRID_N)
                        local gx1 = math.floor((u + hu) * GRID_N) - 1
                        local gz0 = math.floor((v - hv) * GRID_N)
                        local gz1 = math.floor((v + hv) * GRID_N) - 1
                        if gx0 < 0 then gx0 = 0 end
                        if gz0 < 0 then gz0 = 0 end
                        if gx1 > GRID_N - 1 then gx1 = GRID_N - 1 end
                        if gz1 > GRID_N - 1 then gz1 = GRID_N - 1 end
                        if gx0 <= gx1 and gz0 <= gz1 then
                            local y = pos.Y + sz.Y * 0.5
                            for gx = gx0, gx1 do
                                for gz = gz0, gz1 do
                                    local idx = gx * GRID_N + gz
                                    local cur = terrainGrid[idx]
                                    if not cur or y > cur then terrainGrid[idx] = y end
                                end
                            end
                            if pos.Y < terrMinY then terrMinY = pos.Y end
                            if pos.Y > terrMaxY then terrMaxY = pos.Y end
                        end
                    end
                end
                if terrMinY > terrMaxY then terrMinY, terrMaxY = 0, 1 end
            end

            local function buildTerrainFrames()
                if not terrainLayer then return end
                terrainLayer:ClearAllChildren()

                local n = GRID_N
                local span = 1 / n
                local range = math.max(1, terrMaxY - terrMinY)

                for idx, y in pairs(terrainGrid) do
                    local gx = idx // n
                    local gz = idx % n
                    local h = (y - terrMinY) / range
                    local col = C_TERR_A
                    if h > 0.66 then col = C_TERR_C
                    elseif h > 0.33 then col = C_TERR_B end

                    local f = Instance.new("Frame")
                    f.BorderSizePixel = 0
                    f.BackgroundColor3 = col
                    f.Position = UDim2.fromScale(gx * span, gz * span)
                    f.Size = UDim2.fromScale(span + 0.0005, span + 0.0005)
                    f.ZIndex = 1
                    f.Parent = terrainLayer
                end
            end

            ------------------------------------------------------------------
            -- 기지 틴트
            ------------------------------------------------------------------
            local function buildIslandFrames()
                if not baseLayer then return end
                baseLayer:ClearAllChildren()
                if #bedData == 0 then return end

                local a = align
                if not a then return end
                local n = GRID_N
                local invInv = 1 / (2 * a.span)
                local cellStuds = (2 * a.span) / n
                local rad2 = ISLAND_R * ISLAND_R

                local owner = {}
                for bi, bed in ipairs(bedData) do
                    local lo = bed.y - 40
                    local hi = bed.y + 45
                    local reach = math.ceil(ISLAND_R / cellStuds)

                    local rx, rz = bed.x - a.cx, bed.z - a.cz
                    local u = 0.5 + (rx * a.ct - rz * a.st) * invInv
                    local v = 0.5 + (rx * a.st + rz * a.ct) * invInv
                    local cu = math.floor(u * n)
                    local cv = math.floor(v * n)

                    for gx = cu - reach, cu + reach do
                        if gx >= 0 and gx < n then
                            for gz = cv - reach, cv + reach do
                                if gz >= 0 and gz < n then
                                    local du = (gx + 0.5) / n - u
                                    local dv = (gz + 0.5) / n - v
                                    local d2 = (du * 2 * a.span) ^ 2 + (dv * 2 * a.span) ^ 2
                                    if d2 <= rad2 then
                                        local idx = gx * n + gz
                                        local y = terrainGrid[idx]
                                        if y and y >= lo and y <= hi then
                                            if not owner[idx] then owner[idx] = bi end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end

                local span = 1 / n
                for gz = 0, n - 1 do
                    local runStart, runOwner = nil, nil
                    for gx = 0, n do
                        local bi = (gx < n) and owner[gx * n + gz] or nil
                        if bi ~= runOwner then
                            if runOwner then
                                local bed = bedData[runOwner]
                                local f = Instance.new("Frame")
                                f.BorderSizePixel = 0
                                f.BackgroundColor3 = bed.color
                                f.BackgroundTransparency = TINT_TRANS
                                f.Position = UDim2.fromScale(runStart * span, gz * span)
                                f.Size = UDim2.fromScale((gx - runStart) * span + 0.0004, span + 0.0004)
                                f.ZIndex = 2
                                f.Parent = baseLayer
                            end
                            runStart, runOwner = gx, bi
                        end
                    end
                end
            end

            ------------------------------------------------------------------
            -- 침대
            ------------------------------------------------------------------
            local function scanBedsNow()
                local out = {}
                local ok, desc = pcall(function() return workspace:GetDescendants() end)
                if not ok then return out end
                for _, d in ipairs(desc) do
                    if d.Name == "Bed" then
                        local par = d.Parent
                        if par and par.Name == "bed" then
                            local p = bedPos(d)
                            if p then
                                out[#out + 1] = {
                                    x = p.X, y = p.Y, z = p.Z,
                                    team = bedTeam(d),
                                    color = Color3.fromRGB(150, 150, 150),
                                    part = d,
                                }
                            end
                        end
                    end
                end
                return out
            end

            local function assignBedTeams(list)
                for _, b in ipairs(list) do
                    if not b.team then
                        local part = b.part
                        if part and part:IsA("BasePart") then
                            local c = part.Color
                            local best, bestD = nil, math.huge
                            for nm, tc in pairs(TEAM_RGB) do
                                local dr, dg, db = tc.R - c.R, tc.G - c.G, tc.B - c.B
                                local d = math.sqrt(dr * dr + dg * dg + db * db)
                                if d < bestD then bestD, best = d, nm end
                            end
                            if best and bestD < 0.16 then
                                b.team = best
                                b.color = TEAM_RGB[best]
                            end
                        end
                    else
                        local tc = teamColorByName(b.team)
                        if tc then b.color = tc end
                    end
                end
            end

            local function buildBedMark(bed)
                local holder = Instance.new("Frame")
                holder.Name = "bed"
                holder.AnchorPoint = Vector2.new(0.5, 0.5)
                holder.Size = UDim2.fromOffset(BED_W, BED_H)
                holder.BackgroundColor3 = bed.color
                holder.BorderSizePixel = 0
                holder.ZIndex = 3
                holder.Parent = bedLayer
                mkCorner(holder, 3)
                mkStroke(holder, deepen(bed.color), 1.2, 0.2)

                local head = mkFrame(holder, "head", deepen(bed.color), 3)
                head.Size = UDim2.fromScale(1, 0.20)
                head.Position = UDim2.fromScale(0, 0)

                local pillow = mkFrame(holder, "pillow", Color3.fromRGB(250, 250, 252), 3)
                pillow.Size = UDim2.fromScale(0.74, 0.22)
                pillow.Position = UDim2.fromScale(0.13, 0.24)
                mkCorner(pillow, 2)

                local blanket = mkFrame(holder, "blanket", deepen(bed.color), 3)
                blanket.Size = UDim2.fromScale(1, 0.50)
                blanket.Position = UDim2.fromScale(0, 0.50)
                blanket.BackgroundTransparency = 0.18

                local fold = mkFrame(holder, "fold", Color3.fromRGB(255, 255, 255), 4)
                fold.Size = UDim2.new(1, 0, 0, 1)
                fold.Position = UDim2.fromScale(0, 0.50)
                fold.BackgroundTransparency = 0.4

                return holder
            end

            local function rebuildBedMarks()
                if not bedLayer then return end
                bedLayer:ClearAllChildren()
                for _, bed in ipairs(bedData) do
                    local m = buildBedMark(bed)
                    local u, v = toMap(bed.x, bed.z)
                    m.Position = UDim2.fromScale(u, v)
                end
            end

            ------------------------------------------------------------------
            -- 제너레이터
            ------------------------------------------------------------------
            local GEN_TAGS = { "Generator", "GeneratorAdornee", "Gen" }

            local function collectGenerators()
                local seen, out = {}, {}
                for _, tag in ipairs(GEN_TAGS) do
                    local ok, list = pcall(function() return CollectionService:GetTagged(tag) end)
                    if ok and list then
                        for _, v in ipairs(list) do
                            if not seen[v] then
                                seen[v] = true
                                local p = v
                                if not p:IsA("BasePart") then
                                    p = v:FindFirstChildWhichIsA("BasePart", true)
                                end
                                if p then
                                    out[#out + 1] = { part = p, node = v }
                                end
                            end
                        end
                    end
                end
                return out
            end

            local function parseGenId(gen)
                local id = gen.node and gen.node:GetAttribute("Id")
                if not id and gen.part then id = gen.part:GetAttribute("Id") end
                if type(id) ~= "string" or #id == 0 then return nil, nil end
                if id:match("^diamond") then return "diamond", nil end
                if id:match("^emerald") then return "emerald", nil end
                local owner = id:match("^(.-)_generator$")
                if owner then return "iron", owner end
                return "iron", nil
            end

            local function inferGenKindsFallback(gs, teamCount)
                local e, d = 0, 0
                for _, g in ipairs(gs) do
                    if g.kind == "emerald" then e = e + 1
                    elseif g.kind == "diamond" then d = d + 1 end
                end
                local expectE = 2
                local expectD = math.max(4, teamCount)

                local candE, candD = {}, {}
                for _, g in ipairs(gs) do
                    if g.kind ~= "emerald" and g.kind ~= "diamond" then
                        local dx = g.pos.X - align.cx
                        local dz = g.pos.Z - align.cz
                        local r = dx * dx + dz * dz
                        if #candE < (expectE - e) then
                            candE[#candE + 1] = { g = g, r = r }
                        else
                            candD[#candD + 1] = { g = g, r = r }
                        end
                    end
                end
                table.sort(candE, function(a, b) return a.r > b.r end)
                table.sort(candD, function(a, b) return a.r > b.r end)
                for i = 1, math.min(#candE, expectE - e) do candE[i].g.kind = "emerald" end
                for i = 1, math.min(#candD, expectD - d) do candD[i].g.kind = "diamond" end
            end

            local function digitsToSeconds(s)
                if type(s) ~= "string" then return nil end
                local mm, ss = s:match("^(%d+):(%d+)")
                if mm then return tonumber(mm) * 60 + tonumber(ss) end
                local v = s:match("(%d+%.?%d*)")
                if v then return tonumber(v) end
                return nil
            end

            local function getGenCountdown(gen)
                local node = gen.node
                if not node then return nil end

                local cached = gen.tl
                if cached and cached.Parent then
                    local v = digitsToSeconds(cached.Text)
                    if v then return math.ceil(v) end
                end
                gen.tl = nil

                local ok, desc = pcall(function() return node:GetDescendants() end)
                if ok then
                    local best, bestScore, bestLabel = nil, -1, nil
                    for _, d in ipairs(desc) do
                        local cls = d.ClassName
                        if cls == "TextLabel" or cls == "TextButton" or cls == "TextBox" then
                            local v = digitsToSeconds(d.Text)
                            if v then
                                local nm = string.lower(d.Name)
                                local sc = 1
                                if nm:find("time") or nm:find("count") or nm:find("timer") then
                                    sc = 3
                                end
                                if sc > bestScore then
                                    bestScore, best, bestLabel = sc, v, d
                                end
                            end
                        end
                    end
                    if best then
                        gen.tl = bestLabel
                        return math.ceil(best)
                    end
                end

                for _, k in ipairs({ "TimeLeft", "Remaining", "Time", "Seconds" }) do
                    local v = node:GetAttribute(k)
                    if type(v) == "number" then return math.ceil(v) end
                end
                return nil
            end

            local function buildGenHolder(g)
                local col = COL_UNK
                if g.kind == "diamond" then col = COL_DIA
                elseif g.kind == "emerald" then col = COL_EME end

                local holder = makeRhombus(g.kind, col, GEN_SIDE, genLayer, 4)

                local tm = Instance.new("TextLabel")
                tm.Name = "tmr"
                tm.AnchorPoint = Vector2.new(0.5, 1)
                tm.Position = UDim2.new(0.5, 0, 0.5, -(GEN_SIDE * 0.72))
                tm.Size = UDim2.fromOffset(34, 14)
                tm.BackgroundColor3 = C_PILL
                tm.BackgroundTransparency = 0.05
                tm.BorderSizePixel = 0
                tm.Font = Enum.Font.GothamBold
                tm.TextSize = 11
                tm.TextColor3 = COL_CD
                tm.Text = ""
                tm.Visible = false
                tm.ZIndex = 12
                tm.Parent = holder
                mkCorner(tm, 7)
                mkStroke(tm, COL_CD, 1.4, 0.15)

                return holder, tm
            end

            local function rebuildGenMarks()
                if not genLayer then return end
                genLayer:ClearAllChildren()
                table.clear(genList)

                local raw = collectGenerators()
                if #raw == 0 then return end

                local teamCount = 0
                for _, tm in ipairs(Teams:GetChildren()) do
                    if tm.Name ~= "Spectators" then teamCount = teamCount + 1 end
                end
                if teamCount < 2 then teamCount = 4 end

                for _, g in ipairs(raw) do
                    local kind, owner = parseGenId(g)
                    g.pos = g.part.Position
                    g.kind = kind
                    g.owner = owner
                end

                inferGenKindsFallback(raw, teamCount)

                for _, g in ipairs(raw) do
                    if g.kind ~= "iron" then
                        local u, v = toMap(g.pos.X, g.pos.Z)
                        local holder, tm = buildGenHolder(g)
                        holder.Position = UDim2.fromScale(u, v)
                        genList[#genList + 1] = { g = g, holder = holder, tm = tm }
                    end
                end
            end

            local function updateGenLabels()
                if not ST.res or not ST.counts then
                    for _, rec in ipairs(genList) do
                        if rec.tm.Visible then rec.tm.Visible = false end
                    end
                    return
                end
                for _, rec in ipairs(genList) do
                    local cd = getGenCountdown(rec.g)
                    if cd then
                        local txt = tostring(cd) .. "s"
                        if rec.tm.Text ~= txt then rec.tm.Text = txt end
                        if not rec.tm.Visible then rec.tm.Visible = true end
                    else
                        if rec.tm.Visible then rec.tm.Visible = false end
                    end
                end
            end

            ------------------------------------------------------------------
            -- 드롭
            ------------------------------------------------------------------
            local function updateDrops(force)
                if not dropLayer then return end
                local now = tick()
                if not force and (now - ST.lastDrop) < DROP_DEB then return end
                ST.lastDrop = now

                local folder = workspace:FindFirstChild("ItemDrops")
                if not folder then
                    if next(dropFrames) then
                        dropLayer:ClearAllChildren()
                        table.clear(dropFrames)
                    end
                    return
                end

                local buckets = {}
                for _, obj in ipairs(folder:GetChildren()) do
                    local p = obj
                    if not p:IsA("BasePart") then
                        p = obj:FindFirstChildWhichIsA("BasePart", true)
                    end
                    if p then
                        local nm = string.lower(obj.Name or "")
                        local kind = nil
                        if nm:find("diamond") then kind = "diamond"
                        elseif nm:find("emerald") then kind = "emerald" end
                        if kind then
                            local amt = obj:GetAttribute("Amount") or 1
                            if type(amt) ~= "number" then amt = 1 end
                            if amt > 0 then
                                local u, v = toMap(p.Position.X, p.Position.Z)
                                local key = kind
                                    .. "|" .. math.floor(u * DROP_CELL)
                                    .. "|" .. math.floor(v * DROP_CELL)
                                local b = buckets[key]
                                if not b then
                                    b = { kind = kind, u = 0, v = 0, n = 0, amt = 0 }
                                    buckets[key] = b
                                end
                                b.u = b.u + u
                                b.v = b.v + v
                                b.n = b.n + 1
                                b.amt = b.amt + amt
                            end
                        end
                    end
                end

                for key, b in pairs(buckets) do
                    local rec = dropFrames[key]
                    if not rec then
                        local col = (b.kind == "diamond") and COL_DIA or COL_EME
                        local holder = makeRhombus(b.kind, col, DROP_SIDE, dropLayer, 5)

                        local lbl = Instance.new("TextLabel")
                        lbl.AnchorPoint = Vector2.new(0.5, 0)
                        lbl.Position = UDim2.new(0.5, 0, 0.5, 10)
                        lbl.Size = UDim2.fromOffset(32, 13)
                        lbl.BackgroundColor3 = C_PILL
                        lbl.BackgroundTransparency = 0.05
                        lbl.BorderSizePixel = 0
                        lbl.Font = Enum.Font.GothamBold
                        lbl.TextSize = 10
                        lbl.TextColor3 = col
                        lbl.Text = ""
                        lbl.Visible = false
                        lbl.ZIndex = 12
                        lbl.Parent = holder
                        mkCorner(lbl, 6)
                        mkStroke(lbl, col, 1.2, 0.2)

                        rec = { holder = holder, lbl = lbl }
                        dropFrames[key] = rec
                    end
                    local cu = b.u / math.max(1, b.n)
                    local cv = b.v / math.max(1, b.n)
                    rec.holder.Position = UDim2.fromScale(cu, cv)
                    if b.amt >= 2 and ST.counts then
                        local txt = "x" .. tostring(b.amt)
                        if rec.lbl.Text ~= txt then rec.lbl.Text = txt end
                        if not rec.lbl.Visible then rec.lbl.Visible = true end
                    else
                        if rec.lbl.Visible then rec.lbl.Visible = false end
                    end
                end

                for key, rec in pairs(dropFrames) do
                    if not buckets[key] then
                        rec.holder:Destroy()
                        dropFrames[key] = nil
                    end
                end
            end

            ------------------------------------------------------------------
            -- 플레이어 점
            ------------------------------------------------------------------
            local function ensureMark(pl)
                local m = playerMarks[pl]
                if m then return m end

                local isMe = (pl == LP)
                local size = isMe and CH_ME or CH_OTHER

                local ball = Instance.new("Frame")
                ball.Name = "dot"
                ball.AnchorPoint = Vector2.new(0.5, 0.5)
                ball.Size = UDim2.fromOffset(size, size)
                ball.BorderSizePixel = 0
                ball.ZIndex = 8
                ball.Parent = hudLayer
                mkCorner(ball, size * 0.5)

                local baseCol = Color3.fromRGB(255, 255, 255)
                if pl.Team then
                    local tc = teamColorByName(pl.Team.Name)
                    if tc then baseCol = tc end
                end
                ball.BackgroundColor3 = isMe and deepen(baseCol) or baseCol

                local st = Instance.new("UIStroke")
                st.Color = Color3.fromRGB(255, 255, 255)
                st.Thickness = isMe and 2 or 1.2
                st.Transparency = isMe and 0 or 0.35
                st.Parent = ball

                local pivot = nil
                if isMe then
                    pivot = Instance.new("Frame")
                    pivot.Name = "arrowPivot"
                    pivot.AnchorPoint = Vector2.new(0.5, 0.5)
                    pivot.Position = UDim2.fromScale(0.5, 0.5)
                    pivot.Size = UDim2.fromOffset(size + 20, size + 20)
                    pivot.BackgroundTransparency = 1
                    pivot.BorderSizePixel = 0
                    pivot.ZIndex = 9
                    pivot.Parent = ball

                    local bar = Instance.new("Frame")
                    bar.AnchorPoint = Vector2.new(0.5, 1)
                    bar.Position = UDim2.new(0.5, 0, 0.5, -(size * 0.5 + 3))
                    bar.Size = UDim2.fromOffset(2, 9)
                    bar.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
                    bar.BorderSizePixel = 0
                    bar.ZIndex = 9
                    bar.Parent = pivot
                end

                m = {
                    ball = ball, pivot = pivot,
                    lastX = -1e9, lastY = -1e9, lastAng = -1e9,
                }
                playerMarks[pl] = m
                return m
            end

            local function updatePlayers()
                if not hudLayer then return end
                if not ST.players then
                    if hudLayer.Visible then hudLayer.Visible = false end
                    return
                end
                if not hudLayer.Visible then hudLayer.Visible = true end

                local cam = workspace.CurrentCamera
                local lx, lz = 0, -1
                if cam then
                    local lk = cam.CFrame.LookVector
                    lx, lz = lk.X, lk.Z
                end

                for _, pl in ipairs(Players:GetPlayers()) do
                    local char = pl.Character
                    local rp = char and char:FindFirstChild("HumanoidRootPart")
                    local m = playerMarks[pl]
                    if rp then
                        if not m then m = ensureMark(pl) end

                        local u, v = toMap(rp.Position.X, rp.Position.Z)
                        if math.abs(u - m.lastX) > 0.0004 or math.abs(v - m.lastY) > 0.0004 then
                            m.lastX, m.lastY = u, v
                            m.ball.Position = UDim2.fromScale(u, v)
                        end
                        if not m.ball.Visible then m.ball.Visible = true end

                        if m.pivot then
                            local du, dv = dirToMap(lx, lz)
                            local ang = math.deg(math.atan2(du, -dv))
                            if math.abs(ang - m.lastAng) > 0.4 then
                                m.lastAng = ang
                                m.pivot.Rotation = ang
                            end
                        end
                    elseif m then
                        if m.ball.Visible then m.ball.Visible = false end
                    end
                end

                for pl, m in pairs(playerMarks) do
                    if not pl.Parent then
                        m.ball:Destroy()
                        playerMarks[pl] = nil
                    end
                end
            end

            ------------------------------------------------------------------
            -- GUI
            ------------------------------------------------------------------
            local function clampRoot()
                if not root then return end
                local cam = workspace.CurrentCamera
                if not cam then return end
                local vp = cam.ViewportSize
                local px, py = root.Position.X.Offset, root.Position.Y.Offset
                local w, h = root.AbsoluteSize.X, root.AbsoluteSize.Y
                local nx = math.clamp(px, -w + 40, vp.X - 40)
                local ny = math.clamp(py, 0, vp.Y - 40)
                if nx ~= px or ny ~= py then
                    root.Position = UDim2.fromOffset(nx, ny)
                end
            end

            local function inHeader(px, py)
                if not root then return false end
                local ap = root.AbsolutePosition
                local asz = root.AbsoluteSize
                if px < ap.X or px > ap.X + asz.X then return false end
                if py < ap.Y + DRAG_TOP or py > ap.Y + HEADER_H then return false end
                return true
            end

            local function beginDrag(px, py)
                if not root then return end
                DRAG.active = true
                DRAG.start  = Vector2.new(px, py)
                DRAG.pos    = Vector2.new(root.Position.X.Offset, root.Position.Y.Offset)
            end

            local function bindInput()
                addConn(UserInputService.InputBegan:Connect(function(input)
                    local t = input.UserInputType
                    if t ~= Enum.UserInputType.MouseButton1
                    and t ~= Enum.UserInputType.Touch then return end
                    if RESIZE and RESIZE.active then return end
                    local p = input.Position
                    if inHeader(p.X, p.Y) then
                        beginDrag(p.X, p.Y)
                    end
                end))

                addConn(UserInputService.InputChanged:Connect(function(input)
                    local t = input.UserInputType
                    if t ~= Enum.UserInputType.MouseMovement
                    and t ~= Enum.UserInputType.Touch then return end
                    if not root then return end

                    if DRAG.active then
                        local p = input.Position
                        root.Position = UDim2.fromOffset(
                            DRAG.pos.X + (p.X - DRAG.start.X),
                            DRAG.pos.Y + (p.Y - DRAG.start.Y)
                        )
                    end

                    if RESIZE and RESIZE.active then
                        local p = input.Position
                        local dx, dy = p.X - RESIZE.mx, p.Y - RESIZE.my
                        local w, h = RESIZE.w, RESIZE.h
                        if RESIZE.ax == 1 then w = w + dx elseif RESIZE.ax == 0 then w = w - dx end
                        if RESIZE.ay == 1 then h = h + dy elseif RESIZE.ay == 0 then h = h - dy end
                        w = math.clamp(w, MIN_SIZE, 900)
                        h = math.clamp(h, MIN_SIZE, 900)
                        root.Size = UDim2.fromOffset(w, h)
                        local nw, nh = root.AbsoluteSize.X, root.AbsoluteSize.Y
                        local px, py = RESIZE.px, RESIZE.py
                        if RESIZE.ax == 0 then px = px + (RESIZE.w - nw) end
                        if RESIZE.ay == 0 then py = py + (RESIZE.h - nh) end
                        root.Position = UDim2.fromOffset(px, py)
                    end
                end))

                addConn(UserInputService.InputEnded:Connect(function(input)
                    local t = input.UserInputType
                    if t ~= Enum.UserInputType.MouseButton1
                    and t ~= Enum.UserInputType.Touch then return end
                    if DRAG.active then
                        DRAG.active = false
                        clampRoot()
                    end
                    if RESIZE and RESIZE.active then
                        RESIZE.active = false
                        clampRoot()
                    end
                end))
            end

            local function bindResize(f, ax, ay)
                addConn(f.InputBegan:Connect(function(input)
                    local t = input.UserInputType
                    if t ~= Enum.UserInputType.MouseButton1
                    and t ~= Enum.UserInputType.Touch then return end
                    if not root then return end
                    DRAG.active = false
                    RESIZE = {
                        active = true, ax = ax, ay = ay,
                        w = root.AbsoluteSize.X, h = root.AbsoluteSize.Y,
                        px = root.Position.X.Offset, py = root.Position.Y.Offset,
                        mx = input.Position.X, my = input.Position.Y,
                    }
                end))
            end

            local function createPanel()
                local parentGui
                local okH, h = pcall(function() return gethui and gethui() end)
                if okH and h then parentGui = h else parentGui = game:GetService("CoreGui") end

                screenGui = Instance.new("ScreenGui")
                screenGui.Name = "HV4_Minimap"
                screenGui.ResetOnSpawn = false
                screenGui.IgnoreGuiInset = true
                screenGui.DisplayOrder = 100
                screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
                screenGui.Parent = parentGui

                root = Instance.new("Frame")
                root.Name = "Minimap"
                root.Position = UDim2.fromOffset(20, 20)
                root.Size = UDim2.fromOffset(ROOT_SIZE, ROOT_SIZE)
                root.BackgroundColor3 = C_MAIN
                root.BorderSizePixel = 0
                root.Active = true
                root.ClipsDescendants = true
                root.ZIndex = 5
                root.Parent = screenGui
                mkCorner(root, 8)
                mkStroke(root, C_STROKE, 1, 0)

                header = mkFrame(root, "header", C_MAIN_DARK, 20)
                header.Active = true
                header.Size = UDim2.new(1, 0, 0, HEADER_H)
                header.Position = UDim2.fromOffset(0, 0)

                local bar = mkFrame(header, "bar", C_ACCENT, 21)
                bar.Size = UDim2.fromOffset(3, HEADER_H - 10)
                bar.Position = UDim2.fromOffset(10, 5)
                mkCorner(bar, 2)

                local title = Instance.new("TextLabel")
                title.Name = "title"
                title.BackgroundTransparency = 1
                title.Position = UDim2.fromOffset(20, 0)
                title.Size = UDim2.new(1, -30, 1, 0)
                title.Font = Enum.Font.GothamSemibold
                title.TextSize = 13
                title.TextXAlignment = Enum.TextXAlignment.Left
                title.TextColor3 = C_TEXT
                title.Text = "Minimap"
                title.ZIndex = 21
                title.Parent = header

                local divider = mkFrame(header, "div", C_STROKE, 21)
                divider.Size = UDim2.new(1, 0, 0, 1)
                divider.Position = UDim2.new(0, 0, 1, -1)
                divider.BackgroundTransparency = 0.4

                canvas = mkFrame(root, "canvas", C_MAIN_DARK, 1)
                canvas.Size = UDim2.new(1, 0, 1, -HEADER_H)
                canvas.Position = UDim2.fromOffset(0, HEADER_H)
                canvas.ClipsDescendants = true

                contentRoot = Instance.new("Frame")
                contentRoot.Name = "content"
                contentRoot.AnchorPoint = Vector2.new(0.5, 0.5)
                contentRoot.Position = UDim2.fromScale(0.5, 0.5)
                contentRoot.Size = UDim2.fromOffset(300, 300)
                contentRoot.BackgroundTransparency = 1
                contentRoot.BorderSizePixel = 0
                contentRoot.ZIndex = 1
                contentRoot.Parent = canvas

                local function layer(name, z)
                    local f = Instance.new("Frame")
                    f.Name = name
                    f.AnchorPoint = Vector2.new(0.5, 0.5)
                    f.Position = UDim2.fromScale(0.5, 0.5)
                    f.Size = UDim2.fromScale(1, 1)
                    f.BackgroundTransparency = 1
                    f.BorderSizePixel = 0
                    f.ZIndex = z
                    f.Parent = contentRoot
                    return f
                end

                terrainLayer = layer("terrain", 1)
                baseLayer    = layer("base",    2)
                bedLayer     = layer("bed",     3)
                genLayer     = layer("gen",     4)
                dropLayer    = layer("drop",    5)
                hudLayer     = layer("hud",     10)

                northDot = Instance.new("Frame")
                northDot.Name = "north"
                northDot.AnchorPoint = Vector2.new(0.5, 0.5)
                northDot.Size = UDim2.fromOffset(5, 5)
                northDot.BackgroundColor3 = C_ACCENT
                northDot.BorderSizePixel = 0
                northDot.ZIndex = 11
                northDot.Parent = contentRoot
                mkCorner(northDot, 3)

                local handles = {
                    { 0,   0.5, UDim2.fromOffset(7, 7),   UDim2.new(0, -3, 0.5, -3), Enum.UICursorShape.SizeWe },
                    { 1,   0.5, UDim2.fromOffset(7, 7),   UDim2.new(1, -4, 0.5, -3), Enum.UICursorShape.SizeWe },
                    { 0.5, 0,   UDim2.fromOffset(7, 7),   UDim2.new(0.5, -3, 0, -3), Enum.UICursorShape.SizeNS },
                    { 0.5, 1,   UDim2.fromOffset(7, 7),   UDim2.new(0.5, -3, 1, -4), Enum.UICursorShape.SizeNS },
                    { 0,   0,   UDim2.fromOffset(10, 10), UDim2.new(0, -4, 0, -4),  Enum.UICursorShape.SizeNWSE },
                    { 1,   0,   UDim2.fromOffset(10, 10), UDim2.new(1, -6, 0, -4),  Enum.UICursorShape.SizeNESW },
                    { 0,   1,   UDim2.fromOffset(10, 10), UDim2.new(0, -4, 1, -6),  Enum.UICursorShape.SizeNESW },
                    { 1,   1,   UDim2.fromOffset(10, 10), UDim2.new(1, -6, 1, -6),  Enum.UICursorShape.SizeNWSE },
                }
                for _, hh in ipairs(handles) do
                    local f = Instance.new("Frame")
                    f.Name = "rz"
                    f.BackgroundTransparency = 1
                    f.AnchorPoint = Vector2.new(hh[1], hh[2])
                    f.Position = hh[4]
                    f.Size = hh[3]
                    f.ZIndex = 30
                    f.Active = true
                    f.Parent = root
                    bindResize(f, hh[1], hh[2])
                end

                bindInput()

                addConn(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
                    updateContentSize()
                    applyTransform()
                end))
            end

            ------------------------------------------------------------------
            -- 빌드
            ------------------------------------------------------------------
            local autoRebuild

            local function build()
                if not root then return false end
                if not align then
                    if not loadAlign() then
                        if not computeAlign() then return false end
                    end
                end

                buildToken = buildToken + 1
                local tok = buildToken

                local ok, list = pcall(scanBedsNow)
                if not ok then list = {} end
                assignBedTeams(list)
                bedData = list

                if not align then
                    if not computeAlign() then return false end
                end

                local okT, errT = pcall(rasterizeTerrain)
                if not okT then warn("[Minimap] terrain: " .. tostring(errT)) end

                if tok ~= buildToken then return false end

                buildTerrainFrames()
                buildIslandFrames()
                rebuildBedMarks()
                rebuildGenMarks()
                updateDrops(true)
                updateGenLabels()

                if northDot and align then
                    local a = align
                    northDot.Position = UDim2.fromScale(
                        0.5 + a.st * RING_R,
                        0.5 - a.ct * RING_R
                    )
                end

                updateContentSize()
                applyTransform()

                if terrainLayer then terrainLayer.Visible = ST.terrain end
                if baseLayer    then baseLayer.Visible    = ST.beds end
                if bedLayer     then bedLayer.Visible     = ST.beds end
                if genLayer     then genLayer.Visible     = ST.res end
                if dropLayer    then dropLayer.Visible    = ST.res end
                if hudLayer     then hudLayer.Visible     = ST.players end

                return true
            end

            autoRebuild = function()
                if not ST.on then return end
                if ST.busy then return end
                ST.busy = true
                task.spawn(function()
                    local tries = 0
                    while ST.on and tries < MAX_RETRIES do
                        local ok, list = pcall(scanBedsNow)
                        if ok and list and #list > 0 then
                            assignBedTeams(list)
                            bedData = list
                            local haveAlign = align ~= nil
                            if not haveAlign then
                                haveAlign = computeAlign()
                            end
                            if haveAlign then
                                pcall(rasterizeTerrain)
                                buildTerrainFrames()
                                buildIslandFrames()
                                rebuildBedMarks()
                                if northDot and align then
                                    local a = align
                                    northDot.Position = UDim2.fromScale(
                                        0.5 + a.st * RING_R,
                                        0.5 - a.ct * RING_R
                                    )
                                end
                                applyTransform()
                            end
                            break
                        end
                        task.wait(3)
                        tries = tries + 1
                    end
                    ST.busy = false
                end)
            end

            ------------------------------------------------------------------
            -- 루프
            ------------------------------------------------------------------
            local function ensureAlign()
                if align then return true end
                if loadAlign() then return true end
                return computeAlign()
            end

            local function runLoop(dt)
                if not ST.on then return end
                if not root then return end
                if not ensureAlign() then return end
                if dt > 0.2 then dt = 0.2 end

                updateViewRotation(dt)
                updatePlayers()

                local now = tick()
                if now - ST.lastCount >= COUNT_HZ then
                    ST.lastCount = now
                    if ST.res then
                        updateGenLabels()
                        updateDrops(false)
                    end
                end

                if ST.res and #genList == 0 and (now - ST.lastGen) > GEN_RETRY then
                    ST.lastGen = now
                    pcall(rebuildGenMarks)
                    updateGenLabels()
                end
            end

            local function startLoop()
                if loopConn then return end
                loopConn = RunService.RenderStepped:Connect(function(dt)
                    local ok, err = pcall(runLoop, dt)
                    if not ok then
                        warn("[Minimap] loop: " .. tostring(err))
                    end
                end)
            end

            local function stopLoop()
                if loopConn then
                    pcall(function() loopConn:Disconnect() end)
                    loopConn = nil
                end
            end

            local function startHooks()
                if hookConn then return end
                local ok, sig = pcall(function()
                    return CollectionService:GetInstanceAddedSignal("bed")
                end)
                if not ok or not sig then return end
                hookConn = sig:Connect(function()
                    task.delay(1, autoRebuild)
                end)
            end

            local function stopHooks()
                if hookConn then
                    pcall(function() hookConn:Disconnect() end)
                    hookConn = nil
                end
            end

            ------------------------------------------------------------------
            -- 정리
            ------------------------------------------------------------------
            local function teardown()
                buildToken = buildToken + 1
                stopLoop()
                stopHooks()
                eachConn()
                if screenGui then pcall(function() screenGui:Destroy() end) end
                if root then pcall(function() root:Destroy() end) end
                screenGui = nil
                root, header, canvas, northDot, contentRoot = nil, nil, nil, nil, nil
                terrainLayer, baseLayer, bedLayer, genLayer, dropLayer, hudLayer =
                    nil, nil, nil, nil, nil, nil
                table.clear(genList)
                table.clear(dropFrames)
                table.clear(bedData)
                table.clear(playerMarks)
                table.clear(terrainGrid)
                DRAG.active = false
                RESIZE = nil
                ST.busy = false
            end

            ------------------------------------------------------------------
            -- 옵션
            ------------------------------------------------------------------
            show_players = handle:CreateToggle({
                Name = "Show players",
                Default = true,
                Tooltip = "다른 플레이어와 나를 미니맵에 표시",
                Function = function(v)
                    ST.players = v and true or false
                    if hudLayer then hudLayer.Visible = ST.players end
                end,
            })

            rotate_map = handle:CreateToggle({
                Name = "Rotate with player",
                Default = true,
                Tooltip = "내가 보는 방향이 항상 위로 오게 회전",
                Function = function(v)
                    ST.rotate = v and true or false
                    if not ST.rotate and align then
                        align.rot = 0
                        applyTransform()
                    end
                end,
            })

            show_res = handle:CreateToggle({
                Name = "Show resources",
                Default = true,
                Tooltip = "다이아/에메랄드 제너레이터와 드롭 표시",
                Function = function(v)
                    ST.res = v and true or false
                    if genLayer  then genLayer.Visible  = ST.res end
                    if dropLayer then dropLayer.Visible = ST.res end
                    if ST.res then
                        updateGenLabels()
                        updateDrops(true)
                        ST.lastGen = 0
                    end
                end,
            })

            show_beds = handle:CreateToggle({
                Name = "Show beds",
                Default = true,
                Tooltip = "침대와 팀 기지 표시",
                Function = function(v)
                    ST.beds = v and true or false
                    if bedLayer  then bedLayer.Visible  = ST.beds end
                    if baseLayer then baseLayer.Visible = ST.beds end
                end,
            })

            show_terrain = handle:CreateToggle({
                Name = "Show terrain",
                Default = true,
                Tooltip = "지형 블럭 표시",
                Function = function(v)
                    ST.terrain = v and true or false
                    if terrainLayer then terrainLayer.Visible = ST.terrain end
                end,
            })

            show_counts = handle:CreateToggle({
                Name = "Show gen counts",
                Default = true,
                Tooltip = "드롭 개수(xN)와 제너 타이머 표시",
                Function = function(v)
                    ST.counts = v and true or false
                    updateGenLabels()
                    updateDrops(true)
                end,
            })

            if show_players then ST.players = show_players.Enabled and true or false end
            if rotate_map   then ST.rotate  = rotate_map.Enabled   and true or false end
            if show_res     then ST.res     = show_res.Enabled     and true or false end
            if show_beds    then ST.beds    = show_beds.Enabled    and true or false end
            if show_terrain then ST.terrain = show_terrain.Enabled and true or false end
            if show_counts  then ST.counts  = show_counts.Enabled  and true or false end

            ------------------------------------------------------------------
            -- 공개 API
            ------------------------------------------------------------------
            local api = function(enabled: boolean)
                if enabled then
                    ST.on = true
                    ST.lastCount = 0
                    ST.lastGen = 0

                    if not root then
                        local okPanel, errPanel = pcall(createPanel)
                        if not okPanel then
                            warn("[Minimap] panel: " .. tostring(errPanel))
                            ST.on = false
                            return
                        end
                    end

                    updateContentSize()
                    applyTransform()

                    local ok, okBuild = pcall(build)
                    if not ok or not okBuild then
                        task.spawn(autoRebuild)
                    end

                    startLoop()
                    startHooks()
                else
                    ST.on = false
                    pcall(teardown)
                    align = nil
                end
            end

            return api
        end
    end)()

    return module_Minimap
end
