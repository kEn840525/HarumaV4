--!nocheck
-- Extracted from advance 1).lua; factory interface added for explicit dependencies.
return function(deps)
    local notify = (function()



type NotifySink = (title: string, text: string, kind: NotifyKind, duration: number?) -> ()

local Notify = {
	ready = false,
	sink = nil :: NotifySink?,
}
Notify._recent = {} :: { [string]: number }



function Notify.set_sink(self: typeof(Notify), sink: NotifySink?)
	self.sink = sink
end

local function prefix(kind: NotifyKind): string
	if kind == "alert" then
		return "[!]"
	elseif kind == "warning" then
		return "[~]"
	elseif kind == "success" then
		return "[+]"
	end
	return "[i]"
end

function Notify.emit(title: string, text: string, kind: NotifyKind, duration: number?)
	
	print(("[Advance] %s %s: %s"):format(prefix(kind), title, text))
	
	if Notify.sink then
		pcall(Notify.sink, title, text, kind, duration)
	end
end



function Notify.toast(title: string, text: string, kind: NotifyKind, duration: number?)
	Notify.emit(title, text, kind, duration)
end

function Notify.info(title: string, text: string)
	Notify.emit(title, text, "info")
end

function Notify.success(title: string, text: string)
	Notify.emit(title, text, "success")
end

function Notify.alert(title: string, text: string, duration: number?)
	Notify.emit(title, text, "alert", duration)
end

function Notify.warn(title: string, text: string)
	Notify.emit(title, text, "warning")
end


function Notify.error(title: string, text: string)
	local now = os.clock()
	local key = title .. "\0" .. text
	if (Notify._recent[key] or 0) > now then
		return
	end
	Notify._recent[key] = now + 2
	Notify.emit(title, text, "alert")
end

return Notify

    end)()
    return notify
end
