local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- How full each saved file is against what the game can load (SavedFormatLogic.CountConstants).
-- Counting a big file takes a moment, so it runs in a coroutine spread over frames.
local SFL = Tradewright.SavedFormatLogic

-- The saved globals of each saved file, as `/tw storage` lists them. One file's globals share one
-- chunk when the game loads it, so they are counted together.
local SAVED_FILES = {
	{ file = "Tradewright", globals = { "TradewrightDB", "TradewrightLastExport", "TradewrightSourcesDB", "TradewrightCartDB" } },
	{ file = "Tradewright_AuctionData", globals = { "TradewrightAuctionDB" } },
	{ file = "Tradewright_Professions", globals = { "TradewrightProfessionsDB" } },
	{ file = "Tradewright_Inventory", globals = { "TradewrightInventoryDB" } },
}

--- Constants the saved file holding `globalNames` costs. Call inside RunInBackground: it gives way
--- every few thousand values. Tables the addon keeps only in memory (`UnsavedTables`) are left out.
function Tradewright:CountSavedGlobals(globalNames)
	local globals = {}
	for _, name in ipairs(globalNames) do
		globals[name] = _G[name]
	end
	return SFL.CountConstants(globals, nil, coroutine.yield, self:UnsavedTables())
end

--- Tables inside saved globals that are left out of the file at logout, as a set.
function Tradewright:UnsavedTables()
	local unsaved = {}
	local auction = self.db and self.db.auction
	local index = type(auction) == "table" and type(auction.indexes) == "table" and auction.indexes.byItemID
	if index then
		unsaved[index] = true
	end
	return unsaved
end

--- The last counted share of the limit for a module's saved file (see SAVED_FILES), or nil. Kept in
--- `TradewrightDB.meta`, so a login can tell whether the auction file needs counting again.
function Tradewright:GetSavedFileShare(file)
	local meta = self.baseDb and self.baseDb.meta
	return meta and meta.savedFileShares and meta.savedFileShares[file]
end

function Tradewright:SetSavedFileShare(file, share)
	local meta = self.baseDb and self.baseDb.meta
	if meta then
		meta.savedFileShares = meta.savedFileShares or {}
		-- A tenth of a percent is plenty, and a short number in the saved file.
		meta.savedFileShares[file] = share and math.floor(share * 1000 + 0.5) / 1000
	end
end

local function printShares(pe, counts)
	for _, entry in ipairs(SAVED_FILES) do
		local count = counts[entry.file]
		if count then
			pe:PrintMessage(string.format(L["%s: %d%% of what the game can load (%s different values)."], entry.file,
				math.floor(SFL.ShareOfLimit(count) * 100 + 0.5), pe:FormatNumberGrouped(count)))
		end
	end
end

--- `/tw storage`: one chat line per saved file with how full it is.
function Tradewright:PrintSavedFileShares()
	self:PrintMessage(L["Counting the saved data…"])
	self:RunInBackground(function()
		local counts = {}
		for _, entry in ipairs(SAVED_FILES) do
			if _G[entry.globals[1]] ~= nil then
				counts[entry.file] = self:CountSavedGlobals(entry.globals)
				self:SetSavedFileShare(entry.file, SFL.ShareOfLimit(counts[entry.file]))
			end
		end
		return counts
	end, function(counts)
		if counts then
			printShares(self, counts)
		end
	end, "Counting saved files")
end
