local _, Tradewright = ...

local L = Tradewright.L or setmetatable({}, { __index = function(_, text) return text end })
-- The shopping cart shared with the Tradewright website, saved in TradewrightCartDB: one cart per
-- auction house, merged at login with the carts the desktop app writes into Tradewright_Data
-- (Data_Cart.lua), changed in game (Cart tab, purchases, pasted strings) and read back by the app.
-- The rules are in Tradewright_CartLogic.lua; this file reads the game and the saved data.

local CL = Tradewright.CartLogic

--- The saved carts (TradewrightCartDB), made when missing.
function Tradewright:GetCartStore()
	if type(TradewrightCartDB) ~= "table" then
		TradewrightCartDB = { formatVersion = #CL.STEPS }
	end
	TradewrightCartDB.carts = type(TradewrightCartDB.carts) == "table" and TradewrightCartDB.carts or {}
	return TradewrightCartDB
end

-- The carts the desktop app wrote (Data_Cart.lua) for this game client and when; nil without them.
local function serverCarts(pe)
	local data = TradewrightData
	if type(data) ~= "table" or type(data.GetCart) ~= "function" then
		return nil
	end
	return data.GetCart(pe:GetServerGameVersion())
end

--- The market key the website files this auction house's cart under: the house's own key ("3:ah111"
--- on WoW Forever), a retail realm's connected realm through the data addon's aliases. Without a
--- market file (no alias) a retail realm takes the key of the website's cart named after this realm;
--- a cart saved under its own key before then moves there. nil before the auction module has loaded.
function Tradewright:GetCartMarketKey()
	local marketKey = self.GetAuctionMarketKey and self:GetAuctionMarketKey()
	local data = TradewrightData
	if not (marketKey and type(data) == "table" and type(data.ResolveMarketKey) == "function") then
		return marketKey
	end
	local realmKey = self.IS_RETAIL and CL.MarketKeyForRealm(serverCarts(self), GetRealmName(), marketKey:match("^[^:]*"))
	marketKey = data.ResolveMarketKey(marketKey)
	if not realmKey then
		return marketKey
	end
	CL.MoveCart(self:GetCartStore(), marketKey, realmKey)
	return realmKey
end

--- The current auction house's cart; made when `create`, else nil while it has none.
function Tradewright:GetCurrentCart(create)
	local marketKey = self:GetCartMarketKey()
	if not marketKey then
		return nil
	end
	local store = self:GetCartStore()
	if create or store.carts[marketKey] then
		return CL.CartOf(store, marketKey)
	end
	return nil
end

-- Redraws what shows the cart: the Cart tab and the auction house panel's cart.
local function cartChanged(pe)
	if pe.RefreshCartTab then
		pe:RefreshCartTab()
	end
	if pe.RefreshAuctionHousePanel then
		pe:RefreshAuctionHousePanel()
	end
end

--- When the desktop app last wrote the website's carts (epoch seconds), or nil.
function Tradewright:GetServerCartUpdatedAt()
	local _, updatedAt = serverCarts(self)
	return updatedAt
end

--- At login: merges the carts the desktop app wrote into the saved carts.
function Tradewright:MergeServerCart()
	CL.MergeServerCarts(self:GetCartStore(), serverCarts(self), time())
end

local function itemName(pe, itemID)
	if pe.GetItemDisplayName then
		return pe:GetItemDisplayName(itemID)
	end
	return C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID) or tostring(itemID)
end

-- The current auction house's cart, made when missing; says in chat when the house is not known yet.
local function cartToChange(pe)
	local cart = pe:GetCurrentCart(true)
	if not cart then
		pe:PrintMessage(L["The cart is not ready yet. Try again in a moment."])
	end
	return cart
end

--- Adds a line made in game to the current auction house's cart (`fields` as CartLogic.AddLine).
function Tradewright:AddCartLine(fields)
	local cart = cartToChange(self)
	if not cart then
		return nil
	end
	fields.name = fields.name or itemName(self, fields.itemId)
	local line = CL.AddLine(cart, fields, { now = time(), randomNumber = math.random(0, 0xFFFFFF) })
	cartChanged(self)
	return line
end

function Tradewright:RemoveCartLine(line)
	CL.RemoveLine(line, time())
	cartChanged(self)
end

function Tradewright:SetCartLineDone(line, done)
	CL.SetDone(line, done, time())
	cartChanged(self)
end

--- Removes the ticked-off lines of the current cart; returns how many.
function Tradewright:ClearDoneCartLines()
	local cart = self:GetCurrentCart()
	local cleared = cart and CL.ClearDone(cart, time()) or 0
	cartChanged(self)
	return cleared
end

--- Sets a group's budget in copper (nil: no limit) in the current cart.
function Tradewright:SetCartGroupBudget(groupUid, copper)
	local cart = self:GetCurrentCart()
	local group = cart and cart.groups[groupUid]
	if group then
		CL.SetBudget(group, copper, time())
		cartChanged(self)
	end
end

--- The characters this WoW account has saved, as a set of lower-case "Name-Realm".
function Tradewright:GetCartKnownCharacters()
	local known = { [self:GetCharacterKey():lower()] = true }
	for _, map in ipairs({ self.db and self.db.characters, self.inventoryDb and self.inventoryDb.holdings }) do
		for characterKey in pairs(type(map) == "table" and map or {}) do
			known[tostring(characterKey):lower()] = true
		end
	end
	return known
end

