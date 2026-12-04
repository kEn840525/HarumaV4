--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local hotbar = (function()



local Players = game:GetService("Players")

local Hotbar: any = {
	remotes = nil,
	_cache_valid = false,
	_cache_value = nil,
	_cache_at = 0,
}

local CACHE_TTL = 0.05



function Hotbar.state(self: typeof(Hotbar)): { hotbar: any, slot: number }?
	if self._cache_valid and os.clock() - self._cache_at < CACHE_TTL then
		return self._cache_value
	end
	self._cache_valid = true
	self._cache_at = os.clock()

	local gs = self.remotes and self.remotes.store
	if not gs then
		self._cache_value = nil
		return nil
	end
	local state = nil
	pcall(function()
		state = gs:getState()
	end)
	if not state then
		self._cache_value = nil
		return nil
	end
	local obs = state.Inventory and state.Inventory.observedInventory
	if not obs then
		self._cache_value = nil
		return nil
	end
	self._cache_value = { hotbar = obs.hotbar, slot = obs.hotbarSlot }
	return self._cache_value
end


function Hotbar.current_slot(self: typeof(Hotbar)): number?
	local hs = self:state()
	return hs and hs.slot or nil
end


function Hotbar.hand_tool(self: typeof(Hotbar)): any
	local lplr = Players.LocalPlayer
	local char = lplr and lplr.Character
	local link = char and char:FindFirstChild("HandInvItem")
	return link and link.Value or nil
end


function Hotbar.switch_slot(self: typeof(Hotbar), slot: number)
	local gs = self.remotes and self.remotes.store
	if not gs then
		return
	end
	pcall(function()
		gs:dispatch({ type = "InventorySelectHotbarSlot", slot = slot })
	end)
end



function Hotbar.switch_tool(self: typeof(Hotbar), tool: any): boolean
	if not tool then
		return false
	end
	local lplr = Players.LocalPlayer
	local char = lplr and lplr.Character
	local link = char and char:FindFirstChild("HandInvItem")
	if not link then
		return false
	end
	if link.Value == tool then
		return true
	end
	local ok = pcall(function()
		link.Value = tool
		local set_remote = self.remotes and self.remotes.handler and self.remotes.handler:Get("SetInvItem")
		if set_remote then
			set_remote:Fire("CallServerAsync", { hand = tool })
		end
	end)
	return ok
end




function Hotbar.get_slot_for_type(self: typeof(Hotbar), itemType: string): number?
	local hs = self:state()
	if not hs or not hs.hotbar then
		return nil
	end
	local needle = itemType:lower()
	for i = 0, #hs.hotbar - 1 do
		local it = hs.hotbar[i + 1] and hs.hotbar[i + 1].item
		if it and ((it.itemType and it.itemType:lower() == needle) or (it.tool and it.tool.Name and it.tool.Name:lower() == needle)) then
			return i
		end
	end
	return nil
end



function Hotbar.get_tool_for_type(self: typeof(Hotbar), itemType: string): any
	local hs = self:state()
	if hs and hs.hotbar then
		local needle = itemType:lower()
		for _, entry in hs.hotbar do
			local it = entry and entry.item
			if it and it.tool and ((it.itemType and it.itemType:lower() == needle) or (it.tool.Name and it.tool.Name:lower() == needle)) then
				return it.tool
			end
		end
	end
	local lplr = Players.LocalPlayer
	local char = lplr and lplr.Character
	if char then
		for _, child in char:GetChildren() do
			if child:IsA("Tool") and child.Name and child.Name:lower() == itemType:lower() then
				return child
			end
		end
	end
	return nil
end


function Hotbar.is_holding(self: typeof(Hotbar), tool: any): boolean
	if not tool then
		return false
	end
	return self:hand_tool() == tool
end




function Hotbar.is_player_holding(self: typeof(Hotbar), player: any, itemType: string): boolean
	if not player or not player.Character then
		return false
	end
	local needle = itemType:lower()
	local character = player.Character
	local hand_link = character:FindFirstChild("HandInvItem")
	local hand_tool = hand_link and hand_link.Value
	if hand_tool and hand_tool.Name and hand_tool.Name:lower() == needle then
		return true
	end
	if hand_tool then
		local item_type = hand_tool:GetAttribute("ItemType") or hand_tool:GetAttribute("itemType")
		if type(item_type) == "string" and item_type:lower() == needle then
			return true
		end
	end
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			if child.Name and child.Name:lower() == needle then
				return true
			end
			local item_type = child:GetAttribute("ItemType") or child:GetAttribute("itemType")
			if type(item_type) == "string" and item_type:lower() == needle then
				return true
			end
		end
	end
	return false
end

return Hotbar

    end)()
    return hotbar
end
