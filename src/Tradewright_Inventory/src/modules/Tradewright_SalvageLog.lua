local _, Tradewright = ...

-- The salvage log: each disenchant, prospect and mill of every character, saved for the account in
-- TradewrightInventoryDB.salvageLog (format in Tradewright_SalvageLogLogic.lua). An entry is priced
-- when it is written and again after each full scan that ended nearer to it, so its profit uses the
-- prices of the scan closest in time, before or after.

local SalvageLogLogic = Tradewright.SalvageLogLogic

local function savedLog(pe)
	if not pe.inventoryDb then
		pe:InitDB()
	end
	pe.inventoryDb.salvageLog = pe.inventoryDb.salvageLog or {}
	return pe.inventoryDb.salvageLog
end

-- What one item counts for: the better of its AH price after the cut and its vendor price, the same
-- value the Owned view compares destroying against.
local function priceOf(itemID)
	return Tradewright:GetSalvagedItemValue(itemID)
end

--- Writes down one salvage outcome of the logged-in character: `outcome = { inputItemID,
--- inputCount, results, casts }` (see Tradewright_SalvageSightings.lua).
function Tradewright:RecordSalvageLogEntry(action, outcome)
	local entry = {
		t = self:Now(), a = action, id = outcome.inputItemID, n = outcome.inputCount, c = outcome.casts or 1,
		who = self:GetCharacterKey(), r = outcome.results,
	}
	-- Tradewright_AuctionData may be switched off: then no scan is known and a later one reprices.
	SalvageLogLogic.Price(entry, priceOf, self.GetLastFullAuctionScanAt and self:GetLastFullAuctionScanAt() or nil)
	SalvageLogLogic.Add(savedLog(self), entry, entry.t)
	-- The tab reads every character's holdings: while destroys follow one another, redraw it once.
	if self.SalvageTab and self.ui and self.ui.salvagePanel and self.ui.salvagePanel:IsVisible() then
		self:RunWhenQuiet("salvageTab", 1, 5, function()
			if self.ui.salvagePanel:IsVisible() then
				self.SalvageTab:Refresh()
			end
		end)
	end
end

--- Called when a full scan has ended at `scanAt`: the entries it is nearer to take its prices.
function Tradewright:RepriceSalvageLog(scanAt)
	SalvageLogLogic.Reprice(savedLog(self), scanAt, priceOf)
end

--- The saved entries of `action` (nil: all) made at `since` or later, newest first.
function Tradewright:GetSalvageLogEntries(action, since)
	return SalvageLogLogic.Filter(savedLog(self), action, since)
end
