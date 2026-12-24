local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Brings each saved file up to the newest format when its addon loads, before anything reads it.
-- The steps themselves are in SavedFormatLogic and the Logic file of each saved shape.
local SFL = Tradewright.SavedFormatLogic

-- The saved globals each addon of the pack loads. TradewrightLastExport is the last export, not
-- data, and TradewrightItemNamesDB a cache of item names the game
-- gives again; the bag module's old file is taken over by the inventory module and emptied, so it has none.
local SAVED_FILES_BY_ADDON = {
	Tradewright = { "TradewrightDB", "TradewrightSourcesDB", "TradewrightCartDB" },
	Tradewright_AuctionData = { "TradewrightAuctionDB" },
	Tradewright_Professions = { "TradewrightProfessionsDB" },
	Tradewright_Inventory = { "TradewrightInventoryDB" },
}

local function now()
	return debugprofilestop and debugprofilestop() or 0
end

local function migrateFile(pe, name)
	-- The module that owns a file adds its steps when its files load; none yet is version 0.
	local steps = SFL.STEPS[name] or {}
	if pe:IsNewSavedFile(name) then
		_G[name] = _G[name] or {}
		SFL.Stamp(_G[name], steps)
		return
	end
	local started = now()
	local result = SFL.Migrate(_G[name], steps, pe)
	result.name, result.ms = name, now() - started
	if #result.ran > 0 or result.newer or result.failed then
		pe.savedFormatResults = pe.savedFormatResults or {}
		pe.savedFormatResults[#pe.savedFormatResults + 1] = result
	end
end

--- Runs the steps of every saved file `addonName` loads. Call when the addon has loaded, before InitDB.
function Tradewright:MigrateSavedFiles(addonName)
	for _, name in ipairs(SAVED_FILES_BY_ADDON[addonName] or {}) do
		migrateFile(self, name)
	end
end

--- At login, once chat works: a line for saved data from a newer Tradewright or a step that failed,
--- and a debug line for every file brought up to date.
function Tradewright:ReportSavedFormatResults()
	for _, result in ipairs(self.savedFormatResults or {}) do
		if result.newer then
			self:PrintMessage(string.format(L["The saved data in %s is from a newer Tradewright. Update Tradewright to use all of it."],
				result.name))
		elseif result.failed then
			self:PrintMessage(string.format(L["Could not bring the saved data in %s up to date (step %d). It is tried again at the next login; please report this."],
				result.name, result.failed))
			self:DebugLog("Saved", "saved data step failed", { result.name, tostring(result.err) })
		end
		if #result.ran > 0 then
			self:DebugLog("Saved", "saved data brought up to date",
				{ result.name, string.format("steps=%s ms=%d", table.concat(result.ran, ","), result.ms) })
		end
	end
	self.savedFormatResults = nil
end
