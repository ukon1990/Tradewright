-- Just enough of the WoW API for the pack to load and open its window outside the game. Frames are
-- tables that remember their scripts, events, type and children and answer every other method
-- harmlessly; unknown globals answer as a do-nothing API, so code that only draws runs through. Item
-- names are made up (every item counts as cached), so name lookups cost what they cost in game once
-- names are loaded. Drawing costs nothing here, so `counts` keeps how many widget methods were called
-- and how many frames and regions were made: in game each costs real time.
return function(build)
	local Stubs = { frames = {}, timers = {}, clock = { now = os.time() }, counts = { calls = 0, frames = 0, regions = 0 } }
	local frames, timers, clock, counts = Stubs.frames, Stubs.timers, Stubs.clock, Stubs.counts

	-- Unknown API: indexing gives the same do-nothing value, calling it gives nil.
	local API = setmetatable({}, { __index = function(api) return api end, __call = function() return nil end })

	local frameMethods = {}
	local newFrame

	-- Parts of Blizzard templates (`frame.Left`): capitalised like methods, but nil on a plain frame.
	local TEMPLATE_PARTS = {}
	for part in ("Left Middle Right Mid Text ScrollBar ScrollUpButton ScrollDownButton ThumbTexture Track Thumb Background Bg "
		.. "Border NineSlice Inset Icon Instructions TitleText CloseButton Back Forward LeftDisabled MiddleDisabled RightDisabled "
		.. "LeftSeparator RightSeparator"):gmatch("%S+") do
		TEMPLATE_PARTS[part] = true
	end

	-- Methods a frame has no stub for: getters of child objects return frames, other getters 0,
	-- `Is…` false, the rest nothing. Lower-case keys are fields, which stay nil until set.
	local function fallbackMethod(key)
		if type(key) ~= "string" or not key:match("^%u") or TEMPLATE_PARTS[key] then
			return nil
		end
		if key == "GetRegions" then
			return function() end
		end
		if key == "CreateTexture" or key == "CreateFontString" or key == "CreateMaskTexture" or key == "CreateLine" then
			return function()
				counts.regions = counts.regions + 1
				return newFrame(key:sub(7))
			end
		end
		if key:match("^Create") or key:match("^Get.*Texture$") or key:match("^Get.*String$") or key:match("^Get.*Frame$")
			or key == "GetScrollChild" then
			return function() return newFrame() end
		end
		if key == "GetText" or key == "GetTitleText" then
			return function() return "" end
		end
		if key:match("^Get") then
			return function() return 0 end
		end
		if key:match("^Is") then
			return function() return false end
		end
		return function() end
	end

	local function frameIndex(_, key)
		local method = frameMethods[key]
		if method or (type(key) == "string" and key:match("^%u") and not TEMPLATE_PARTS[key]) then
			counts.calls = counts.calls + 1
		end
		return method or fallbackMethod(key)
	end

	newFrame = function(kind, parent, name)
		local frame = { scripts = {}, events = {}, children = {}, kind = kind or "Frame", name = name }
		frames[#frames + 1] = frame
		setmetatable(frame, { __index = frameIndex })
		if type(parent) == "table" and parent.children then
			frame.parent = parent
			parent.children[#parent.children + 1] = frame
		end
		return frame
	end

	function frameMethods.GetChildren(self) return unpack(self.children) end
	function frameMethods.GetNumChildren(self) return #self.children end
	function frameMethods.GetObjectType(self) return self.kind end
	function frameMethods.GetName(self) return self.name end
	function frameMethods.GetParent(self) return self.parent or newFrame() end
	function frameMethods.SetParent(self, parent)
		local old = self.parent
		if old then
			for index, child in ipairs(old.children) do
				if child == self then
					table.remove(old.children, index)
					break
				end
			end
		end
		self.parent = nil
		if type(parent) == "table" and parent.children then
			self.parent = parent
			parent.children[#parent.children + 1] = self
		end
	end

	function frameMethods.SetScript(self, name, fn) self.scripts[name] = fn end
	function frameMethods.GetScript(self, name) return self.scripts[name] end
	function frameMethods.HookScript(self, name, fn)
		local old = self.scripts[name]
		self.scripts[name] = function(...)
			if old then old(...) end
			fn(...)
		end
	end
	function frameMethods.RegisterEvent(self, event) self.events[event] = true end
	frameMethods.RegisterUnitEvent = frameMethods.RegisterEvent
	function frameMethods.UnregisterEvent(self, event) self.events[event] = nil end
	function frameMethods.Show(self)
		self.shown = true
		if self.scripts.OnShow then self.scripts.OnShow(self) end
	end
	function frameMethods.Hide(self) self.shown = false end
	function frameMethods.IsShown(self) return self.shown or false end
	-- As in game: shown, and every parent shown too.
	function frameMethods.IsVisible(self)
		return (self.shown or false) and (not self.parent or self.parent:IsVisible())
	end
	function frameMethods.SetShown(self, shown) if shown then self:Show() else self:Hide() end end
	function frameMethods.GetWidth() return 800 end
	function frameMethods.GetHeight() return 600 end
	function frameMethods.GetEffectiveScale() return 1 end
	function frameMethods.GetScale() return 1 end
	function frameMethods.GetStringWidth() return 50 end
	function frameMethods.GetFont() return "Fonts\\FRIZQT__.TTF", 12, "" end

	local itemNames = {}
	local function itemName(id)
		id = tonumber(id)
		if not id then
			return nil
		end
		itemNames[id] = itemNames[id] or ("Item " .. string.char(65 + id % 26) .. id)
		return itemNames[id]
	end
	local function getItemInfo(id)
		local name = itemName(id)
		if not name then
			return nil
		end
		return name, "|Hitem:" .. id .. "|h", 2, 30, 25, "Trade Goods", "Cloth", 20, "", 134400, 100, 7, 5
	end
	local function getItemInfoInstant(id)
		return tonumber(id), "Trade Goods", "Cloth", "", 134400, 7, 5
	end
	local function strsplit(separator, text)
		local parts = {}
		for part in (text .. separator):gmatch("(.-)" .. separator:gsub("%p", "%%%0")) do
			parts[#parts + 1] = part
		end
		return unpack(parts)
	end

	local api = {
		CreateFrame = function(kind, name, parent)
			counts.frames = counts.frames + 1
			return newFrame(kind, parent, name)
		end,
		GetBuildInfo = function() return build.version, "1", "Dec 2026", build.interface end,
		WOW_PROJECT_ID = 1, WOW_PROJECT_MAINLINE = 1, WOW_PROJECT_CLASSIC = 2, NUM_BAG_SLOTS = 4,
		GetLocale = function() return "enUS" end,
		GetScreenWidth = function() return 1920 end, GetScreenHeight = function() return 1080 end,
		time = function(t) return t and os.time(t) or clock.now end, date = os.date,
		GetServerTime = function() return clock.now end, GetTime = function() return os.clock() end,
		debugprofilestop = function() return os.clock() * 1000 end, debugprofilestart = function() end,
		C_Timer = {
			After = function(_, fn) timers[#timers + 1] = fn end,
			NewTimer = function(_, fn)
				timers[#timers + 1] = fn
				return { Cancel = function() end, IsCancelled = function() return false end }
			end,
			NewTicker = function() return { Cancel = function() end, IsCancelled = function() return false end } end,
		},
		hooksecurefunc = function() end, SlashCmdList = {}, DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) print("  chat: " .. tostring(text)) end },
		strsplit = strsplit,
		strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end,
		strjoin = function(separator, ...) return table.concat({ ... }, separator) end,
		wipe = function(t) for key in pairs(t) do t[key] = nil end return t end,
		tinsert = table.insert, tremove = table.remove, sort = table.sort,
		format = string.format, strmatch = string.match, strfind = string.find, strsub = string.sub,
		strlower = string.lower, strupper = string.upper, strlen = string.len, gsub = string.gsub,
		floor = math.floor, ceil = math.ceil, abs = math.abs, max = math.max, min = math.min, mod = math.fmod,
		tContains = function(t, value) for _, x in pairs(t) do if x == value then return true end end return false end,
		Mixin = function(object, ...)
			for _, mixin in ipairs({ ... }) do for key, value in pairs(mixin) do object[key] = value end end
			return object
		end,
		UnitName = function() return "Profiler", nil end, UnitFullName = function() return "Profiler", "Realm" end,
		UnitGUID = function() return "Player-1-1" end, UnitClass = function() return "Mage", "MAGE", 8 end,
		UnitFactionGroup = function() return "Alliance" end, UnitLevel = function() return 60 end,
		UnitRace = function() return "Human", "Human" end,
		GetRealmName = function() return "Realm" end, GetNormalizedRealmName = function() return "Realm" end,
		GetRealmID = function() return build.realmID end, GetNormalizedRealmID = function() return build.realmID end,
		GetCurrentRegion = function() return build.region end, GetMoney = function() return 1000000 end,
		InCombatLockdown = function() return false end, IsLoggedIn = function() return true end,
		geterrorhandler = function() return function(err) print("  error: " .. tostring(err)) end end,
		GetItemInfo = getItemInfo, GetItemInfoInstant = getItemInfoInstant,
		C_Item = {
			GetItemInfo = getItemInfo, GetItemInfoInstant = getItemInfoInstant, GetItemNameByID = itemName,
			GetItemQualityByID = function() return 2 end, IsItemDataCachedByID = function() return true end,
		},
	}
	for key, value in pairs(api) do
		_G[key] = value
	end
	_G.UIParent, _G.GameTooltip, _G.WorldFrame = newFrame(), newFrame(), newFrame()
	_G.UIParent.shown, _G.WorldFrame.shown = true, true
	-- The pack's own globals and the libraries' must read nil until set; GlobalStrings-style names
	-- (ALL_CAPS) read as their own name, so format patterns built from them still work.
	setmetatable(_G, { __index = function(_, key)
		if type(key) ~= "string" or key:match("^Tradewright") or key:match("^Lib") or key:match("^SLASH_") or key:match("^BINDING") then
			return nil
		end
		return key:match("^[%u%d_]+$") and key or API
	end })

	--- Sends `event` to every frame that registered it; a failing handler is reported, not raised.
	function Stubs.Fire(event, ...)
		for _, frame in ipairs(frames) do
			if frame.events[event] and frame.scripts.OnEvent then
				local ok, err = pcall(frame.scripts.OnEvent, frame, event, ...)
				if not ok then
					print("  " .. event .. " handler failed: " .. tostring(err))
				end
			end
		end
	end

	--- Runs the queued timers, each as one frame, until none are left. Returns how many ran and the
	--- longest one in milliseconds.
	function Stubs.RunTimers()
		local count, worst = 0, 0
		while #timers > 0 and count < 100000 do
			count = count + 1
			local started = os.clock()
			local ok, err = pcall(table.remove(timers, 1))
			if not ok then
				print("  timer failed: " .. tostring(err))
			end
			worst = math.max(worst, (os.clock() - started) * 1000)
		end
		return count, worst
	end

	return Stubs
end
