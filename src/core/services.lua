--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local env = deps.env
    local services = (function()



type Ordering = { Service }

local Services = {
	registry = {} :: { [string]: Service },
	order = {} :: Ordering,
	report = nil :: BootReport?,
}

local function make_entry(name: string): BootReportEntry
	return {
		name = name,
		ok = false,
		detail = "pending",
		elapsed_ms = 0,
	}
end





function Services.register(self: typeof(Services), service: Service)
	if self.registry[service.name] then
		error(("[Advance] duplicate service registration: %s"):format(service.name), 2)
	end
	service.state = "pending"
	self.registry[service.name] = service
end





local visited: { [string]: boolean } = {}
local result: Ordering = {}

local function visit(service: Service)
	if visited[service.name] then
		return
	end
	visited[service.name] = true
	for _, dep in service.dependencies do
		local dep_service = Services.registry[dep]
		if dep_service then
			visit(dep_service)
		end
	end
	table.insert(result, service)
end

function Services._order(self: typeof(Services))
	table.clear(visited)
	table.clear(result)
	for _, service in self.registry do
		visit(service)
	end
	self.order = result
end





function Services.start_all(self: typeof(Services), env: typeof(env))
	Services._order(self)

	local started = os.clock()
	local report: BootReport = {
		started_at = started,
		finished_at = started,
		entries = {},
	}
	self.report = report

	
	
	if env and env.capabilities and env.capabilities.makefolder and env.fs then
		env.fs.makefolder("advance")
		env.fs.makefolder("advance/configs")
	end

	for _, service in self.order do
		if service.state == "failed" or service.state == "stopped" then
			continue
		end

		local entry = make_entry(service.name)
		local t0 = os.clock()
		service.state = "starting"

		if service.start then
			local ok, err = pcall(service.start)
			if ok then
				service.state = "running"
				entry.ok = true
				entry.detail = "ready"
			else
				service.state = "failed"
				service.error = tostring(err)
				entry.ok = false
				entry.detail = tostring(err)
			end
		else
			service.state = "running"
			entry.ok = true
			entry.detail = "no start hook"
		end

		entry.elapsed_ms = (os.clock() - t0) * 1000
		report.entries[#report.entries + 1] = entry
	end

	report.finished_at = os.clock()
end





function Services.stop_all(self: typeof(Services))
	for i = #self.order, 1, -1 do
		local service = self.order[i]
		if service.stop then
			pcall(service.stop)
		end
		service.state = "stopped"
	end
end





function Services.get(self: typeof(Services), name: string): Service?
	return self.registry[name]
end

function Services.is_ready(self: typeof(Services), name: string): boolean
	local service = self.registry[name]
	return service ~= nil and service.state == "running"
end



function Services.render_report(self: typeof(Services)): string
	local report = self.report
	if not report then
		return "[Advance] no boot report available"
	end

	local lines: { string } = {}
	table.insert(lines, string.rep("-", 64))
	table.insert(lines, "Advance SDK boot report")
	table.insert(lines, ("total: %.0fms"):format((report.finished_at - report.started_at) * 1000))
	table.insert(lines, string.rep("-", 64))

	for _, entry in report.entries do
		local status = entry.ok and "[ OK  ]" or "[FAIL ]"
		local detail = entry.ok and entry.detail or ("error: " .. entry.detail)
		table.insert(lines, ("%s %-28s %6.2fms  %s"):format(status, entry.name, entry.elapsed_ms, detail))
	end

	table.insert(lines, string.rep("-", 64))
	return table.concat(lines, "\n")
end

return Services

    end)()
    return services
end