--- Merges a parsed copy string (CartLogic.ParseCartString) into the current cart. Returns how many
--- lines were added and updated.
function Tradewright:ImportCartString(parsed)
	local cart = cartToChange(self)
	if not cart then
		return 0, 0
	end
	local added, updated = CL.MergePaste(cart, parsed, {
		now = time(), randomNumber = math.random(0, 0xFFFFFF), known = self:GetCartKnownCharacters(),
		nameOf = function(itemId) return itemName(self, itemId) end,
	})
	cartChanged(self)
	return added, updated
end

-- ---------- Buying ----------

--- Units of `itemID` credited to cart lines in this session: the bags hold them, but they are for
--- the cart lines, not for the craft queue's reagents.
function Tradewright:GetCartPurchaseCredit(itemID)
	local credits = self:GetState().cartLineCredits
	return credits and credits[itemID] or 0
end

--- Credits an auction house purchase to the current cart's lines for this character (see
--- CartLogic.CreditPurchase). `paidCopper` is what it cost in all (commodities: the game's price
--- quote); when it is unknown (single auctions), the AH price stands in. A purchase the cart started
--- passes `cartFit` (`{ lineUnits, lineCost }`): only those units count, at that cost. Returns the
--- units credited.
function Tradewright:CreditCartPurchase(itemID, quantity, paidCopper, cartFit)
	local cart = self:GetCurrentCart()
	if not cart then
		return 0
	end
	if not paidCopper and self.GetNativeAhPrice then
		local unitPrice = self:GetNativeAhPrice(itemID)
		paidCopper = unitPrice and unitPrice * quantity or nil
	end
	cartFit = cartFit or {}
	local credited = CL.CreditPurchase(cart, { characterKey = self:GetCharacterKey(), itemId = itemID, quantity = quantity,
		paidCopper = paidCopper, lineUnits = cartFit.lineUnits, lineCost = cartFit.lineCost }, time())
	if credited > 0 then
		local state = self:GetState()
		state.cartLineCredits = state.cartLineCredits or {}
		state.cartLineCredits[itemID] = (state.cartLineCredits[itemID] or 0) + credited
		cartChanged(self)
	end
	return credited
end

--- What the cart lets this character pay for `itemID` (CartLogic.BuyLimit), or nil without a line.
function Tradewright:GetCartBuyLimit(itemID)
	local cart = self:GetCurrentCart()
	return cart and CL.BuyLimit(cart, self:GetCharacterKey(), tonumber(itemID)) or nil
end

--- How many of `wanted` units of a commodity to buy when `lineUnits` of them are for cart lines:
--- the rest (craft queue reagents) first, from the cheapest of the live price `tiers`, then the
--- line units at or under the lines' max price and within their budget. Says in chat when no line
--- unit fits. Returns the units to buy, how many of them are for the lines and what those cost.
function Tradewright:FitCartPurchase(itemID, wanted, tiers, lineUnits)
	local limit = self:GetCartBuyLimit(itemID)
	lineUnits = math.min(wanted, lineUnits or wanted)
	if not limit or lineUnits <= 0 then
		return wanted, 0, 0
	end
	local units, cost = 0, 0
	if not limit.spent then
		units, cost = CL.AffordableUnits(CL.TiersAfter(tiers or {}, wanted - lineUnits), lineUnits, limit.maxEach, limit.room)
	end
	if units <= 0 and limit.maxEach then
		self:PrintMessage(string.format(L["No %s left at or under %s each."], itemName(self, itemID), self.AuctionLogic.MoneyText(limit.maxEach)))
	elseif units <= 0 then
		self:PrintMessage(string.format(L["The cart's budget for %s is spent."], itemName(self, itemID)))
	end
	return wanted - lineUnits + units, units, cost
end

local function cartSource(cart, line)
	local group = line.groupUid and cart.groups[line.groupUid]
	return { recipeName = group and group.name and string.format(L["Cart · %s"], group.name) or L["Cart"] }
end

local function addNeed(needs, itemID, lineUnits, reagentUnits, source)
	local need = needs[itemID] or { lineUnits = 0, reagentUnits = 0, sources = {} }
	needs[itemID] = need
	need.lineUnits, need.reagentUnits = need.lineUnits + lineUnits, need.reagentUnits + reagentUnits
	need.sources[#need.sources + 1] = source
end

-- A craft line's reagents still to get: the server's reagents (for the whole line) for its crafts left.
local function addCraftReagents(needs, line, source)
	local share = CL.Remaining(line) / math.max(1, tonumber(line.quantity) or 1)
	for _, reagent in ipairs(type(line.reagents) == "table" and line.reagents or {}) do
		local itemID, quantity = tonumber(reagent.itemId), tonumber(reagent.quantity)
		if itemID and quantity and quantity > 0 then
			addNeed(needs, itemID, 0, math.ceil(quantity * share), source)
		end
	end
end

--- What this character buys for the current cart at the auction house, per item:
--- `{ [itemID] = { lineUnits, reagentUnits, sources } }`. `lineUnits` come from item lines whose group
--- has budget left and are bought on top of what the bags hold; `reagentUnits` are the reagents of
--- craft lines, which the bags count toward.
function Tradewright:GetCartAuctionNeeds()
	local cart = self:GetCurrentCart()
	local needs = {}
	if not cart then
		return needs
	end
	local characterKey = self:GetCharacterKey()
	for _, line in ipairs(CL.LinesFor(cart, characterKey, "item")) do
		local room = CL.BudgetRoom(cart, line.groupUid)
		if room == nil or room > 0 then
			addNeed(needs, line.itemId, CL.Remaining(line), 0, cartSource(cart, line))
		end
	end
	for _, line in ipairs(CL.LinesFor(cart, characterKey, "craft")) do
		addCraftReagents(needs, line, cartSource(cart, line))
	end
	return needs
end
