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

            ------------------------------------------------------------------
            -- 서비스
            ------------------------------------------------------------------
            local Players           = game:GetService("Players")
            local RunService        = game:GetService("RunService")
            local UserInputService  = game:GetService("UserInputService")
            local CollectionService = game:GetService("CollectionService")

            local LP = Players.LocalPlayer

            ------------------------------------------------------------------
            -- 상수
            ------------------------------------------------------------------
            local ROOT_SIZE   = 338
            local MIN_SIZE    = 180
            local HEADER_H    = 28
            local TURN_RATE   = 7
            local COUNT_HZ    = 0.25
            local DROP_DEB    = 0.06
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
            local PAD_STUDS   = 10
            local SNAP_ANG    = 0.0015

            local C_MAIN      = Color3.fromRGB(26, 25, 26)
            local C_MAIN_DARK = Color3.fromRGB(18, 17, 18)
            local C_TEXT      = Color3.fromRGB(200, 200, 200)
            local C_TEXT_DIM  = Color3.fromRGB(140, 140, 140)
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
                genBusy   = false,
                terrBusy  = false,
                buildGen  = 0,
                rotate    = true,
                players   = true,
                res       = true,
                beds      = true,
                terrain   = true,
                counts    = true,
                lastCount = 0,
                lastDrop  = 0,
                lastBeds  = 0,
            }

            local conns = {}
            local align = nil

            local root, header, canvas, northDot, contentRoot
            local terrainLayer, baseLayer, bedLayer, genLayer, dropLayer, hudLayer

            local contentBase = 300
            local lastSizePx  = 0

            local terrainGrid = {}
            local terrMinY, terrMaxY = 0, 1

            local genList      = {}
            local genTimers    = {}
            local genIcons     = {}
            local dropFrames   = {}
            local bedMarks     = {}
            local bedData      = {}
            local playerMarks  = {}

            local show_players, rotate_map, show_res, show_beds, show_terrain, show_counts

            ------------------------------------------------------------------
            -- 유틸
            ------------------------------------------------------------------
            local function addConn(c)
                if c then conns[#conns + 1] = c end
            end

            local function eachConn()
                for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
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

            local function nearestTeam(c3)
                local best, bestD = nil, math.huge
                for n, c in pairs(TEAM_RGB) do
                    local dr = c.R - c3.R
                    local dg = c.G - c3.G
                    local db = c.B - c3.B
                    local d  = dr * dr + dg * dg + db * db
                    if d < bestD then bestD, best = d, n end
                end
                return best, bestD
            end

            ------------------------------------------------------------------
            -- 좌표 변환 (theta 고정, 회전은 contentRoot가 담당)
            ------------------------------------------------------------------
            local function toMap(x, z)
                local a = align
                if not a then return 0.5, 0.5 end
                local rx, rz = x - a.cx, z - a.cz
                local u = rx * a.ct - rz * a.st
                local v = rx * a.st + rz * a.ct
                return 0.5 + u / (2 * a.span), 0.5 + v / (2 * a.span)
            end

            local function toMapN(x, z)
                local a = align
                if not a then return 0.5, 0.5 end
                local rx, rz = x - a.cx, z - a.cz
                local u = rx * a.ct - rz * a.st
                local v = rx * a.st + rz * a.ct
                return 0.5 + u / (2 * a.span), 0.5 + v / (2 * a.span)
            end

            ------------------------------------------------------------------
            -- 정렬 캐시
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
                local beds = CollectionService:GetTagged("bed")
                if not beds or #beds == 0 then return false end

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
            -- contentRoot 변환 (매 프레임 이거만)
            ------------------------------------------------------------------
            local function applyTransform()
                local a = align
                if not a or not contentRoot then return end
                local r = a.rot or 0
                contentRoot.Rotation = math.deg(r)

                local c = math.abs(math.cos(r)) + math.abs(math.sin(r))
                if c < 1e-4 then c = 1 end
                local s = contentBase / c
                if math.abs(s - lastSizePx) > 0.5 then
                    lastSizePx = s
                    contentRoot.Size = UDim2.fromOffset(s, s)
                end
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
                    local bx, by, bz = bed.x, bed.y, bed.z
                    local lo = by - 40
                    local hi = by + 45
                    local reach = math.ceil(ISLAND_R / cellStuds)

                    local gx0 = math.floor((bx - a.cx) * invInv + 0.5) -- placeholder
                    -- 정확 계산: 맵 좌표 → 그리드
                    local rx, rz = bx - a.cx, bz - a.cz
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
                                    local dStuds2 = (du * 2 * a.span) ^ 2 + (dv * 2 * a.span) ^ 2
                                    if dStuds2 <= rad2 then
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
                                local tm = bedTeam(d)
                                local tc = teamColorByName(tm)
                                if not tc then
                                    local named = nearestTeam(Color3.fromRGB(150, 150, 150))
                                    tc = TEAM_RGB[named] or Color3.fromRGB(150, 150, 150)
                                end
                                out[#out + 1] = {
                                    x = p.X, y = p.Y, z = p.Z,
                                    team = tm, color = tc, part = d,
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
                        -- 침대 색상 → 가장 가까운 팀 (임계값 0.16 = 약 68/255)
                        local best, bestD = nil, math.huge
                        local part = b.part
                        if part and part:IsA("BasePart") then
                            local c = part.Color
                            for nm, tc in pairs(TEAM_RGB) do
                                local dr, dg, db = tc.R - c.R, tc.G - c.G, tc.B - c.B
                                local d = math.sqrt(dr * dr + dg * dg + db * db)
                                if d < bestD then bestD, best = d, nm end
                            end
                            if bestD and bestD < 0.16 then
                                b.team = best
                                b.color = TEAM_RGB[best]
                            end
                        end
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

                -- 머리판
                local head = mkFrame(holder, "head", deepen(bed.color), 0)
                head.Size = UDim2.fromScale(1, 0.20)
                head.Position = UDim2.fromScale(0, 0)
                head.BackgroundTransparency = 0

                -- 베개
                local pillow = mkFrame(holder, "pillow", Color3.fromRGB(250, 250, 252), 0)
                pillow.Size = UDim2.fromScale(0.74, 0.22)
                pillow.Position = UDim2.fromScale(0.13, 0.24)
                mkCorner(pillow, 2)

                -- 담요
                local blanket = mkFrame(holder, "blanket", deepen(bed.color), 0)
                blanket.Size = UDim2.fromScale(1, 0.50)
                blanket.Position = UDim2.fromScale(0, 0.50)
                blanket.BackgroundTransparency = 0.18

                -- 접힌 선
                local fold = mkFrame(holder, "fold", Color3.fromRGB(255, 255, 255), 1)
                fold.Size = UDim2.new(1, 0, 0, 1)
                fold.Position = UDim2.fromScale(0, 0.50)
                fold.BackgroundTransparency = 0.4

                return holder
            end

            local function rebuildBedMarks()
                if not bedLayer then return end
                bedLayer:ClearAllChildren()
                table.clear(bedMarks)
                for _, bed in ipairs(bedData) do
                    local m = buildBedMark(bed)
                    local u, v = toMap(bed.x, bed.z)
                    m.Position = UDim2.fromScale(u, v)
                    bedMarks[#bedMarks + 1] = m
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
                local node = gen.node
                local id = nil
                if node then id = node:GetAttribute("Id") end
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
                        -- 맵 중심에서 먼 것 = 다이아 후보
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

            local function getGenCountdown(gen)
                local node = gen.node
                if not node then return nil end
                local app = node:FindFirstChild("RoactTree", true)
                if not app then app = node end
                local t = app:FindFirstChild("Countdown", true) or app:FindFirstChild("Timer", true)
                if not t then
                    t = node:FindFirstChild("Countdown", true) or node:FindFirstChild("Timer", true)
                end
                if not t then return nil end
                local v = t:GetAttribute("TimeLeft") or t:GetAttribute("Time")
                if type(v) == "number" then return math.ceil(v) end
                local txt = t:IsA("TextLabel") and t.Text or tostring(t:GetAttribute("Value") or "")
                local n = tonumber(txt:match("(%d+%.?%d*)"))
                if n then return math.ceil(n) end
                return nil
            end

            local function buildGenMark(g)
                local col = COL_UNK
                if g.kind == "diamond" then col = COL_DIA
                elseif g.kind == "emerald" then col = COL_EME end

                local holder = Instance.new("Frame")
                holder.Name = "gen_" .. tostring(g.kind)
                holder.AnchorPoint = Vector2.new(0.5, 0.5)
                holder.Size = UDim2.fromOffset(GEN_SIDE * 2, GEN_SIDE * 2)
                holder.BackgroundTransparency = 1
                holder.ZIndex = 4
                holder.Parent = genLayer

                local outer = Instance.new("Frame")
                outer.AnchorPoint = Vector2.new(0.5, 0.5)
                outer.Position = UDim2.fromScale(0.5, 0.5)
                outer.BackgroundTransparency = 1
                outer.ClipsDescendants = true
                outer.ZIndex = 4
                outer.Parent = holder

                local vis = GEN_SIDE * math.sqrt(2)
                if g.kind == "emerald" then
                    outer.Size = UDim2.fromOffset(vis, vis * 0.68)
                else
                    outer.Size = UDim2.fromOffset(vis, vis)
                end

                local inner = Instance.new("Frame")
                inner.AnchorPoint = Vector2.new(0.5, 0.5)
                inner.Position = UDim2.fromScale(0.5, 0.5)
                inner.Size = UDim2.fromOffset(GEN_SIDE, GEN_SIDE)
                inner.Rotation = 45
                inner.BackgroundColor3 = col
                inner.BorderSizePixel = 0
                inner.ZIndex = 4
                inner.Parent = outer

                local glow = Instance.new("UIStroke")
                glow.Color = col
                glow.Thickness = 2.5
                glow.Transparency = 0.5
                glow.Parent = inner

                local edge = Instance.new("UIStroke")
                edge.Color = Color3.fromRGB(255, 255, 255)
                edge.Thickness = 1.6
                edge.Transparency = 0.1
                edge.Parent = inner

                -- 개수 배지 (아이콘 아래 16px)
                local cnt = Instance.new("TextLabel")
                cnt.Name = "cnt"
                cnt.AnchorPoint = Vector2.new(0.5, 0)
                cnt.Position = UDim2.new(0.5, 0, 0.5, 16)
                cnt.Size = UDim2.fromOffset(38, 15)
                cnt.BackgroundColor3 = C_PILL
                cnt.BackgroundTransparency = 0.05
                cnt.BorderSizePixel = 0
                cnt.Font = Enum.Font.GothamBold
                cnt.TextSize = 11
                cnt.TextColor3 = Color3.fromRGB(255, 255, 255)
                cnt.Text = ""
                cnt.Visible = false
                cnt.ZIndex = 12
                cnt.Parent = holder
                mkCorner(cnt, 8)
                mkStroke(cnt, col, 1.5, 0.15)

                -- 타이머 배지 (아이콘 위 20px)
                local tm = Instance.new("TextLabel")
                tm.Name = "tmr"
                tm.AnchorPoint = Vector2.new(0.5, 1)
                tm.Position = UDim2.new(0.5, 0, 0.5, -20)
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

                return holder, cnt, tm
            end

            local function rebuildGenMarks()
                if not genLayer then return end
                genLayer:ClearAllChildren()
                table.clear(genIcons)
                table.clear(genTimers)

                local raw = collectGenerators()
                if #raw == 0 then return end

                local teamCount = 4
                for _, tm in ipairs(game:GetService("Teams"):GetChildren()) do
                    if tm.Name ~= "Spectators" then teamCount = teamCount + 0 end
                end

                -- 1차: Id 파싱
                for _, g in ipairs(raw) do
                    local p = g.part
                    local kind, owner = parseGenId(g)
                    g.pos = p.Position
                    g.kind = kind
                    g.owner = owner
                    g.level = (g.node and g.node:GetAttribute("GeneratorLevel"))
                        or p:GetAttribute("GeneratorLevel") or 0
                end

                -- 2차: 추론 (Id 파싱 끝난 뒤)
                inferGenKindsFallback(raw, teamCount)

                -- 3차: 아이콘 생성 (iron 제외)
                table.clear(genList)
                for _, g in ipairs(raw) do
                    if g.kind ~= "iron" then
                        local u, v = toMap(g.pos.X, g.pos.Z)
                        local holder, cnt, tm = buildGenMark(g)
                        holder.Position = UDim2.fromScale(u, v)
                        genList[#genList + 1] = { g = g, holder = holder, cnt = cnt, tm = tm, u = u, v = v }
                        genIcons[g.part] = holder
                    end
                end
            end

            local function updateGenLabels()
                if not ST.res then return end
                for _, rec in ipairs(genList) do
                    local g = rec.g
                    -- 타이머
                    if ST.counts then
                        local cd = getGenCountdown(g)
                        if cd then
                            rec.tm.Text = tostring(cd) .. "s"
                            rec.tm.Visible = true
                        else
                            rec.tm.Visible = false
                        end
                    else
                        rec.tm.Visible = false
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
                        local nm = (obj.Name or ""):lower()
                        local kind = nil
                        if nm:find("diamond") then kind = "diamond"
                        elseif nm:find("emerald") then kind = "emerald"
                        elseif nm:find("iron") then kind = "iron" end
                        if kind and kind ~= "iron" then
                            local amt = obj:GetAttribute("Amount") or 1
                            if type(amt) ~= "number" then amt = 1 end
                            if amt > 0 then
                                local u, v = toMap(p.Position.X, p.Position.Z)
                                local kx = math.floor(u * DROP_CELL)
                                local ky = math.floor(v * DROP_CELL)
                                local key = kind .. "|" .. kx .. "|" .. ky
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
                        local holder = Instance.new("Frame")
                        holder.AnchorPoint = Vector2.new(0.5, 0.5)
                        holder.Size = UDim2.fromOffset(DROP_SIDE * 2, DROP_SIDE * 2)
                        holder.BackgroundTransparency = 1
                        holder.ZIndex = 5
                        holder.Parent = dropLayer

                        local outer = Instance.new("Frame")
                        outer.AnchorPoint = Vector2.new(0.5, 0.5)
                        outer.Position = UDim2.fromScale(0.5, 0.5)
                        outer.BackgroundTransparency = 1
                        outer.ClipsDescendants = true
                        outer.ZIndex = 5
                        outer.Parent = holder
                        local vis = DROP_SIDE * math.sqrt(2)
                        if b.kind == "emerald" then
                            outer.Size = UDim2.fromOffset(vis, vis * 0.68)
                        else
                            outer.Size = UDim2.fromOffset(vis, vis)
                        end

                        local inner = Instance.new("Frame")
                        inner.AnchorPoint = Vector2.new(0.5, 0.5)
                        inner.Position = UDim2.fromScale(0.5, 0.5)
                        inner.Size = UDim2.fromOffset(DROP_SIDE, DROP_SIDE)
                        inner.Rotation = 45
                        inner.BackgroundColor3 = col
                        inner.BorderSizePixel = 0
                        inner.ZIndex = 5
                        inner.Parent = outer

                        local lbl = Instance.new("TextLabel")
                        lbl.AnchorPoint = Vector2.new(0.5, 0)
                        lbl.Position = UDim2.new(0.5, 0, 0.5, 11)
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
                    if rec then
                        local cu = b.u / math.max(1, b.n)
                        local cv = b.v / math.max(1, b.n)
                        rec.holder.Position = UDim2.fromScale(cu, cv)
                        if b.amt >= 2 then
                            rec.lbl.Text = "x" .. tostring(b.amt)
                            rec.lbl.Visible = ST.counts
                        else
                            rec.lbl.Visible = false
                        end
                    end
                end

                -- 사라진 드롭 정리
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
                local c = Instance.new("UICorner")
                c.CornerRadius = UDim.new(1, 0)
                c.Parent = ball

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

                -- 시선 화살표
                local arrow = Instance.new("Frame")
                arrow.Name = "arrow"
                arrow.AnchorPoint = Vector2.new(0.5, 0.5)
                arrow.Size = UDim2.fromOffset(2, isMe and 11 or 8)
                arrow.Position = UDim2.new(0.5, 0, 0, -(size * 0.5 + 6))
                arrow.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
                arrow.BorderSizePixel = 0
                arrow.ZIndex = 9
                arrow.Parent = ball

                m = { ball = ball, arrow = arrow, rad = size * 0.5 + 4, lastX = -1e9, lastY = -1e9 }
                playerMarks[pl] = m
                return m
            end

            local function updatePlayers()
                if not hudLayer then return end
                hudLayer.Visible = ST.players and true or false
                if not ST.players then return end

                local cam = workspace.CurrentCamera
                for _, pl in ipairs(Players:GetPlayers()) do
                    if pl ~= LP then
                        local ok, _ = pcall(function() return pl.Team end)
                        if ok then end
                    end
                    local char = pl.Character
                    local hrp  = char and char:FindFirstChild("Humanoid")
                    local rootPart = char and char:FindFirstChild("HumanoidRootPart")
                    if rootPart then
                        local m = ensureMark(pl)
                        local u, v = toMap(rootPart.Position.X, rootPart.Position.Z)
                        if math.abs(u - m.lastX) > 0.0005 or math.abs(v - m.lastY) > 0.0005 then
                            m.lastX, m.lastY = u, v
                            m.ball.Position = UDim2.fromScale(u, v)
                        end
                        m.ball.Visible = true
                        -- 시선
                        if cam then
                            local look = cam.CFrame.LookVector
                            local ang  = math.atan2(look.X, -look.Z)
                            if pl == LP then
                                m.ball.Rotation = 0
                                m.arrow.Rotation = math.deg(ang)
                                m.arrow.Visible = true
                            else
                                m.arrow.Visible = false
                            end
                        end
                    else
                        local m = playerMarks[pl]
                        if m then m.ball.Visible = false end
                    end
                end

                -- 나간 플레이어 정리
                for pl, m in pairs(playerMarks) do
                    if not pl.Parent or not pl.Character then
                        if not pl.Parent then
                            m.ball:Destroy()
                            playerMarks[pl] = nil
                        end
                    end
                end
            end

            ------------------------------------------------------------------
            -- GUI
            ------------------------------------------------------------------
            local function clampRoot()
                if not root then return end
                local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
                if not vp then return end
                local px, py = root.Position.X.Offset, root.Position.Y.Offset
                local w, h   = root.AbsoluteSize.X, root.AbsoluteSize.Y
                local nx = math.clamp(px, -w + 40, vp.X - 40)
                local ny = math.clamp(py, 0, vp.Y - 40)
                if nx ~= px or ny ~= py then
                    root.Position = UDim2.fromOffset(nx, ny)
                end
            end

            local function bindDrag(handleFrame)
                local dragging, startPos, startMouse = false, nil, nil
                addConn(handleFrame.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.Touch then
                        dragging   = true
                        startMouse = input.Position
                        startPos   = root.Position
                    end
                end))
                addConn(UserInputService.InputChanged:Connect(function(input)
                    if not dragging then return end
                    if input.UserInputType ~= Enum.UserInputType.MouseMovement
                    and input.UserInputType ~= Enum.UserInputType.Touch then return end
                    local d = input.Position - startMouse
                    root.Position = UDim2.fromOffset(
                        startPos.X.Offset + d.X,
                        startPos.Y.Offset + d.Y
                    )
                end))
                addConn(UserInputService.InputEnded:Connect(function(input)
                    if not dragging then return end
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.Touch then
                        dragging = false
                        clampRoot()
                    end
                end))
            end

            local function bindResize(f, ax, ay)
                local resizing, sSize, sPos, sMouse = false, nil, nil, nil
                addConn(f.InputBegan:Connect(function(input)
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.Touch then
                        resizing = true
                        sSize    = root.AbsoluteSize
                        sPos     = root.Position
                        sMouse   = input.Position
                    end
                end))
                addConn(UserInputService.InputChanged:Connect(function(input)
                    if not resizing then return end
                    if input.UserInputType ~= Enum.UserInputType.MouseMovement
                    and input.UserInputType ~= Enum.UserInputType.Touch then return end
                    local d = input.Position - sMouse
                    local w, h = sSize.X, sSize.Y
                    if ax == 1 then w = w + d.X elseif ax == 0 then w = w - d.X end
                    if ay == 1 then h = h + d.Y elseif ay == 0 then h = h - d.Y end
                    w = math.clamp(w, MIN_SIZE, 900)
                    h = math.clamp(h, MIN_SIZE, 900)
                    root.Size = UDim2.fromOffset(w, h)
                    if ax == 0 or ay == 0 then
                        local nw, nh = root.AbsoluteSize.X, root.AbsoluteSize.Y
                        local px, py = sPos.X.Offset, sPos.Y.Offset
                        if ax == 0 then px = px + (sSize.X - nw) end
                        if ay == 0 then py = py + (sSize.Y - nh) end
                        root.Position = UDim2.fromOffset(px, py)
                    end
                end))
                addConn(UserInputService.InputEnded:Connect(function(input)
                    if not resizing then return end
                    if input.UserInputType == Enum.UserInputType.MouseButton1
                    or input.UserInputType == Enum.UserInputType.Touch then
                        resizing = false
                        clampRoot()
                    end
                end))
            end

            local function createPanel()
                root = Instance.new("Frame")
                root.Name = "Minimap"
                root.AnchorPoint = Vector2.new(0, 0)
                root.Position = UDim2.fromOffset(20, 20)
                root.Size = UDim2.fromOffset(ROOT_SIZE, ROOT_SIZE)
                root.BackgroundColor3 = C_MAIN
                root.BorderSizePixel = 0
                root.Active = true
                root.ClipsDescendants = true
                root.ZIndex = 5
                root.Parent = (gethui and gethui()) or game:GetService("CoreGui")
                mkCorner(root, 8)
                mkStroke(root, C_STROKE, 1, 0)

                header = mkFrame(root, "header", C_MAIN_DARK, 20)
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
                contentRoot.ClipsDescendants = false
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
                    f.ClipsDescendants = false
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

                -- 북쪽 점 (contentRoot 안 → 회전 자동 추종)
                northDot = Instance.new("Frame")
                northDot.Name = "north"
                northDot.AnchorPoint = Vector2.new(0.5, 0.5)
                northDot.Size = UDim2.fromOffset(5, 5)
                northDot.BackgroundColor3 = C_ACCENT
                northDot.BorderSizePixel = 0
                northDot.ZIndex = 11
                northDot.Parent = contentRoot
                local nc = Instance.new("UICorner")
                nc.CornerRadius = UDim.new(1, 0)
                nc.Parent = northDot

                -- 리사이즈 핸들
                local handles = {
                    { 0,   0.5, UDim2.fromOffset(7, 7),  UDim2.new(0, -3, 0.5, -3),  Enum.UICursorShape.SizeWe },
                    { 1,   0.5, UDim2.fromOffset(7, 7),  UDim2.new(1, -4, 0.5, -3),  Enum.UICursorShape.SizeWe },
                    { 0.5, 0,   UDim2.fromOffset(7, 7),  UDim2.new(0.5, -3, 0, -3),  Enum.UICursorShape.SizeNS },
                    { 0.5, 1,   UDim2.fromOffset(7, 7),  UDim2.new(0.5, -3, 1, -4),  Enum.UICursorShape.SizeNS },
                    { 0,   0,   UDim2.fromOffset(10, 10), UDim2.new(0, -4, 0, -4),   Enum.UICursorShape.SizeNWSE },
                    { 1,   0,   UDim2.fromOffset(10, 10), UDim2.new(1, -6, 0, -4),   Enum.UICursorShape.SizeNESW },
                    { 0,   1,   UDim2.fromOffset(10, 10), UDim2.new(0, -4, 1, -6),   Enum.UICursorShape.SizeNESW },
                    { 1,   1,   UDim2.fromOffset(10, 10), UDim2.new(1, -6, 1, -6),   Enum.UICursorShape.SizeNWSE },
                }
                for _, h in ipairs(handles) do
                    local f = Instance.new("Frame")
                    f.Name = "rz"
                    f.BackgroundTransparency = 1
                    f.AnchorPoint = Vector2.new(h[1], h[2])
                    f.Position = h[4]
                    f.Size = h[3]
                    f.ZIndex = 30
                    f.Active = true
                    f.Parent = root
                    bindResize(f, h[1], h[2])
                end

                bindDrag(header)

                addConn(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
                    if not canvas then return end
                    local w = root.AbsoluteSize.X
                    local h = root.AbsoluteSize.Y - HEADER_H
                    contentBase = math.min(w, h)
                    lastSizePx = 0
                    applyTransform()
                end))
            end

            ------------------------------------------------------------------
            -- 빌드/티어다운
            ------------------------------------------------------------------
            local buildToken = 0

            local function build()
                if not root then return false end
                if not align then
                    if not loadAlign() then
                        if not computeAlign() then return false end
                    end
                end

                buildToken = buildToken + 1
                local tok = buildToken

                -- 침대
                local ok, list = pcall(scanBedsNow)
                if not ok then list = {} end
                assignBedTeams(list)
                bedData = list

                if not align then
                    if not computeAlign() then return false end
                end

                -- 지형
                local okT, errT = pcall(rasterizeTerrain)
                if not okT then warn("[Minimap] terrain: " .. tostring(errT)) end

                if tok ~= buildToken then return false end

                buildTerrainFrames()
                buildIslandFrames()
                rebuildBedMarks()
                rebuildGenMarks()
                updateDrops(true)
                updateGenLabels()

                -- 북쪽 점 위치
                if northDot and align then
                    local a = align
                    northDot.Position = UDim2.fromScale(
                        0.5 + a.st * RING_R,
                        0.5 - a.ct * RING_R
                    )
                end

                -- contentBase
                contentBase = math.min(root.AbsoluteSize.X, root.AbsoluteSize.Y - HEADER_H)
                if contentBase < 40 then contentBase = 40 end
                lastSizePx = 0
                applyTransform()

                -- 초기 가시성
                if terrainLayer then terrainLayer.Visible = ST.terrain end
                if baseLayer    then baseLayer.Visible    = ST.beds end
                if bedLayer     then bedLayer.Visible     = ST.beds end
                if genLayer     then genLayer.Visible     = ST.res end
                if dropLayer    then dropLayer.Visible    = ST.res end
                if hudLayer     then hudLayer.Visible     = ST.players end

                return true
            end

            local function teardown()
                buildToken = buildToken + 1
                eachConn()
                if root then
                    pcall(function() root:Destroy() end)
                end
                root, header, canvas, northDot, contentRoot = nil, nil, nil, nil, nil
                terrainLayer, baseLayer, bedLayer, genLayer, dropLayer, hudLayer =
                    nil, nil, nil, nil, nil, nil
                table.clear(genList)
                table.clear(genTimers)
                table.clear(genIcons)
                table.clear(dropFrames)
                table.clear(bedMarks)
                table.clear(bedData)
                table.clear(playerMarks)
                table.clear(terrainGrid)
                ST.busy = false
            end

            ------------------------------------------------------------------
            -- 옵션 (Level 2 = 순수 GUI 등록)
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
                    applyTransform()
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
                    if not ST.counts then
                        for _, rec in ipairs(genList) do
                            if rec.tm then rec.tm.Visible = false end
                        end
                        for _, rec in pairs(dropFrames) do
                            if rec.lbl then rec.lbl.Visible = false end
                        end
                    else
                        updateGenLabels()
                        updateDrops(true)
                    end
                end,
            })

            ------------------------------------------------------------------
            -- 초기 상태 동기화
            ------------------------------------------------------------------
            if show_players then ST.players = show_players.Enabled and true or false end
            if rotate_map   then ST.rotate  = rotate_map.Enabled   and true or false end
            if show_res     then ST.res     = show_res.Enabled     and true or false end
            if show_beds    then ST.beds    = show_beds.Enabled    and true or false end
            if show_terrain then ST.terrain = show_terrain.Enabled and true or false end
            if show_counts  then ST.counts  = show_counts.Enabled  and true or false end

            ------------------------------------------------------------------
            -- 루프
            ------------------------------------------------------------------
            local loopConn = RunService.RenderStepped:Connect(function(dt)
                if not ST.on then return end
                if not align then return end
                if dt > 0.2 then dt = 0.2 end

                updateViewRotation(dt)
                if hudLayer and hudLayer.Visible then
                    updatePlayers()
                end

                local now = tick()
                if now - ST.lastCount >= COUNT_HZ then
                    ST.lastCount = now
                    if ST.res then
                        updateGenLabels()
                        updateDrops(false)
                    end
                end
            end)
            conns[#conns + 1] = loopConn

            ------------------------------------------------------------------
            -- 재빌드 훅 (침대 재스캔)
            ------------------------------------------------------------------
            local function autoRebuild()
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
                            if not align then
                                if not computeAlign() then
                                    task.wait(3)
                                    tries = tries + 1
                                    continue
                                end
                            end
                            if align then
                                pcall(rasterizeTerrain)
                                buildTerrainFrames()
                                buildIslandFrames()
                                rebuildBedMarks()
                                if northDot then
                                    local a = align
                                    northDot.Position = UDim2.fromScale(
                                        0.5 + a.st * RING_R,
                                        0.5 - a.ct * RING_R
                                    )
                                end
                            end
                            break
                        end
                        task.wait(3)
                        tries = tries + 1
                    end
                    ST.busy = false
                end)
            end

            local bedTagConn = CollectionService:GetInstanceAddedSignal("bed")
            addConn(bedTagConn:Connect(function()
                task.delay(1, autoRebuild)
            end))

            ------------------------------------------------------------------
            -- 공개 API
            ------------------------------------------------------------------
            local api = function(enabled: boolean)
                if enabled then
                    ST.on = true
                    if not root then
                        pcall(createPanel)
                    end
                    local ok, okBuild = pcall(build)
                    if not ok or not okBuild then
                        -- 침대 없음 → 재시도 예약
                        task.spawn(autoRebuild)
                    end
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
