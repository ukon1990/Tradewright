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

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All buy key tests passed")
