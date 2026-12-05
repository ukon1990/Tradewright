-- Run with: lua5.1 tests/test_cart.lua (from Tradewright root)
-- The cart in game (Tradewright_Cart.lua): merging the desktop app's file at login under the
-- connected realm's key, purchases at the auction house, and what the auction house cart buys.
local root = arg and arg[0] and arg[0]:match("^(.*)[/\\]tests[/\\]") or "."

local failed = 0
local function check(name, cond, detail)
	if cond then
		print("OK  " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. (detail and (" — " .. tostring(detail)) or ""))
	end
end

_G.time = function() return 5000 end
local pe = {}
for _, file in ipairs({ "util/Tradewright_SavedFormatLogic.lua", "util/Tradewright_AuctionLogic.lua", "util/Tradewright_CartLogic.lua",
	"util/Tradewright_CartStringLogic.lua", 	"modules/Tradewright_Cart.lua" }) do
	assert(loadfile(root .. "/src/" .. file))("Tradewright", pe)
end
local state = {}
pe.GetState = function() return state end
pe.GetCharacterKey = function() return "Ane-Draenor" end
pe.GetServerGameVersion = function() return "retail" end
pe.GetAuctionMarketKey = function() return "3:1305" end
pe.GetItemDisplayName = function(_, itemID) return "Item " .. itemID end
pe.GetNativeAhPrice = function() return 100 end

local HERB, ORE = 210796, 210930
_G.TradewrightCartDB = nil
_G.TradewrightData = {
	ResolveMarketKey = function(key) return key == "3:1305" and "3:1084" or key end,
	GetCart = function()
		return { carts = { { marketKey = "3:1084", updatedAt = 4000,
			groups = { { uid = "grp", name = "Flips", budgetCopper = 1000, budgetUpdatedAt = 4000 } },
			lines = {
				{ uid = "a1", kind = "item", itemId = HERB, quantity = 10, bought = 0, groupUid = "grp", updatedAt = 4000 },
				{ uid = "a2", kind = "craft", itemId = 1, recipeId = 2, quantity = 2, bought = 0, updatedAt = 4000,
					reagents = { { itemId = ORE, quantity = 6 } } },
			} } } }, 4000
	end,
}

pe:MergeServerCart()
local cart = pe:GetCurrentCart()
check("Login: the website's cart is merged under the connected realm's key", cart and TradewrightCartDB.carts["3:1084"] == cart
	and cart.lines.a1 and TradewrightCartDB.formatVersion == 2)
check("Login: when the website's cart was written", pe:GetServerCartUpdatedAt() == 4000)

local needs = pe:GetCartAuctionNeeds()
check("Auction house: item lines are bought on top of the bags", needs[HERB] and needs[HERB].lineUnits == 10
	and needs[HERB].sources[1].recipeName:find("Flips") ~= nil)
check("Auction house: a craft line's reagents count as reagents", needs[ORE] and needs[ORE].reagentUnits == 6
	and needs[ORE].lineUnits == 0)

check("Purchase: credited to the line, priced at the auction house when the game does not tell",
	pe:CreditCartPurchase(HERB, 4) == 4 and cart.lines.a1.bought == 4 and cart.groups.grp.spentCopper == 400
	and pe:GetCartPurchaseCredit(HERB) == 4)
check("Budget: the line's group has 600 left", pe:GetCartBuyLimit(HERB).room == 600)
check("Purchase: an item without lines credits nothing", pe:CreditCartPurchase(ORE, 3, 300) == 0)
check("Purchase: units the cart did not fit for its lines are not credited",
	pe:CreditCartPurchase(HERB, 5, 500, { lineUnits = 0, lineCost = 0 }) == 0 and cart.lines.a1.bought == 4)
check("Purchase: the cart's line units are credited and charged at their own cost",
	pe:CreditCartPurchase(HERB, 5, 900, { lineUnits = 2, lineCost = 150 }) == 2 and cart.lines.a1.bought == 6
	and cart.groups.grp.spentCopper == 550)
pe:CreditCartPurchase(HERB, 1, 700)
check("Budget: a spent group stops buying", pe:GetCartBuyLimit(HERB).spent and pe:GetCartAuctionNeeds()[HERB] == nil)
local messages = {}
pe.PrintMessage = function(_, text) messages[#messages + 1] = text end

pe:AddCartLine({ itemId = ORE, quantity = 3, maxPriceCopper = 50 })
local units, lineUnits, lineCost = pe:FitCartPurchase(ORE, 3, { { unitPrice = 40, quantity = 2 }, { unitPrice = 60, quantity = 9 } }, 3)
check("Fit: only what is at or under the line's max", units == 2 and lineUnits == 2 and lineCost == 80)
check("Fit: none says so in chat", pe:FitCartPurchase(ORE, 3, { { unitPrice = 60, quantity = 9 } }, 3) == 0 and #messages == 1)
check("Fit: reagent units are not capped, and buy the cheapest", pe:FitCartPurchase(ORE, 5, { { unitPrice = 40, quantity = 3 },
	{ unitPrice = 60, quantity = 9 } }, 3) == 3)
check("Fit: items without a line keep the quantity", pe:FitCartPurchase(12345, 7, {}) == 7)

local parsed = pe.CartLogic.ParseCartString("TW1:retail:3:draenor:i,19019,,,2,Ghost-Draenor,,77")
local added = pe:ImportCartString(parsed)
local pasted
for _, line in pairs(cart.lines) do
	pasted = line.itemId == 19019 and line or pasted
end
check("Paste: a line of a character not on this account goes to any character", added == 1
	and pasted.characterName == nil and pasted.name == "Item 19019")

-- Without a market file a retail realm finds the website's cart by its realm name.
_G.GetRealmName = function() return "Azjol-Nerub" end
_G.TradewrightCartDB = { carts = { ["3:77"] = { lines = { g1 = { uid = "g1", kind = "item", itemId = ORE, quantity = 1 } } } } }
pe.IS_RETAIL = true
pe.GetAuctionMarketKey = function() return "3:77" end
TradewrightData.ResolveMarketKey = function(key) return key end
TradewrightData.GetCart = function() return { carts = { { marketKey = "1:1084", realmName = "Azjol-Nerub", lines = {} } } }, 1 end
check("Realm: a cart of that realm name in another region is not used", pe:GetCartMarketKey() == "3:77")
TradewrightData.GetCart = function() return { carts = { { marketKey = "3:1084", realmName = "Azjol-Nerub", lines = {} } } }, 1 end
pe:MergeServerCart()
check("Realm: the cart named after this realm is used, and the realm's own cart moves into it",
	pe:GetCartMarketKey() == "3:1084" and TradewrightCartDB.carts["3:1084"].lines.g1 and TradewrightCartDB.carts["3:77"] == nil)
pe:AddCartLine({ itemId = HERB, quantity = 1 })
check("Realm: lines added in game go to that cart", next(TradewrightCartDB.carts["3:1084"].lines) ~= nil
	and TradewrightCartDB.carts["3:77"] == nil)

if failed > 0 then
	print(failed .. " cart test(s) failed")
	os.exit(1)
end
print("All cart tests passed")
