-- Run with: lua5.1 tests/test_auction_buy_key.lua (from Tradewright root)
-- The buy key against a stubbed classic auction list: which row it bids on, the row the player
-- picked, the max price per item, and one bid per answer from the list.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."
local repo = root .. "/.."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

-- The auction list: `{ itemID, buyout, count, owner }` per row.
local list = {}
local bids, hooks, now, eventFrame = {}, {}, 100, nil
_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
_G.C_Timer = { After = function() end }
_G.GetTime = function() return now end
_G.UnitName = function() return "Me" end
_G.GetNumAuctionItems = function() return #list end
_G.GetAuctionItemInfo = function(_, index)
	local row = list[index]
	return "Item " .. row[1], nil, row[3] or 1, nil, nil, nil, nil, nil, nil, row[2], nil, nil, nil, row[4] or "Seller",
		nil, nil, row[1]
end
_G.SetSelectedAuctionItem = function(listType, index)
	for _, hook in ipairs(hooks) do
		hook(listType, index)
	end
end
_G.PlaceAuctionBid = function(_, index, amount) bids[#bids + 1] = { index = index, amount = amount } end
_G.hooksecurefunc = function(_, hook) hooks[#hooks + 1] = hook end
_G.CreateFrame = function()
	eventFrame = { RegisterEvent = function() end, SetScript = function(self, _, handler) self.onEvent = handler end }
	return eventFrame
end

local pe = {}
for _, path in ipairs({
	"Tradewright/src/core/Tradewright.lua",
	"Tradewright/src/util/Tradewright_AuctionLogic.lua",
	"Tradewright_AuctionData/src/modules/Tradewright_AuctionBuyKey.lua",
}) do
	local chunk = assert(loadfile(repo .. "/" .. path))
	chunk("Tradewright", pe)
end

local state, messages = {}, {}
pe.GetState = function() return state end
pe.IsAuctionHouseFrameOpen = function() return true end
pe.PrintMessage = function(_, message) messages[#messages + 1] = message end
pe.RefreshAuctionBuyMaxBox = function() end
local function listUpdated()
	now = now + 0.2
	eventFrame.onEvent(eventFrame, "AUCTION_ITEM_LIST_UPDATE")
end
local function lastBid()
	return bids[#bids] or {}
end

list = { { 7, 288 }, { 7, 288 }, { 7, 288 }, { 7, 900 } }
pe:PressAuctionBuyKey()
check("Buy key: the first row by default, at its buyout", #bids == 1 and lastBid().index == 1 and lastBid().amount == 288)
pe:PressAuctionBuyKey()
check("Buy key: no second bid before the list answers", #bids == 1)
now = now + 2
pe:PressAuctionBuyKey()
check("Buy key: a bid the list never answered stops blocking", #bids == 2)
listUpdated()

SetSelectedAuctionItem("list", 3)
pe:PressAuctionBuyKey()
check("Buy key: buys at the row the player clicked", lastBid().index == 3)
table.remove(list, 3)
listUpdated()
pe:PressAuctionBuyKey()
check("Buy key: keeps buying at that row once the list moves up", lastBid().index == 3 and lastBid().amount == 900)
listUpdated()

pe:SetAuctionBuyMaxEach(7, 500)
pe:PressAuctionBuyKey()
check("Buy key: a row over the max goes to the nearest one under it", lastBid().index == 2 and lastBid().amount == 288)
listUpdated()

local before = #bids
pe:SetAuctionBuyMaxEach(7, 100)
pe:PressAuctionBuyKey()
check("Buy key: nothing under the max buys nothing and says so", #bids == before and messages[#messages]:find("1s") ~= nil)
pe:SetAuctionBuyMaxEach(7, nil)

pe.GetSalvageInput = function() return { quality = 2 } end
pe.GetSalvageValue = function() return { value = 1000 } end
pe.GetSalvageBuyMargin = function() return 0.15 end
local maxEach, source = pe:GetAuctionBuyMaxEach(7)
check("Max price: the disenchant value less the margin by default", maxEach == 850 and source == "disenchant")
pe:SetAuctionBuyMaxEach(7, 600)
maxEach, source = pe:GetAuctionBuyMaxEach(7)
check("Max price: a typed max comes first", maxEach == 600 and source == "typed")
pe:SetAuctionBuyMaxEach(7, nil)
pe.GetOpportunityBuyMaxEach = function() return 700 end
maxEach, source = pe:GetAuctionBuyMaxEach(7)
check("Max price: an opportunity's price comes before the disenchant value", maxEach == 700 and source == "opportunity")
pe.GetOpportunityBuyMaxEach = nil
pe:SetAuctionBuyMaxEach(7, 600)

list = { { 9, 50 }, { 9, 60 } }
listUpdated()
pe:PressAuctionBuyKey()
check("Buy key: another item's list starts again at its first row", lastBid().index == 1 and lastBid().amount == 50)
listUpdated()

list = { { 9, 50, 1, "Me" }, { 9, 60 } }
pe:PressAuctionBuyKey()
check("Buy key: passes over the player's own auction", lastBid().index == 2)
listUpdated()

before = #bids
pe.IsAuctionHouseFrameOpen = function() return false end
pe:PressAuctionBuyKey()
check("Buy key: does nothing with the auction house closed", #bids == before)

-- The modern buy page, as Forever shows it: results from C_AuctionHouse, bids by auction id.
pe.IsAuctionHouseFrameOpen = function() return true end
pe:SetAuctionBuyMaxEach(11, nil)
local results, placed, selectedEntry = {}, {}, nil
_G.C_AuctionHouse = {
	GetNumItemSearchResults = function() return #results end,
	GetItemSearchResultInfo = function(_, index) return results[index] end,
	PlaceBid = function(auctionID, amount) placed[#placed + 1] = { auctionID = auctionID, amount = amount } end,
}
_G.AuctionHouseFrame = { ItemBuyFrame = {
	IsVisible = function() return true end,
	GetItemKey = function() return { itemID = 11 } end,
	ItemList = { GetSelectedEntry = function() return selectedEntry end },
} }
local function result(auctionID, buyout, own)
	return { auctionID = auctionID, buyoutAmount = buyout, quantity = 1, containsOwnerItem = own }
end
local function searchUpdated()
	now = now + 0.2
	eventFrame.onEvent(eventFrame, "ITEM_SEARCH_RESULTS_UPDATED")
end
local function lastPlaced()
	return placed[#placed] or {}
end
pe.GetSalvageInput = function() return nil end
before = #bids

results = { result(101, 1500, true), result(102, 1500), result(103, 1500), result(104, 9000) }
pe:PressAuctionBuyKey()
check("Buy page: bids on the first auction not the player's own, at its buyout",
	lastPlaced().auctionID == 102 and lastPlaced().amount == 1500 and #bids == before)
searchUpdated()

selectedEntry = results[3]
pe:PressAuctionBuyKey()
check("Buy page: buys the auction the player clicked", lastPlaced().auctionID == 103)
table.remove(results, 3)
searchUpdated()
pe:PressAuctionBuyKey()
check("Buy page: keeps buying at that row once the auction is gone", lastPlaced().auctionID == 104)
searchUpdated()

pe:SetAuctionBuyMaxEach(11, 2000)
selectedEntry = nil
local placedBefore = #placed
results = { result(201, 9000) }
pe:PressAuctionBuyKey()
check("Buy page: nothing under the max buys nothing", #placed == placedBefore)

-- A cart line of the item: its max price, and its group's budget for a whole auction.
pe:SetAuctionBuyMaxEach(11, nil)
local cartLimit = { maxEach = 3000, room = 4000 }
pe.GetCartBuyLimit = function() return cartLimit end
local cartMax, cartSource = pe:GetAuctionBuyMaxEach(11)
check("Max price: a cart line's max comes after a typed one", cartMax == 3000 and cartSource == "cart")
results = { { auctionID = 301, buyoutAmount = 5000, quantity = 2 }, result(302, 2500), result(303, 3500) }
searchUpdated()
pe:PressAuctionBuyKey()
check("Cart: a stack over the group's budget is passed over", lastPlaced().auctionID == 302)
searchUpdated()
cartLimit = { spent = true }
placedBefore = #placed
pe:PressAuctionBuyKey()
check("Cart: a spent budget buys nothing and says so", #placed == placedBefore and messages[#messages]:find("budget") ~= nil)
pe.GetCartBuyLimit = nil

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All buy key tests passed")
