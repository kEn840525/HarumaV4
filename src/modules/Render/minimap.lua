--!nocheck
return function(deps)
	local helpers, profiler, env, services, notify, config = deps.helpers, deps.profiler, deps.env, deps.services, deps.notify, deps.config
	local store, wallcheck, entity, remotes, hotbar, prediction = deps.store, deps.wallcheck, deps.entity, deps.remotes, deps.hotbar, deps.prediction
	local draw, guidraw, icons, core = deps.draw, deps.guidraw, deps.icons, deps.core
	local Profiler = profiler

	local module_minimap = (function()
		return function(Advance, handle)
			local P = game:GetService("Players")
			local T = game:GetService("Teams")
			local RS = game:GetService("RunService")
			local UIS = game:GetService("UserInputService")
			local CS = game:GetService("CollectionService")
			local V2 = Vector2.new
			local abs, floor, sqrt, max, min, clamp = math.abs, math.floor, math.sqrt, math.max, math.min, math.clamp

			local refreshTerrain
			local lastDropSig, lastGenSig, lastDropChangeSig = "", "", ""
			local dropDirty, dropHashDirty, buildGen = false, true, 0
			local genTimerRetry, genTimers = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
			local genLabelCache, pmark, bedMarks, dropFrames, terrainFrames = {}, {}, {}, {}, {}
			local gens, align, teamColorsG, teamColorsG_byName, bedColorByTeam = {}, nil, {}, {}, {}
			local gridN, cellY, terrainDirty, dropHash = 64, {}, true, {}

			local show_players = handle:CreateToggle({ Name = "Show players", Default = true })
			local show_resources = handle:CreateToggle({ Name = "Show resources", Default = true })
			local show_beds = handle:CreateToggle({ Name = "Show beds", Default = true })
			local show_terrain = handle:CreateToggle({ Name = "Show terrain", Default = true })
			local show_counts = handle:CreateToggle({ Name = "Show gen counts", Default = true })

			local headingOpt = nil
			pcall(function()
				headingOpt = handle:CreateDropdown({
					Name = "Heading",
					Default = "facing",
					List = { "facing", "velocity" }
				})
			end)

			local MAIN = Color3.fromRGB(26, 25, 26)
			local MAIN_LIGHT = Color3.fromRGB(38, 37, 38)
			local MAIN_DARK = Color3.fromRGB(18, 17, 18)
			local TEXT = Color3.fromRGB(200, 200, 200)
			local TEXT_DIM = Color3.fromRGB(140, 140, 140)
			local STROKE = Color3.fromRGB(55, 54, 55)
			local ACCENT = Color3.fromHSV(0.46, 0.96, 0.52)
			local COL_DIA = Color3.fromRGB(90, 190, 255)
			local COL_EME = Color3.fromRGB(60, 220, 120)
			local COL_IRON = Color3.fromRGB(235, 235, 235)
			local TERR_A, TERR_B, TERR_C = Color3.fromRGB(30, 32, 38), Color3.fromRGB(45, 48, 56), Color3.fromRGB(60, 64, 74)
			local MIN_SIZE = 140
			local DROP_CELL, DROP_RADIUS, DROP_RADIUS_SQ = 8, 6, 36
			local DROP_Y_MIN, DROP_Y_MAX = -12, 4
			local SCAN_WORKERS, SCAN_YIELD, SCAN_TIMEOUT = 4, 400, 8
			local RASTER_BATCH = 100
			local conns = {}
			local gui, root, canvas
			local terrainLayer, bedLayer, genLayer, genLabelLayer, dropLayer, hudLayer

			local function normTeam(s) return (s or ""):lower():gsub("%s+", ""):gsub("_", ""):gsub("team$", "") end
			local function genvTab() local ok, g = pcall(function() return (getgenv and getgenv()) end) return ok and g or nil end
			local function loadAlign() local G = genvTab() if G and type(G.__MM_ALIGN) == "table" and G.__MM_ALIGN.job == game.JobId then return G.__MM_ALIGN end end
			local function saveAlign(a) local G = genvTab() if G then pcall(function() G.__MM_ALIGN = a end) end end
			local function toMap(x, z) local a = align local dx, dz = x - a.cx, z - a.cz return 0.5 + (dx * a.ct - dz * a.st) / (2 * a.span), 0.5 + (dx * a.st + dz * a.ct) / (2 * a.span) end
			local function rotDir(x, z) local a = align return x * a.ct - z * a.st, x * a.st + z * a.ct end
			local function colorFor(pl) return bedColorByTeam[pl.Team] or teamColorsG[pl.Team] or Color3.new(1, 1, 1) end
			local function marker(color, wPx, hPx, shape, rotDeg, parent)
				local f = Instance.new("Frame")
				f.AnchorPoint = V2(0.5, 0.5)
				f.Size = UDim2.fromOffset(wPx, hPx or wPx)
				f.BackgroundColor3 = color
				f.BorderSizePixel = 0
				if shape == "circle" then
					local c = Instance.new("UICorner") c.CornerRadius = UDim.new(1, 0) c.Parent = f
				elseif shape == "diamond" then
					f.Rotation = 45
				elseif rotDeg then
					f.Rotation = rotDeg
				end
				f.Parent = parent
				return f
			end
			local function place(f, sx, sy) f.Position = UDim2.fromScale(sx, sy) return f end

			local function ensureMark(pl)
				local m = pmark[pl]
				if m then return m end
				local isMe = pl == P.LocalPlayer
				local ball = marker(colorFor(pl), isMe and 9 or 7, nil, "circle")
				ball.ZIndex = 8
				local s = Instance.new("UIStroke")
				s.Color = isMe and Color3.new(1, 1, 1) or Color3.new(0, 0, 0)
				s.Thickness = isMe and 1.6 or 1
				s.Parent = ball
				local v = Instance.new("Frame")
				v.AnchorPoint = V2(0.5, 0.5)
				v.Size = UDim2.fromOffset(14, 14)
				v.BackgroundTransparency = 1
				v.ZIndex = 9
				for _, cfg in ipairs({{45, 0.3}, {-45, 0.7}}) do
					local bar = Instance.new("Frame")
					bar.AnchorPoint = V2(0.5, 0.5)
					bar.Size = UDim2.fromOffset(2, 7)
					bar.Position = UDim2.fromScale(cfg[2], 0.42)
					bar.Rotation = cfg[1]
					bar.BackgroundColor3 = Color3.new(1, 1, 1)
					bar.BorderSizePixel = 0
					bar.Parent = v
				end
				m = { ball = ball, v = v, rot = 0, lastFx = 0, lastFz = -1, lastSx = -1, lastSy = -1, lastOffX = -1, lastOffY = -1 }
				pmark[pl] = m
				return m
			end

			local function rebuildDropHash()
				dropHash = {}
				local folder = workspace:FindFirstChild("ItemDrops")
				if not folder then dropHashDirty = false return end
				for _, d in ipairs(folder:GetChildren()) do
					if d:IsA("BasePart") and (d.Name == "diamond" or d.Name == "emerald" or d.Name == "iron") then
						local ok, x, y, z, amt = pcall(function()
							local p = d.Position
							local a = d:GetAttribute("Amount")
							return p.X, p.Y, p.Z, (type(a) == "number") and a or 1
						end)
						if ok and x then
							local kx, kz = floor(x / DROP_CELL), floor(z / DROP_CELL)
							local key = kx .. "," .. kz
							local b = dropHash[key]
							if not b then b = {} dropHash[key] = b end
							b[#b + 1] = { kind = d.Name, x = x, y = y, z = z, amount = amt }
						end
					end
				end
				dropHashDirty = false
			end

			local function tallyAt(x, y, z, kind)
				if kind == "?" then return 0 end
				local kx, kz = floor(x / DROP_CELL), floor(z / DROP_CELL)
				local total = 0
				for ox = -1, 1 do
					for oz = -1, 1 do
						local b = dropHash[(kx + ox) .. "," .. (kz + oz)]
						if b then
							for i = 1, #b do
								local d = b[i]
								if d.kind == kind then
									local dx, dz = d.x - x, d.z - z
									local dy = d.y - y
									if dx * dx + dz * dz <= DROP_RADIUS_SQ and dy >= DROP_Y_MIN and dy <= DROP_Y_MAX then
										total = total + d.amount
									end
								end
							end
						end
					end
				end
				return total
			end

			local function isNearGen(px, py, pz)
				for i = 1, #gens do
					local g = gens[i]
					local dx, dz = px - g.pos.X, pz - g.pos.Z
					if dx * dx + dz * dz <= DROP_RADIUS_SQ then
						local dy = py - g.pos.Y
						if dy >= DROP_Y_MIN and dy <= DROP_Y_MAX then return true end
					end
				end
				return false
			end

			local function computeDropSig()
				local folder = workspace:FindFirstChild("ItemDrops")
				if not folder then return "" end
				local parts = {}
				for _, d in ipairs(folder:GetChildren()) do
					if d:IsA("BasePart") and (d.Name == "diamond" or d.Name == "emerald" or d.Name == "iron") then
						local ok, x, y, z, amt = pcall(function()
							local p = d.Position
							local a = d:GetAttribute("Amount")
							return p.X, p.Y, p.Z, (type(a) == "number") and a or 1
						end)
						if ok and x then
							parts[#parts + 1] = d.Name .. ":" .. floor(x * 4) .. "," .. floor(y * 4) .. "," .. floor(z * 4) .. ":" .. amt
						end
					end
				end
				table.sort(parts)
				return table.concat(parts, "|")
			end

			local function terrainColor(y)
				if y < 40 then return TERR_A elseif y < 52 then return TERR_B end
				return TERR_C
			end

			local function drawTerrain()
				for _, f in ipairs(terrainFrames) do pcall(function() f:Destroy() end) end
				terrainFrames = {}
				if not show_terrain.Enabled or not terrainLayer or not align or terrainDirty then return end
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
							local f = Instance.new("Frame")
							f.AnchorPoint = V2(0, 0)
							f.Position = UDim2.fromScale((c0 - 1) / gridN, (r - 1) / gridN)
							f.Size = UDim2.new((c - c0) / gridN, 1, 1 / gridN, 1)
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

			local rasterizeToken = 0
			local function rasterizeIncremental(list, gen)
				rasterizeToken += 1
				local myToken = rasterizeToken
				local a = align
				if not a then return end
				table.clear(cellY)
				local ct, st, cx, cz, span = a.ct, a.st, a.cx, a.cz, a.span
				local cs = (2 * span) / gridN
				local total = #list
				local i = 1
				task.spawn(function()
					while i <= total do
						if myToken ~= rasterizeToken or gen ~= buildGen then return end
						local upper = min(i + RASTER_BATCH - 1, total)
						for j = i, upper do
							local part = list[j]
							if part and part.Parent then
								local cf = part.CFrame
								local s = part.Size
								local hx, hy, hz = s.X * 0.5, s.Y * 0.5, s.Z * 0.5
								local wp = cf.Position
								local dx, dz = wp.X - cx, wp.Z - cz
								local mpx = dx * ct - dz * st
								local mpz = dx * st + dz * ct
								local rv, uv, lv = cf.RightVector, cf.UpVector, cf.LookVector
								local rX, rZ = rv.X * ct - rv.Z * st, rv.X * st + rv.Z * ct
								local uX, uZ = uv.X * ct - uv.Z * st, uv.X * st + uv.Z * ct
								local lX, lZ = lv.X * ct - lv.Z * st, lv.X * st + lv.Z * ct
								local ex = abs(rX) * hx + abs(uX) * hy + abs(lX) * hz
								local ez = abs(rZ) * hx + abs(uZ) * hy + abs(lZ) * hz
								local topY = wp.Y + abs(rv.Y) * hx + abs(uv.Y) * hy + abs(lv.Y) * hz
								local c0 = clamp(floor((mpx - ex + span) / cs) + 1, 1, gridN)
								local c1 = clamp(floor((mpx + ex + span) / cs) + 1, 1, gridN)
								local r0 = clamp(floor((mpz - ez + span) / cs) + 1, 1, gridN)
								local r1 = clamp(floor((mpz + ez + span) / cs) + 1, 1, gridN)
								for r = r0, r1 do
									local base = (r - 1) * gridN
									for c = c0, c1 do
										local idx = base + c
										local cur = cellY[idx]
										if not cur or cur < topY then cellY[idx] = topY end
									end
								end
							end
						end
						i = upper + 1
						task.wait()
					end
					if myToken ~= rasterizeToken or gen ~= buildGen then return end
					terrainDirty = false
					drawTerrain()
				end)
			end

			local function getGenResource(gen)
				local ok, id = pcall(function() return gen:GetAttribute("Id") end)
				if not ok or type(id) ~= "string" or #id == 0 then return nil, nil end
				local owner = id:match("^(.-)_generator$") or id:match("^(.-)_generator_%d+$")
				if owner then return "iron", owner end
				if id:match("^(diamond)_") then return "diamond", nil end
				if id:match("^(emerald)_") then return "emerald", nil end
			end

			local TIMER_RETRY = 10
			local function getGenCountdown(gen)
				local part = gen.part
				local label = genTimers[part]
				local now = os.clock()
				local nextRetry = genTimerRetry[part]
				if (not label or not label.Parent) and now >= (nextRetry or 0) then
					local ok, res = pcall(function()
						local app = part:FindFirstChild("RoactTree")
						app = app and app:FindFirstChild("TeamOreGeneratorApp")
						if not app then return nil end
						return app:FindFirstChild("Countdown", true) or app:FindFirstChild("Timer", true)
					end)
					label = ok and res or nil
					genTimers[part] = label
					if not label then genTimerRetry[part] = now + TIMER_RETRY else genTimerRetry[part] = nil end
				end
				if not label or not label:IsA("TextLabel") then return nil end
				local ok2, text = pcall(function() return label.Text end)
				if not ok2 or type(text) ~= "string" then return nil end
				local sec = tonumber(text:match("%[([%d%.]+)%]") or text:match("(%d+%.?%d*)"))
				if sec and sec >= 0 then return math.ceil(sec) end
			end

			local function inferGenKindsFallback(gs, teamCount)
				local expectE, expectD = 2, max(4, teamCount)
				local total = #gs
				if total < expectE + expectD then
					expectE = max(1, floor(expectE * total / (expectE + expectD)))
					expectD = max(0, total - expectE)
				end
				local alreadyE, alreadyD, unknown = 0, 0, {}
				for _, g in ipairs(gs) do
					if g.kind == "emerald" then alreadyE += 1
					elseif g.kind == "diamond" then alreadyD += 1
					elseif g.kind == "?" then unknown[#unknown + 1] = g end
				end
				local needE, needD = max(0, expectE - alreadyE), max(0, expectD - alreadyD)
				local ranked = {}
				for i, g in ipairs(unknown) do
					local dx, dz = g.pos.X - align.cx, g.pos.Z - align.cz
					ranked[i] = { g = g, d = dx * dx + dz * dz }
				end
				table.sort(ranked, function(a, b) return a.d < b.d end)
				local idx = 1
				for _ = 1, needE do if ranked[idx] then ranked[idx].g.kind = "emerald" ranked[idx].g.confidence = "fallback" idx += 1 end end
				for _ = 1, needD do if ranked[idx] then ranked[idx].g.kind = "diamond" ranked[idx].g.confidence = "fallback" idx += 1 end end
				for i = idx, #ranked do ranked[i].g.kind = "iron" ranked[i].g.confidence = "fallback" end
			end

			local function genIcon(color, sx, sy)
				local outer = Instance.new("Frame")
				outer.AnchorPoint = V2(0.5, 0.5)
				outer.Size = UDim2.fromOffset(13, 13)
				outer.Position = UDim2.fromScale(sx, sy)
				outer.BackgroundColor3 = color
				outer.Rotation = 45
				outer.BorderSizePixel = 0
				outer.ZIndex = 3
				local glow = Instance.new("UIStroke")
				glow.Color = color
				glow.Transparency = 0.55
				glow.Thickness = 2
				glow.Parent = outer
				local inner = Instance.new("Frame")
				inner.AnchorPoint = V2(0.5, 0.5)
				inner.Size = UDim2.fromOffset(7, 7)
				inner.Position = UDim2.fromScale(0.5, 0.5)
				inner.BackgroundTransparency = 1
				local line = Instance.new("UIStroke")
				line.Color = Color3.new(1, 1, 1)
				line.Transparency = 0.15
				line.Thickness = 1.4
				line.Parent = inner
				inner.Parent = outer
				outer.Parent = genLayer
			end

			local function bedIcon(color, sx, sy, deg)
				local body = Instance.new("Frame")
				body.AnchorPoint = V2(0.5, 0.5)
				body.Size = UDim2.fromOffset(15, 20)
				body.Position = UDim2.fromScale(sx, sy)
				body.BackgroundColor3 = color
				body.Rotation = deg
				body.BorderSizePixel = 0
				body.ZIndex = 2
				local corner = Instance.new("UICorner") corner.CornerRadius = UDim.new(0, 4) corner.Parent = body
				local st = Instance.new("UIStroke") st.Color = Color3.new(1, 1, 1) st.Transparency = 0.45 st.Thickness = 1.4 st.Parent = body
				local pillow = Instance.new("Frame")
				pillow.AnchorPoint = V2(0.5, 0.5)
				pillow.Size = UDim2.new(0.72, 0, 0.22, 0)
				pillow.Position = UDim2.fromScale(0.5, 0.2)
				pillow.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.45)
				pillow.BorderSizePixel = 0
				local pc = Instance.new("UICorner") pc.CornerRadius = UDim.new(0, 2) pc.Parent = pillow
				pillow.Parent = body
				body.Parent = bedLayer
				return body
			end

			local function clearGenLayer()
				if not genLayer then return end
				for _, ch in ipairs(genLayer:GetChildren()) do pcall(function() ch:Destroy() end) end
			end

			local function clearGenLabels()
				if genLabelLayer then
					for _, ch in ipairs(genLabelLayer:GetChildren()) do pcall(function() ch:Destroy() end) end
				end
				genLabelCache = {}
			end

			local function rebuildTeamColorMap()
				teamColorsG_byName = {}
				for t, c in pairs(teamColorsG) do teamColorsG_byName[normTeam(t.Name)] = c end
			end

			local function updateGenLabels()
				if not genLabelLayer or not align then return end
				if not show_resources.Enabled then
					for _, lbl in pairs(genLabelCache) do pcall(function() lbl.Visible = false end) end
					return
				end
				for _, g in ipairs(gens) do
					local lbl = genLabelCache[g]
					if not lbl or not lbl.Parent then
						lbl = Instance.new("TextLabel")
						lbl.AnchorPoint = V2(0.5, 0)
						lbl.Size = UDim2.fromOffset(56, 10)
						lbl.BackgroundTransparency = 1
						lbl.Font = Enum.Font.SourceSansBold
						lbl.TextSize = 10
						lbl.TextStrokeTransparency = 0.4
						lbl.TextStrokeColor3 = Color3.new()
						lbl.ZIndex = 5
						lbl.Parent = genLabelLayer
						genLabelCache[g] = lbl
					end
					local sx, sy = toMap(g.pos.X, g.pos.Z)
					lbl.Position = UDim2.new(sx, 0, sy, 8)
					local txt = ""
					if show_counts.Enabled then
						local a = g.stored and g.stored > 0 and tostring(g.stored) or nil
						local b = g.countdown and g.countdown > 0 and (g.countdown .. "s") or nil
						if a and b then txt = a .. "·" .. b elseif a then txt = a elseif b then txt = b end
					end
					if lbl.Text ~= txt then lbl.Text = txt end
					local vis = #txt > 0
					if lbl.Visible ~= vis then lbl.Visible = vis end
				end
				local liveSet = {}
				for _, g in ipairs(gens) do liveSet[g] = true end
				for g, lbl in pairs(genLabelCache) do
					if not liveSet[g] then pcall(function() lbl:Destroy() end) genLabelCache[g] = nil end
				end
			end

			local function drawGenIcons(force)
				if not genLayer or not align then return end
				if not show_resources.Enabled then
					clearGenLayer()
					clearGenLabels()
					lastGenSig = "__off__"
					return
				end
				local parts = {}
				for i = 1, #gens do
					local g = gens[i]
					parts[i] = g.kind .. "|" .. tostring(g.owner) .. "|" .. floor(g.pos.X) .. "," .. floor(g.pos.Z)
				end
				local sig = table.concat(parts, ";")
				if not force and sig == lastGenSig then
					updateGenLabels()
					return
				end
				lastGenSig = sig
				clearGenLayer()
				for i = 1, #gens do
					local g = gens[i]
					local sx, sy = toMap(g.pos.X, g.pos.Z)
					if g.kind == "diamond" then genIcon(COL_DIA, sx, sy)
					elseif g.kind == "emerald" then genIcon(COL_EME, sx, sy)
					elseif g.kind == "iron" then
						local color = (g.owner and teamColorsG_byName[normTeam(g.owner)]) or COL_IRON
						genIcon(color, sx, sy)
					else
						place(marker(Color3.fromRGB(150, 150, 150), 8, nil, "diamond", nil, genLayer), sx, sy)
					end
				end
				updateGenLabels()
			end

			local function updateDrops(force)
				if not dropLayer then return end
				local function clearFrames()
					if #dropFrames > 0 then
						for i = 1, #dropFrames do pcall(function() dropFrames[i]:Destroy() end) end
						dropFrames = {}
					end
				end
				if not show_resources.Enabled then clearFrames() lastDropSig = "" return end
				local folder = workspace:FindFirstChild("ItemDrops")
				if not folder then clearFrames() lastDropSig = "" return end
				local groups, order, sig = {}, {}, {}
				for _, d in ipairs(folder:GetChildren()) do
					if d:IsA("BasePart") and (d.Name == "diamond" or d.Name == "emerald") then
						local okP, x, y, z = pcall(function() local p = d.Position return p.X, p.Y, p.Z end)
						if okP and x and y < 50000 and not isNearGen(x, y, z) then
							local kx, kz = floor(x / 3 + 0.5), floor(z / 3 + 0.5)
							local key = d.Name .. "|" .. kx .. "," .. kz
							if not groups[key] then groups[key] = { name = d.Name, x = x, z = z, n = 0 } order[#order + 1] = groups[key] end
							groups[key].n += 1
						end
					end
				end
				for i = 1, #order do
					local gr = order[i]
					sig[i] = gr.name .. gr.n .. "@" .. floor(gr.x) .. "," .. floor(gr.z)
				end
				table.sort(sig)
				local ns = table.concat(sig, ";")
				if not force and ns == lastDropSig then return end
				lastDropSig = ns
				clearFrames()
				for i = 1, #order do
					local gr = order[i]
					local sx, sy = toMap(gr.x, gr.z)
					dropFrames[#dropFrames + 1] = place(marker(gr.name == "diamond" and COL_DIA or COL_EME, 5, 5, "diamond", nil, dropLayer), sx, sy)
					if gr.n >= 2 then
						local t = Instance.new("TextLabel")
						t.AnchorPoint = V2(0.5, 0.5)
						t.Position = UDim2.fromScale(sx, sy)
						t.Size = UDim2.fromOffset(26, 12)
						t.BackgroundTransparency = 1
						t.Font = Enum.Font.SourceSansBold
						t.TextSize = 11
						t.TextColor3 = Color3.new(1, 1, 1)
						t.TextStrokeTransparency = 0.4
						t.Text = "x" .. gr.n
						t.ZIndex = 4
						t.Parent = dropLayer
						dropFrames[#dropFrames + 1] = t
					end
				end
			end

			local function updateBeds()
				for i = 1, #bedMarks do
					local bm = bedMarks[i]
					local alive = bm.part:IsDescendantOf(workspace)
					local want = alive and show_beds.Enabled
					if bm.body.Visible ~= want then bm.body.Visible = want end
				end
			end

			local function teardown()
				buildGen += 1
				for i = 1, #conns do pcall(function() conns[i]:Disconnect() end) end
				table.clear(conns)
				if gui then pcall(function() gui:Destroy() end) end
				gui, root, canvas = nil, nil, nil
				terrainLayer, bedLayer, genLayer, genLabelLayer, dropLayer, hudLayer = nil, nil, nil, nil, nil, nil
				pmark, bedMarks, dropFrames, terrainFrames, cellY, dropHash = {}, {}, {}, {}, {}, {}
				genLabelCache = {}
				lastGenSig, lastDropSig, lastDropChangeSig = "", "", ""
				dropDirty, dropHashDirty, terrainDirty = false, true, true
			end

			local function parallelScan(gen, mode, cb)
				local needBeds = mode ~= "struct"
				local needGens = mode ~= "struct"
				local needStruct = mode ~= "fast"
				task.spawn(function()
					local okDesc, desc = pcall(function() return workspace:GetDescendants() end)
					if not okDesc or not desc then cb({}, {}, {}, false) return end
					local charParts = {}
					for _, pl in ipairs(P:GetPlayers()) do
						local ch = pl.Character
						if ch then for _, cd in ipairs(ch:GetDescendants()) do charParts[cd] = true end end
					end
					local total = #desc
					local chunk = math.ceil(total / SCAN_WORKERS)
					local slices, done, timedOut, startT = {}, 0, false, os.clock()
					for w = 1, SCAN_WORKERS do
						local s0 = (w - 1) * chunk + 1
						local s1 = min(w * chunk, total)
						local bucket = { beds = {}, gens = {}, structs = {}, seenGen = {} }
						slices[w] = bucket
						task.spawn(function()
							for i = s0, s1 do
								if gen ~= buildGen then done += 1 return end
								if i % SCAN_YIELD == 0 then
									task.wait()
									if gen ~= buildGen then done += 1 return end
									if os.clock() - startT > SCAN_TIMEOUT then timedOut = true done += 1 return end
								end
								local d = desc[i]
								if d and d.Parent then
									if needBeds and d:IsA("BasePart") and d.Name:lower() == "bed" and d.Parent.Name:lower():find("bed") then
										local okB, p, c, l = pcall(function() return d.Position, d.Color, d.CFrame.LookVector end)
										if okB and p then bucket.beds[#bucket.beds + 1] = { part = d, pos = p, color = c, look = l } end
									end
									if needGens and d.Name == "GeneratorAdornee" and d:IsA("BasePart") and not bucket.seenGen[d] then
										bucket.seenGen[d] = true
										local kind, owner = getGenResource(d)
										bucket.gens[#bucket.gens + 1] = { part = d, pos = d.Position, kind = kind or "?", owner = owner, level = d:GetAttribute("GeneratorLevel") or 0, confidence = kind and "id" or nil, countdown = nil, stored = 0 }
									end
									if needStruct and d:IsA("BasePart") and not charParts[d] then
										local s = d.Size
										if s.X >= 2 and s.Z >= 2 and s.X <= 60 and s.Z <= 60 then
											local cf = d.CFrame
											local py = cf.Position.Y
											if py > -50 and py < 200 and d.Transparency < 0.9 then
												local n = d.Name:lower()
												if not n:find("bed") then bucket.structs[#bucket.structs + 1] = d end
											end
										end
									end
								end
							end
							done += 1
						end)
					end
					local waited = 0
					while done < SCAN_WORKERS do
						task.wait(0.03)
						waited += 0.03
						if waited > SCAN_TIMEOUT + 2 then timedOut = true break end
					end
					if gen ~= buildGen then return end
					local allBeds, allGens, allStructs = {}, {}, {}
					for w = 1, SCAN_WORKERS do
						local b = slices[w]
						if b then
							for _, v in ipairs(b.beds) do allBeds[#allBeds + 1] = v end
							for _, v in ipairs(b.gens) do allGens[#allGens + 1] = v end
							for _, v in ipairs(b.structs) do allStructs[#allStructs + 1] = v end
						end
					end
					if needGens then
						local seen = {}
						for _, g in ipairs(allGens) do seen[g.part] = true end
						for _, v in ipairs(CS:GetTagged("Generator")) do
							if gen ~= buildGen then return end
							if v:IsA("BasePart") and not seen[v] then
								seen[v] = true
								local kind, owner = getGenResource(v)
								allGens[#allGens + 1] = { part = v, pos = v.Position, kind = kind or "?", owner = owner, level = v:GetAttribute("GeneratorLevel") or 0, confidence = kind and "id" or nil, countdown = nil, stored = 0 }
							end
						end
					end
					cb(allBeds, allGens, allStructs, not timedOut)
				end)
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
			end

			local function assignBedTeams(beds, teamColors)
				for i = 1, #beds do
					local b = beds[i]
					b.team = teamFromAncestors(b.part, teamColors)
					if not b.team then
						local best, bestT = 1e9, nil
						for t, c in pairs(teamColors) do
							local dc = (c.R - b.color.R) ^ 2 + (c.G - b.color.G) ^ 2 + (c.B - b.color.B) ^ 2
							if dc < best then best, bestT = dc, t end
						end
						b.team = bestT
					end
				end
			end

			local function on_render()
				if not root or not root.Parent or not align then return end
				local absX, absY = max(root.AbsoluteSize.X, 1), max(root.AbsoluteSize.Y, 1)
				local offX, offY = 14 / absX, 14 / absY
				local mode = (headingOpt and headingOpt.Value) or "facing"
				for _, pl in ipairs(P:GetPlayers()) do
					local m = pmark[pl]
					local hrp = nil
					if show_players.Enabled and pl.Team and pl.Team.Name ~= "Spectators" and pl.Character then
						hrp = pl.Character:FindFirstChild("HumanoidRootPart")
					end
					if hrp then
						m = ensureMark(pl)
						if not m.ball.Parent and canvas then
							m.ball.Parent = canvas
							m.v.Parent = canvas
						end
						local sx, sy = toMap(hrp.Position.X, hrp.Position.Z)
						if abs(sx - m.lastSx) > 0.0005 or abs(sy - m.lastSy) > 0.0005 then
							m.ball.Position = UDim2.fromScale(sx, sy)
							m.lastSx, m.lastSy = sx, sy
						end
						if not m.ball.Visible then m.ball.Visible = true end
						local fx, fz
						if mode == "facing" then
							local lv = hrp.CFrame.LookVector
							local rfx, rfz = rotDir(lv.X, lv.Z)
							local mag = sqrt(rfx * rfx + rfz * rfz)
							if mag > 1e-3 then fx, fz = rfx / mag, rfz / mag m.lastFx, m.lastFz = fx, fz else fx, fz = m.lastFx, m.lastFz end
						else
							local v = hrp.AssemblyLinearVelocity
							local vx, vz = v.X, v.Z
							if vx * vx + vz * vz < 4 then
								fx, fz = m.lastFx, m.lastFz
							else
								local rfx, rfz = rotDir(vx, vz)
								local mag = sqrt(rfx * rfx + rfz * rfz)
								fx, fz = rfx / mag, rfz / mag
								m.lastFx, m.lastFz = fx, fz
							end
						end
						local target = math.deg(math.atan2(fx, -fz))
						local d = ((target - m.rot + 540) % 360) - 180
						m.rot = m.rot + d * 0.35
						local ox2, oy2 = fx * offX, fz * offY
						if abs(ox2 - m.lastOffX) > 0.0005 or abs(oy2 - m.lastOffY) > 0.0005 then
							m.v.Position = UDim2.fromScale(sx + ox2, sy + oy2)
							m.lastOffX, m.lastOffY = ox2, oy2
						end
						if abs(m.v.Rotation - m.rot) > 0.1 then m.v.Rotation = m.rot end
						if not m.v.Visible then m.v.Visible = true end
					elseif m then
						if m.ball.Visible then m.ball.Visible = false end
						if m.v.Visible then m.v.Visible = false end
					end
				end
			end

			local function clampToScreen(x, y, w, h)
				local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or V2(1920, 1080)
				local maxX, maxY = max(vp.X - w * 0.25, 0), max(vp.Y - h * 0.25, 0)
				return clamp(x, -w * 0.75, maxX), clamp(y, 0, maxY)
			end

			local function buildGui()
				local pg = P.LocalPlayer:FindFirstChildOfClass("PlayerGui")
				if not pg then return false end
				local ok, err = pcall(function()
					gui = Instance.new("ScreenGui")
					gui.Name = "VapeMinimap"
					gui.ResetOnSpawn = false
					gui.DisplayOrder = 50
					gui.Parent = pg

					root = Instance.new("Frame")
					root.Size = UDim2.fromOffset(260, 260)
					root.Position = UDim2.new(0.72, 0, 0.12, 0)
					root.BackgroundColor3 = MAIN
					root.BackgroundTransparency = 0.08
					root.BorderSizePixel = 0
					root.Active = true
					root.Parent = gui

					local rc = Instance.new("UICorner") rc.CornerRadius = UDim.new(0, 5) rc.Parent = root
					local rs = Instance.new("UIStroke") rs.Color = STROKE rs.Thickness = 1 rs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border rs.Parent = root
					local header = Instance.new("Frame") header.Size = UDim2.new(1, 0, 0, 28) header.BackgroundColor3 = MAIN_DARK header.BorderSizePixel = 0 header.Parent = root
					local hc = Instance.new("UICorner") hc.CornerRadius = UDim.new(0, 5) hc.Parent = header
					local hfix = Instance.new("Frame") hfix.Size = UDim2.new(1, 0, 0, 5) hfix.Position = UDim2.new(0, 0, 1, -5) hfix.BackgroundColor3 = MAIN_DARK hfix.BorderSizePixel = 0 hfix.Parent = header
					local ac = Instance.new("Frame") ac.Size = UDim2.fromOffset(2, 14) ac.Position = UDim2.fromOffset(8, 7) ac.BackgroundColor3 = ACCENT ac.BorderSizePixel = 0 ac.Parent = header
					local abc = Instance.new("UICorner") abc.CornerRadius = UDim.new(1, 0) abc.Parent = ac
					local tl = Instance.new("TextLabel") tl.Size = UDim2.new(1, -160, 1, 0) tl.Position = UDim2.fromOffset(18, 0) tl.BackgroundTransparency = 1
					tl.Text = "Minimap" tl.TextXAlignment = Enum.TextXAlignment.Left tl.TextColor3 = TEXT tl.TextSize = 13 tl.Font = Enum.Font.GothamSemibold tl.Parent = header
					local dv = Instance.new("Frame") dv.Size = UDim2.new(1, 0, 0, 1) dv.Position = UDim2.new(0, 0, 1, -1) dv.BackgroundColor3 = STROKE dv.BorderSizePixel = 0 dv.Parent = header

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

					terrainLayer, bedLayer, genLayer, genLabelLayer, dropLayer, hudLayer = makeLayer(1), makeLayer(2), makeLayer(3), makeLayer(4), makeLayer(5), makeLayer(10)
					local nd = Instance.new("Frame") nd.Name = "NorthDot" nd.AnchorPoint = V2(0.5, 0.5) nd.Size = UDim2.fromOffset(4, 4) nd.BackgroundColor3 = ACCENT nd.BorderSizePixel = 0 nd.ZIndex = 8 nd.Parent = hudLayer
					local ndc = Instance.new("UICorner") ndc.CornerRadius = UDim.new(1, 0) ndc.Parent = nd

					local blockDrag = false
					local function makeHeaderToggle(offsetRight, label, ref, onChanged)
						local btn = Instance.new("TextButton")
						btn.Size = UDim2.fromOffset(20, 20)
						btn.Position = UDim2.new(1, offsetRight, 0, 4)
						btn.BackgroundColor3 = MAIN_LIGHT
						btn.BackgroundTransparency = 0.5
						btn.BorderSizePixel = 0
						btn.Text = label
						btn.TextColor3 = ref.Enabled and ACCENT or TEXT_DIM
						btn.TextSize = 9
						btn.Font = Enum.Font.GothamBold
						btn.AutoButtonColor = false
						btn.ZIndex = 6
						btn.Parent = header
						local bc = Instance.new("UICorner") bc.CornerRadius = UDim.new(0, 3) bc.Parent = btn
						btn.MouseEnter:Connect(function() btn.BackgroundTransparency = 0.2 btn.TextColor3 = TEXT end)
						btn.MouseLeave:Connect(function() btn.BackgroundTransparency = 0.5 btn.TextColor3 = ref.Enabled and ACCENT or TEXT_DIM end)
						btn.MouseButton1Click:Connect(function()
							ref.Enabled = not ref.Enabled
							btn.TextColor3 = ref.Enabled and ACCENT or TEXT_DIM
							if onChanged then onChanged() end
						end)
						btn.InputBegan:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then blockDrag = true end end)
						btn.InputEnded:Connect(function(input) if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then blockDrag = false end end)
						return btn
					end

					makeHeaderToggle(-26, "T", show_terrain, function() if show_terrain.Enabled then refreshTerrain(true) else drawTerrain() end end)
					makeHeaderToggle(-50, "B", show_beds, function() updateBeds() end)
					makeHeaderToggle(-74, "R", show_resources, function() drawGenIcons(true) dropDirty = true end)
					makeHeaderToggle(-98, "P", show_players, function() end)
					makeHeaderToggle(-122, "C", show_counts, function() updateGenLabels() end)

					local edgeHandles = {}
					local function makeHandle(edge, size, pos)
						local b = Instance.new("TextButton") b.Size = size b.Position = pos b.BackgroundTransparency = 1 b.BorderSizePixel = 0 b.Text = "" b.AutoButtonColor = false b.ZIndex = 20 b.Parent = root
						edgeHandles[edge] = b
					end

					makeHandle("l", UDim2.new(0, 6, 1, 0), UDim2.new(0, 0, 0, 0))
					makeHandle("r", UDim2.new(0, 6, 1, 0), UDim2.new(1, -6, 0, 0))
					makeHandle("t", UDim2.new(1, 0, 0, 6), UDim2.new(0, 0, 0, 0))
					makeHandle("b", UDim2.new(1, 0, 0, 6), UDim2.new(0, 0, 1, -6))
					makeHandle("tl", UDim2.new(0, 10, 0, 10), UDim2.new(0, 0, 0, 0))
					makeHandle("tr", UDim2.new(0, 10, 0, 10), UDim2.new(1, -10, 0, 0))
					makeHandle("bl", UDim2.new(0, 10, 0, 10), UDim2.new(0, 0, 1, -10))
					makeHandle("br", UDim2.new(0, 10, 0, 10), UDim2.new(1, -10, 1, -10))

					local grip = Instance.new("TextButton") grip.Size = UDim2.fromOffset(14, 14) grip.Position = UDim2.new(1, -16, 1, -16) grip.BackgroundTransparency = 1 grip.BorderSizePixel = 0 grip.Text = "" grip.AutoButtonColor = false grip.ZIndex = 21 grip.Parent = root
					for dx = 0, 1 do
						for dy = 0, 1 do
							local dot = Instance.new("Frame") dot.Size = UDim2.fromOffset(2, 2) dot.Position = UDim2.fromOffset(3 + dx * 5, 3 + dy * 5) dot.BackgroundColor3 = TEXT_DIM dot.BorderSizePixel = 0 dot.ZIndex = 21
							local dc = Instance.new("UICorner") dc.CornerRadius = UDim.new(1, 0) dc.Parent = dot dot.Parent = grip
						end
					end

					local dragging = false
					local dragStart, dragPosAbs
					local resizeEdge = nil
					local rsStart, rsSize, rsAbs, rsAspect
					local dragThreshold, pendingDrag, pendingStartPos = 3, false, nil

					local function beginResize(edge, input)
						dragging = false
						resizeEdge = edge
						rsStart = input.Position
						rsSize = root.AbsoluteSize
						rsAbs = root.AbsolutePosition
						rsAspect = rsSize.X / max(rsSize.Y, 1)
					end

					conns[#conns + 1] = header.InputBegan:Connect(function(input)
						if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
							if blockDrag then return end
							pendingDrag = true
							pendingStartPos = input.Position
							dragPosAbs = root.AbsolutePosition
						end
					end)

					for edge, b in pairs(edgeHandles) do
						conns[#conns + 1] = b.InputBegan:Connect(function(input)
							if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then beginResize(edge, input) end
						end)
					end

					conns[#conns + 1] = grip.InputBegan:Connect(function(input)
						if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then beginResize("br", input) end
					end)

					conns[#conns + 1] = UIS.InputChanged:Connect(function(input)
						if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
						if pendingDrag then
							local dx, dy = input.Position.X - pendingStartPos.X, input.Position.Y - pendingStartPos.Y
							if dx * dx + dy * dy > dragThreshold * dragThreshold then dragging = true dragStart = pendingStartPos pendingDrag = false end
						end
						if dragging and dragPosAbs then
							local de = input.Position - dragStart
							local ax, ay = clampToScreen(dragPosAbs.X + de.X, dragPosAbs.Y + de.Y, root.AbsoluteSize.X, root.AbsoluteSize.Y)
							root.Position = UDim2.fromOffset(ax, ay)
						end
						if resizeEdge then
							local de = input.Position - rsStart
							local dx, dy = de.X, de.Y
							local e = resizeEdge
							local dW, dH = 0, 0
							if e:find("r") then dW = dx elseif e:find("l") then dW = -dx end
							if e:find("b") then dH = dy elseif e:find("t") then dH = -dy end
							local isCorner = (e == "tl" or e == "tr" or e == "bl" or e == "br")
							local newW, newH
							if isCorner then
								local mag = max(abs(dW), abs(dH))
								local sign = (dW ~= 0 and dW or dH)
								if sign < 0 then mag = -mag end
								if rsAspect >= 1 then newW = rsSize.X + mag newH = newW / rsAspect else newH = rsSize.Y + mag newW = newH * rsAspect end
							elseif e == "l" or e == "r" then
								newW = rsSize.X + dW newH = newW / rsAspect
							else
								newH = rsSize.Y + dH newW = newH * rsAspect
							end
							if rsAspect >= 1 then newW = max(MIN_SIZE, newW) newH = newW / rsAspect else newH = max(MIN_SIZE, newH) newW = newH * rsAspect end
							local x, y = rsAbs.X, rsAbs.Y
							if e:find("l") then x = rsAbs.X + (rsSize.X - newW) end
							if e:find("t") then y = rsAbs.Y + (rsSize.Y - newH) end
							local ax, ay = clampToScreen(x, y, newW, newH)
							root.Position = UDim2.fromOffset(ax, ay)
							root.Size = UDim2.fromOffset(newW, newH)
						end
					end)

					conns[#conns + 1] = UIS.InputEnded:Connect(function(input)
						if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
							dragging = false
							resizeEdge = nil
							pendingDrag = false
						end
					end)
				end)
				if not ok then
					warn("[Minimap] buildGui failed: " .. tostring(err))
					if gui then pcall(function() gui:Destroy() end) end
					gui, root = nil, nil
					return false
				end
				return true
			end

			refreshTerrain = function(force)
				if not align then return end
				if not force and not terrainDirty then return end
				local gen = buildGen
				parallelScan(gen, "struct", function(_, _, structures, complete)
					if gen ~= buildGen then return end
					if not complete then warn("[Minimap] terrain scan incomplete") return end
					rasterizeIncremental(structures, gen)
				end)
			end

			local function build()
				teardown()
				local gen = buildGen
				parallelScan(gen, "full", function(beds, gs, structures, complete)
					if gen ~= buildGen then return end
					if #beds == 0 then warn("[Minimap] no beds found") return end
					gens = gs
					local teamColors = {}
					local teamCount = 0
					for _, t in ipairs(T:GetTeams()) do
						pcall(function() teamColors[t] = t.TeamColor.Color end)
						teamCount += 1
					end
					teamColorsG = teamColors
					rebuildTeamColorMap()
					assignBedTeams(beds, teamColors)
					local myBed = nil
					bedColorByTeam = {}
					local myTeam = P.LocalPlayer.Team
					for i = 1, #beds do
						local b = beds[i]
						if b.team then bedColorByTeam[b.team] = b.color end
						if myTeam and b.team and b.team == myTeam then myBed = b end
					end
					local minx, maxx, minz, maxz = 1e9, -1e9, 1e9, -1e9
					for i = 1, #beds do
						local p = beds[i].pos
						if p.X < minx then minx = p.X end if p.X > maxx then maxx = p.X end
						if p.Z < minz then minz = p.Z end if p.Z > maxz then maxz = p.Z end
					end
					for i = 1, #gens do
						local p = gens[i].pos
						if p.X < minx then minx = p.X end if p.X > maxx then maxx = p.X end
						if p.Z < minz then minz = p.Z end if p.Z > maxz then maxz = p.Z end
					end
					local cx, cz = (minx + maxx) * 0.5, (minz + maxz) * 0.5
					local theta
					if myBed then
						theta = math.atan2(myBed.pos.X - cx, myBed.pos.Z - cz)
						saveAlign({ job = game.JobId, theta = theta, cx = cx, cz = cz })
					else
						local c = loadAlign()
						if c then theta, cx, cz = c.theta, c.cx, c.cz end
					end
					if not theta then theta = 0 end
					align = { theta = theta, ct = math.cos(theta), st = math.sin(theta), cx = cx, cz = cz, span = 1 }
					local a = align
					local function acc(x, z)
						local dx, dz = x - cx, z - cz
						local ex = max(abs(dx * a.ct - dz * a.st), abs(dx * a.st + dz * a.ct))
						if ex > a.span then a.span = ex end
					end
					for i = 1, #beds do acc(beds[i].pos.X, beds[i].pos.Z) end
					for i = 1, #gens do acc(gens[i].pos.X, gens[i].pos.Z) end
					a.span += 20
					inferGenKindsFallback(gens, teamCount)
					rebuildDropHash()
					for i = 1, #gens do
						local g = gens[i]
						g.stored = tallyAt(g.pos.X, g.pos.Y, g.pos.Z, g.kind)
						g.countdown = getGenCountdown(g)
					end
					if gen ~= buildGen then return end
					if not buildGui() then teardown() return end
					do
						local dot = hudLayer and hudLayer:FindFirstChild("NorthDot")
						if dot then
							local nx, nz = rotDir(0, -1)
							dot.Position = UDim2.fromScale(0.5 + nx * 0.46, 0.5 + nz * 0.46)
						end
					end
					drawGenIcons(true)
					for i = 1, #beds do
						local b = beds[i]
						local sx, sy = toMap(b.pos.X, b.pos.Z)
						local rx, rz = rotDir(b.look.X, b.look.Z)
						local deg = math.deg(math.atan2(rx, -rz))
						bedMarks[#bedMarks + 1] = { part = b.part, body = bedIcon(b.color, sx, sy, deg) }
					end
					updateBeds()
					if complete then rasterizeIncremental(structures, gen) else terrainDirty = true end
					updateDrops(true)

					local dropFolder = workspace:FindFirstChild("ItemDrops")
					if dropFolder then
						local function markDirty() dropDirty = true end
						conns[#conns + 1] = dropFolder.ChildAdded:Connect(markDirty)
						conns[#conns + 1] = dropFolder.ChildRemoved:Connect(markDirty)
					end
					local blocks = workspace:FindFirstChild("Blocks")
					if blocks then
						local queued = false
						local function queue()
							if queued then return end
							queued = true
							task.delay(0.6, function()
								queued = false
								if gen ~= buildGen then return end
								terrainDirty = true
								if show_terrain.Enabled then refreshTerrain(true) end
							end)
						end
						conns[#conns + 1] = blocks.ChildAdded:Connect(queue)
						conns[#conns + 1] = blocks.ChildRemoved:Connect(queue)
					end

					conns[#conns + 1] = P.PlayerRemoving:Connect(function(pl)
						local m = pmark[pl]
						if m then
							pmark[pl] = nil
							pcall(function() m.ball:Destroy() end)
							pcall(function() m.v:Destroy() end)
						end
					end)

					conns[#conns + 1] = RS.Heartbeat:Connect(function()
						if gen ~= buildGen then return end
						if Profiler and Profiler.measure then Profiler:measure("module.Minimap.render", on_render) else on_render() end
					end)

					task.spawn(function()
						local lastSync, genIdx = 0, 1
						while true do
							task.wait(0.5)
							if gen ~= buildGen or not gui or not gui.Parent then break end
							local curSig = computeDropSig()
							if curSig ~= lastDropChangeSig then lastDropChangeSig = curSig dropHashDirty = true dropDirty = true end
							if dropDirty then dropDirty = false dropHashDirty = true pcall(function() rebuildDropHash() updateDrops() end) end
							pcall(updateBeds)
							for pl, m in pairs(pmark) do
								local c = colorFor(pl)
								if m.ball.BackgroundColor3 ~= c then m.ball.BackgroundColor3 = c end
							end
							local now = os.clock()
							if now - lastSync > 2 then
								lastSync = now
								if dropHashDirty then rebuildDropHash() end
								local n = #gens
								for _ = 1, min(5, n) do
									if genIdx > n then genIdx = 1 break end
									local g = gens[genIdx]
									if g then
										local ns = tallyAt(g.pos.X, g.pos.Y, g.pos.Z, g.kind)
										if ns ~= g.stored then g.stored = ns end
										g.countdown = getGenCountdown(g)
									end
									genIdx += 1
								end
								if show_counts.Enabled then updateGenLabels() end
							end
						end
					end)
				end)
			end

			return function(enabled)
				if enabled then build() else teardown() end
			end
		end
	end)()
	return module_minimap
end
