local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- Keeps the saved auction file under what the game can load. A file past the limit is refused at
-- the next login and the addon starts empty, so when the file comes close the oldest prices go:
-- hourly days first (they are kept as daily prices), then the items seen longest ago. Dropping old
-- daily days would free almost nothing: an item's daily prices are one string however many days.
local SFL = Tradewright.SavedFormatLogic
local AFL = Tradewright.AuctionFormatLogic

local AUCTION_FILE = "Tradewright_AuctionData"
-- Above this share of the limit the oldest prices are trimmed, down to the second share.
local TRIM_ABOVE, TRIM_TO = 0.8, 0.7
-- Above this share Settings shows the share in the warning colour.
local WARN_ABOVE = 0.7
-- Above this share a login counts the file again, even when no day was rolled up since the last count.
local RECOUNT_AT_LOGIN_ABOVE = 0.7
-- Share of the listings removed at a time once hourly prices are down to the rolled-up days, and
-- the least, so a small file still gets somewhere.
local STALE_LISTING_SHARE, MIN_STALE_LISTINGS = 0.05, 100
local DAY = 24 * 3600

local function countShare(pe)
	local share = SFL.ShareOfLimit(pe:CountSavedGlobals({ "TradewrightAuctionDB" }))
	pe:SetSavedFileShare(AUCTION_FILE, share)
	return share
end

local function listingCount(auction)
	local count = 0
	for _ in pairs(auction.indexes.byItemID or {}) do
		count = count + 1
	end
	return count
end

-- Removes the stalest listings (none seen today) and rebuilds the item index. Returns how many.
local function removeStalest(pe, auction)
	local count = math.max(MIN_STALE_LISTINGS, math.floor(listingCount(auction) * STALE_LISTING_SHARE))
	local today = math.floor(Tradewright:Now() / DAY) * DAY
	local removed = AFL.RemoveStalestListings(auction, count, today)
	auction.indexes.byItemID = nil
	pe:InitAuctionDB()
	return removed
end

-- Runs inside RunInBackground. Returns the hourly days and the listings removed.
local function trimToFit(pe)
	local trimmed = { hourly = 0, listings = 0 }
	local share = countShare(pe)
	if share < TRIM_ABOVE then
		return trimmed
	end
	local auction = pe:InitAuctionDB()
	while share > TRIM_TO do
		if AFL.DropOldestHourlyDay(auction.history) then
			trimmed.hourly = trimmed.hourly + 1
		else
			local removed = removeStalest(pe, auction)
			if removed == 0 then
				break
			end
			trimmed.listings = trimmed.listings + removed
		end
		share = countShare(pe)
	end
	pe:ClearDailyPriceCache()
	return trimmed
end

local HOURLY_TRIMMED = L["Saved prices were near what the game can load: the oldest %d days of hourly prices were removed. Daily prices keep those days."]
local LISTINGS_TRIMMED = L["Saved prices were near what the game can load: the prices of the %d items seen longest ago were removed."]

local function reportTrim(pe, trimmed)
	if trimmed.hourly > 0 then
		pe:PrintMessage(string.format(HOURLY_TRIMMED, trimmed.hourly))
	end
	if trimmed.listings > 0 then
		pe:PrintMessage(string.format(LISTINGS_TRIMMED, trimmed.listings))
	end
end

--- Counts the saved auction file in the background and trims the oldest prices when it is close to
--- the limit. Runs after each full scan and after the daily rollup at login. With `onlyWhenDue` (a
--- login on a day already rolled up) it counts only when no count is saved or the last one was close
--- to the limit: counting a big file takes a second of background work, and little was added since.
function Tradewright:GuardAuctionStorage(onlyWhenDue)
	local state, share = self:GetState(), self:GetSavedFileShare(AUCTION_FILE)
	if state.auctionStorageGuardRunning or (onlyWhenDue and share and share <= RECOUNT_AT_LOGIN_ABOVE) then
		return
	end
	state.auctionStorageGuardRunning = true
	self:RunInBackground(function()
		return trimToFit(self)
	end, function(trimmed)
		state.auctionStorageGuardRunning = nil
		if trimmed then
			reportTrim(self, trimmed)
		end
	end, "Counting saved prices")
end

--- The Settings line on how full the saved prices are.
function Tradewright:GetSavedPriceShareText()
	local share = self:GetSavedFileShare(AUCTION_FILE)
	if not share then
		return L["Saved prices: counted after the next login or full scan."]
	end
	local text = string.format(L["Saved prices: %d%% of what the game can load."], math.floor(share * 100 + 0.5))
	return share > WARN_ABOVE and self:Colorize(text, "warning") or text
end
