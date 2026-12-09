		-- ===== 팀/침대 실측 =====
		local MATTRESS = {
			["74,181,242"] = "Blue", ["242,143,41"] = "Orange",
			["255,84,255"] = "Pink", ["255,255,84"] = "Yellow",
		}
		local function bedTeam(bedPart)
			local c = bedPart.Color
			return MATTRESS[math.floor(c.R * 255 + 0.5) .. "," .. math.floor(c.G * 255 + 0.5) .. "," .. math.floor(c.B * 255 + 0.5)]
		end
		local function enemyBeds()
			local out = {}
			local mine = LP.Team and LP.Team.Name or ""
			for _, m in ipairs(W:GetChildren()) do
				if m.Name == "bed" then
					for _, d in ipairs(m:GetDescendants()) do
						if d:IsA("BasePart") and d.Name == "Bed" then
							local t = bedTeam(d)
							if t and t ~= mine then table.insert(out, { part = d, team = t, pos = d.Position }) end
							break
						end
					end
				end
			end
			return out
		end
		local function findBlocksFolder()
			if S.blockFolder and S.blockFolder.Parent then return S.blockFolder end
			S.blockFolder = nil
			local worlds = getSeg(W, "Map.Worlds")
			if worlds then
				local best
				for _, w in ipairs(worlds:GetChildren()) do
					local b = w:FindFirstChild("Blocks")
					if b and (not best or #b:GetChildren() > #best:GetChildren()) then best = b end
				end
				S.blockFolder = best
			end
			if not S.blockFolder then
				for _, d in ipairs(W:GetDescendants()) do
					if d:IsA("Folder") and d.Name == "Blocks" then S.blockFolder = d break end
				end
			end
			return S.blockFolder
		end

		-- ===== 방어 셀 스캔 =====
		local H4 = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }
		local UP = Vector3.new(0, 1, 0)
		local function cellsNear(pos, R, dy, onlyPlaced)
			local out = {}
			local bf = findBlocksFolder()
			if not bf then return out end
			for _, b in ipairs(bf:GetChildren()) do
				if b:IsA("BasePart") then
					local dx, dz = b.Position.X - pos.X, b.Position.Z - pos.Z
					if dx * dx + dz * dz <= R * R and math.abs(b.Position.Y - pos.Y) <= (dy or 15) then
						if (not onlyPlaced) or (b:GetAttribute("PlacedByUserId") or 0) ~= 0 then
							out[key(cellOf(b.Position))] = b
						end
					end
				end
			end
			return out
		end

		-- ===== 지점 선정: 바닥 있는 설치블록 D = 포켓 후보 =====
		local function pickSpot(bedPos)
			local cells = cellsNear(bedPos, 16, 15, true)
			local bedCell = cellOf(bedPos)
			local best
			for _, part in pairs(cells) do
				local D = cellOf(part.Position)
				local dv = D - bedCell
				local dist = Vector3.new(dv.X, 0, dv.Z).Magnitude
				if dist <= 9 then
					local floor = cells[key(D - UP)]
					if floor then
						local head = cells[key(D + UP)]
						local cost = 1 + (head and 1 or 0)
						for _, d in ipairs(H4) do
							if not cells[key(D + d)] then cost += 1 end
							if not cells[key(D + d + UP)] then cost += 1 end
						end
						if not cells[key(D + UP * 2)] then cost += 1 end
						if cost <= 7 then
							local score = cost + dist * 2
							if (not best) or score < best.score then
								best = { cell = D, entry = part, head = head, dist = dist, score = score, bedPos = bedPos }
							end
						end
					end
				end
			end
			return best
		end

		-- ===== 하이라이트 =====
		local function clearFx()
			if S.highlight then pcall(function() S.highlight:Destroy() end) S.highlight = nil end
			if S.spotTag then pcall(function() S.spotTag:Destroy() end) S.spotTag = nil end
		end
		local function setHighlight(spot)
			clearFx()
			if not (spot and spot.entry and spot.entry.Parent and S.opt.hl) then return end
			pcall(function()
				local h = Instance.new("Highlight")
				h.Adornee = spot.entry
				h.FillColor = Color3.fromRGB(255, 70, 70)
				h.OutlineColor = Color3.fromRGB(255, 220, 80)
				h.FillTransparency = 0.55
				h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				h.Parent = spot.entry
				S.highlight = h
				local bb = Instance.new("BillboardGui")
				bb.Size = UDim2.new(0, 90, 0, 22)
				bb.StudsOffset = Vector3.new(0, 4, 0)
				bb.AlwaysOnTop = true
				bb.Parent = spot.entry
				local t = Instance.new("TextLabel")
				t.Size = UDim2.new(1, 0, 1, 0)
				t.BackgroundTransparency = 1
				t.Text = "BLOCK-IN"
				t.TextColor3 = Color3.fromRGB(255, 220, 80)
				t.TextStrokeTransparency = 0.4
				t.TextScaled = true
				t.Font = Enum.Font.GothamBold
				t.Parent = bb
				S.spotTag = bb
			end)
		end

		-- ===== 툴 판정(칼 차단 + 타입별 자동장착) =====
		local function swordInHand()
			return handName():find("sword") ~= nil
		end
		local TOOL_PAT = { shears = { "shears" }, axe = { "_axe" }, pick = { "pickaxe" } }
		local function toolKindFor(blockName)
			local ln = (blockName or ""):lower()
			if ln:find("wool") or ln:find("cotton") then return "shears" end
			if ln:find("wood") or ln:find("log") or ln:find("plank") or ln:find("barrel") or ln:find("bookshelf") then return "axe" end
			return "pick"
		end
		local function equipFor(blockName)
			if not S.opt.atool then return true end
			return equip(TOOL_PAT[toolKindFor(blockName)])
		end

		-- ===== 감싸기 (막는 방향 보며 배치) =====
		local function blockExists(cell, occ)
			local p = occ[key(cell)]
			return p ~= nil and p.Parent ~= nil
		end
		local function enclose(c, occ)
			for _, d in ipairs(H4) do
				for hh = 0, 1 do
					local wc = c + d + UP * hh
					if not blockExists(wc, occ) then
						face(d)
						if not placeCell(wc, bestBlockName()) then return false end
						occ[key(wc)] = true
					end
				end
			end
			local ceil = c + UP * 2
			if not blockExists(ceil, occ) then
				if not placeCell(ceil, bestBlockName()) then return false end
				occ[key(ceil)] = true
			end
			return true
		end

		-- ===== 침대 타격(리모트 런타임 탐색 + 폴백) =====
		local BedRemotes = { done = false, list = {}, sword = nil }
		local function scanBedRemotes()
			if BedRemotes.done then return end
			BedRemotes.done = true
			local roots = { getSeg(RS, "rbxts_include.node_modules.@rbxts.net.out._NetManaged"), beNet }
			for _, root in ipairs(roots) do
				if root then
					for _, c in ipairs(root:GetChildren()) do
						local ln = c.Name:lower()
						if ln:find("bed") and (ln:find("damage") or ln:find("break") or ln:find("destroy") or ln:find("hit")) then
							table.insert(BedRemotes.list, c)
						elseif ln == "swordhit" then
							BedRemotes.sword = c
						end
					end
				end
			end
		end
		local function finishBed(spot)
			scanBedRemotes()
			local bed = spot.bed and spot.bed.part
			if not (bed and bed.Parent) then return end
			S.phase = "FINISH"
			local h = hrp()
			if h then face(cellOf(bed.Position) - cellOf(h.Position)) end
			for _, r in ipairs(BedRemotes.list) do
				if not bed.Parent then break end
				if r:IsA("RemoteEvent") then
					pcall(function() r:FireServer(bed) end)
					task.wait(0.25)
					if not bed.Parent then break end
					pcall(function() r:FireServer({ bed = bed }) end)
					task.wait(0.25)
				elseif r:IsA("RemoteFunction") then
					pcall(function() r:InvokeServer(bed) end)
					task.wait(0.25)
					if not bed.Parent then break end
					pcall(function() r:InvokeServer({ bed = bed }) end)
					task.wait(0.25)
				end
			end
			if bed.Parent and BedRemotes.sword then
				for _ = 1, 10 do
					if not bed.Parent then break end
					pcall(function() BedRemotes.sword:FireServer(bed) end)
					task.wait(0.15)
				end
			end
			if bed.Parent then
				say("침대 타격 미확정 — 보호판/시그니처 확인 필요(근접 유지)")
			else
				say("★ 침대 파괴 완료 [" .. tostring(spot.bed and spot.bed.team or "?") .. "]")
				S.phase = "DONE"
			end
		end

		-- ===== 터널: 침대 방향 파기→전진→뒤 최강블록 메우기 =====
		local function tunnelToBed(spot, occ)
			local bedCell = cellOf(spot.bedPos)
			local cur = spot.cell
			for _ = 1, 14 do
				if swordInHand() then say("칼 감지 — 중단") S.phase = "SPOT" return end
				local to = bedCell - cur
				local hz = Vector3.new(to.X, 0, to.Z)
				if hz.Magnitude <= 1.01 then break end
				local dir
				if math.abs(to.X) >= math.abs(to.Z) and math.abs(to.X) > 0.01 then
					dir = Vector3.new(math.sign(to.X), 0, 0)
				elseif math.abs(to.Z) > 0.01 then
					dir = Vector3.new(0, 0, math.sign(to.Z))
				end
				if not dir then break end
				local nxt = cur + dir
				for hh = 0, 1 do
					local tc = nxt + UP * hh
					local p = occ[key(tc)]
					if p and p.Parent then
						if p:GetAttribute("NoBreak") == true then say("NoBreak 블록 막힘 — 중단") S.phase = "SPOT" return end
						face(dir)
						if not equipFor(p.Name) then say("캘 툴 없음 — 중단") S.phase = "SPOT" return end
						if not breakUntilGone(p) then say("터널 파괴 실패 — 중단") S.phase = "SPOT" return end
						occ[key(tc)] = nil
					end
				end
				if S.opt.fill then
					local back = cur - dir
					for hh = 0, 1 do
						local bc = back + UP * hh
						if not blockExists(bc, occ) then
							face(-dir)
							if placeCell(bc, bestBlockName()) then occ[key(bc)] = true end
						end
					end
				end
				jumpTo(cellWorld(nxt) + Vector3.new(0, 1.5, 0), dir)
				cur = nxt
				task.wait(0.04)
			end
			if S.opt.finish then finishBed(spot) end
		end

		-- ===== 블럭인 실행 =====
		local function runBlockIn(spot)
			if S.busy or not spot then return end
			S.busy = true
			S.phase = "ACTIVE"
			clearFx()
			pcall(function()
				local occ = cellsNear(spot.bedPos, 24, 20, false)
				local entry = spot.entry
				if not (entry and entry.Parent) then S.phase = "SPOT" return end
				if swordInHand() then say("칼 들음 — 대기") S.phase = "SPOT" return end
				if not equipFor(entry.Name) then say("캘 툴 없음 — 중단") S.phase = "SPOT" return end
				face(cellOf(spot.bedPos) - cellOf(entry.Position))
				if not breakUntilGone(entry) then say("진입 파괴 실패") S.phase = "SPOT" return end
				occ[key(spot.cell)] = nil
				if spot.head and spot.head.Parent then
					if not breakUntilGone(spot.head) then say("상부 파괴 실패") S.phase = "SPOT" return end
					occ[key(spot.cell + UP)] = nil
				end
				local outDir = spot.cell - cellOf(spot.bedPos)
				outDir = Vector3.new(outDir.X, 0, outDir.Z)
				outDir = (outDir.Magnitude > 0.01) and outDir.Unit or Vector3.new(0, 0, 1)
				jumpTo(cellWorld(spot.cell) + Vector3.new(0, 1.5, 0), -outDir)
				task.wait(0.05)
				if S.opt.fill then
					if not enclose(spot.cell, occ) then say("감싸기 일부 실패 — 계속") end
				end
				tunnelToBed(spot, occ)
			end)
			S.busy = false
			if S.phase ~= "DONE" then S.phase = "SPOT" end
		end

		-- ===== 메인 루프 (스캔 1s + 근접 트리거 매 프레임) =====
		local acc, lastScan = 0, 0
		local function tick(dt)
			if not S.enabled then return end
			lastScan += dt
			if lastScan >= 1 then
				lastScan = 0
				findBlocksFolder()
				local best
				for _, b in ipairs(enemyBeds()) do
					local sp = pickSpot(b.pos)
					if sp then
						sp.bed = b
						if (not best) or sp.score < best.score then best = sp end
					end
				end
				S.spot = best
				if best and not swordInHand() then
					S.phase = "SPOT"
					setHighlight(best)
				else
					S.phase = swordInHand() and "HOLD" or "SCAN"
					clearFx()
				end
			end
			if (not S.busy) and S.phase == "SPOT" and S.spot then
				local h = hrp()
				if h and (h.Position - cellWorld(S.spot.cell)).Magnitude < 7 then
					task.spawn(runBlockIn, S.spot)
				end
			end
		end

		-- ===== 팩토리 =====
		return function(Advance: any, handle: ModuleHandle)
			local tgl = {}
			local defs = {
				{ "Auto Block-In", "master", true },
				{ "Spot Highlight", "hl", true },
				{ "Block Fill", "fill", true },
				{ "Auto Finish Bed", "finish", true },
				{ "Auto Tool", "atool", true },
			}
			for _, d in ipairs(defs) do
				tgl[d[2]] = handle:CreateToggle(d[1], { Default = d[3] })
			end
			local function val(t)
				local ok, v = pcall(function() return t.Enabled end)
				if ok and v ~= nil then return v end
				local ok2, v2 = pcall(function() return t.Value end)
				if ok2 then return v2 end
				return false
			end
			local hb
			local function build()
				S.enabled = true
				S.phase = "SCAN"
				findBlocksFolder()
				scanBedRemotes()
				hb = RunService.Heartbeat:Connect(function(dt)
					S.opt.master = val(tgl.master)
					S.opt.hl = val(tgl.hl)
					S.opt.fill = val(tgl.fill)
					S.opt.finish = val(tgl.finish)
					S.opt.atool = val(tgl.atool)
					tick(dt)
				end)
				say("오토블럭인 ON — 침방 분석 시작")
			end
			local function teardown()
				S.enabled = false
				S.busy = false
				S.spot = nil
				S.phase = "IDLE"
				clearFx()
				if hb then hb:Disconnect() hb = nil end
				say("오토블럭인 OFF")
			end
			return function(enabled)
				if enabled then build() else teardown() end
			end
		end
	end)()
	return module_autoblockin
