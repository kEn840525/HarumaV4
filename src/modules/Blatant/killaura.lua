--!nocheck
return function(deps)
    local helpers = deps.helpers
    local entity = deps.entity
    local store = deps.store
    local notify = deps.notify
    local remotes = deps.remotes
    local hotbar = deps.hotbar

    local module_killaura = (function()
        local Helpers = helpers
        local Players = game:GetService("Players")
        local RS = game:GetService("RunService")
        local UIS = game:GetService("UserInputService")
        local WS = workspace

        -- 자동 상수
        local SERVER_TICK = 0.05
        local LOCK_INIT = 0.275
        local LOCK_MIN = 0.25
        local LOCK_MAX = 0.30
        local LOCK_NUDGE = 0.0015
        local LOCK_DRIFT = 0.003
        local LOCK_GHOST = 0.04
        local LOCK_EDGE = 0.02
        local MARGIN_MIN = 0.012
        local MARGIN_CAP = 0.06
        local RETRY_CAP = 0.12
        local RETRY_HOLD = 0.18
        local TRANSIT_WINDOW = 8
        local OUTLIER_GAP = 0.06
        local OUTLIER_MAX = 3
        local ANIM_MIN = 0.11
        local PING_LOCK = 0.09
        local SWING_GAP = 0.11

        -- ═══ 3연타 상수 ═══
        local TRIPLE_GAP = 0.001        -- 패킷 간 1ms
        local IFRAME_INIT = 0.28
        local IFRAME_MIN = 0.20
        local IFRAME_MAX = 0.40
        local IFRAME_ALPHA = 0.3
        local TRANSIT_INIT = 0.08
        local TRANSIT_ALPHA = 0.2
        local TICK_SAFETY = 0.003       -- 서버 틱 앞 3ms 조기 발사

        return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
            local entity = Advance.entity
            local store = Advance.store
            local remotes = Advance.remotes
            local notify = Advance.notify
            if not entity or not store then return nil end

            -- OPTIONS
            local targets = handle:CreateTargets({ Players = true, NPCs = true, Walls = false })
            local swing_range = handle:CreateSlider({ Name = "Swing range", Min = 1, Max = 40, Default = 28, Suffix = "studs" })
            local attack_range = handle:CreateSlider({ Name = "Attack range", Min = 1, Max = 20, Default = 18, Suffix = "studs" })
            local max_angle = handle:CreateSlider({ Name = "Max angle", Min = 1, Max = 360, Default = 360, Suffix = "deg" })
            local hits_setting = handle:CreateSlider({ Name = "Hits per 10s", Min = 30, Max = 37, Default = 36 })
            local airhit = handle:CreateSlider({ Name = "Airhit chance", Min = 0, Max = 100, Default = 100, Suffix = "%" })
            local triple_mode = handle:CreateDropdown({
                Name = "Triple mode",
                Default = "Off",
                List = { "Off", "Test", "On" },
                Tooltip = "Test = 3패킷 발사 로그만 | On = 3패킷 데미지 기대",
            })
            local limit_items = handle:CreateToggle({ Name = "Limit to items", Default = true })
            local require_mouse = handle:CreateToggle({ Name = "Require mouse down", Default = true })
            local gui_check = handle:CreateToggle({ Name = "GUI check", Default = true })
            local attackable = handle:CreateToggle({ Name = "Attackable check", Default = true })
            local no_swing = handle:CreateToggle({ Name = "No swing", Default = false })
            local face_tgt = handle:CreateToggle({ Name = "Face target", Default = false })
            local ghost_stats = handle:CreateToggle({ Name = "Ghost hit stats", Default = false })
            local triple_debug = handle:CreateToggle({ Name = "Triple debug", Default = false })

            -- STATE
            local gen = 0
            local session_gen = 0
            local session_conns = {}
            local AttackRemote = nil
            local item_meta = nil
            local tick_cur = 17
            local tick_floor = 17
            local last_send = 0
            local last_anim = 0
            local next_allowed = 0
            local confirm_streak = 0
            local ghost_total = 0
            local confirm_total = 0
            local sent_total = 0
            local pending = {}
            local stamp_map = {}
            local LockSends = {}
            local LockStamp = 0
            local LockOffset = nil
            local LockSearch = true
            local LockSpace = LOCK_INIT
            local LockTarget = 0
            local LockSent = 0
            local HitPending = {}
            local GhostPending = {}
            local TransitSamples = {}
            local TransitRecent = {}
            local TransitMin = nil
            local ConfirmMin = nil
            local HitDeadline = 0
            local TargetStamps = {}
            local OutlierStreak = 0
            local RetryAt = 0
            local RetryUntil = 0
            local SwingCooldown = 0
            local LastHit = 0
            local GhostDelay = 0
            local GhostCount = 0
            local GhostWindow = 0
            local GhostStep = 0
            local GhostHold = 0
            local FrameTime = 1/60
            local FrameStep = 1/60
            local last_heart = os.clock()
            local recent_char = nil
            local hit_rng = Random.new()

            -- ═══ 3연타 상태 ═══
            local iframe_start = {}           -- [char] = 서버 시각
            local iframe_samples = {}         -- [char] = {samples}
            local iframe_length = IFRAME_INIT
            local transit_est = TRANSIT_INIT
            local triple_pending = {}         -- {target, fire_at, sent_packets}
            local triple_stats = {
                attempts = 0,
                hits_multi = 0,
                hits_single = 0,
                iframe_avg = IFRAME_INIT,
                transit_avg = TRANSIT_INIT,
            }
            local triple_last_log = 0

            local function clean(fn) if fn then table.insert(session_conns, fn) end end
            local function run_cleanup()
                for i = #session_conns, 1, -1 do
                    pcall(session_conns[i])
                    session_conns[i] = nil
                end
            end

            local function reset_timing()
                LockSends = {} LockStamp = 0 LockOffset = nil LockSearch = true
                LockSpace = LOCK_INIT LockTarget = 0 LockSent = 0
                HitPending = {} GhostPending = {}
                TransitSamples = {} TransitRecent = {}
                TransitMin = nil ConfirmMin = nil HitDeadline = 0
                TargetStamps = {} OutlierStreak = 0
                RetryAt = 0 RetryUntil = 0
                GhostDelay = 0 GhostCount = 0 GhostWindow = 0 GhostStep = 0 GhostHold = 0
                SwingCooldown = 0 LastHit = 0
                confirm_streak = 0 ghost_total = 0 confirm_total = 0 sent_total = 0
                pending = {} stamp_map = {}
                iframe_start = {} iframe_samples = {}
                iframe_length = IFRAME_INIT
                transit_est = TRANSIT_INIT
                triple_pending = {}
                triple_stats = { attempts = 0, hits_multi = 0, hits_single = 0,
                    iframe_avg = IFRAME_INIT, transit_avg = TRANSIT_INIT }
            end

            -- ═══ REMOTE / META ═══
            local function resolve_remote()
                if AttackRemote then return AttackRemote end
                local ok, r = pcall(function()
                    if remotes.handler then
                        local sw = remotes.handler:Get("SwordHit")
                        return sw and sw.Remote
                    end
                end)
                if ok and r then AttackRemote = r return r end
                pcall(function()
                    local g = getgenv and getgenv()
                    if g and g.bedwars and g.bedwars.Handler then
                        local sw = g.bedwars.Handler:Get("SwordHit")
                        if sw and sw.Remote then AttackRemote = sw.Remote end
                    end
                end)
                return AttackRemote
            end

            local function resolve_meta()
                if item_meta ~= nil then return item_meta end
                pcall(function()
                    local m = remotes.item_meta
                    if m then item_meta = m end
                end)
                return item_meta
            end

            -- ═══ TARGET SCAN ═══
            local function scan_targets()
                local origin = entity.local_entity and entity.local_entity.root_position
                if not origin then return {} end
                local opts = {
                    origin = origin, range = swing_range.Value, part = "RootPart",
                    flags = {
                        players = targets.Players and targets.Players.Enabled == true,
                        npcs = targets.NPCs and targets.NPCs.Enabled == true,
                        walls = targets.Walls and targets.Walls.Enabled == true,
                        invisible = true,
                    },
                    sort = "Distance", limit = 3,
                }
                local ok, list = pcall(function() return entity:query(opts) end)
                if ok and type(list) == "table" then return list end
                return {}
            end

            local function angle_ok(target, root)
                if max_angle.Value >= 360 then return true end
                local cam = WS.CurrentCamera
                if not cam or not root or not target.root_position then return true end
                local look = cam.CFrame.LookVector * Vector3.new(1,0,1)
                local to = (target.root_position - root) * Vector3.new(1,0,1)
                if look.Magnitude < 0.001 or to.Magnitude < 0.001 then return true end
                return math.acos(math.clamp(look.Unit:Dot(to.Unit), -1, 1)) <= math.rad(max_angle.Value) / 2
            end

            -- ═══ SWING HOOK ═══
            local old_swing = nil
            local hook_ref = nil
            local function install_swing_hook()
                local sc = remotes.knit and remotes.knit.Controllers and remotes.knit.Controllers.SwordController
                if not sc or not sc.playSwordEffect then return end
                old_swing = sc.playSwordEffect
                local last_effect = 0
                local gap = 0.11
                hook_ref = function(self, meta, charged, config)
                    if hook_ref ~= sc.playSwordEffect then return old_swing(self, meta, charged, config) end
                    if config and config.playAnimation == false then return old_swing(self, meta, charged, config) end
                    if (tick() - last_effect) < gap then return end
                    last_effect = tick()
                    gap = math.max(ANIM_MIN, gap)
                    return old_swing(self, meta, charged, config)
                end
                sc.playSwordEffect = hook_ref
                clean(function()
                    if sc.playSwordEffect == hook_ref then sc.playSwordEffect = old_swing end
                end)
            end

            -- ═══ 3연타: iframe 감지 ═══
            local function detect_iframe(target_char)
                local stamp = target_char:GetAttribute("LastDamageTakenTime")
                if type(stamp) ~= "number" or stamp ~= stamp then return nil end
                local prev = iframe_start[target_char]
                if prev and stamp <= prev then return nil end

                -- 학습: 이전 히트와의 간격
                if prev then
                    local gap = stamp - prev
                    if gap >= IFRAME_MIN and gap <= IFRAME_MAX then
                        local samples = iframe_samples[target_char]
                        if not samples then samples = {} iframe_samples[target_char] = samples end
                        table.insert(samples, gap)
                        if #samples > 6 then table.remove(samples, 1) end
                        -- 전체 평균 EMA
                        local avg = 0
                        for _, s in ipairs(samples) do avg = avg + s end
                        avg = avg / #samples
                        iframe_length = iframe_length * (1 - IFRAME_ALPHA) + avg * IFRAME_ALPHA
                    end
                end

                iframe_start[target_char] = stamp
                return stamp
            end

            -- ═══ 3연타: 발사 시점 예측 ═══
            local function predict_fire_at(target_char)
                local s = iframe_start[target_char]
                if not s then return nil end
                local iframe_end = s + iframe_length
                local now_srv = WS:GetServerTimeNow()

                -- 다음 서버 틱 경계
                local elapsed = now_srv - iframe_end
                local next_tick_offset = SERVER_TICK - (elapsed % SERVER_TICK)
                local next_tick_srv = now_srv + next_tick_offset

                -- 발사 시점 = 다음 틱 - transit + safety
                local fire_at = next_tick_srv - transit_est + TICK_SAFETY

                -- 이미 지났으면 다음 틱
                if fire_at < now_srv then
                    fire_at += SERVER_TICK
                end

                return fire_at, iframe_end
            end

            -- ═══ 3연타: 패킷 발사 ═══
            local function fire_triple(target, tool, meta)
                local remote = resolve_remote()
                if not remote then return false end
                local lp = entity.local_entity
                if not lp then return false end
                local hp = lp.root_position
                local tp = target.root_position
                local d = tp - hp
                local dir = d.Magnitude > 0.001 and d.Unit or Vector3.new(0, -1, 0)
                local now_srv = WS:GetServerTimeNow()
                local char = target.character

                triple_stats.attempts += 1

                local function fire_one(idx)
                    local ratio = (idx - 1) * 0.5
                    local delta = (idx - 1) * 0.5
                    local payload = {
                        weapon = tool,
                        chargedAttack = { chargeRatio = ratio },
                        lastSwingServerTimeDelta = delta,
                        entityInstance = char,
                        validate = {
                            raycast = { cameraPosition = { value = hp }, cursorDirection = { value = dir } },
                            targetPosition = { value = tp },
                            selfPosition = { value = hp },
                        },
                    }
                    local ok = pcall(function()
                        if remote.SendToServer then
                            remote:SendToServer(payload)
                        else
                            remote:FireServer(payload)
                        end
                    end)
                    return ok
                end

                -- 3패킷 연사 (1ms 간격)
                local sent = 0
                for i = 1, 3 do
                    if fire_one(i) then sent += 1 end
                    if i < 3 then task.wait(TRIPLE_GAP) end
                end

                if triple_debug.Enabled then
                    print(string.format("[Triple] fire %d/3 pkts | iframe %.3f transit %.3f",
                        sent, iframe_length, transit_est))
                end

                -- pending에 등록 (나중에 confirm 매칭)
                table.insert(pending, {
                    char = char, srv = now_srv, life = 1.5,
                    triple = true, sent_count = sent,
                })
                sent_total += 1

                return sent > 0
            end

            -- ═══ 데미지 ack ═══
            local function on_damage(dmg)
                if dmg.fromEntity ~= Players.LocalPlayer.Character then return end
                if dmg.damageType ~= 0 or not dmg.entityInstance then return end
                local stamp = dmg.entityInstance:GetAttribute("LastDamageTakenTime")
                if type(stamp) ~= "number" or stamp ~= stamp then return end

                -- 3연타: iframe 감지
                detect_iframe(dmg.entityInstance)

                -- transit 학습
                local last_triple = nil
                for i = #pending, 1, -1 do
                    local p = pending[i]
                    if p.char == dmg.entityInstance and p.triple then
                        last_triple = p
                        break
                    end
                end
                if last_triple then
                    local transit = stamp - last_triple.srv
                    if transit >= 0 and transit < 0.5 then
                        transit_est = transit_est * (1 - TRANSIT_ALPHA) + transit * TRANSIT_ALPHA
                    end
                end

                -- Lock tick 정렬
                if stamp > LockStamp then
                    for i, send in ipairs(LockSends) do
                        if not send.Done and stamp >= send.Srv - 0.05 and stamp <= send.Srv + 0.24 then
                            send.Done = true
                            local prev = LockSends[i - 1]
                            local extra = 0
                            if prev and prev.Done and LockStamp > 0 then
                                extra = math.round((stamp - LockStamp) / SERVER_TICK) - math.round((send.Srv - prev.Srv) / SERVER_TICK)
                            end
                            local offset = stamp - send.Srv
                            local spike = LockSearch and extra == 1 and LockOffset ~= nil
                                and (LockOffset - LOCK_DRIFT + SERVER_TICK - offset) > LOCK_EDGE
                            LockOffset = offset - (LockSearch and extra > 0 and extra * SERVER_TICK or 0)
                            if extra == 1 and LockSearch and not spike then
                                LockSearch = false
                                LockSpace = math.clamp(LOCK_INIT, LOCK_MIN, LOCK_MAX)
                                LockTarget += SERVER_TICK - LOCK_DRIFT * 0.5
                            elseif extra >= 1 and extra <= 45 then
                                LockTarget += extra * SERVER_TICK - (LockSearch and 0 or LOCK_NUDGE)
                                LockSpace = math.clamp(LockSpace + (extra - 1) * 0.001, LOCK_MIN, LOCK_MAX)
                            end
                            LockStamp = stamp
                            break
                        end
                    end
                end

                -- Transit matching (일반)
                local received = os.clock()
                local selected, best = nil, math.huge
                for pass = 1, 2 do
                    for i, entry in ipairs(HitPending) do
                        local elapsed = received - entry.timer
                        local implied = stamp - entry.timer
                        if entry.target == dmg.entityInstance and elapsed >= 0 and elapsed < 1
                            and (pass == 2 or implied >= (TransitMin or 0) - 0.03) then
                            local diff = TransitMin and math.abs(implied - (TransitMin or 0)) or i - 1
                            if diff < best then selected, best = i, diff end
                        end
                    end
                    if selected then break end
                end
                local prevStamp = TargetStamps[dmg.entityInstance]
                TargetStamps[dmg.entityInstance] = stamp
                if selected then
                    local entry = HitPending[selected]
                    local transit = stamp - entry.timer
                    local usable = not (prevStamp and stamp <= prevStamp)
                    if usable and #TransitRecent >= 5 then
                        local sorted = table.clone(TransitRecent)
                        table.sort(sorted)
                        local median = sorted[(#sorted + 1) // 2]
                        if transit < median - OUTLIER_GAP then
                            OutlierStreak += 1
                            if OutlierStreak > OUTLIER_MAX then
                                OutlierStreak = 0
                                TransitRecent = {} TransitSamples = {}
                                TransitMin = nil
                            else
                                usable = false
                            end
                        else
                            OutlierStreak = 0
                        end
                    end
                    if not usable then
                        for _ = 1, selected do table.remove(HitPending, 1) end
                    else
                        table.insert(TransitSamples, transit)
                        if #TransitSamples > TRANSIT_WINDOW then table.remove(TransitSamples, 1) end
                        table.insert(TransitRecent, transit)
                        if #TransitRecent > 6 then table.remove(TransitRecent, 1) end
                        local floor = transit
                        for _, v in ipairs(TransitRecent) do floor = math.min(floor, v) end
                        TransitMin = math.min(TransitMin and (TransitMin + 0.001) or transit, transit)
                        ConfirmMin = math.min(ConfirmMin and (ConfirmMin + 0.001) or (received - entry.timer), received - entry.timer)
                        HitDeadline = math.max(HitDeadline, entry.sent + entry.gap + math.clamp(transit - floor, 0, 0.08))
                        for _ = 1, selected do table.remove(HitPending, 1) end
                        confirm_total += 1
                        confirm_streak += 1
                    end
                end
                if GhostPending[1] then table.remove(GhostPending, 1) end
            end

            -- ═══ 일반 히트 ═══
            local function send_hit(target, tool, meta)
                local remote = resolve_remote()
                if not remote then return false end
                local lp = entity.local_entity
                if not lp then return false end
                local hp = lp.root_position
                local tp = target.root_position
                local d = tp - hp
                local dir = d.Magnitude > 0.001 and d.Unit or Vector3.new(0, -1, 0)
                local now_srv = WS:GetServerTimeNow()
                local ok = pcall(function()
                    remote:SendToServer({
                        weapon = tool,
                        chargedAttack = { chargeRatio = 0 },
                        lastSwingServerTimeDelta = 0.5,
                        entityInstance = target.character,
                        validate = {
                            raycast = { cameraPosition = { value = hp }, cursorDirection = { value = dir } },
                            targetPosition = { value = tp },
                            selfPosition = { value = hp },
                        },
                    })
                end)
                sent_total += 1
                last_send = now_srv
                local ping = Players.LocalPlayer:GetNetworkPing()
                table.insert(HitPending, {
                    target = target.character, sent = now_srv, timer = os.clock(),
                    clock = now_srv, gap = 0.08,
                })
                table.insert(GhostPending, tick() + math.max(0.3 + ping, ping * 2 + 0.3, 1))
                return true
            end

            -- ═══ MAIN HEARTBEAT ═══
            local function on_heartbeat()
                if gen ~= session_gen then return end
                local now = os.clock()
                FrameStep = now - last_heart
                FrameTime = FrameTime * 0.9 + FrameStep * 0.1
                last_heart = now
                local now_srv = WS:GetServerTimeNow()

                -- Triple pending 처리
                if triple_mode.Value ~= "Off" then
                    local i = 1
                    while i <= #triple_pending do
                        local p = triple_pending[i]
                        if now_srv >= p.fire_at then
                            fire_triple(p.target, p.tool, p.meta)
                            table.remove(triple_pending, i)
                        else
                            i += 1
                        end
                    end
                end

                -- Ghost 체크
                local i = 1
                while i <= #GhostPending do
                    if tick() > GhostPending[i] then
                        table.remove(GhostPending, i)
                        ghost_total += 1
                    else
                        i += 1
                    end
                end

                -- Blocked 체크
                local blocked = false
                if not entity.is_alive then blocked = true end
                if not blocked and require_mouse.Enabled and not UIS:IsMouseButtonPressed(0) then blocked = true end
                if not blocked and gui_check.Enabled then
                    pcall(function()
                        if remotes.knit and remotes.knit.Controllers.AppController
                            and remotes.knit.Controllers.AppController:isLayerOpen(
                                remotes.knit.Controllers.AppController.UILayers.MAIN) then
                            blocked = true
                        end
                    end)
                end
                if not blocked and attackable.Enabled then
                    local ch = Players.LocalPlayer.Character
                    if not ch then blocked = true
                    else
                        local stunned = ch:GetAttribute("StunnedUntilTime") or 0
                        if stunned > now_srv or ch:FindFirstChild("elk") then blocked = true end
                    end
                end

                local tool = nil
                local snapshot = store:get()
                if not blocked and snapshot then
                    local hand = snapshot.hand
                    if limit_items.Enabled then
                        if hand and hand.toolType == "sword" and hand.tool then tool = hand.tool end
                    elseif snapshot.tools and snapshot.tools.sword and snapshot.tools.sword.tool then
                        tool = snapshot.tools.sword.tool
                    end
                end
                if not tool then return end
                local meta = resolve_meta()
                local m = meta and meta[tool.Name]
                if not m or not m.sword then return end

                local root = Players.LocalPlayer.Character and Players.LocalPlayer.Character.PrimaryPart
                if not root then return end

                local candidates = scan_targets()
                if #candidates == 0 then return end

                local pool = {}
                for idx, t in ipairs(candidates) do
                    if idx > 3 then break end
                    if t.root_position and t.character and t.character.Parent
                        and (t.root_position - root.Position).Magnitude <= attack_range.Value
                        and angle_ok(t, root.Position) then
                        pool[#pool + 1] = t
                    end
                end
                if #pool == 0 then return end

                table.sort(pool, function(a, b)
                    local ra = recent_char ~= nil and a.character == recent_char
                    local rb = recent_char ~= nil and b.character == recent_char
                    if ra ~= rb then return rb end
                    return (a.root_position - root.Position).Magnitude < (b.root_position - root.Position).Magnitude
                end)

                local tgt = pool[1]

                -- ═══ 3연타 모드 ═══
                if triple_mode.Value ~= "Off" then
                    -- iframe 감지된 타겟만
                    local fire_at = predict_fire_at(tgt.character)
                    if fire_at and now_srv >= fire_at then
                        local queued = false
                        for _, p in ipairs(triple_pending) do
                            if p.target == tgt then queued = true break end
                        end
                        if not queued then
                            table.insert(triple_pending, {
                                target = tgt, tool = tool, meta = m,
                                fire_at = fire_at,
                            })
                        end
                    end
                end

                -- 일반 스윙 타이밍
                local speed = m.sword.attackSpeed or 0.3
                local fury = 1
                pcall(function()
                    local ch = Players.LocalPlayer.Character
                    if ch and ch:GetAttribute("StatusEffect_fury_potion") then fury = 0.65 end
                end)

                local target_interval = 10 / hits_setting.Value
                local tick_wanted = math.floor(target_interval / SERVER_TICK + 0.5)
                tick_floor = math.max(14, math.min(17, tick_wanted))

                local ping = Players.LocalPlayer:GetNetworkPing()
                local use_lock = ping < PING_LOCK and hits_setting.Value >= 35
                local want_swing = now >= next_allowed and now_srv >= last_send + (speed * fury - 0.015)

                if use_lock then
                    local latest = LockSends[#LockSends]
                    if latest and not latest.Done and now - LockSent > 0.25 + FrameTime * 2 then
                        latest.Done = true
                        LockStamp, LockOffset, LockSearch = 0, nil, true
                        LockSpace = LOCK_INIT
                        LockTarget = LockSent + LOCK_GHOST
                    end
                    want_swing = want_swing and (tick() >= LockTarget - SERVER_TICK)
                end

                if not want_swing then
                    if confirm_streak >= 8 and tick_floor < 17 then
                        tick_floor += 1
                        confirm_streak = 0
                    end
                    return
                end

                local airborne = false
                pcall(function()
                    local hum = tgt.character and tgt.character:FindFirstChildOfClass("Humanoid")
                    if hum and hum.FloorMaterial == Enum.Material.Air then airborne = true end
                    local t_r = tgt.character and tgt.character.PrimaryPart
                    if t_r and math.abs(t_r.AssemblyLinearVelocity.Y) > 0.01 then airborne = true end
                end)
                local hit_ok = not airborne or hit_rng:NextNumber(0, 100) <= airhit.Value
                if not hit_ok then return end

                -- 3연타가 아닐 때만 일반 히트
                if triple_mode.Value == "Off" then
                    send_hit(tgt, tool, m)
                end

                recent_char = tgt.character
                last_send = now_srv
                next_allowed = now_srv + math.max(speed * fury - 0.015, tick_floor * SERVER_TICK)
                LastHit = tick()

                if use_lock then
                    local n = os.clock()
                    if LockTarget == 0 or math.abs(n - LockTarget) > 0.05 then LockTarget = n end
                    LockTarget += LockSpace
                    LockSent = n
                    table.insert(LockSends, { Srv = now_srv, Done = false })
                    if #LockSends > 6 then table.remove(LockSends, 1) end
                end

                if not no_swing.Enabled then
                    pcall(function()
                        local sc = remotes.knit and remotes.knit.Controllers.SwordController
                        if sc and sc.playSwordEffect and now_srv - last_anim >= math.max(tick_floor * SERVER_TICK, 0.25) then
                            last_anim = now_srv
                            sc:playSwordEffect(m, false)
                        end
                    end)
                end

                if face_tgt.Enabled and tgt.root_position then
                    local flat = (tgt.root_position - root.Position) * Vector3.new(1,0,1)
                    if flat.Magnitude > 0.001 then
                        pcall(function()
                            root.CFrame = CFrame.lookAt(root.Position, root.Position + flat.Unit)
                        end)
                    end
                end
            end

            -- ═══ STATS ═══
            local function stats_loop()
                while true do
                    task.wait(5)
                    if not ghost_stats.Enabled or sent_total == 0 then continue end
                    if gen ~= session_gen then return end
                    local triple_rate = triple_stats.attempts > 0
                        and math.floor(triple_stats.hits_multi / triple_stats.attempts * 100) or 0
                    print(string.format("[Killaura] sent %d confirm %d ghost %d (%d%%) | tick %d (%.1f/10s) | triple %d%% (%d/%d)",
                        sent_total, confirm_total, ghost_total,
                        math.floor((ghost_total / math.max(sent_total, 1)) * 100),
                        tick_floor, 10 / (tick_floor * SERVER_TICK),
                        triple_rate, triple_stats.hits_multi, triple_stats.attempts))
                    print(string.format("[Killaura] iframe %.3fs transit %.3fs",
                        iframe_length, transit_est))
                end
            end

            -- ═══ MODULE FACTORY ═══
            local stats_thread = nil

            return function(enabled: boolean)
                session_gen += 1
                gen = session_gen
                if not enabled then
                    run_cleanup()
                    reset_timing()
                    return
                end

                reset_timing()
                last_heart = os.clock()
                resolve_remote()
                resolve_meta()
                install_swing_hook()

                local dmg_conn = nil
                pcall(function()
                    local vapeEvents = getgenv().vapeEvents or (getgenv().bedwars and getgenv().bedwars.Events)
                    if vapeEvents and vapeEvents.EntityDamageEvent then
                        dmg_conn = vapeEvents.EntityDamageEvent.Event:Connect(on_damage)
                    end
                end)
                if not dmg_conn then
                    pcall(function()
                        local events = remotes.knit and remotes.knit.Events
                        if events and events.EntityDamageEvent then
                            dmg_conn = events.EntityDamageEvent.Event:Connect(on_damage)
                        end
                    end)
                end
                if dmg_conn then clean(function() dmg_conn:Disconnect() end) end

                local hb = RS.Heartbeat:Connect(on_heartbeat)
                clean(function() hb:Disconnect() end)

                if not stats_thread then
                    stats_thread = task.spawn(stats_loop)
                    clean(function() pcall(function() task.cancel(stats_thread) end) stats_thread = nil end)
                end

                if notify and notify.info then
                    notify.info(handle.Name, string.format("Killaura Active (%d/10s, triple=%s)",
                        hits_setting.Value, triple_mode.Value))
                end
            end
        end
    end)()

    return module_killaura
end
