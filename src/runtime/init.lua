
--!nocheck
-- Runtime entry extracted from the original file.
return function(deps)
    local core = deps.core
    local adapter = deps.adapter




repeat
	task.wait()
until game:IsLoaded()

local Advance = core





local report = Advance.boot(Advance)

print("")
print("[Advance] =======================================================")
print("[Advance] ADVANCE SDK — boot self-test report")
print("[Advance] =======================================================")
print(Advance.services.render_report(Advance.services))
print("[Advance] =======================================================")
print("[Advance] executor : " .. Advance.env.capabilities.executor_name)
print("[Advance] full debug: " .. tostring(Advance.env.capabilities.full_debug))
print("[Advance] drawing  : " .. tostring(Advance.env.capabilities.drawing))
print("[Advance] fs write : " .. tostring(Advance.env.capabilities.writefile))
print("[Advance] fs read  : " .. tostring(Advance.env.capabilities.readfile))
print("[Advance] place id : " .. tostring(Advance.remotes.place_id))



local function runtime_info(): { [string]: string }
	local info: { [string]: string } = {}

	local lplr = game:GetService("Players").LocalPlayer

	
	local kit = ""
	pcall(function()
		local attr = lplr and lplr:GetAttribute("PlayingAsKits")
		if attr and #attr > 0 then
			kit = attr:split(",")[1]
		end
	end)
	info.kit = kit == "" and "none" or kit

	
	local team = -1
	pcall(function()
		team = lplr and lplr:GetAttribute("Team") or -1
	end)
	info.team = tostring(team)

	
	
	
	local snap = Advance.store:get()
	local match_state = snap and snap.game and snap.game.match_state or 0
	info.match_state = tostring(match_state)
	info.in_match = tostring(snap and snap.game and snap.game.in_match == true or false)

	
	pcall(function()
		local hs = Advance.hotbar and Advance.hotbar:state()
		local count = 0
		if hs and hs.hotbar then
			for _, entry in hs.hotbar do
				if entry and entry.item then
					count += 1
				end
			end
		end
		info.hotbar = tostring(count)
	end)

	
	local n = 0
	pcall(function()
		for _ in Advance.modules.registered do
			n += 1
		end
	end)
	info.modules = tostring(n)

	
	local rows: { string } = {}
	pcall(function()
		local players_svc = game:GetService("Players")
		for _, p in players_svc:GetPlayers() do
			if p ~= lplr then
				local pkit = ""
				local pattr = p:GetAttribute("PlayingAsKits")
				if pattr and #pattr > 0 then
					pkit = pattr:split(",")[1]
				end
				local pteam = p:GetAttribute("Team") or -1
				local alive = (p.Character and p.Character.Parent ~= nil) and "alive" or "dead"
				rows[#rows + 1] = ("%s team=%s kit=%s %s"):format(p.Name, tostring(pteam), pkit == "" and "none" or pkit, alive)
			end
		end
	end)
	info.players = table.concat(rows, " | ")

	return info
end

local info = runtime_info()
print("[Advance] equipped kit: " .. info.kit)
print("[Advance] team        : " .. info.team)
print("[Advance] match state : " .. info.match_state)
print("[Advance] in match    : " .. info.in_match)
print("[Advance] hotbar slots: " .. info.hotbar)
print("[Advance] modules     : " .. info.modules)
print("[Advance] players     : " .. (info.players == "" and "none" or info.players))
print("[Advance] =======================================================")





local ok_gui, gui_err = pcall(function()
	return adapter
end)

if not ok_gui then
	print("[Advance] [FAIL ] gui-adapter: " .. tostring(gui_err))
	print("[Advance] running headless (console only).")
	Advance.gui = nil
else
	print("[Advance] [ OK  ] gui-adapter: mounted")
	Advance.gui = ok_gui
end

return Advance

end
