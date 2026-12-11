-- Run with: lua5.1 tests/test_auction_data.lua (from Tradewright root)
-- Loads the real core and auction module files with stubbed WoW globals.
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

local timers = {}
_G.C_Timer = { After = function(_, callback) timers[#timers + 1] = callback end }
_G.GetBuildInfo = function() return "1.16.1", "1", "", 16001 end
_G.CreateFrame = function() return {} end
_G.GetServerTime = function() return 1700000000 end

local pe = {}
local function load(path)
	local chunk, err = loadfile(repo .. "/" .. path)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
load("Tradewright/src/core/Tradewright.lua")
load("Tradewright/src/util/Tradewright_ForeverLogic.lua")
load("Tradewright/src/util/Tradewright_CoreHelpers.lua")
load("Tradewright/src/util/Tradewright_Util.lua")
load("Tradewright/src/util/Tradewright_JsonCodec.lua")
load("Tradewright/src/util/Tradewright_ItemInfo.lua")
load("Tradewright/src/core/Tradewright_Data.lua")
load("Tradewright/src/core/Tradewright_ProfessionSpecTree.lua")
load("Tradewright/src/core/Tradewright_ProfessionScan.lua")
load("Tradewright/src/core/Tradewright_ExportBuild.lua")
load("Tradewright/src/core/Tradewright_CopyBox.lua")
load("Tradewright/src/core/Tradewright_SlashCommands.lua")
for _, path in ipairs(dofile(root .. "/tests/auction_data_files.lua")(repo)) do
	load(path)
end

local messages = {}
pe.PrintMessage = function(_, message) messages[#messages + 1] = message end
local function printed(pattern)
	for _, message in ipairs(messages) do
		if message:find(pattern) then
			return true
		end
	end
	return false
end
local function runTimers()
	while #timers > 0 do
		table.remove(timers, 1)()
	end
end

-- Shared clock
check("Now uses server time", pe:Now() == 1700000000)

-- /tw auction dump
pe.RefreshAuctionHousePanel = function() end
pe.FormatNumberGrouped = function(_, value) return tostring(value) end
pe.PrimeAuctionPanelRows = function() end
pe.StopAuctionScanForDump = function() end
pe.GetSetting = function(_, _, default) return default end
pe.PersistAuctionDumpObservation = function() return true end
local dumpRows = { { itemID = 2589, currentPrice = 100 } }
pe.CollectVisibleAuctionDumpRows = function() return dumpRows end

pe:HandleAuctionSlash("dump")
check("Dump prints started", printed("^Saving the shown prices"), messages[1])
check("Dump is not complete before it ran", not printed("saved"))
runTimers()
check("Dump prints complete after it ran", printed("^Shown prices saved: 1"), messages[#messages])

messages = {}
pe:GetState().auctionDump.running = true
pe:HandleAuctionSlash("dump")
check("Refused dump prints the reason", printed("already running"))
check("Refused dump prints no started or completed line", #messages == 1, table.concat(messages, " | "))
pe:GetState().auctionDump.running = false

messages = {}
dumpRows = {}
pe:HandleAuctionSlash("dump")
check("Empty dump completes without a started line", printed("^No shown prices to save") and not printed("^Saving"))

messages = {}
pe.QueueCraftEconomyAuctionRefresh = function() end
pe:HandleAuctionSlash("refresh crafts")
check("Refresh crafts confirms", printed("^Checking craft prices%."))

-- Commodity purchase from the shopping cart: the first click starts it, the quote arms the second.
load("Tradewright/src/util/Tradewright_CartLogic.lua")
local calls, now = {}, 10
_G.GetTime = function() return now end
_G.C_AuctionHouse = {
	StartCommoditiesPurchase = function() calls[#calls + 1] = "start" end,
	ConfirmCommoditiesPurchase = function(itemID, quantity)
		calls[#calls + 1] = "confirm"
		pe:GetState().auctionCartPendingConfirm = { itemID = itemID, quantity = quantity } -- as the game hook does
	end,
	CancelCommoditiesPurchase = function() calls[#calls + 1] = "cancel" end,
}
local function callsWere(text)
	local done = table.concat(calls, ",") == text
	calls, messages = {}, {}
	return done
end
pe.PauseAuctionScanForManualBuy = function() end
pe.SearchAuctionCartRow = function() return false end
pe.GetLiveAuctionSearchAggregate = function() return { kind = "commodity", tiers = { { unitPrice = 100, quantity = 9 } } } end
pe.GetItemDisplayName = function() return "Item" end
pe.ScheduleAuctionCartPurchaseRefresh = function() end
pe.AuctionLogic = pe.AuctionLogic or { MoneyText = tostring }
local cartRow = { itemID = 2589, quantityToBuy = 3 }

pe.IS_RETAIL = false
check("Forever cart buy is refused and calls no purchase API", pe:TryBuyAuctionCartRow(cartRow) == false and callsWere(""))

pe.IS_RETAIL = true
check("Buy: the first click only starts the purchase", pe:TryBuyAuctionCartRow(cartRow) == true and callsWere("start"))
check("Buy: another buy while the price is awaited is refused", pe:TryBuyAuctionCartRow(cartRow) == false
	and printed("waiting for its price") and callsWere(""))
pe:OnCommodityPriceUpdated(100, 300)
check("Buy: the quote arms the confirm click", pe:GetAuctionCartConfirmText(2589) == "Confirm: Item × 3 for 300" and callsWere(""))
check("Buy: the second click confirms", pe:TryBuyAuctionCartRow(cartRow) == true and callsWere("confirm"))
runTimers()

pe:TryBuyAuctionCartRow(cartRow)
pe:OnCommodityPriceUpdated(100, 300)
now = 70
check("Buy: a confirm after the quote lapsed cancels", pe:TryBuyAuctionCartRow(cartRow) == false and printed("too old")
	and callsWere("start,cancel"))
now = 10
pe:TryBuyAuctionCartRow(cartRow)
now = 14
pe:OnCommodityPriceUpdated(100, 300)
check("Buy: a late quote cancels", printed("did not arrive in time") and callsWere("start,cancel"))
now = 10
pe:TryBuyAuctionCartRow(cartRow)
pe:OnCommodityPriceUnavailable()
check("Buy: no price cancels", printed("not available right now") and callsWere("start,cancel"))
pe:TryBuyAuctionCartRow(cartRow)
pe:OnCommodityPriceUpdated(100, 300)
now = 30
pe:OnCommodityPriceUpdated(90, 270)
check("Buy: a cheaper new quote while the confirm waits replaces it", pe:GetAuctionCartConfirmText(2589) == "Confirm: Item × 3 for 270"
	and callsWere("start"))
pe:OnCommodityPriceUpdated(100, 300)
check("Buy: a dearer new quote while the confirm waits cancels", printed("costs more now") and callsWere("cancel")
	and pe:GetAuctionCartConfirmText(2589) == nil)
now = 10

-- Cart lines: 1 craft queue unit at 100 and 2 line units the budget fits for 200 make 300.
pe.FitCartPurchase = function(_, _, quantity) return quantity, 2, 200 end
local lineRow = { itemID = 2589, quantityToBuy = 3, cartLineUnits = 3 }
pe:TryBuyAuctionCartRow(lineRow)
pe:OnCommodityPriceUpdated(110, 330)
check("Buy: a quote over what the search and budget allowed is cancelled", printed("costs more now") and callsWere("start,cancel"))
pe:TryBuyAuctionCartRow(lineRow)
pe:OnCommodityPriceUpdated(100, 300)
pe:TryBuyAuctionCartRow(lineRow)
local pending = pe:GetState().auctionCartPendingConfirm
check("Buy: the confirmed purchase carries the line units and their cost", callsWere("start,confirm")
	and pending.lineUnits == 2 and pending.lineCost == 200)
runTimers()

-- Session lookups use the same item key as the saved data, so a plain item and an all-zero key match.
local zeroFields = { itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
pe:MarkAuctionTargetSearched(2589, zeroFields, "test")
check("All-zero key counts as the plain item searched", pe:HasAuctionTargetBeenSearchedThisSession(2589, nil))
check("Session key is the saved item key", pe:GetAuctionSearchedTargetsState()["2589"] == true)
pe:MarkAuctionTargetSearched(19019, { itemLevel = 71 }, "test")
check("Item level key is kept apart", pe:HasAuctionTargetBeenSearchedThisSession(19019, { itemLevel = 71 })
	and not pe:HasAuctionTargetBeenSearchedThisSession(19019, nil))
check("Search event matches its item key", pe:DoesAuctionSearchEventMatchItem(19019, { itemKey = { itemID = 19019, itemLevel = 71 } }, { itemLevel = 71 }))
check("Search event of another item level does not match",
	not pe:DoesAuctionSearchEventMatchItem(19019, { itemKey = { itemID = 19019, itemLevel = 60 } }, { itemLevel = 71 }))

-- Queued refresh: each priced item adds to one source counter.
pe.MarkAuctionTargetSearched = function() end
pe.DebugLog = function() end
pe.GetItemDisplayName = function() return "Item" end
pe.GetItemEconomySummary = function() return nil end
pe.UpdateAuctionPanelRowPrice = function() end
pe.ContinueQueuedAuctionRefresh = function() end
local refreshState = pe:GetState()
refreshState.auctionSourceCounts = nil
local priceBefore = nil
pe.BuildAuctionPanelPriceState = function() return { currentPrice = priceBefore } end
local function finishWith(priceState)
	pe.ProcessAuctionRefreshItem = function() return priceState end
	pe:FinishQueuedAuctionRefreshItem(2589)
end
finishWith({ currentPrice = 100, currentPriceIsNative = true, currentPriceSource = "snapshot" })
finishWith({ currentPrice = 100, currentPriceSource = "snapshot" })
finishWith({ currentPrice = 100, currentPriceSource = "scan" })
finishWith({ currentPrice = 100 })
finishWith({ currentPrice = 0, currentPriceIsNative = true })
local counts = refreshState.auctionSourceCounts or {}
check("Native price counts as native even when its source says snapshot", counts.native == 1, counts.native)
check("Snapshot price counts as snapshot", counts.snapshot == 1, counts.snapshot)
check("Any other or missing source counts as fallback", counts.fallback == 2, counts.fallback)
check("Unpriced item is not counted and the last price stays", refreshState.auctionLivePriceByItem[2589] == 100)

-- A refresh only counts as a change (and so works out craft profit again) when an item's price differs.
refreshState.auctionPricesChangedInRefresh = false
priceBefore = 100
finishWith({ currentPrice = 100, currentPriceSource = "snapshot" })
check("Same price as before is no change", refreshState.auctionPricesChangedInRefresh == false)
finishWith({ currentPrice = 120, currentPriceSource = "snapshot" })
check("A different price is a change", refreshState.auctionPricesChangedInRefresh == true)
refreshState.auctionPricesChangedInRefresh = false
priceBefore = nil
finishWith({ currentPrice = 120, currentPriceSource = "snapshot" })
check("A price where there was none is a change", refreshState.auctionPricesChangedInRefresh == true)

-- Bulk post: a post from either button (Post next or the game's Create Auction) moves the job on
_G.GetTime = _G.GetTime or function() return 100 end
pe.RecordAuctionTransaction = function() end
local function bulkWaitingFor(itemID, phase)
	pe:GetState().auctionBulk = { running = true, phase = phase, currentItemID = itemID, index = 1, total = 2,
		posted = 0, rows = { { itemID = itemID }, { itemID = 999 } } }
	return pe:GetState().auctionBulk
end
local bulk = bulkWaitingFor(2589, "waiting_button")
pe:OnAuctionPostCalled(2589)
check("Bulk: Create Auction on the waiting item counts as posted", bulk.posted == 1 and bulk.index == 2 and bulk.phase == "selecting")
bulk = bulkWaitingFor(2589, "waiting_confirmation")
pe:OnAuctionPostCalled(nil)
check("Bulk: a post whose stack is gone still confirms the waiting item", bulk.posted == 1 and bulk.index == 2)
bulk = bulkWaitingFor(2589, "waiting_button")
pe:OnAuctionPostCalled(4306)
check("Bulk: posting another item leaves the job waiting", bulk.posted == 0 and bulk.index == 1 and bulk.phase == "waiting_button")
bulk = bulkWaitingFor(2589, "selecting")
pe:OnAuctionPostCalled(2589)
check("Bulk: a post while the job is still selecting is not counted", bulk.posted == 0)
-- Post next: the post hook fires inside the button click; the job must not fall back to waiting
bulk = bulkWaitingFor(2589, "waiting_button")
bulk.nextPostAt = 0
local readyPostButton = { Click = function() pe:OnAuctionPostCalled(2589) end }
pe.GetReadyAuctionPostButton = function() return readyPostButton end
pe:PostAuctionBulkCurrent()
check("Bulk: Post next confirmed by the hook moves on, not back to waiting", bulk.posted == 1 and bulk.phase == "selecting")
pe.GetReadyAuctionPostButton = function() return nil end
bulk = bulkWaitingFor(2589, "waiting_button")
bulk.nextPostAt = 0
pe:PostAuctionBulkCurrent()
check("Bulk: a click on a button that is not ready keeps the job waiting for Post next", bulk.phase == "waiting_button")
-- A late "auction created" event for the item just posted must not count the next one
bulk = bulkWaitingFor(2589, "waiting_button")
pe:OnAuctionPostCalled(2589)
bulk.phase, bulk.currentItemID = "waiting_button", 999
pe:OnAuctionHouseAuctionCreated()
check("Bulk: a late created event leaves the next item waiting", bulk.index == 2 and bulk.posted == 1 and bulk.phase == "waiting_button")
-- The post key: Post next while a job runs, otherwise the game's post button with the AH open
local clicks = 0
pe.GetReadyAuctionPostButton = function() return { Click = function() clicks = clicks + 1 end } end
pe.IsAuctionHouseFrameOpen = function() return true end
bulk = bulkWaitingFor(2589, "waiting_button")
bulk.nextPostAt = 0
pe:PressAuctionPostKey()
check("Post key: during a job it posts the waiting item", bulk.phase ~= "waiting_button" and clicks == 1)
pe:GetState().auctionBulk = nil
pe:PressAuctionPostKey()
check("Post key: without a job it presses the game's post button", clicks == 2)
pe.IsAuctionHouseFrameOpen = function() return false end
pe:PressAuctionPostKey()
check("Post key: does nothing with the auction house closed", clicks == 2)
-- The secure post key: the click between the two halves is the game's, not ours
pe.IsAuctionHouseFrameOpen = function() return true end
bulk = bulkWaitingFor(2589, "waiting_button")
bulk.nextPostAt = 0
local toClick = pe:BeginAuctionPost()
check("Post key: names the button to click and marks the item clicked", toClick ~= nil and bulk.phase == "waiting_confirmation" and clicks == 2)
check("Post key: nothing more to click while it waits for the confirmation", pe:BeginAuctionPost() == nil)
pe:FinishAuctionPost()
check("Post key: then waits for the confirmation", bulk.phase == "waiting_confirmation" and bulk.status ~= nil)
pe:GetState().auctionBulk = nil
timers = {}

-- Crafts tab prices: no batch is queued while craft profit is worked out, since the rows shown are about to change.
local queuedBatches = 0
pe.CanStartFullAuctionSideActions = function() return true end
pe.BuildVisibleCraftsTabAuctionTargets = function() return { { itemID = 2589 } } end
pe.HasAuctionTargetBeenSearchedThisSession = function() return false end
pe.IsItemAuctionScanStale = function() return true end
pe.QueueAuctionScanTargets = function() queuedBatches = queuedBatches + 1 end
pe.ui = {}
pe.GetCraftEvalProgress = function() return 100, 2432 end
check("Crafts tab queues no prices while craft profit is worked out", pe:QueueVisibleCraftsTabAuctionRefresh(false) == 0 and queuedBatches == 0)
pe.GetCraftEvalProgress = function() return nil end
check("Crafts tab queues its prices once craft profit is done", pe:QueueVisibleCraftsTabAuctionRefresh(false) == 1 and queuedBatches == 1)

if failed > 0 then
	print(failed .. " test(s) failed")
	os.exit(1)
end
print("All auction data tests passed")