end
		-- ===== 팀/침대 실측 =====
		local MATTRESS = {
			["74,181,242"] = "Blue", ["242,143,41"] = "Orange",
			["255,84,255"] = "Pink", ["255,255,84"] = "Yellow",
		}
		local function bedTeam(bedPart)
			local c = bedPart.Color
			return MATTRESS[math.floor(c.R * 255 + 0.5) .. "," .. math.floor(c.G * 255 + 0.5) .. "," .. math.floor(c.B * 255 + 0.5)]
		end
		local function enemyBeds()
			local out = {}
			local mine = LP.Team and LP.Team.Name or ""
			for _, m in ipairs(W:GetChildren()) do
				if m.Name == "bed" then
					for _, d in ipairs(m:GetDescendants()) do
						if d:IsA("BasePart") and d.Name == "Bed" then
							local t = bedTeam(d)
							if t and t ~= mine then table.insert(out, { part = d, team = t, pos = d.Position }) end
							break
						end
					end
				end
			end
			return out
		end
		local function findBlocksFolder()
			if S.blockFolder and S.blockFolder.Parent then return S.blockFolder end
			S.blockFolder = nil
			local worlds = getSeg(W, "Map.Worlds")
			if worlds then
				local best
				for _, w in ipairs(worlds:GetChildren()) do
					local b = w:FindFirstChild("Blocks")
					if b and (not best or #b:GetChildren() > #best:GetChildren()) then best = b end
				end
				S.blockFolder = best
			end
			if not S.blockFolder then
				for _, d in ipairs(W:GetDescendants()) do
					if d:IsA("Folder") and d.Name == "Blocks" then S.blockFolder = d break end
				end
			end
			return S.blockFolder
		end

		-- ===== 방어 셀 스캔 =====
		local H4 = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }
		local UP = Vector3.new(0, 1, 0)
		local function cellsNear(pos, R, dy, onlyPlaced)
			local out = {}
			local bf = findBlocksFolder()
			if not bf then return out end
			for _, b in ipairs(bf:GetChildren()) do
				if b:IsA("BasePart") then
					local dx, dz = b.Position.X - pos.X, b.Position.Z - pos.Z
					if dx * dx + dz * dz <= R * R and math.abs(b.Position.Y - pos.Y) <= (dy or 15) then
						if (not onlyPlaced) or (b:GetAttribute("PlacedByUserId") or 0) ~= 0 then
							out[key(cellOf(b.Position))] = b
						end
					end
				end
			end
			return out
		end

		-- ===== 지점 선정: 바닥 있는 설치블록 D = 포켓 후보 =====
		local function pickSpot(bedPos)
			local cells = cellsNear(bedPos, 16, 15, true)
			local bedCell = cellOf(bedPos)
			local best
			for _, part in pairs(cells) do
				local D = cellOf(part.Position)
				local dv = D - bedCell
				local dist = Vector3.new(dv.X, 0, dv.Z).Magnitude
				if dist <= 9 then
					local floor = cells[key(D - UP)]
					if floor then
						local head = cells[key(D + UP)]
						local cost = 1 + (head and 1 or 0)
						for _, d in ipairs(H4) do
							if not cells[key(D + d)] then cost += 1 end
							if not cells[key(D + d + UP)] then cost += 1 end
						end
						if not cells[key(D + UP * 2)] then cost += 1 end
						if cost <= 7 then
							local score = cost + dist * 2
							if (not best) or score < best.score then
								best = { cell = D, entry = part, head = head, dist = dist, score = score, bedPos = bedPos }
							end
						end
					end
				end
			end
			return best
		end

		-- ===== 하이라이트 =====
		local function clearFx()
			if S.highlight then pcall(function() S.highlight:Destroy() end) S.highlight = nil end
			if S.spotTag then pcall(function() S.spotTag:Destroy() end) S.spotTag = nil end
		end
		local function setHighlight(spot)
			clearFx()
			if not (spot and spot.entry and spot.entry.Parent and S.opt.hl) then return end
			pcall(function()
				local h = Instance.new("Highlight")
				h.Adornee = spot.entry
				h.FillColor = Color3.fromRGB(255, 70, 70)
				h.OutlineColor = Color3.fromRGB(255, 220, 80)
				h.FillTransparency = 0.55
				h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				h.Parent = spot.entry
				S.highlight = h
				local bb = Instance.new("BillboardGui")
				bb.Size = UDim2.new(0, 90, 0, 22)
				bb.StudsOffset = Vector3.new(0, 4, 0)
				bb.AlwaysOnTop = true
				bb.Parent = spot.entry
				local t = Instance.new("TextLabel")
				t.Size = UDim2.new(1, 0, 1, 0)
				t.BackgroundTransparency = 1
				t.Text = "BLOCK-IN"
				t.TextColor3 = Color3.fromRGB(255, 220, 80)
				t.TextStrokeTransparency = 0.4
				t.TextScaled = true
				t.Font = Enum.Font.GothamBold
				t.Parent = bb
				S.spotTag = bb
			end)
		end

		-- ===== 툴 판정(칼 차단 + 타입별 자동장착) =====
		local function swordInHand()
			return handName():find("sword") ~= nil
		end
		local TOOL_PAT = { shears = { "shears" }, axe = { "_axe" }, pick = { "pickaxe" } }
		local function toolKindFor(blockName)
			local ln = (blockName or ""):lower()
			if ln:find("wool") or ln:find("cotton") then return "shears" end
			if ln:find("wood") or ln:find("log") or ln:find("plank") or ln:find("barrel") or ln:find("bookshelf") then return "axe" end
			return "pick"
		end
		local function equipFor(blockName)
			if not S.opt.atool then return true end
			return equip(TOOL_PAT[toolKindFor(blockName)])
		end

		-- ===== 감싸기 (막는 방향 보며 배치) =====
		local function blockExists(cell, occ)
			local p = occ[key(cell)]
			return p ~= nil and p.Parent ~= nil
		end
		local function enclose(c, occ)
			for _, d in ipairs(H4) do
				for hh = 0, 1 do
					local wc = c + d + UP * hh
					if not blockExists(wc, occ) then
						face(d)
						if not placeCell(wc, bestBlockName()) then return false end
						occ[key(wc)] = true
					end
				end
			end
			local ceil = c + UP * 2
			if not blockExists(ceil, occ) then
				if not placeCell(ceil, bestBlockName()) then return false end
				occ[key(ceil)] = true
			end
			return true
		end

		-- ===== 침대 타격(리모트 런타임 탐색 + 폴백) =====
		local BedRemotes = { done = false, list = {}, sword = nil }
		local function scanBedRemotes()
			if BedRemotes.done then return end
			BedRemotes.done = true
			local roots = { getSeg(RS, "rbxts_include.node_modules.@rbxts.net.out._NetManaged"), beNet }
			for _, root in ipairs(roots) do
				if root then
					for _, c in ipairs(root:GetChildren()) do
						local ln = c.Name:lower()
						if ln:find("bed") and (ln:find("damage") or ln:find("break") or ln:find("destroy") or ln:find("hit")) then
							table.insert(BedRemotes.list, c)
						elseif ln == "swordhit" then
							BedRemotes.sword = c
						end
					end
				end
			end
		end
		local function finishBed(spot)
			scanBedRemotes()
			local bed = spot.bed and spot.bed.part
			if not (bed and bed.Parent) then return end
			S.phase = "FINISH"
			local h = hrp()
			if h then face(cellOf(bed.Position) - cellOf(h.Position)) end
			for _, r in ipairs(BedRemotes.list) do
				if not bed.Parent then break end
				if r:IsA("RemoteEvent") then
					pcall(function() r:FireServer(bed) end)
					task.wait(0.25)
					if not bed.Parent then break end
					pcall(function() r:FireServer({ bed = bed }) end)
					task.wait(0.25)
				elseif r:IsA("RemoteFunction") then
					pcall(function() r:InvokeServer(bed) end)
					task.wait(0.25)
					if not bed.Parent then break end
					pcall(function() r:InvokeServer({ bed = bed }) end)
					task.wait(0.25)
				end
			end
			if bed.Parent and BedRemotes.sword then
				for _ = 1, 10 do
					if not bed.Parent then break end
					pcall(function() BedRemotes.sword:FireServer(bed) end)
					task.wait(0.15)
				end
			end
			if bed.Parent then
				say("침대 타격 미확정 — 보호판/시그니처 확인 필요(근접 유지)")
			else
				say("★ 침대 파괴 완료 [" .. tostring(spot.bed and spot.bed.team or "?") .. "]")
				S.phase = "DONE"
			end
		end

		-- ===== 터널: 침대 방향 파기→전진→뒤 최강블록 메우기 =====
		local function tunnelToBed(spot, occ)
			local bedCell = cellOf(spot.bedPos)
			local cur = spot.cell
			for _ = 1, 14 do
				if swordInHand() then say("칼 감지 — 중단") S.phase = "SPOT" return end
				local to = bedCell - cur
				local hz = Vector3.new(to.X, 0, to.Z)
				if hz.Magnitude <= 1.01 then break end
				local dir
				if math.abs(to.X) >= math.abs(to.Z) and math.abs(to.X) > 0.01 then
					dir = Vector3.new(math.sign(to.X), 0, 0)
				elseif math.abs(to.Z) > 0.01 then
					dir = Vector3.new(0, 0, math.sign(to.Z))
				end
				if not dir then break end
				local nxt = cur + dir
				for hh = 0, 1 do
					local tc = nxt + UP * hh
					local p = occ[key(tc)]
					if p and p.Parent then
						if p:GetAttribute("NoBreak") == true then say("NoBreak 블록 막힘 — 중단") S.phase = "SPOT" return end
						face(dir)
						if not equipFor(p.Name) then say("캘 툴 없음 — 중단") S.phase = "SPOT" return end
						if not breakUntilGone(p) then say("터널 파괴 실패 — 중단") S.phase = "SPOT" return end
						occ[key(tc)] = nil
					end
				end
				if S.opt.fill then
					local back = cur - dir
					for hh = 0, 1 do
						local bc = back + UP * hh
						if not blockExists(bc, occ) then
							face(-dir)
							if placeCell(bc, bestBlockName()) then occ[key(bc)] = true end
						end
					end
				end
				jumpTo(cellWorld(nxt) + Vector3.new(0, 1.5, 0), dir)
				cur = nxt
				task.wait(0.04)
			end
			if S.opt.finish then finishBed(spot) end
		end

		-- ===== 블럭인 실행 =====
		local function runBlockIn(spot)
			if S.busy or not spot then return end
			S.busy = true
			S.phase = "ACTIVE"
			clearFx()
			pcall(function()
				local occ = cellsNear(spot.bedPos, 24, 20, false)
				local entry = spot.entry
				if not (entry and entry.Parent) then S.phase = "SPOT" return end
				if swordInHand() then say("칼 들음 — 대기") S.phase = "SPOT" return end
				if not equipFor(entry.Name) then say("캘 툴 없음 — 중단") S.phase = "SPOT" return end
				face(cellOf(spot.bedPos) - cellOf(entry.Position))
				if not breakUntilGone(entry) then say("진입 파괴 실패") S.phase = "SPOT" return end
				occ[key(spot.cell)] = nil
				if spot.head and spot.head.Parent then
					if not breakUntilGone(spot.head) then say("상부 파괴 실패") S.phase = "SPOT" return end
					occ[key(spot.cell + UP)] = nil
				end
				local outDir = spot.cell - cellOf(spot.bedPos)
				outDir = Vector3.new(outDir.X, 0, outDir.Z)
				outDir = (outDir.Magnitude > 0.01) and outDir.Unit or Vector3.new(0, 0, 1)
				jumpTo(cellWorld(spot.cell) + Vector3.new(0, 1.5, 0), -outDir)
				task.wait(0.05)
				if S.opt.fill then
					if not enclose(spot.cell, occ) then say("감싸기 일부 실패 — 계속") end
				end
				tunnelToBed(spot, occ)
			end)
			S.busy = false
			if S.phase ~= "DONE" then S.phase = "SPOT" end
		end

		-- ===== 메인 루프 (스캔 1s + 근접 트리거 매 프레임) =====
		local acc, lastScan = 0, 0
		local function tick(dt)
			if not S.enabled then return end
			lastScan += dt
			if lastScan >= 1 then
				lastScan = 0
				findBlocksFolder()
				local best
				for _, b in ipairs(enemyBeds()) do
					local sp = pickSpot(b.pos)
					if sp then
						sp.bed = b
						if (not best) or sp.score < best.score then best = sp end
					end
				end
				S.spot = best
				if best and not swordInHand() then
					S.phase = "SPOT"
					setHighlight(best)
				else
					S.phase = swordInHand() and "HOLD" or "SCAN"
					clearFx()
				end
			end
			if (not S.busy) and S.phase == "SPOT" and S.spot then
				local h = hrp()
				if h and (h.Position - cellWorld(S.spot.cell)).Magnitude < 7 then
					task.spawn(runBlockIn, S.spot)
				end
			end
		end

		-- ===== 팩토리 =====
		return function(Advance: any, handle: ModuleHandle)
			local tgl = {}
			local defs = {
				{ "Auto Block-In", "master", true },
				{ "Spot Highlight", "hl", true },
				{ "Block Fill", "fill", true },
				{ "Auto Finish Bed", "finish", true },
				{ "Auto Tool", "atool", true },
			}
			for _, d in ipairs(defs) do
				tgl[d[2]] = handle:CreateToggle(d[1], { Default = d[3] })
			end
			local function val(t)
				local ok, v = pcall(function() return t.Enabled end)
				if ok and v ~= nil then return v end
				local ok2, v2 = pcall(function() return t.Value end)
				if ok2 then return v2 end
				return false
			end
			local hb
			local function build()
				S.enabled = true
				S.phase = "SCAN"
				findBlocksFolder()
				scanBedRemotes()
				hb = RunService.Heartbeat:Connect(function(dt)
					S.opt.master = val(tgl.master)
					S.opt.hl = val(tgl.hl)
					S.opt.fill = val(tgl.fill)
					S.opt.finish = val(tgl.finish)
					S.opt.atool = val(tgl.atool)
					tick(dt)
				end)
				say("오토블럭인 ON — 침방 분석 시작")
			end
			local function teardown()
				S.enabled = false
				S.busy = false
				S.spot = nil
				S.phase = "IDLE"
				clearFx()
				if hb then hb:Disconnect() hb = nil end
				say("오토블럭인 OFF")
			end
			return function(enabled)
				if enabled then build() else teardown() end
			end
		end
	end)()
	return module_autoblockin
end
