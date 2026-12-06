-- Shared helpers of the storage report: reading and writing saved files, counting what they cost,
-- and loading the addon's own Logic files so the report counts and migrates the way the game does.
return function(repo)
	local Report = {}
	local util = repo .. "/src/Tradewright/src/util/"

	-- Read numbers as the Windows game client does: its tonumber with a base goes through C's
	-- strtoul, whose unsigned long is 32 bits there, so every number past 2^32 - 1 comes back as
	-- 2^32 - 1. Linux is 64 bits; without this the migration check passes where the game fails.
	local WINDOWS_ULONG_MAX = 4294967295
	local realTonumber = tonumber
	_G.tonumber = function(value, base)
		local n = realTonumber(value, base)
		if base and base ~= 10 and n and n > WINDOWS_ULONG_MAX then
			return WINDOWS_ULONG_MAX
		end
		return n
	end

	-- The addon's Logic files the report needs, in TOC order. They take (addonName, addonTable).
	local LOGIC_FILES = {
		"Tradewright_ForeverLogic.lua", "Tradewright_SavedFormatLogic.lua", "Tradewright_DailyPackLogic.lua", "Tradewright_MarketSignals.lua",
		"Tradewright_MarketLogic.lua", "Tradewright_AuctionFormatLogic.lua", "Tradewright_InventoryFormatLogic.lua",
		"Tradewright_SourceLogic.lua", "Tradewright_NpcInfoLogic.lua", "Tradewright_DensityLogic.lua", "Tradewright_SourceShipping.lua",
	}
	local addon = {}
	for _, file in ipairs(LOGIC_FILES) do
		assert(loadfile(util .. file))("Tradewright", addon)
	end
	assert(loadfile(repo .. "/src/Tradewright_Professions/src/util/Tradewright_RecipeFormatLogic.lua"))("Tradewright", addon)
	Report.addon = addon
	Report.SFL = addon.SavedFormatLogic

	function Report.SortedKeys(t)
		local keys = {}
		for key in pairs(t) do
			keys[#keys + 1] = key
		end
		table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
		return keys
	end

	--- Tradewright saved files in `folder` (not the .bak copies), sorted.
	function Report.SavedFiles(folder)
		local files = {}
		local listing = io.popen('ls -1 "' .. folder .. '" 2>/dev/null')
		for name in listing:lines() do
			if name:match("^Tradewright.*%.lua$") then
				files[#files + 1] = folder .. "/" .. name
			end
		end
		listing:close()
		table.sort(files)
		return files
	end

	function Report.FileSize(path)
		local file = assert(io.open(path, "rb"))
		local size = file:seek("end")
		file:close()
		return size
	end

	--- The globals a saved file sets, read in a sandbox: `{ [globalName] = value }`.
	function Report.LoadSavedFile(path)
		local chunk = assert(loadfile(path))
		local globals = {}
		setfenv(chunk, globals)
		chunk()
		return globals
	end

	--- Constants the whole file costs: its globals share one chunk, so their names count once each.
	function Report.CountFile(globals)
		return Report.SFL.CountConstants(globals)
	end

	--- True when luac5.1 compiles the file, else false and its message.
	function Report.Compiles(path)
		local probe = io.popen('luac5.1 -p "' .. path .. '" 2>&1')
		local output = probe:read("*a")
		probe:close()
		if output == "" then
			return true
		end
		return false, (output:gsub("%s+$", ""))
	end

	-- Keys that are ids, timestamps or storage keys are one section: "*".
	local function sectionName(key)
		if type(key) == "number" then
			return "#"
		end
		if #key > 24 or key:find("^[%d%-]") or key:find("[:%-]") or key:find("^[nogpf]%d+$") then
			return "*"
		end
		return key
	end

	local function noteSection(owners, value, section)
		local valueType = type(value)
		if valueType ~= "string" and valueType ~= "number" then
			return
		end
		local key = valueType:sub(1, 1) .. tostring(value)
		local owner = owners[key]
		if owner == nil then
			owners[key] = section
		elseif owner ~= section then
			owners[key] = false
		end
	end

	local function walkSections(t, path, depth, owners)
		local arrayLength = #t
		local section = table.concat(path, "/", 1, math.min(#path, depth))
		for key, value in pairs(t) do
			if not (type(key) == "number" and key >= 1 and key <= arrayLength and key % 1 == 0) then
				noteSection(owners, key, section)
			end
			if type(value) == "table" then
				path[#path + 1] = sectionName(key)
				walkSections(value, path, depth, owners)
				path[#path] = nil
			else
				noteSection(owners, value, section)
			end
		end
	end

	--- Sections of the file (keys down to `depth`, ids folded into "*"), most expensive first:
	--- `{ section, only = constants found in that section and nowhere else }`.
	function Report.SectionCosts(globals, depth)
		local owners = {}
		for name, value in pairs(globals) do
			if type(value) == "table" then
				walkSections(value, { name }, depth, owners)
			end
		end
		local only = {}
		for _, owner in pairs(owners) do
			if owner then
				only[owner] = (only[owner] or 0) + 1
			end
		end
		local rows = {}
		for section, count in pairs(only) do
			rows[#rows + 1] = { section = section, only = count }
		end
		table.sort(rows, function(a, b) return a.only > b.only end)
		return rows
	end

	-- The game writes one key per line without indenting, and array entries with their position.
	local function writeValue(out, value)
		local valueType = type(value)
		if valueType == "string" then
			out[#out + 1] = string.format("%q", value)
		elseif valueType == "number" then
			out[#out + 1] = value % 1 == 0 and string.format("%d", value) or string.format("%.14g", value)
		elseif valueType == "table" then
			out[#out + 1] = "{\n"
			local arrayLength = #value
			for index = 1, arrayLength do
				writeValue(out, value[index])
				out[#out + 1] = ", -- [" .. index .. "]\n"
			end
			for _, key in ipairs(Report.SortedKeys(value)) do
				if not (type(key) == "number" and key >= 1 and key <= arrayLength and key % 1 == 0) then
					out[#out + 1] = "["
					writeValue(out, key)
					out[#out + 1] = "] = "
					writeValue(out, value[key])
					out[#out + 1] = ",\n"
				end
			end
			out[#out + 1] = "}"
		else
			out[#out + 1] = tostring(value)
		end
	end

	--- Writes `globals` as a saved file the way the game does: one `Name = value` per global.
	function Report.WriteSavedFile(globals, path)
		local out = {}
		for _, name in ipairs(Report.SortedKeys(globals)) do
			out[#out + 1] = name .. " = "
			writeValue(out, globals[name])
			out[#out + 1] = "\n"
		end
		local file = assert(io.open(path, "w"))
		file:write(table.concat(out))
		file:close()
	end

	--- The addon's saved-data code with the game stubbed, for simulating scans: the core files the
	--- auction module needs and the auction module itself. `clock.now` is the game's time.
	function Report.LoadAuctionAddon(region, realm, clock)
		_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
		_G.C_Timer = { After = function(_, callback) callback() end }
		_G.CreateFrame = function() return {} end
		_G.GetServerTime = function() return clock.now end
		_G.time = function() return clock.now end
		_G.GetCurrentRegion = function() return tonumber(region) or region end
		_G.GetNormalizedRealmID = function() return realm end
		local pe = {}
		local addons = repo .. "/src/"
		for _, path in ipairs({
			"Tradewright/src/core/Tradewright.lua", "Tradewright/src/util/Tradewright_ForeverLogic.lua",
			"Tradewright/src/util/Tradewright_SavedFormatLogic.lua", "Tradewright/src/util/Tradewright_DailyPackLogic.lua",
			"Tradewright/src/util/Tradewright_MarketSignals.lua", "Tradewright/src/util/Tradewright_MarketLogic.lua",
			"Tradewright/src/util/Tradewright_AuctionFormatLogic.lua", "Tradewright/src/util/Tradewright_CoreHelpers.lua",
			"Tradewright/src/util/Tradewright_Util.lua", "Tradewright/src/core/Tradewright_Data.lua",
		}) do
			assert(loadfile(addons .. path))("Tradewright", pe)
		end
		for _, path in ipairs(dofile(repo .. "/src/Tradewright/tests/auction_data_files.lua")(addons)) do
			assert(loadfile(addons .. path))("Tradewright", pe)
		end
		for _, file in ipairs({ "Tradewright_PriceSteps.lua", "Tradewright_PriceHistory.lua" }) do
			assert(loadfile(addons .. "Tradewright_AuctionData/src/modules/" .. file))("Tradewright", pe)
		end
		pe.GetSetting = function(_, _, default) return default end
		pe.DebugLog = function() end
		pe.PrintMessage = function() end
		pe.LedgerPurchaseStats = function() return nil end
		pe.LedgerSaleStats = function() return nil end
		return pe
	end

	return Report
end
