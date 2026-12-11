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

    local module_autoblockin = (function()
        return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
            -- ============ 상수 ============
            local CELL = 3
            local EPS = 1e-4
            local UP = Vector3.new(0, 1, 0)
            local MAX_MISS = 5
            local MIN_DELAY = 0.20
            local MAX_DELAY = 0.40
            local DEF_DIST = 3
            local DEF_ATTACH = 4
            local DEF_DELAY = 0.28
            local HL_FILL = Color3.fromRGB(255, 48, 48)
            local HL_LINE = Color3.fromRGB(255, 96, 96)
            local CHUNK = 9

            -- ============ 알림 ============
            local function nmsg(level, text)
                if type(notify) ~= "table" then return end
                local fn = notify[level]
                if type(fn) ~= "function" then return end
                local ok = pcall(fn, text)
                if not ok then pcall(fn, "AutoBlockIn", text) end
            end

            -- ============ 상태 ============
            local ST = {
                on = false, gen = 0, conns = {},
                busy = false, busyToken = nil,
                placing = false, placingToken = nil,
                ticking = false, slotBusy = false,
                phase = "idle",
                opt = {
                    live = true, attach = DEF_ATTACH, refill = true,
                    tunnel = true, enclose = true, tool = true, direct = true,
                    hl = true, learn = false, phaseMine = true,
                    dist = DEF_DIST, bdelay = DEF_DELAY,
                },
                spatial = {},
                enemyBeds = {},
                myTeam = nil, bedless = true, myName = 0,
                mapRoot = nil, blocksFolder = nil,
                localChar = nil, target = nil,
                myCells = {}, hotbarMap = {}, lastTool = nil,
                placeTpl = nil, schemaIdx = 1,
                placeQueue = {}, refillQueue = {},
                lastBreak = 0, lastPlace = 0,
                adaptDelay = DEF_DELAY, missStreak = 0, tplMiss = 0,
                activeUntil = 0,
                gqu = nil, phaseMarked = {}, phaseParts = {},
                hl = nil, hlCell = nil,
                damageRemote = nil, placeRemote = nil,
                breakEvent = nil, placeEvent = nil,
                net = nil,
            }

            -- ============ 옵션 판독 ============
            local function readToggle(o, fb)
                if o == nil then return fb end
                return o.Enabled == true
            end
            local function readSlider(o, fb)
                if o == nil then return fb end
                local v = tonumber(o.Value)
                if v == nil then return fb end
                return v
            end
            local setupPhaseMine, teardownPhaseMine

            -- ============ 옵션 ============
            local liveOpt = handle:CreateToggle({ Name = "Live scan", Default = true,
                Tooltip = "Rescan the bed defense every second while idle.",
                Function = function(v) ST.opt.live = (v == true) end })
            local attachOpt = handle:CreateSlider({ Name = "Attach range",
                Min = 2, Max = 8, Decimal = 1, Default = DEF_ATTACH, Suffix = " studs",
                Tooltip = "Start block-in the moment you touch the defense.",
                Function = function(v) ST.opt.attach = tonumber(v) or DEF_ATTACH end })
            local refillOpt = handle:CreateToggle({ Name = "Instant refill", Default = true,
                Tooltip = "Re-place a block-in block the instant it breaks.",
                Function = function(v) ST.opt.refill = (v == true) end })
            local tunnelOpt = handle:CreateToggle({ Name = "Auto tunnel", Default = true,
                Tooltip = "Mine through the defense and advance cell by cell.",
                Function = function(v) ST.opt.tunnel = (v == true) end })
            local encloseOpt = handle:CreateToggle({ Name = "Full enclose", Default = true,
                Tooltip = "Wrap every side of your body except the mining front.",
                Function = function(v) ST.opt.enclose = (v == true) end })
            local toolOpt = handle:CreateToggle({ Name = "Auto tool", Default = true,
                Tooltip = "Switch to the correct tool for each layer material.",
                Function = function(v) ST.opt.tool = (v == true) end })
            local directOpt = handle:CreateToggle({ Name = "Direct bed break", Default = true,
                Tooltip = "Skip enclose when the defense is one layer or less.",
                Function = function(v) ST.opt.direct = (v == true) end })
            local hlOpt = handle:CreateToggle({ Name = "Highlight", Default = true,
                Tooltip = "Draw a red box on the best entry point.",
                Function = function(v) ST.opt.hl = (v == true) end })
            local distOpt = handle:CreateSlider({ Name = "Break distance",
                Min = 1, Max = 6, Decimal = 0, Default = DEF_DIST, Suffix = " blocks",
                Tooltip = "Break the bed once you are this close.",
                Function = function(v) ST.opt.dist = tonumber(v) or DEF_DIST end })
            local bdelayOpt = handle:CreateSlider({ Name = "Break interval",
                Min = MIN_DELAY, Max = MAX_DELAY, Decimal = 2, Default = DEF_DELAY, Suffix = "s",
                Tooltip = "Delay between block breaks. Game cooldown is 0.30s.",
                Function = function(v) ST.opt.bdelay = tonumber(v) or DEF_DELAY end })
            local learnOpt = handle:CreateToggle({ Name = "Learn placement", Default = false,
                Tooltip = "Record one manual block placement as the template.",
                Function = function(v) ST.opt.learn = (v == true) end })
            local phaseOpt = handle:CreateToggle({ Name = "Mine through players", Default = true,
                Tooltip = "Ignore player bodies during block queries.",
                Function = function(v)
                    ST.opt.phaseMine = (v == true)
                    if ST.on and setupPhaseMine then
                        if ST.opt.phaseMine then setupPhaseMine() else teardownPhaseMine() end
                    end
                end })

            ST.opt.live = readToggle(liveOpt, ST.opt.live)
            ST.opt.refill = readToggle(refillOpt, ST.opt.refill)
            ST.opt.tunnel = readToggle(tunnelOpt, ST.opt.tunnel)
            ST.opt.enclose = readToggle(encloseOpt, ST.opt.enclose)
            ST.opt.tool = readToggle(toolOpt, ST.opt.tool)
            ST.opt.direct = readToggle(directOpt, ST.opt.direct)
            ST.opt.hl = readToggle(hlOpt, ST.opt.hl)
            ST.opt.learn = readToggle(learnOpt, ST.opt.learn)
            ST.opt.phaseMine = readToggle(phaseOpt, ST.opt.phaseMine)
            ST.opt.attach = readSlider(attachOpt, ST.opt.attach)
            ST.opt.dist = readSlider(distOpt, ST.opt.dist)
            ST.opt.bdelay = readSlider(bdelayOpt, ST.opt.bdelay)

            if ST.opt.attach < 2 then ST.opt.attach = 2 end
            if ST.opt.attach > 8 then ST.opt.attach = 8 end
            ST.opt.dist = math.floor((tonumber(ST.opt.dist) or DEF_DIST) + 0.5)
            if ST.opt.dist < 1 then ST.opt.dist = 1 end
            if ST.opt.dist > 6 then ST.opt.dist = 6 end
            if ST.opt.bdelay < MIN_DELAY then ST.opt.bdelay = MIN_DELAY end
            if ST.opt.bdelay > MAX_DELAY then ST.opt.bdelay = MAX_DELAY end
            ST.adaptDelay = ST.opt.bdelay

            -- ============ 서비스 ============
            local SV = {}
            local function getSvc(name)
                local s = SV[name]
                if s then return s end
                local ok, got = pcall(game.GetService, game, name)
                if ok and got then SV[name] = got; return got end
                return nil
            end
            local function getLP()
                local ps = getSvc("Players")
                return ps and ps.LocalPlayer or nil
            end

            -- ============ 리모트 ============
            local NET_PATH = {
                "rbxts_include", "node_modules", "@easy-games", "block-engine",
                "node_modules", "@rbxts", "net", "out", "_NetManaged",
            }
            local function netFolder()
                if ST.net then return ST.net end
                local rs = getSvc("ReplicatedStorage")
                if not rs then return nil end
                local cur = rs
                for _, seg in ipairs(NET_PATH) do
                    local ok, nxt = pcall(function() return cur:FindFirstChild(seg) end)
                    if not ok or not nxt then return nil end
                    cur = nxt
                end
                ST.net = cur
                return cur
            end
            local function grabRemote(name)
                local f = netFolder()
                if not f then return nil end
                local ok, r = pcall(function() return f:FindFirstChild(name) end)
                if ok and r then return r end
                return nil
            end

            -- ============ 그리드 ============
            local function worldToCell(p)
                if not p then return nil end
                return Vector3.new(
                    math.floor(p.X / CELL + 0.5),
                    math.floor(p.Y / CELL + 0.5),
                    math.floor(p.Z / CELL + 0.5))
            end
            local function cellToWorld(c)
                if not c then return nil end
                return Vector3.new(c.X * CELL, c.Y * CELL, c.Z * CELL)
            end
            local function ck(c)
                if not c then return "" end
                return tostring(math.floor(c.X)) .. "|" ..
                       tostring(math.floor(c.Y)) .. "|" ..
                       tostring(math.floor(c.Z))
            end

            -- ============ 강도표 ============
            local STRENGTH = {
                { "bedrock", 9999 }, { "obsidian", 500 },
                { "emerald_block", 200 }, { "diamond_block", 200 }, { "iron_block", 100 },
                { "moss", 40 }, { "marble", 30 }, { "andesite", 25 }, { "granite", 25 },
                { "stone", 25 },
                { "red_sandstone", 20 }, { "sandstone", 20 }, { "limestone", 20 },
                { "barrel", 20 }, { "bookshelf", 20 }, { "chest", 20 },
                { "log", 16 }, { "plank", 16 }, { "wood", 16 },
                { "red_sand", 15 }, { "haybale", 15 },
                { "clay", 8 }, { "wool", 8 }, { "cotton", 8 },
                { "sand", 10 }, { "grass", 10 }, { "snow", 5 }, { "glass", 1 },
            }
            local function strengthOf(name)
                local n = string.lower(tostring(name or ""))
                if n == "" then return 0 end
                for _, row in ipairs(STRENGTH) do
                    if string.find(n, row[1], 1, true) then return row[2] end
                end
                return 1
            end

            -- ============ 도구 판별 ============
            local function toolKindOf(name)
                local n = string.lower(tostring(name or ""))
                if n == "" then return nil end
                if string.find(n, "shear", 1, true) then return "shears" end
                if string.find(n, "pickaxe", 1, true) then return "pick" end
                if string.find(n, "pick", 1, true) then return "pick" end
                if string.find(n, "_axe", 1, true) then return "axe" end
                if string.find(n, "axe_", 1, true) then return "axe" end
                if n == "axe" then return "axe" end
                return nil
            end
            local function matchesTool(name, kind)
                local k = toolKindOf(name)
                return k ~= nil and k == kind
            end
            local function materialKindOf(blockName)
                local n = string.lower(tostring(blockName or ""))
                if n == "" then return "pick" end
                if string.find(n, "wool", 1, true) then return "shears" end
                if string.find(n, "cotton", 1, true) then return "shears" end
                if string.find(n, "carpet", 1, true) then return "shears" end
                if string.find(n, "log", 1, true) then return "axe" end
                if string.find(n, "plank", 1, true) then return "axe" end
                if string.find(n, "barrel", 1, true) then return "axe" end
                if string.find(n, "bookshelf", 1, true) then return "axe" end
                if string.find(n, "haybale", 1, true) then return "axe" end
                if string.find(n, "wood", 1, true) then return "axe" end
                if string.find(n, "chest", 1, true) then return "axe" end
                return "pick"
            end

            -- ============ 손 / 인벤토리 ============
            local function handName()
                local lp = getLP()
                if not lp or not lp.Character then return nil end
                local h = lp.Character:FindFirstChild("HandInvItem")
                if h and h:IsA("ObjectValue") then
                    local v = h.Value
                    if v then return v.Name end
                end
                return nil
            end
            local function inventory()
                local lp = getLP()
                if not lp or not lp.Character then return nil end
                return lp.Character:FindFirstChild("InventoryFolder")
                    or lp.Character:FindFirstChild("Inventory")
            end

            -- ============ 핫바 ============
            local SLOT_KEYS = {
                Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three,
                Enum.KeyCode.Four, Enum.KeyCode.Five, Enum.KeyCode.Six,
                Enum.KeyCode.Seven, Enum.KeyCode.Eight, Enum.KeyCode.Nine,
            }
            local function pressSlot(n)
                if type(n) ~= "number" or n < 1 or n > 9 then return false end
                local kc = SLOT_KEYS[n]
                if not kc then return false end
                local vim = getSvc("VirtualInputManager")
                if not vim then return false end
                local okA = pcall(function() vim:SendKeyEvent(kc, true) end)
                if okA then
                    task.wait(0.03)
                    pcall(function() vim:SendKeyEvent(kc, false) end)
                    return true
                end
                local okB = pcall(function() vim:SendKeyEvent(true, false, "", kc) end)
                if okB then
                    task.wait(0.03)
                    pcall(function() vim:SendKeyEvent(false, false, "", kc) end)
                    return true
                end
                return false
            end
            local function learnHotbar()
                if ST.slotBusy then return ST.hotbarMap end
                ST.slotBusy = true
                local map = {}
                local prev = handName()
                for i = 1, 9 do
                    if not ST.on or ST.busy then
                        ST.slotBusy = false
                        return ST.hotbarMap
                    end
                    pressSlot(i)
                    task.wait(0.06)
                    local h = handName()
                    if h then map[h] = i end
                end
                if prev and map[prev] then pressSlot(map[prev]) end
                ST.hotbarMap = map
                ST.slotBusy = false
                return map
            end
            local function equipKind(kind)
                if not ST.opt.tool then return false end
                if ST.slotBusy then return false end
                local want = string.lower(tostring(kind or ""))
                if want == "" then return false end
                local cur = handName()
                if cur and matchesTool(cur, want) then
                    ST.lastTool = cur
                    return true
                end
                ST.slotBusy = true
                for name, s in pairs(ST.hotbarMap) do
                    if matchesTool(name, want) then
                        pressSlot(s)
                        local h = handName()
                        if h and matchesTool(h, want) then
                            ST.lastTool = h
                            ST.slotBusy = false
                            return true
                        end
                    end
                end
                for i = 1, 9 do
                    pressSlot(i)
                    local h = handName()
                    if h and matchesTool(h, want) then
                        ST.hotbarMap[h] = i
                        ST.lastTool = h
                        ST.slotBusy = false
                        return true
                    end
                end
                ST.slotBusy = false
                return false
            end
            local function equipByName(name)
                if not name then return false end
                if ST.slotBusy then return false end
                local low = string.lower(name)
                local cur = handName()
                if cur and string.lower(cur) == low then return true end
                ST.slotBusy = true
                local slot = ST.hotbarMap[name]
                if slot then
                    pressSlot(slot)
                    local h = handName()
                    if h and string.lower(h) == low then
                        ST.slotBusy = false
                        return true
                    end
                end
                for i = 1, 9 do
                    pressSlot(i)
                    local h = handName()
                    if h and string.lower(h) == low then
                        ST.hotbarMap[h] = i
                        ST.slotBusy = false
                        return true
                    end
                end
                ST.slotBusy = false
                return false
            end

            -- ============ 블럭 필터 ============
            local NOT_BLOCK = {
                fireball = true, tnt = true, snowball = true,
                potion = true, apple = true, golden_apple = true,
                enchanted_apple = true, egg = true,
            }
            local NOT_BLOCK_PAT = {
                "pickaxe", "_axe", "shear", "sword", "bow", "arrow",
                "helmet", "chestplate", "boots", "leggings",
            }
            local function isBlockItem(name)
                local n = string.lower(tostring(name or ""))
                if n == "" then return false end
                if NOT_BLOCK[n] then return false end
                for _, p in ipairs(NOT_BLOCK_PAT) do
                    if string.find(n, p, 1, true) then return false end
                end
                return true
            end
            local function bestBlock()
                local inv = inventory()
                if not inv then return nil end
                local best, bestScore = nil, 0
                for _, c in ipairs(inv:GetChildren()) do
                    local name = c.Name
                    if isBlockItem(name) then
                        local amt = c:GetAttribute("Amount") or c:GetAttribute("Count")
                        local amtN = tonumber(amt)
                        if amtN == nil or amtN > 0 then
                            local s = strengthOf(name)
                            if s > bestScore and s < 999 then
                                best, bestScore = name, s
                            end
                        end
                    end
                end
                return best
            end

            -- ============ 유틸 ============
            local function faceNormalToward(fromPos, toPos)
                if not fromPos or not toPos then return UP end
                local d = toPos - fromPos
                local ax, ay, az = math.abs(d.X), math.abs(d.Y), math.abs(d.Z)
                if ax >= ay and ax >= az then
                    return Vector3.new(d.X >= 0 and 1 or -1, 0, 0)
                elseif az >= ay then
                    return Vector3.new(0, 0, d.Z >= 0 and 1 or -1)
                else
                    return Vector3.new(0, d.Y >= 0 and 1 or -1, 0)
                end
            end
            local function ser(v)
                if typeof(v) == "Vector3" then
                    return { __v3 = true, X = v.X, Y = v.Y, Z = v.Z }
                elseif type(v) == "table" then
                    local c = {}
                    for k, vv in pairs(v) do c[k] = ser(vv) end
                    return c
                end
                return v
            end
            local function deser(v)
                if type(v) == "table" then
                    if v.__v3 then return Vector3.new(v.X or 0, v.Y or 0, v.Z or 0) end
                    local c = {}
                    for k, vv in pairs(v) do c[k] = deser(vv) end
                    return c
                end
                return v
            end

            -- ============ config ============
            local function cfgLoad()
                if not config then return nil end
                for _, call in ipairs({
                    function() return config.load() end,
                    function() return config:load() end,
                    function() return config.Load() end,
                    function() return config:Load() end,
                }) do
                    local ok, v = pcall(call)
                    if ok and type(v) == "table" then return v end
                end
                return nil
            end
            local function cfgSave(t)
                if not config or type(t) ~= "table" then return false end
                for _, call in ipairs({
                    function() return config.save(t) end,
                    function() return config:save(t) end,
                    function() return config.Save(t) end,
                    function() return config:Save(t) end,
                }) do
                    local ok = pcall(call)
                    if ok then return true end
                end
                return false
            end
            local function loadTemplate()
                local cfg = cfgLoad()
                if type(cfg) ~= "table" then return nil end
                local raw = cfg.autoblockin_place_template
                if not raw then return nil end
                local okD, tpl = pcall(deser, raw)
                if okD and type(tpl) == "table" then return tpl end
                return nil
            end
            local function saveTemplate(tpl)
                if type(tpl) ~= "table" then return end
                local cfg = cfgLoad()
                if type(cfg) ~= "table" then return end
                cfg.autoblockin_place_template = ser(tpl)
                cfgSave(cfg)
            end

            -- ============ Place 스키마 ============
            local SCHEMAS = {
                function(item, cell, wp, n)
                    return { blockRef = { blockPosition = cell }, blockType = item,
                             position = wp, hitPosition = wp, hitNormal = n }
                end,
                function(item, cell, wp, n)
                    return { blockRef = { blockPosition = cell }, itemName = item,
                             hitPosition = wp, hitNormal = n }
                end,
                function(item, cell, wp, n)
                    return { blockPosition = cell, blockType = item,
                             hitPosition = wp, hitNormal = n }
                end,
            }
            local function buildPlacePayload(item, cell, wp, n, idx)
                idx = tonumber(idx) or 1
                local fn = SCHEMAS[idx] or SCHEMAS[1]
                local ok, p = pcall(fn, item, cell, wp, n)
                if ok and type(p) == "table" then return p end
                return nil
            end

            -- ============ 팀 ============
            local TEAM_COLORS = {
                { name = "Blue", r = 74, g = 180, b = 242 },
                { name = "Orange", r = 242, g = 142, b = 41 },
                { name = "Pink", r = 255, g = 85, b = 255 },
                { name = "Yellow", r = 255, g = 255, b = 85 },
            }
            local function teamFromColor(c3)
                if not c3 then return nil end
                local r, g, b = c3.R * 255, c3.G * 255, c3.B * 255
                for _, t in ipairs(TEAM_COLORS) do
                    if math.abs(r - t.r) <= 5 and math.abs(g - t.g) <= 5
                    and math.abs(b - t.b) <= 5 then return t.name end
                end
                return nil
            end
            local function getMyTeam()
                local lp = getLP()
                if not lp then return nil end
                local ok, team = pcall(function() return lp.Team end)
                if ok and team then return team.Name end
                local ch = lp.Character
                if ch then
                    local okA, a = pcall(function() return ch:GetAttribute("Team") end)
                    if okA and a then return tostring(a) end
                end
                return nil
            end
            local function teamsMatch(a, b)
                if a == nil or b == nil then return false end
                local la = string.lower(tostring(a))
                local lb = string.lower(tostring(b))
                if la == lb then return true end
                if string.find(la, lb, 1, true) then return true end
                if string.find(lb, la, 1, true) then return true end
                return false
            end

            -- ============ Spatial index ============
            local function chunkKey(cx, cy, cz)
                return tostring(cx) .. "|" .. tostring(cy) .. "|" .. tostring(cz)
            end
            local function pointInPart(p, pt)
                if not p or not p.Parent then return false end
                local pos, sz = p.Position, p.Size
                return math.abs(pt.X - pos.X) <= sz.X * 0.5 + EPS
                    and math.abs(pt.Y - pos.Y) <= sz.Y * 0.5 + EPS
                    and math.abs(pt.Z - pos.Z) <= sz.Z * 0.5 + EPS
            end
            local function indexPart(p)
                if not p or not p.Parent or not p:IsA("BasePart") then return end
                if not ST.spatial then ST.spatial = {} end
                local cf, sz = p.CFrame, p.Size
                local half = sz * 0.5
                local center = cf.Position
                local minX, maxX = center.X - half.X, center.X + half.X
                local minY, maxY = center.Y - half.Y, center.Y + half.Y
                local minZ, maxZ = center.Z - half.Z, center.Z + half.Z
                local c0x, c1x = math.floor(minX / CHUNK), math.floor(maxX / CHUNK)
                local c0y, c1y = math.floor(minY / CHUNK), math.floor(maxY / CHUNK)
                local c0z, c1z = math.floor(minZ / CHUNK), math.floor(maxZ / CHUNK)
                local total = (c1x-c0x+1) * (c1y-c0y+1) * (c1z-c0z+1)
                if total > 2000 then
                    c0x = math.floor(center.X / CHUNK); c1x = c0x
                    c0y = math.floor(center.Y / CHUNK); c1y = c0y
                    c0z = math.floor(center.Z / CHUNK); c1z = c0z
                end
                for cx = c0x, c1x do
                    for cy = c0y, c1y do
                        for cz = c0z, c1z do
                            local k = chunkKey(cx, cy, cz)
                            local list = ST.spatial[k]
                            if not list then list = {}; ST.spatial[k] = list end
                            table.insert(list, p)
                        end
                    end
                end
            end
            local function buildSpatial()
                ST.spatial = {}
                if not ST.blocksFolder then return end
                for _, p in ipairs(ST.blocksFolder:GetChildren()) do
                    indexPart(p)
                end
            end
            local function spatialQuery(pos, radius)
                if not ST.spatial then return {} end
                local r = math.max(1, radius or 3)
                local c0x = math.floor((pos.X - r) / CHUNK)
                local c1x = math.floor((pos.X + r) / CHUNK)
                local c0y = math.floor((pos.Y - r) / CHUNK)
                local c1y = math.floor((pos.Y + r) / CHUNK)
                local c0z = math.floor((pos.Z - r) / CHUNK)
                local c1z = math.floor((pos.Z + r) / CHUNK)
                local seen, out = {}, {}
                for cx = c0x, c1x do
                    for cy = c0y, c1y do
                        for cz = c0z, c1z do
                            local list = ST.spatial[chunkKey(cx, cy, cz)]
                            if list then
                                for _, p in ipairs(list) do
                                    if not seen[p] and p.Parent then
                                        seen[p] = true
                                        table.insert(out, p)
                                    end
                                end
                            end
                        end
                    end
                end
                return out
            end

            -- ============ 침대 ============
            local function normalizeBed(obj)
                if not obj then return nil end
                local okA, isP = pcall(function() return obj:IsA("BasePart") end)
                if okA and isP then return obj end
                local okM, isM = pcall(function() return obj:IsA("Model") end)
                if okM and isM then
                    if obj.PrimaryPart then return obj.PrimaryPart end
                    for _, c in ipairs(obj:GetDescendants()) do
                        local okB, isB = pcall(function() return c:IsA("BasePart") end)
                        if okB and isB then return c end
                    end
                end
                return nil
            end
            local function bedTeam(part)
                local okA, a = pcall(function() return part:GetAttribute("Team") end)
                if okA and a then return tostring(a) end
                local okC, c = pcall(function() return part.Color end)
                if okC and c then
                    local t = teamFromColor(c)
                    if t then return t end
                end
                return nil
            end
            local function scanBeds()
                local cs = getSvc("CollectionService")
                if not cs then return {} end
                local ok, tagged = pcall(function() return cs:GetTagged("bed") end)
                if not ok or not tagged then return {} end
                local list = {}
                for _, obj in ipairs(tagged) do
                    local part = normalizeBed(obj)
                    if part then
                        table.insert(list, { obj = obj, part = part, team = bedTeam(part) })
                    end
                end
                return list
            end
            local function bedAABB(obj)
                local parts = {}
                local okD, desc = pcall(function() return obj:GetDescendants() end)
                if not okD then return nil, nil, {} end
                local okP, isP = pcall(function() return obj:IsA("BasePart") end)
                if okP and isP then table.insert(parts, obj) end
                for _, c in ipairs(desc) do
                    local okB, isB = pcall(function() return c:IsA("BasePart") end)
                    if okB and isB then table.insert(parts, c) end
                end
                if #parts == 0 then return nil, nil, {} end
                local minP = Vector3.new(math.huge, math.huge, math.huge)
                local maxP = Vector3.new(-math.huge, -math.huge, -math.huge)
                for _, p in ipairs(parts) do
                    local cf, half = p.CFrame, p.Size * 0.5
                    for sx = -1, 1, 2 do
                        for sy = -1, 1, 2 do
                            for sz = -1, 1, 2 do
                                local corner = cf:PointToWorldSpace(
                                    Vector3.new(sx * half.X, sy * half.Y, sz * half.Z))
                                minP = Vector3.new(math.min(minP.X, corner.X),
                                                   math.min(minP.Y, corner.Y),
                                                   math.min(minP.Z, corner.Z))
                                maxP = Vector3.new(math.max(maxP.X, corner.X),
                                                   math.max(maxP.Y, corner.Y),
                                                   math.max(maxP.Z, corner.Z))
                            end
                        end
                    end
                end
                return minP, maxP, parts
            end

            -- ============ 방어 분석 ============
            local FACE_DIRS = {
                { n = Vector3.new(1, 0, 0), s = "+X" },
                { n = Vector3.new(-1, 0, 0), s = "-X" },
                { n = Vector3.new(0, 0, 1), s = "+Z" },
                { n = Vector3.new(0, 0, -1), s = "-Z" },
                { n = Vector3.new(0, 1, 0), s = "+Y" },
                { n = Vector3.new(0, -1, 0), s = "-Y" },
            }
            local function scanFace(center, half, dir, maxDepth, near, exclude)
                local h
                if dir.X ~= 0 then h = half.X
                elseif dir.Y ~= 0 then h = half.Y
                else h = half.Z end
                local layers = {}
                for d = 1, maxDepth do
                    local pt = center + dir * (h + CELL * (d - 0.5))
                    local cell = worldToCell(pt)
                    if not cell then break end
                    local cw = cellToWorld(cell)
                    local hit = nil
                    for _, p in ipairs(near or {}) do
                        if pointInPart(p, cw) and not (exclude and exclude[p]) then
                            hit = p; break
                        end
                    end
                    if hit then
                        table.insert(layers, { cell = cell, part = hit, name = hit.Name })
                    else
                        table.insert(layers, { cell = cell, part = nil, name = "" })
                        break
                    end
                end
                return layers
            end
            local function analyzeBed(bed)
                local minP, maxP, parts = bedAABB(bed.obj)
                if not minP then return nil end
                local center = (minP + maxP) * 0.5
                local half = (maxP - minP) * 0.5
                local partSet = {}
                for _, p in ipairs(parts) do partSet[p] = true end
                local near = spatialQuery(center, 20)
                local info = {
                    obj = bed.obj, part = bed.part or parts[1],
                    center = center, half = half, minP = minP, maxP = maxP,
                    parts = partSet, partList = parts,
                    team = bed.team, near = near,
                    openFaces = {}, open = false,
                }
                for _, fd in ipairs(FACE_DIRS) do
                    local layers = scanFace(center, half, fd.n, 1, near, partSet)
                    local exposed = (layers[1] == nil or layers[1].part == nil)
                    if exposed then table.insert(info.openFaces, fd.s) end
                end
                info.open = (#info.openFaces > 0)
                return info
            end
            local function pickEntry(info)
                if not info or info.open then return nil end
                local best = nil
                for _, fd in ipairs(FACE_DIRS) do
                    local layers = scanFace(info.center, info.half, fd.n, 4, info.near, info.parts)
                    local occ = 0
                    for _, l in ipairs(layers) do
                        if l.part then occ = occ + 1 else break end
                    end
                    if occ > 0 then
                        local outer = layers[occ]
                        local score = occ * 100 + strengthOf(outer.name)
                        if not best or score < best.score then
                            best = {
                                score = score, face = fd.s, dir = fd.n,
                                layers = layers, occupied = occ,
                                cell = outer.cell, part = outer.part, name = outer.name,
                            }
                        end
                    end
                end
                return best
            end

            -- ============ 하이라이트 ============
            local function destroyHighlight()
                if ST.hl then
                    pcall(function() ST.hl:Destroy() end)
                    ST.hl = nil
                end
                ST.hlCell = nil
            end
            local function updateHighlight(entry)
                if not ST.opt.hl or not entry or not entry.part then
                    destroyHighlight(); return
                end
                if ST.hl and ST.hl.Adornee == entry.part then
                    ST.hlCell = entry.cell; return
                end
                destroyHighlight()
                local sb = Instance.new("SelectionBox")
                sb.Name = "AutoBlockIn_HL"
                sb.Adornee = entry.part
                sb.Color3 = HL_FILL
                sb.LineThickness = 0.15
                sb.SurfaceColor3 = HL_LINE
                sb.SurfaceTransparency = 0.55
                pcall(function() sb.Parent = workspace end)
                ST.hl = sb
                ST.hlCell = entry.cell
            end

            -- ============ 침대 새로고침 ============
            local function refreshBeds()
                if not ST.on then return end
                if not ST.myTeam then
                    ST.myTeam = getMyTeam()
                    if not ST.myTeam then
                        ST.enemyBeds = {}
                        ST.bedless = true
                        return
                    end
                end
                local all = scanBeds()
                local enemy = {}
                for _, b in ipairs(all) do
                    if b.team and not teamsMatch(b.team, ST.myTeam) then
                        local info = analyzeBed(b)
                        if info then table.insert(enemy, info) end
                    end
                end
                ST.enemyBeds = enemy
                ST.bedless = (#enemy == 0)
            end
            local function pickTargetBed()
                local lp = getLP()
                if not lp or not lp.Character then return nil end
                local hrp = lp.Character:FindFirstChild("HumanoidRootPart")
                if not hrp then return nil end
                local myPos = hrp.Position
                local best, bestD = nil, math.huge
                for _, info in ipairs(ST.enemyBeds or {}) do
                    local d = (info.center - myPos).Magnitude
                    if d < bestD then best, bestD = info, d end
                end
                return best, bestD
            end

            -- ============ PhaseMine ============
            local function applyQuery(part, ignored)
                if not part or not part.Parent then return end
                if ST.gqu then
                    local fn = ST.gqu.setQueryIgnored
                    if type(fn) == "function" then
                        local ok = pcall(fn, part, ignored)
                        if not ok then
                            pcall(function() ST.gqu:setQueryIgnored(part, ignored) end)
                        end
                    end
                end
                pcall(function() part.CanQuery = not ignored end)
            end

            setupPhaseMine = function()
                if not ST.opt.phaseMine then return end
                local players = getSvc("Players")
                if not players then return end
                local sources = {}
                local ok1, gv = pcall(getgenv)
                if ok1 and type(gv) == "table" then table.insert(sources, gv) end
                if type(env) == "table" then table.insert(sources, env) end
                local okG, g = pcall(function() return _G end)
                if okG and type(g) == "table" then table.insert(sources, g) end
                local okS, sh = pcall(function() return shared end)
                if okS and type(sh) == "table" then table.insert(sources, sh) end
                for _, src in ipairs(sources) do
                    if src.GameQueryUtil then ST.gqu = src.GameQueryUtil; break end
                    if src.Controllers and src.Controllers.GameQueryUtil then
                        ST.gqu = src.Controllers.GameQueryUtil; break
                    end
                    if src.Game and src.Game.Controllers and src.Game.Controllers.GameQueryUtil then
                        ST.gqu = src.Game.Controllers.GameQueryUtil; break
                    end
                end
                if not ST.gqu then
                    nmsg("warn", "AutoBlockIn: query util missing, using CanQuery")
                end
                local function markChar(char)
                    if not char or ST.phaseMarked[char] then return end
                    ST.phaseMarked[char] = true
                    for _, d in ipairs(char:GetDescendants()) do
                        if d:IsA("BasePart") and not ST.phaseParts[d] then
                            ST.phaseParts[d] = true
                            applyQuery(d, true)
                        end
                    end
                end
                local function watch(pl)
                    if not pl or pl == players.LocalPlayer then return end
                    table.insert(ST.conns, pl.CharacterAdded:Connect(function(ch)
                        if not ST.on then return end
                        task.delay(1, function()
                            if ST.on and ST.opt.phaseMine then markChar(ch) end
                        end)
                    end))
                    if pl.Character then markChar(pl.Character) end
                end
                for _, pl in ipairs(players:GetPlayers()) do watch(pl) end
                table.insert(ST.conns, players.PlayerAdded:Connect(function(pl)
                    if ST.on then watch(pl) end
                end))
            end
            teardownPhaseMine = function()
                for char in pairs(ST.phaseMarked) do
                    local ok, desc = pcall(function() return char:GetDescendants() end)
                    if ok and desc then
                        for _, d in ipairs(desc) do
                            if d:IsA("BasePart") and ST.phaseParts[d] then
                                applyQuery(d, false)
                                ST.phaseParts[d] = nil
                            end
                        end
                    end
                end
                for p in pairs(ST.phaseParts) do
                    if p.Parent then applyQuery(p, false) end
                end
                ST.phaseMarked = {}
                ST.phaseParts = {}
                ST.gqu = nil
            end

            -- ============ 블럭 추적 ============
            local function trackMyBlock(p)
                if not p:IsA("BasePart") then return end
                local okP, placer = pcall(function() return p:GetAttribute("PlacedByUserId") end)
                if not okP then return end
                if tonumber(placer) ~= ST.myName then return end
                local cell = worldToCell(p.Position)
                if not cell then return end
                ST.myCells[ck(cell)] = { part = p, name = p.Name, cell = cell }
                if ST.opt.learn then
                    ST.placeTpl = {
                        item = p.Name, cell = cell, world = p.Position,
                        schema = (ST.placeTpl and ST.placeTpl.schema) or 1,
                    }
                    saveTemplate(ST.placeTpl)
                    nmsg("info", "AutoBlockIn: template captured (" .. p.Name .. ")")
                end
            end
            local function onAdded(p)
                if not p:IsA("BasePart") then return end
                indexPart(p)
                trackMyBlock(p)
            end
            local function onRemoved(p)
                if not p:IsA("BasePart") then return end
                local cell = worldToCell(p.Position)
                if not cell then return end
                local k = ck(cell)
                if ST.myCells[k] then ST.myCells[k] = nil end
            end

            -- ============ 맵 ============
            local function findMapRoot()
                local ws = getSvc("Workspace")
                if not ws then return nil, nil end
                local map = ws:FindFirstChild("Map")
                if not map then return nil, nil end
                local worlds = map:FindFirstChild("Worlds")
                if not worlds then return nil, nil end
                for _, w in ipairs(worlds:GetChildren()) do
                    local blocks = w:FindFirstChild("Blocks")
                    if blocks then return w, blocks end
                end
                return nil, nil
            end
            local function getMyHRP()
                local lp = getLP()
                local ch = lp and lp.Character
                if not ch then return nil end
                return ch:FindFirstChild("HumanoidRootPart")
            end

            -- ============ 셀 ============
            local function nearestCellInPart(part, myPos)
                if not part or not part.Parent then return nil end
                local cf, sz = part.CFrame, part.Size
                local nx = math.floor(sz.X / CELL + 0.5)
                local ny = math.floor(sz.Y / CELL + 0.5)
                local nz = math.floor(sz.Z / CELL + 0.5)
                if nx < 1 or ny < 1 or nz < 1 then
                    return worldToCell(part.Position)
                end
                local minP = cf.Position - sz * 0.5
                local pRel = myPos - minP
                local kx = math.max(0, math.min(nx - 1, math.floor(pRel.X / CELL)))
                local ky = math.max(0, math.min(ny - 1, math.floor(pRel.Y / CELL)))
                local kz = math.max(0, math.min(nz - 1, math.floor(pRel.Z / CELL)))
                local cellCenter = minP + Vector3.new(
                    CELL * (kx + 0.5), CELL * (ky + 0.5), CELL * (kz + 0.5))
                return worldToCell(cellCenter)
            end

            -- ============ 실행 ============
            local function executeBreak(cell, worldPos)
                if not ST.damageRemote or not cell then return end
                if ST.busy then return end
                local payload = {
                    blockRef = { blockPosition = cell },
                    hitPosition = worldPos + Vector3.new(0, CELL * 0.5, 0),
                    hitNormal = UP,
                }
                local token = {}
                ST.busy = true
                ST.busyToken = token
                ST.lastBreak = os.clock()
                local gen = ST.gen
                task.delay(2, function()
                    if ST.on and ST.gen == gen and ST.busyToken == token then
                        ST.busy = false
                        ST.busyToken = nil
                    end
                end)
                task.spawn(function()
                    local ok = pcall(function()
                        ST.damageRemote:InvokeServer(payload)
                    end)
                    if not ST.on or ST.gen ~= gen then return end
                    if ST.busyToken == token then
                        ST.busy = false
                        ST.busyToken = nil
                    end
                    if not ok then
                        ST.missStreak = (ST.missStreak or 0) + 1
                        if ST.missStreak >= MAX_MISS then
                            ST.adaptDelay = math.min(MAX_DELAY,
                                (ST.adaptDelay or ST.opt.bdelay) + 0.02)
                            ST.missStreak = 0
                        end
                    else
                        ST.missStreak = 0
                    end
                end)
            end
            local function executePlace(job, blockName)
                if not ST.placeRemote or not job or not job.cell then return false end
                if ST.placing then return false end
                local world = cellToWorld(job.cell)
                local payload = buildPlacePayload(
                    blockName, job.cell, world, job.normal or UP, ST.schemaIdx)
                if not payload then return false end
                local token = {}
                ST.placing = true
                ST.placingToken = token
                ST.lastPlace = os.clock()
                local gen = ST.gen
                task.delay(2, function()
                    if ST.on and ST.gen == gen and ST.placingToken == token then
                        ST.placing = false
                        ST.placingToken = nil
                    end
                end)
                task.spawn(function()
                    local ok = pcall(function()
                        ST.placeRemote:InvokeServer(payload)
                    end)
                    if not ST.on or ST.gen ~= gen then return end
                    if ST.placingToken == token then
                        ST.placing = false
                        ST.placingToken = nil
                    end
                    if not ok then
                        ST.tplMiss = (ST.tplMiss or 0) + 1
                        if ST.tplMiss >= 3 then
                            ST.schemaIdx = ((ST.schemaIdx or 1) % #SCHEMAS) + 1
                            ST.tplMiss = 0
                        end
                    else
                        ST.tplMiss = 0
                    end
                end)
                return true
            end

            -- ============ occupied ============
            local function isCellOccupied(cell)
                if not cell then return true end
                if ST.myCells[ck(cell)] then return true end
                local w = cellToWorld(cell)
                for _, p in ipairs(spatialQuery(w, 2)) do
                    if p.Parent and pointInPart(p, w) then return true end
                end
                return false
            end

            -- ============ 랩 (6면) ============
            local function queueWalls(myPos, dir)
                if not ST.opt.enclose then return end
                local baseCell = worldToCell(myPos)
                if not baseCell then return end
                local fdir = Vector3.new(dir.X, 0, dir.Z)
                local dCell
                if fdir.Magnitude < 0.1 then
                    dCell = Vector3.new(1, 0, 0)
                else
                    if math.abs(fdir.X) >= math.abs(fdir.Z) then
                        dCell = Vector3.new(fdir.X >= 0 and 1 or -1, 0, 0)
                    else
                        dCell = Vector3.new(0, 0, fdir.Z >= 0 and 1 or -1)
                    end
                end
                local lCell = Vector3.new(-dCell.Z, 0, dCell.X)
                local offsets = {
                    { dx = -dCell.X, dz = -dCell.Z, tag = "back" },
                    { dx =  lCell.X, dz =  lCell.Z, tag = "left" },
                    { dx = -lCell.X, dz = -lCell.Z, tag = "right" },
                    { dx = -dCell.X + lCell.X, dz = -dCell.Z + lCell.Z, tag = "bl" },
                    { dx = -dCell.X - lCell.X, dz = -dCell.Z - lCell.Z, tag = "br" },
                }
                ST.placeQueue = ST.placeQueue or {}
                local ran = {}
                for _, off in ipairs(offsets) do
                    for level = -1, 1 do
                        local c = Vector3.new(
                            baseCell.X + off.dx,
                            baseCell.Y + level,
                            baseCell.Z + off.dz)
                        local k = ck(c)
                        if not ran[k] and not isCellOccupied(c) then
                            ran[k] = true
                            local w = cellToWorld(c)
                            table.insert(ST.placeQueue, {
                                cell = c, normal = faceNormalToward(w, myPos) })
                        end
                    end
                end
                local topCell = Vector3.new(baseCell.X, baseCell.Y + 1, baseCell.Z)
                if not isCellOccupied(topCell) then
                    table.insert(ST.placeQueue, { cell = topCell, normal = UP })
                end
                while #ST.placeQueue > 20 do table.remove(ST.placeQueue) end
            end

            -- ============ 방어 감지 ============
            local function nearestDefenseBlock(bed, myPos)
                if not bed then return nil, math.huge end
                local best, bestD = nil, math.huge
                for _, p in ipairs(spatialQuery(bed.center, 15)) do
                    if p.Parent and not bed.parts[p] then
                        if (p.Position - bed.center).Magnitude <= 15 then
                            local dMe = (p.Position - myPos).Magnitude
                            if dMe < bestD then best, bestD = p, dMe end
                        end
                    end
                end
                return best, bestD
            end

            -- ============ 침대 파괴 ============
            local function doBreakBed(bed, hand, myPos)
                if not bed or not bed.partList then return end
                local best, bestD = nil, math.huge
                for _, p in ipairs(bed.partList) do
                    if p.Parent then
                        local d = (p.Position - myPos).Magnitude
                        if d < bestD then best, bestD = p, d end
                    end
                end
                if not best then return end
                if ST.opt.tool then
                    local want = materialKindOf(best.Name)
                    if not matchesTool(hand, want) then
                        if equipKind(want) then return end
                    end
                end
                local cell = nearestCellInPart(best, myPos)
                if not cell then return end
                executeBreak(cell, cellToWorld(cell))
            end

            -- ============ 블럭인/터널 ============
            local function doBlockIn(bed, myPos, hand, skipWalls)
                local toBed = bed.center - myPos
                toBed = Vector3.new(toBed.X, 0, toBed.Z)
                if toBed.Magnitude < 0.1 then return end
                local dir = toBed.Unit
                if not skipWalls then queueWalls(myPos, dir) end
                local bestTarget, bestD = nil, math.huge
                for _, p in ipairs(spatialQuery(myPos + dir * 6, 6)) do
                    if p.Parent and not bed.parts[p] then
                        local v = p.Position - myPos
                        local vx = Vector3.new(v.X, 0, v.Z)
                        if vx.Magnitude > 0.2 then
                            local dot = vx.Unit:Dot(dir)
                            if dot > 0.3 then
                                local d = vx.Magnitude
                                if d < bestD then bestTarget, bestD = p, d end
                            end
                        end
                    end
                end
                if not bestTarget then return end
                if ST.opt.tool then
                    local want = materialKindOf(bestTarget.Name)
                    if not matchesTool(hand, want) then
                        if equipKind(want) then return end
                    end
                end
                local cell = nearestCellInPart(bestTarget, myPos)
                if not cell then return end
                executeBreak(cell, cellToWorld(cell))
            end

            -- ============ 큐 ============
            local function processPlaceQueue(hand)
                if not ST.placeQueue or #ST.placeQueue == 0 then return false end
                if ST.placing then return false end
                local blockName = bestBlock()
                if not blockName then ST.placeQueue = {}; return false end
                if not hand or string.lower(hand) ~= string.lower(blockName) then
                    equipByName(blockName)
                    return true
                end
                local job = table.remove(ST.placeQueue, 1)
                if not job then return false end
                return executePlace(job, blockName)
            end
            local function processRefill(hand, myPos)
                if not ST.refillQueue or #ST.refillQueue == 0 then return false end
                if ST.placing then return false end
                local job = ST.refillQueue[1]
                if not job then return false end
                local blockName = bestBlock()
                if not blockName then table.remove(ST.refillQueue, 1); return false end
                if not hand or string.lower(hand) ~= string.lower(blockName) then
                    equipByName(blockName)
                    return true
                end
                local world = cellToWorld(job.cell)
                local normal = faceNormalToward(world, myPos)
                table.remove(ST.refillQueue, 1)
                return executePlace({ cell = job.cell, normal = normal }, blockName)
            end

            -- ============ 손에 뭐 들었나 ============
            local function isSword(name)
                local n = string.lower(tostring(name or ""))
                return string.find(n, "sword", 1, true) ~= nil
            end

            -- ============ 메인 틱 ============
            local function tick(dt)
                if not ST.on then return end
                if ST.ticking then return end
                if ST.busy or ST.placing then return end
                if ST.bedless then return end
                ST.ticking = true
                local ok, err = pcall(function()
                    local hand = handName()
                    if not hand then return end
                    if isSword(hand) then
                        ST.activeUntil = 0
                        ST.phase = "idle"
                        return
                    end
                    local hKind = toolKindOf(hand)
                    if hKind then ST.activeUntil = os.clock() + 1.5 end
                    if not (hKind or (ST.activeUntil or 0) > os.clock()) then
                        ST.phase = "idle"
                        return
                    end
                    local hrp = getMyHRP()
                    if not hrp then return end
                    local myPos = hrp.Position
                    if ST.opt.refill and processRefill(hand, myPos) then return end
                    if processPlaceQueue(hand) then return end
                    if not hKind then return end
                    if os.clock() - (ST.lastBreak or 0) < (ST.adaptDelay or ST.opt.bdelay) then
                        return
                    end
                    local bed, bedDist = pickTargetBed()
                    if not bed then return end
                    ST.target = bed
                    if bed.open then
                        if bedDist <= CELL * ST.opt.dist then
                            ST.phase = "break"
                            doBreakBed(bed, hand, myPos)
                        else
                            ST.phase = "approach"
                        end
                        return
                    end
                    if not ST.opt.tunnel then
                        ST.phase = "approach"
                        return
                    end
                    local ndPart, ndDist = nearestDefenseBlock(bed, myPos)
                    if not ndPart then
                        ST.phase = "approach"
                        return
                    end
                    if ndDist <= ST.opt.attach then
                        ST.phase = "blockin"
                        local skip = false
                        if ST.opt.direct then
                            local entry = pickEntry(bed)
                            if entry and entry.occupied <= 1 then skip = true end
                        end
                        doBlockIn(bed, myPos, hand, skip)
                    else
                        ST.phase = "approach"
                    end
                end)
                ST.ticking = false
                if not ok and not ST.warnedTick then
                    ST.warnedTick = true
                    nmsg("warn", "AutoBlockIn tick: " .. tostring(err))
                end
            end

            -- ============ build / teardown ============
            local build, teardown
            build = function()
                if ST.on then return end
                ST.on = true
                ST.gen = ST.gen + 1
                local gen = ST.gen
                ST.conns = {}
                ST.spatial = {}
                ST.myCells = {}
                ST.placeQueue = {}
                ST.refillQueue = {}
                ST.phaseMarked = {}
                ST.phaseParts = {}
                ST.placing = false
                ST.placingToken = nil
                ST.busy = false
                ST.busyToken = nil
                ST.ticking = false
                ST.slotBusy = false
                ST.myName = 0
                ST.myTeam = nil
                ST.enemyBeds = {}
                ST.bedless = true
                ST.target = nil
                ST.phase = "idle"
                ST.lastBreak = 0
                ST.lastPlace = 0
                ST.adaptDelay = ST.opt.bdelay
                ST.missStreak = 0
                ST.tplMiss = 0
                ST.schemaIdx = 1
                ST.activeUntil = 0
                ST.warnedRefresh = nil
                ST.warnedTick = nil

                getSvc("Players"); getSvc("RunService"); getSvc("CollectionService")
                getSvc("VirtualInputManager"); getSvc("UserInputService"); getSvc("TweenService")

                local lp = getLP()
                if not lp then
                    nmsg("warn", "AutoBlockIn: LocalPlayer missing")
                    teardown(); return
                end
                ST.myName = lp.UserId or 0
                ST.myTeam = getMyTeam()
                if not ST.myTeam then
                    nmsg("info", "AutoBlockIn: team pending")
                end

                local mapRoot, blocksFolder = findMapRoot()
                ST.mapRoot = mapRoot
                ST.blocksFolder = blocksFolder
                if not blocksFolder then
                    nmsg("warn", "AutoBlockIn: Blocks folder not found")
                    teardown(); return
                end

                ST.damageRemote = grabRemote("DamageBlock")
                ST.placeRemote = grabRemote("PlaceBlock")
                ST.breakEvent = grabRemote("BreakBlockEvent")
                ST.placeEvent = grabRemote("PlaceBlockEvent")
                if not ST.damageRemote then
                    nmsg("warn", "AutoBlockIn: DamageBlock missing")
                    teardown(); return
                end

                ST.placeTpl = loadTemplate()
                if ST.placeTpl and type(ST.placeTpl.schema) == "number" then
                    ST.schemaIdx = ST.placeTpl.schema
                end

                buildSpatial()
                table.insert(ST.conns, blocksFolder.ChildAdded:Connect(function(p)
                    if not ST.on or ST.gen ~= gen then return end
                    onAdded(p)
                end))
                table.insert(ST.conns, blocksFolder.ChildRemoved:Connect(function(p)
                    if not ST.on or ST.gen ~= gen then return end
                    onRemoved(p)
                end))
                for _, p in ipairs(blocksFolder:GetChildren()) do
                    trackMyBlock(p)
                end

                if ST.breakEvent then
                    table.insert(ST.conns, ST.breakEvent.OnClientEvent:Connect(
                        function(cellArg, nameArg)
                            if not ST.on or ST.gen ~= gen then return end
                            if typeof(cellArg) ~= "Vector3" then return end
                            local k = ck(cellArg)
                            if ST.myCells[k] then
                                if #ST.refillQueue < 20 then
                                    table.insert(ST.refillQueue,
                                        { cell = cellArg, name = nameArg })
                                end
                                ST.myCells[k] = nil
                            end
                        end))
                end

                local function watchChar(ch)
                    ST.localChar = ch
                    if not ch then return end
                    task.defer(function()
                        if not ST.on or ST.gen ~= gen then return end
                        local h = ch:FindFirstChild("HandInvItem")
                        if h and h:IsA("ObjectValue") then
                            table.insert(ST.conns,
                                h:GetPropertyChangedSignal("Value"):Connect(function()
                                    if not ST.on or ST.gen ~= gen then return end
                                    ST.lastTool = handName()
                                end))
                        end
                    end)
                end
                table.insert(ST.conns, lp.CharacterAdded:Connect(function(ch)
                    if not ST.on or ST.gen ~= gen then return end
                    watchChar(ch)
                end))
                watchChar(lp.Character)

                task.spawn(function()
                    task.wait(0.5)
                    if not ST.on or ST.gen ~= gen or ST.busy then return end
                    pcall(learnHotbar)
                end)

                task.spawn(function()
                    task.wait(0.2)
                    while ST.on and ST.gen == gen do
                        local ok, err = pcall(refreshBeds)
                        if not ok then
                            if not ST.warnedRefresh then
                                ST.warnedRefresh = true
                                nmsg("warn", "AutoBlockIn scan: " .. tostring(err))
                            end
                        else
                            local bed = pickTargetBed()
                            if bed then
                                if bed.open then
                                    updateHighlight({ part = bed.part })
                                else
                                    local entry = pickEntry(bed)
                                    if entry then updateHighlight(entry)
                                    else destroyHighlight() end
                                end
                            else
                                destroyHighlight()
                            end
                        end
                        local interval = ST.opt.live and 1.0 or 2.0
                        local deadline = os.clock() + interval
                        while ST.on and ST.gen == gen and os.clock() < deadline do
                            task.wait(0.05)
                        end
                    end
                end)

                setupPhaseMine()

                local run = getSvc("RunService")
                if run then
                    table.insert(ST.conns, run.PostSimulation:Connect(function(dt)
                        if not ST.on or ST.gen ~= gen then return end
                        tick(dt)
                    end))
                end

                nmsg("info", "AutoBlockIn: armed")
            end

            teardown = function()
                ST.on = false
                ST.gen = ST.gen + 1
                teardownPhaseMine()
                for _, c in ipairs(ST.conns or {}) do
                    pcall(function() c:Disconnect() end)
                end
                ST.conns = {}
                destroyHighlight()
                ST.busy = false
                ST.busyToken = nil
                ST.placing = false
                ST.placingToken = nil
                ST.ticking = false
                ST.slotBusy = false
                ST.phase = "idle"
                ST.target = nil
                ST.myCells = {}
                ST.placeQueue = {}
                ST.refillQueue = {}
                ST.warnedRefresh = nil
                ST.warnedTick = nil
                ST.activeUntil = 0
            end

            return function(enabled: boolean)
                if enabled then build() else teardown() end
            end
        end
    end)()

    return module_autoblockin
end
