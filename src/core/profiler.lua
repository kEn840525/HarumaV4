--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local profiler = (function()
local RunService = game:GetService("RunService")

local Profiler = {
	_enabled = false,
	_samples = {} :: { [string]: { calls: number, total: number, worst: number } },
	_connection = nil :: RBXScriptConnection?,
	_last_report = 0,
}

local function enabled_by_user(): boolean
	local ok, value = pcall(function()
		return getgenv().__advance_profiler == true
	end)
	return ok and value == true
end

local function record(name: string, elapsed: number)
	local entry = Profiler._samples[name]
	if not entry then
		entry = { calls = 0, total = 0, worst = 0 }
		Profiler._samples[name] = entry
	end
	entry.calls += 1
	entry.total += elapsed
	entry.worst = math.max(entry.worst, elapsed)
end

function Profiler.measure(self: typeof(Profiler), name: string, fn: (...any) -> (), ...: any)
	if not self._enabled then
		fn(...)
		return
	end
	local started = os.clock()
	pcall(function()
		if debug and debug.profilebegin then
			debug.profilebegin(name)
		end
	end)
	local ok, err = pcall(fn, ...)
	pcall(function()
		if debug and debug.profileend then
			debug.profileend()
		end
	end)
	record(name, os.clock() - started)
	if not ok then
		error(err, 0)
	end
end

function Profiler.start(self: typeof(Profiler))
	self._enabled = enabled_by_user()
	if not self._enabled or self._connection then
		return
	end
	self._connection = RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if now - self._last_report < 5 then
			return
		end
		self._last_report = now
		local rows: { any } = {}
		for name, entry in self._samples do
			rows[#rows + 1] = { name = name, calls = entry.calls, total = entry.total, worst = entry.worst }
		end
		table.sort(rows, function(a, b)
			return a.total > b.total
		end)
		if #rows > 0 then
			print("[Advance profiler] top callbacks")
			for i = 1, math.min(#rows, 12) do
				local row = rows[i]
				local avg = row.calls > 0 and row.total / row.calls or 0
				print(("  %s calls=%d avg=%.3fms worst=%.3fms total=%.1fms"):format(
					row.name, row.calls, avg * 1000, row.worst * 1000, row.total * 1000
				))
			end
		end
		table.clear(self._samples)
	end)
end

function Profiler.stop(self: typeof(Profiler))
	if self._connection then
		self._connection:Disconnect()
		self._connection = nil
	end
	self._enabled = false
	self._last_report = 0
	table.clear(self._samples)
end

return Profiler

    end)()
    return profiler
end
