--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local env = deps.env
    local services = deps.services
    local notify = deps.notify
    local config = deps.config
    local store = deps.store
    local entity = deps.entity
    local remotes = deps.remotes
    local hotbar = deps.hotbar
    local prediction = deps.prediction
    local wallcheck = deps.wallcheck
    local draw = deps.draw
    local guidraw = deps.guidraw
    local icons = deps.icons
    local profiler = deps.profiler
    local core = (function()



local Env = env
local Services = services
local Notify = notify
local Config = config
local Store = store
local Entity = entity
local Remotes = remotes
local Hotbar = hotbar
local Prediction = prediction
local WallCheck = wallcheck
local Draw = draw
local GuiDraw = guidraw
local Icons = icons
local Profiler = profiler

local Advance: {
	env: typeof(Env),
	services: typeof(Services),
	notify: typeof(Notify),
	config: typeof(Config),
	store: typeof(Store),
	entity: EntityService,
	remotes: typeof(Remotes),
	hotbar: typeof(Hotbar),
	prediction: typeof(Prediction),
	wallcheck: typeof(WallCheck),
	draw: typeof(Draw),
	guidraw: typeof(GuiDraw),
	icons: typeof(Icons),
	profiler: typeof(Profiler),
	modules: any,
	startup_gate: any,
	boot: (self: any) -> BootReport?,
	unload: (self: any) -> (),
} = {
	env = Env,
	services = Services,
	notify = Notify,
	config = Config,
	store = Store,
	entity = Entity,
	remotes = Remotes,
	hotbar = Hotbar,
	prediction = Prediction,
	wallcheck = WallCheck,
	draw = Draw,
	guidraw = GuiDraw,
	icons = Icons,
	profiler = Profiler,
	modules = nil,
	startup_gate = nil,
	boot = function()
		return nil :: any
	end,
	unload = function() end,
}








type ModuleFactory = (Advance: any, handle: ModuleHandle) -> ()

local ModuleRegistry = {
	registered = {} :: { [string]: { name: string, category: string, factory: ModuleFactory, handle: ModuleHandle? } },
	order = {} :: { string },
}

function ModuleRegistry.register(
	self: typeof(ModuleRegistry),
	name: string,
	category: string,
	factory: ModuleFactory
)
	self.registered[name] = { name = name, category = category, factory = factory }
	self.order[#self.order + 1] = name
end



function ModuleRegistry.mount(self: typeof(ModuleRegistry), Advance: any, gui: any)
	for _, name in self.order do
		local def = self.registered[name]
		if not def then
			continue
		end
		local category = gui.Categories and gui.Categories[def.category]
		if not category then
			local fallback_icons = {
				Bed = "newvape/assets/new/worldicon.png",
				Blatant = "newvape/assets/new/blatanticon.png",
				Performance = "newvape/assets/new/inventoryicon.png",
				Utility = "newvape/assets/new/utilityicon.png",
			}
			local ok_cat, newcat = pcall(function()
				return gui:CreateCategory({
					Name = def.category,
					Icon = gui.Libraries.getcustomasset(fallback_icons[def.category] or "newvape/assets/new/utilityicon.png"),
					Size = UDim2.fromOffset(13, 14),
				})
			end)
			if ok_cat and newcat then
				category = newcat
			end
		end
		if not category then
			Advance.notify.alert("Advance", ("category %q missing for module %q"):format(def.category, name))
			continue
		end

		
		
		
		local handler: ((boolean) -> ())? = nil
		local ok, handle = pcall(function()
			return category:CreateModule({
				Name = name,
			Function = function(enabled: boolean)
				if handler == nil then
					warn("[HarumaV4] toggle skipped, module never built: " .. name)
					return
				end
				local gate = Advance.startup_gate
				if gate and gate.active and name ~= "MatchDodge" then
					gate.deferred[name] = { handler = handler, enabled = enabled }
					return
				end
				local ok_call, call_err = pcall(handler, enabled)
				if not ok_call then
					warn("[HarumaV4] handler error in " .. name .. ": " .. tostring(call_err))
				end
			end,
			})
		end)
		if not ok or not handle then
			Advance.notify.error("Advance", ("module %s failed to create: %s"):format(name, tostring(ok and "no handle" or handle)))
			continue
		end
		def.handle = handle

		local ok_factory, result = pcall(def.factory, Advance, handle)
		if ok_factory and type(result) == "function" then
			handler = result
		else
			local why = ok_factory and "factory returned no function (got " .. typeof(result) .. ")" or tostring(result)
			warn("[HarumaV4] module build failed: " .. name .. " | " .. why)
		end
	end
end

Advance.modules = ModuleRegistry





function Advance.boot(self: any): BootReport
	Profiler.start(Profiler)
	
	
	Services.register(Services, {
		name = "notify",
		dependencies = {},
		start = function()
			Notify.ready = true
		end,
	})

	Services.register(Services, {
		name = "config",
		dependencies = {},
		start = function()
			Config.configure(Config, Env)
			Config.start(Config)
		end,
		stop = function()
			Config.stop(Config)
		end,
	})

	Services.register(Services, {
		name = "store",
		dependencies = {},
		start = function()
			Store.start(Store)
		end,
		stop = function()
			Store.stop(Store)
		end,
	})

	Services.register(Services, {
		name = "remotes",
		dependencies = {},
		start = function()
			Remotes.start(Remotes)
		end,
		stop = function()
			Remotes.stop(Remotes)
		end,
	})

	Services.register(Services, {
		name = "hotbar",
		dependencies = { "remotes" },
		start = function()
			Hotbar.remotes = Remotes
		end,
		stop = function()
			Hotbar.remotes = nil
		end,
	})

	Services.register(Services, {
		name = "entity",
		dependencies = { "remotes", "store" },
		start = function()
			Entity.start(Entity)
		end,
		stop = function()
			Entity.stop(Entity)
		end,
	})

	Services.register(Services, {
		name = "prediction",
		dependencies = {},
		start = function()
			Prediction.ready = true
		end,
	})

	Services.register(Services, {
		name = "draw",
		dependencies = {},
		start = function()
			Draw.start(Draw)
		end,
		stop = function()
			Draw.stop(Draw)
		end,
	})

	Services.register(Services, {
		name = "guidraw",
		dependencies = {},
		start = function()
			GuiDraw.start(GuiDraw)
		end,
		stop = function()
			GuiDraw.stop(GuiDraw)
		end,
	})

	Services.register(Services, {
		name = "icons",
		dependencies = {},
		start = function()
			Icons.start(Icons)
		end,
		stop = function()
			Icons.stop(Icons)
		end,
	})

	Services.start_all(Services, Env)
	return Services.report :: BootReport
end

function Advance.unload(self: any)
	
	
	for i = #ModuleRegistry.order, 1, -1 do
		local name = ModuleRegistry.order[i]
		local def = ModuleRegistry.registered[name]
		local handle = def and def.handle
		if handle and handle.Enabled then
			pcall(function()
				handle:Toggle(true)
			end)
		end
	end
	Services.stop_all(Services)
	Profiler.stop(Profiler)
end

return Advance

    end)()
    return core
end
