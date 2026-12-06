--!nocheck
-- Extracted module factory. Dependencies are supplied by the repository loader.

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

    local module_minimap = (function()
return function(Advance: any, handle: ModuleHandle): ((enabled: boolean) -> ())?
	local Players = game:GetService("Players")
	local Teams = game:GetService("Teams")
	local RunService = game:GetService("RunService")
	local UserInputService = game:GetService("UserInputService")
	local Profiler = profiler

	local show_players = handle:CreateToggle({
		Name = "Show players",
		Default = true,
		Tooltip = "Team-colored dots + smooth V heading",
	})
	local show_resources = handle:CreateToggle({
		Name = "Show resources",
		Default = true,
		Tooltip = "Generators + stacked drops (xN)",
	})
	local show_beds = handle:CreateToggle({
		Name = "Show beds",
		Default = true,
		Tooltip = "Bed icons per team",
	})
	local show_terrain = handle:CreateToggle({
		Name = "Show terrain",
		Default = true,
		Tooltip = "Top-down structures (applied when toggled)",
	})

	-- state
	local conns: { any } = {}
	local gui: any = nil
	local root: any = nil
	local canvas: any = nil
	local terrainLayer: any = nil
	local bedLayer: any = nil
	local genLayer: any = nil
	local dropLayer: any = nil
	local pmark: { [any]: any } = {}
	local bedMarks: { any } = {}
	local dropFrames: { any } = {}
	local terrainFrames: { any } = {}
	local dropSig = ""
	local gens: { any } = {}
	local align: any = nil
	local teamColorsG: { [any]: any } = {}
	local bedColorByTeam: { [any]: any } = {}
	local gridN = 64
	local cellY: { number } = {}

	local COL_DIA = Color3.fromRGB(90, 190, 255)
	local COL_EME = Color3.fromRGB(60, 220, 120)
	local TERR_A = Color3.fromRGB(30, 32, 38)
	local TERR_B = Color3.fromRGB(45, 48, 56)
	local TERR_C = Color3.fromRGB(60, 64, 74)

	-- align cache (per server): 침대 파괴 후에도 정렬 보존
	local function genvTab(): any
		local ok, g = pcall(function() return (getgenv and getgenv()) end)
		return ok and g or nil
	end
	local function loadAlign(): any
		local G = genvTab()
		if G and type(G.__MM_ALIGN) == "table" and G.__MM_ALIGN.job == game.JobId then
			return G.__MM_ALIGN
		end
		return nil
	end
	local function saveAlign(a: any)
		local G = genvTab()
		if G then pcall(function() G.__MM_ALIGN = a end) end
	end

	local function toMap(x: number, z: number): (number, number)
		local a = align
		local rx, rz = x - a.cx, z - a.cz
		return 0.5 + (rx * a.ct - rz * a.st) / (2 * a.span), 0.5 + (rx * a.st + rz * a.ct) / (2 * a.span)
	end
	local function rotDir(x: number, z: number): (number, number)
		local a = align
		return x * a.ct - z * a.st, x * a.st + z * a.ct
	end

	local function dropKey(x: number, z: number, name: string): (string, number, number)
		for _, g in ipairs(gens) do
			if math.abs(x - g.pos.X) < 12 and math.abs(z - g.pos.Z) < 12 then
				return name .. "|G|" .. math.floor(g.pos.X + 0.5) .. "," .. math.floor(g.pos.Z + 0.5), g.pos.X, g.pos.Z
			end
		end
		return name .. "|" .. math.floor(x / 3 + 0.5) .. "," .. math.floor(z / 3 + 0.5), x, z
	end

	local function colorFor(pl: any): Color3
		return bedColorByTeam[pl.Team] or teamColorsG[pl.Team] or Color3.new(1, 1, 1)
	end

	local function marker(color: Color3, wPx: number, hPx: number?, shape: string?, rotDeg: number?, parent: any?): any
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Size = UDim2.fromOffset(wPx, hPx or wPx)
		f.BackgroundColor3 = color
		f.BorderSizePixel = 0
		if shape == "circle" then
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(1, 0)
			c.Parent = f
		elseif shape == "diamond" then
			f.Rotation = 45
		elseif rotDeg then
			f.Rotation = rotDeg
		end
		f.Parent = parent or canvas
		return f
	end
	local function place(f: any, sx: number, sy: number): any
		f.Position = UDim2.fromScale(sx, sy)
		return f
	end

	-- 플레이어 마크: 팀색 공 + V(부드러운 회전)
	local function ensureMark(pl: any): any
		local m = pmark[pl]
		if m then return m end
		local isMe = pl == Players.LocalPlayer
		local ball = marker(colorFor(pl), isMe and 9 or 7, nil, "circle")
		ball.ZIndex = 5
		local s = Instance.new("UIStroke")
		s.Color = isMe and Color3.new(1, 1, 1) or Color3.new(0, 0, 0)
		s.Thickness = isMe and 1.6 or 1
		s.Parent = ball
		local v = Instance.new("Frame")
		v.AnchorPoint = Vector2.new(0.5, 0.5)
		v.Size = UDim2.fromOffset(14, 14)
		v.BackgroundTransparency = 1
		v.ZIndex = 6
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
		m = { ball = ball, v = v, rot = 0 }
		pmark[pl] = m
		return m
	end

	------------------------------------------------------------------
	-- 지형 래스터: 블록 X/Z 투영 -> 격자 -> 가로 런 병합 프레임
	------------------------------------------------------------------
	local function terrainColor(y: number): Color3
		if y < 40 then return TERR_A elseif y < 52 then return TERR_B end
		return TERR_C
	end

	local function collectStructures(): { any }
		local list = {}
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("BasePart") and d.Transparency < 0.9 then
				local s = d.Size
				local p = d.Position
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
		end
		return list
	end

	local function rasterize()
		table.clear(cellY)
		if not align then return end
		local a = align
		local cs = (2 * a.span) / gridN
		for _, part in ipairs(collectStructures()) do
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
	end

	local function drawTerrain()
		for _, f in ipairs(terrainFrames) do pcall(function() f:Destroy() end) end
		terrainFrames = {}
		if not show_terrain.Enabled or not terrainLayer or not align then return end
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
					f.Parent = terrainLayer
					terrainFrames[#terrainFrames + 1] = f
				else
					c += 1
				end
			end
		end
	end
	local function updateDrops(force: boolean?)
		if not dropLayer then return end
		for _, f in ipairs(dropFrames) do pcall(function() f:Destroy() end) end
		dropFrames = {}
		if not show_resources.Enabled then dropSig = "" return end
		local folder = workspace:FindFirstChild("ItemDrops")
		if not folder then return end
		local groups, order, sig = {}, {}, {}
		for _, d in ipairs(folder:GetChildren()) do
			if d:IsA("BasePart") and d.Position.Y < 50000 and (d.Name == "diamond" or d.Name == "emerald") then
				local key, gx, gz = dropKey(d.Position.X, d.Position.Z, d.Name)
				if not groups[key] then
					groups[key] = { name = d.Name, x = gx, z = gz, n = 0 }
					order[#order + 1] = groups[key]
				end
				groups[key].n += 1
			end
		end
		for _, gr in ipairs(order) do
			sig[#sig + 1] = gr.name .. gr.n .. "@" .. math.floor(gr.x) .. "," .. math.floor(gr.z)
		end
		table.sort(sig)
		local ns = table.concat(sig, ";")
		if not force and ns == dropSig then return end
		dropSig = ns
		for _, gr in ipairs(order) do
			local sx, sy = toMap(gr.x, gr.z)
			dropFrames[#dropFrames + 1] = place(marker(gr.name == "diamond" and COL_DIA or COL_EME, 5, 5, "diamond", nil, dropLayer), sx, sy)
			if gr.n >= 2 then
				local t = Instance.new("TextLabel")
				t.AnchorPoint = Vector2.new(0.5, 0.5)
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
		for _, bm in ipairs(bedMarks) do
			local alive = bm.part:IsDescendantOf(workspace)
			bm.body.Visible = alive and show_beds.Enabled
		end
	end

	local function genIcon(color: Color3, sx: number, sy: number)
		local outer = Instance.new("Frame")
		outer.AnchorPoint = Vector2.new(0.5, 0.5)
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
		inner.AnchorPoint = Vector2.new(0.5, 0.5)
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

	local function bedIcon(color: Color3, sx: number, sy: number, deg: number): any
		local body = Instance.new("Frame")
		body.AnchorPoint = Vector2.new(0.5, 0.5)
		body.Size = UDim2.fromOffset(15, 20)
		body.Position = UDim2.fromScale(sx, sy)
		body.BackgroundColor3 = color
		body.Rotation = deg
		body.BorderSizePixel = 0
		body.ZIndex = 2
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 4)
		corner.Parent = body
		local st = Instance.new("UIStroke")
		st.Color = Color3.new(1, 1, 1)
		st.Transparency = 0.45
		st.Thickness = 1.4
		st.Parent = body
		local pillow = Instance.new("Frame")
		pillow.AnchorPoint = Vector2.new(0.5, 0.5)
		pillow.Size = UDim2.new(0.72, 0, 0.22, 0)
		pillow.Position = UDim2.fromScale(0.5, 0.2)
		pillow.BackgroundColor3 = color:Lerp(Color3.new(1, 1, 1), 0.45)
		pillow.BorderSizePixel = 0
		local pc = Instance.new("UICorner")
		pc.CornerRadius = UDim.new(0, 2)
		pc.Parent = pillow
		pillow.Parent = body
		body.Parent = bedLayer
		return body
	end

	local function teardown()
		for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
		table.clear(conns)
		if gui then pcall(function() gui:Destroy() end) end
		gui, root, canvas = nil, nil, nil
		terrainLayer, bedLayer, genLayer, dropLayer = nil, nil, nil, nil
		table.clear(pmark)
		table.clear(bedMarks)
		table.clear(dropFrames)
		table.clear(terrainFrames)
		table.clear(cellY)
		pmark, bedMarks, dropFrames, terrainFrames = {}, {}, {}, {}
		dropSig = ""
	end

	local function scanWorld(): ({ any }, { any })
		local beds, gs = {}, {}
		for _, d in ipairs(workspace:GetDescendants()) do
			if d:IsA("BasePart") and d.Name == "Bed" and d.Parent and d.Parent.Name == "bed" then
				beds[#beds + 1] = { part = d, pos = d.Position, color = d.Color, look = d.CFrame.LookVector }
			end
		end
		for _, d in ipairs(workspace:GetChildren()) do
			if d:IsA("BasePart") and d.Name == "GeneratorAdornee" then
				gs[#gs + 1] = { pos = d.Position, kind = "?" }
			end
		end
		return beds, gs
	end

	local function on_render()
		if not root or not root.Parent or not align then return end
		local abs = math.max(root.AbsoluteSize.X, 1)
		local off = 9 / abs
		for _, pl in ipairs(Players:GetPlayers()) do
			local m = pmark[pl]
			local hrp = nil
			if show_players.Enabled and pl.Team and pl.Team.Name ~= "Spectators" and pl.Character then
				hrp = pl.Character:FindFirstChild("HumanoidRootPart")
			end
			if hrp then
				m = ensureMark(pl)
				local sx, sy = toMap(hrp.Position.X, hrp.Position.Z)
				m.ball.Position = UDim2.fromScale(sx, sy)
				m.ball.Visible = true
				local v = hrp.AssemblyLinearVelocity
				local vx, vz = v.X, v.Z
				if vx * vx + vz * vz < 4 then
					local lv = hrp.CFrame.LookVector
					vx, vz = lv.X, lv.Z
				end
				local fx, fz = rotDir(vx, vz)
				local target = math.deg(math.atan2(fx, -fz))
				local d = ((target - m.rot + 540) % 360) - 180
				m.rot = m.rot + d * 0.35
				m.v.Position = UDim2.fromScale(sx + fx * off, sy + fz * off)
				m.v.Rotation = m.rot
				m.v.Visible = true
			elseif m then
				m.ball.Visible = false
				m.v.Visible = false
			end
		end
	end

	local function build()
		teardown()
		local beds, gs = scanWorld()
		if #beds == 0 then
			warn("[Minimap] no beds found - join a match first")
			return
		end
		gens = gs
		local drops = {}
		local folder = workspace:FindFirstChild("ItemDrops")
		if folder then
			for _, d in ipairs(folder:GetChildren()) do
				if d:IsA("BasePart") and d.Position.Y < 50000 then
					drops[#drops + 1] = { name = d.Name, x = d.Position.X, z = d.Position.Z }
				end
			end
		end
		local teamColors = {}
		for _, t in ipairs(Teams:GetTeams()) do
			pcall(function() teamColors[t] = t.TeamColor.Color end)
		end
		teamColorsG = teamColors
		local myBed = nil
		for _, b in ipairs(beds) do
			b.team, b.best = nil, 1e9
			for t, c in pairs(teamColors) do
				local dc = (c.R - b.color.R) ^ 2 + (c.G - b.color.G) ^ 2 + (c.B - b.color.B) ^ 2
				if dc < b.best then b.best, b.team = dc, t end
			end
			if b.team == Players.LocalPlayer.Team then myBed = b end
		end
		bedColorByTeam = {}
		for _, b in ipairs(beds) do
			if b.team then bedColorByTeam[b.team] = b.color end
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
				warn("[Minimap] cannot find our bed - north-up mode (toggle once at match start to lock)")
			end
		end
		align = { theta = theta, ct = math.cos(theta), st = math.sin(theta), cx = cx, cz = cz, span = 1 }
		local a = align
		local function acc(x: number, z: number)
			local rx, rz = x - cx, z - cz
			local ex = math.max(math.abs(rx * a.ct - rz * a.st), math.abs(rx * a.st + rz * a.ct))
			if ex > a.span then a.span = ex end
		end
		for _, b in ipairs(beds) do acc(b.pos.X, b.pos.Z) end
		for _, g in ipairs(gens) do acc(g.pos.X, g.pos.Z) end
		for _, d in ipairs(drops) do acc(d.x, d.z) end
		a.span += 20
		for _, g in ipairs(gens) do
			local cnt = {}
			for _, dr in ipairs(drops) do
				if math.abs(dr.x - g.pos.X) < 12 and math.abs(dr.z - g.pos.Z) < 12 then
					cnt[dr.name] = (cnt[dr.name] or 0) + 1
				end
			end
			local best, bn = nil, 0
			for k, n in pairs(cnt) do
				if n > bn then best, bn = k, n end
			end
			g.kind = best or "?"
		end
		if #gens == 12 then
			local all = {}
			for i, g in ipairs(gens) do
				local dx, dz = g.pos.X - cx, g.pos.Z - cz
				all[i] = { g = g, d = dx * dx + dz * dz }
			end
			table.sort(all, function(x, y) return x.d < y.d end)
			for i, e in ipairs(all) do
				if e.g.kind == "?" then
					e.g.kind = (i <= 4 and "emerald") or (i <= 8 and "diamond") or "iron"
				end
			end
		end
		local pg = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if not pg then return end
		gui = Instance.new("ScreenGui")
		gui.Name = "VapeMinimap"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 50
		gui.Parent = pg
		root = Instance.new("Frame")
		root.Size = UDim2.fromOffset(260, 260)
		root.Position = UDim2.new(0.72, 0, 0.12, 0)
		root.BackgroundColor3 = Color3.new(0, 0, 0)
		root.BackgroundTransparency = 0.15
		root.BorderSizePixel = 0
		root.Active = true
		root.Parent = gui
		local rc = Instance.new("UICorner")
		rc.CornerRadius = UDim.new(0, 12)
		rc.Parent = root
		local rs = Instance.new("UIStroke")
		rs.Color = Color3.fromRGB(200, 90, 255)
		rs.Thickness = 2
		rs.Transparency = 0.25
		rs.Parent = root
		canvas = Instance.new("Frame")
		canvas.Size = UDim2.fromScale(1, 1)
		canvas.BackgroundTransparency = 1
		canvas.ClipsDescendants = true
		canvas.Parent = root
		terrainLayer = Instance.new("Frame")
		terrainLayer.Size = UDim2.fromScale(1, 1)
		terrainLayer.BackgroundTransparency = 1
		terrainLayer.ZIndex = 1
		terrainLayer.Parent = canvas
		bedLayer = Instance.new("Frame")
		bedLayer.Size = UDim2.fromScale(1, 1)
		bedLayer.BackgroundTransparency = 1
		bedLayer.ZIndex = 2
		bedLayer.Parent = canvas
		genLayer = Instance.new("Frame")
		genLayer.Size = UDim2.fromScale(1, 1)
		genLayer.BackgroundTransparency = 1
		genLayer.ZIndex = 3
		genLayer.Parent = canvas
		dropLayer = Instance.new("Frame")
		dropLayer.Size = UDim2.fromScale(1, 1)
		dropLayer.BackgroundTransparency = 1
		dropLayer.ZIndex = 4
		dropLayer.Parent = canvas
		rasterize()
		drawTerrain()
		for _, g in ipairs(gens) do
			local sx, sy = toMap(g.pos.X, g.pos.Z)
			if g.kind == "diamond" then
				genIcon(COL_DIA, sx, sy)
			elseif g.kind == "emerald" then
				genIcon(COL_EME, sx, sy)
			elseif g.kind == "iron" then
				local dot = marker(Color3.fromRGB(235, 235, 235), 5, nil, "circle", nil, genLayer)
				place(dot, sx, sy)
			else
				local dot = marker(Color3.fromRGB(150, 150, 150), 8, nil, "diamond", nil, genLayer)
				place(dot, sx, sy)
			end
		end
		for _, b in ipairs(beds) do
			local sx, sy = toMap(b.pos.X, b.pos.Z)
			local rx, rz = rotDir(b.look.X, b.look.Z)
			local deg = math.deg(math.atan2(rx, -rz))
			bedMarks[#bedMarks + 1] = { part = b.part, body = bedIcon(b.color, sx, sy, deg) }
		end
		updateDrops(true)
		updateBeds()
		local grip = Instance.new("TextButton")
		grip.Size = UDim2.fromOffset(16, 16)
		grip.Position = UDim2.new(1, -18, 1, -18)
		grip.BackgroundColor3 = Color3.fromRGB(160, 160, 170)
		grip.BackgroundTransparency = 0.45
		grip.BorderSizePixel = 0
		grip.Text = ""
		grip.AutoButtonColor = false
		grip.Parent = root
		local gc = Instance.new("UICorner")
		gc.CornerRadius = UDim.new(0, 4)
		gc.Parent = grip
		local drag, dragStart, startPos = false, nil, nil
		local resize, rsStart, rsSize = false, nil, 0
		conns[#conns + 1] = root.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				drag, dragStart, startPos = true, input.Position, root.Position
			end
		end)
		conns[#conns + 1] = grip.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				resize, rsStart, rsSize = true, input.Position, root.AbsoluteSize.X
			end
		end)
		conns[#conns + 1] = UserInputService.InputChanged:Connect(function(input)
			if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
			if drag then
				local de = input.Position - dragStart
				root.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + de.X, startPos.Y.Scale, startPos.Y.Offset + de.Y)
			end
			if resize then
				local de = input.Position - rsStart
				local sz = math.clamp(rsSize + math.max(de.X, de.Y), 140, 420)
				root.Size = UDim2.fromOffset(sz, sz)
			end
		end)
		conns[#conns + 1] = UserInputService.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				drag, resize = false, false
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
		local qTerrain = false
		local function queueTerrain()
			if qTerrain then return end
			qTerrain = true
			task.delay(0.6, function()
				qTerrain = false
				if not terrainLayer or not root or not root.Parent then return end
				pcall(function()
					rasterize()
					drawTerrain()
				end)
			end)
		end
		local blocks = workspace:FindFirstChild("Blocks")
		if blocks then
			conns[#conns + 1] = blocks.ChildAdded:Connect(queueTerrain)
			conns[#conns + 1] = blocks.ChildRemoved:Connect(queueTerrain)
		end
		if Profiler and Profiler.measure then
			conns[#conns + 1] = RunService.Heartbeat:Connect(function()
				Profiler:measure("module.Minimap.render", on_render)
			end)
		else
			conns[#conns + 1] = RunService.Heartbeat:Connect(on_render)
		end
		task.spawn(function()
			local blocksCount = blocks and #blocks:GetChildren() or -1
			while gui and gui.Parent do
				task.wait(1)
				pcall(updateBeds)
				pcall(updateDrops)
				for pl, m in pairs(pmark) do
					pcall(function() m.ball.BackgroundColor3 = colorFor(pl) end)
				end
				pcall(function()
					local b = workspace:FindFirstChild("Blocks")
					if b then
						local n = #b:GetChildren()
						if n ~= blocksCount then
							blocksCount = n
							queueTerrain()
						end
					end
				end)
			end
		end)
	end

	return function(enabled: boolean)
		if enabled then
			build()
		else
			teardown()
		end
	end
end
    end)()
    return module_minimap
end
