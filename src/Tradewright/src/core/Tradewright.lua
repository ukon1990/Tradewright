local _, addonTable = ...

local Tradewright = _G.Tradewright or addonTable or {}
_G.Tradewright = Tradewright

-- The version is written in one place, the TOC (`npm run release` sets it).
-- Older clients have the global function instead of C_AddOns.
local getAddOnMetadata = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
Tradewright.VERSION = getAddOnMetadata and getAddOnMetadata("Tradewright", "Version") or "unknown"
Tradewright.SCHEMA_VERSION = 13
-- The name players see: window titles, tooltip headers, the chat prefix.
Tradewright.DISPLAY_NAME = "Tradewright"
-- The window title, the minimap button and the box shown when a module is missing.
Tradewright.ADDON_ICON = "Interface\\AddOns\\Tradewright\\media\\logo"
-- Forever shares retail's project ID; detect by interface band via ForeverLogic (loaded next).
-- Temporary defaults until Tradewright_ForeverLogic.lua runs ApplyClientFlags.
local interfaceVersion = select(4, GetBuildInfo()) or 0
Tradewright.IS_FOREVER = interfaceVersion >= 16000 and interfaceVersion < 17000
Tradewright.IS_RETAIL = (WOW_PROJECT_ID == WOW_PROJECT_MAINLINE) and not Tradewright.IS_FOREVER
Tradewright.IS_SUPPORTED = Tradewright.IS_RETAIL or Tradewright.IS_FOREVER
-- Days of hourly prices kept unless the player picks another (Settings), and the longest choice.
-- Older days live on as daily prices, so the default stays short: hourly prices fill saved files fastest.
Tradewright.HOURLY_RETENTION_DEFAULT_DAYS = 7
Tradewright.HOURLY_RETENTION_MAX_DAYS = 14
-- Days an item's latest AH price and its price steps are kept after its last scan, whatever the
-- hourly setting: rarely listed items stay priced between scans.
Tradewright.LATEST_PRICE_RETENTION_DAYS = 30
-- Daily prices: one point a day for the last DAILY_POINT_DAYS days, one a week before that, kept
-- this many days unless the player picks another. A year of retail prices makes the auction file
-- about 140 MB, slow to load and save, so the default is half a year and a year is a choice.
Tradewright.DAILY_POINT_DAYS = 90
Tradewright.DAILY_RETENTION_DEFAULT_DAYS = 180
-- The auction house's share of a sale when nothing better is known (see Tradewright:GetAuctionCut).
Tradewright.DEFAULT_AUCTION_CUT = 0.05
-- A price at or under this share of the market price is unusually low (Settings can change it, 0 is off).
Tradewright.DEFAULT_DUMP_LOW_FACTOR = 0.35
-- How far up the listings above the cheapest the market price is read (Settings can change it).
Tradewright.DEFAULT_MARKET_PRICE_SHARE = 0.25
Tradewright.SCAN_WAIT_SECONDS = 0.25
Tradewright.MAX_SANITIZE_DEPTH = 8
Tradewright.MAX_EXPORT_BYTES = 2 * 1024 * 1024
Tradewright.MAX_SAVEDEXPORT_BYTES = Tradewright.MAX_EXPORT_BYTES
Tradewright.COPYBOX_PREVIEW_BYTES = 48 * 1024
Tradewright.COPYBOX_PAGE_BYTES = 48 * 1024
Tradewright.JSON_ENCODE_YIELD_STEPS = 1000
Tradewright.EXPORT_PROGRESS_STAGE_COUNT = 2
Tradewright.EXPORT_PROGRESS_GATHER_WEIGHT = 0.30
Tradewright.EXPORT_PROGRESS_GATHER_CREEP_CAP = 0.95
Tradewright.EXPORT_PROGRESS_GATHER_CREEP_MAX_SEC = 5
Tradewright.EXPORT_PROGRESS_ENCODE_PROGRESS_K = 80000
Tradewright.DASHBOARD_ACCOUNT_KEY = "__AH_ACCOUNT__"
Tradewright.EXPORT_FORMAT = "AHCBOR1"
Tradewright.frame = Tradewright.frame or CreateFrame("Frame")

--- Server time, so timestamps saved by every character and module share one clock.
function Tradewright:Now()
	return (GetServerTime and GetServerTime()) or time()
end

function Tradewright:PrintMessage(message)
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd100" .. self.DISPLAY_NAME .. "|r: " .. tostring(message))
end

--- Inside work run by RunInBackground: lets the runner pause here once the frame's time is used, so a
--- long loop spreads over frames. Anywhere else it does nothing, so code that also runs at once can
--- call it in its loops. Never under pcall inside background work: Lua 5.1 cannot yield across it.
function Tradewright.GiveWay()
	if coroutine.running() then
		coroutine.yield()
	end
end

--- The debug log lives in the Professions module, which loads after this one and after Auction
--- Data. Until it replaces this, log calls made while those modules start up do nothing.
function Tradewright:DebugLog() end

-- The reagent bag's index when this client has one: from Enum.BagIndex, else bag 5 when it has slots.
local function reagentBagIndex()
	local reagent = Enum and Enum.BagIndex and tonumber(Enum.BagIndex.ReagentBag)
	if reagent then
		return reagent
	end
	local slots = C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(5)
	return (tonumber(slots) or 0) > 0 and 5 or nil
end

--- Highest bag index the player carries: backpack 0, bags 1-4, and the reagent bag when the client
--- has one. Every bag walk (mail, auction, inventory) goes 0..this.
function Tradewright:GetLastBagIndex()
	return math.max(4, tonumber(NUM_BAG_SLOTS) or 4, reagentBagIndex() or 0)
end
