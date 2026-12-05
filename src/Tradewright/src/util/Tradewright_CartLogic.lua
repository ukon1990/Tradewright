local _, Tradewright = ...

--- Pure helpers for the shopping cart the player shares with the Tradewright website: the saved
--- cart (`TradewrightCartDB`), merging the server's cart the desktop app writes (Data_Cart.lua),
--- purchases and group budgets. No WoW API. The website's copy strings are in Tradewright_CartStringLogic.lua.
---
--- A cart is per auction house, keyed by its market key ("3:1084", "3:ah111"):
---   `{ lines = { [uid] = line }, groups = { [uid] = group } }`
--- A line: `{ uid, groupUid, kind = "item" | "craft", itemId, recipeId, petSpeciesId, name, quantity,
--- bought, characterName ("Name-Realm", nil for any character), maxPriceCopper (each), origin = "web" |
--- "game", doneAt, removedAt, updatedAt, reagents = { { itemId, quantity } } }`. Times are epoch
--- seconds; when the website and the game changed the same line, the newer `updatedAt` wins.
--- `onServer` is the addon's own: the server listed the line once, so a line it stops listing is gone there.
--- A group: `{ uid, name, dashboardId, budgetCopper (nil: no limit), budgetUpdatedAt, maxPriceRule,
--- characterName, removedAt }`, plus the addon's own `spentCopper`: what purchases in game for its lines
--- cost. It stays on the group when those lines leave, so the budget left never grows back.
local CartLogic = {}
Tradewright.CartLogic = CartLogic

CartLogic.MAX_QUANTITY = 10000
-- A removed line is kept this long, so the desktop app can tell the website it is gone.
CartLogic.TOMBSTONE_KEEP_SEC = 30 * 86400

local MAX_UID_LENGTH = 40
local LINE_KINDS = { i = "item", c = "craft", item = "item", craft = "craft" }

--- The uid as a string when it is 1–40 characters of letters, digits, "_" and "-", else nil.
function CartLogic.ValidUid(uid)
	if type(uid) == "number" then
		uid = tostring(uid)
	end
	if type(uid) ~= "string" or #uid < 1 or #uid > MAX_UID_LENGTH or not uid:match("^[A-Za-z0-9_%-]+$") then
		return nil
	end
	return uid
end

local function wholeNumber(value)
	value = tonumber(value)
	return value and math.floor(value + 0.5) or nil
end

local function positiveNumber(value)
	value = wholeNumber(value)
	return value and value > 0 and value or nil
end
CartLogic.PositiveNumber = positiveNumber

local function quantityOf(value)
	local quantity = positiveNumber(value)
	return quantity and math.min(quantity, CartLogic.MAX_QUANTITY) or nil
end

local function textOrNil(value)
	return type(value) == "string" and value ~= "" and value or nil
end

-- ---------- The saved cart ----------

--- The cart of one auction house in `store` (TradewrightCartDB), made when missing.
function CartLogic.CartOf(store, marketKey)
	store.carts = type(store.carts) == "table" and store.carts or {}
	local cart = store.carts[marketKey]
	if type(cart) ~= "table" then
		cart = {}
		store.carts[marketKey] = cart
	end
	cart.lines = type(cart.lines) == "table" and cart.lines or {}
	cart.groups = type(cart.groups) == "table" and cart.groups or {}
	return cart
end

function CartLogic.IsDone(line)
	return line.doneAt ~= nil
end

--- Not removed and not ticked off.
function CartLogic.IsOpen(line)
	return line.removedAt == nil and line.doneAt == nil
end

--- How many are still to get: quantity less what is bought, never below 0.
function CartLogic.Remaining(line)
	return math.max(0, (tonumber(line.quantity) or 0) - (tonumber(line.bought) or 0))
end

local function sameCharacter(a, b)
	return a ~= nil and b ~= nil and a:lower() == b:lower()
end

--- A line for `characterKey` ("Name-Realm"), or for any character.
function CartLogic.IsForCharacter(line, characterKey)
	return line.characterName == nil or sameCharacter(line.characterName, characterKey)
end

-- ---------- Merging the server's cart (Data_Cart.lua) ----------

-- The fields of a server or pasted line that may be missing, in the saved shape.
local function optionalLineFields(line, source)
	line.groupUid, line.petSpeciesId = CartLogic.ValidUid(source.groupUid), positiveNumber(source.petSpeciesId)
	line.recipeId = line.kind == "craft" and positiveNumber(source.recipeId) or nil
	line.name, line.characterName = textOrNil(source.name), textOrNil(source.characterName)
	line.maxPriceCopper = positiveNumber(source.maxPriceCopper)
	line.doneAt, line.removedAt = wholeNumber(source.doneAt), wholeNumber(source.removedAt)
	line.reagents = type(source.reagents) == "table" and source.reagents or nil
	return line
end

--- A server or pasted line in the saved shape, or nil when it has no uid, kind, item or quantity.
function CartLogic.NormalizedLine(source)
	local uid, kind = CartLogic.ValidUid(source.uid), LINE_KINDS[source.kind]
	local itemId, quantity = positiveNumber(source.itemId), quantityOf(source.quantity)
	if not (uid and kind and itemId and quantity) then
		return nil
	end
	return optionalLineFields({
		uid = uid, kind = kind, itemId = itemId, quantity = quantity, bought = math.max(0, wholeNumber(source.bought) or 0),
		origin = source.origin == "game" and "game" or "web", updatedAt = wholeNumber(source.updatedAt) or 0,
	}, source)
end

-- A newer server line replaces the saved one, but never lowers `bought`: what was bought in game
-- would be bought again. A line bought in full is done.
local function keepBought(line, saved)
	line.bought = math.max(line.bought, tonumber(saved.bought) or 0)
	if line.bought >= line.quantity then
		line.doneAt = line.doneAt or saved.doneAt or line.updatedAt
	end
end

local function mergeServerLine(lines, serverLine)
	local line = CartLogic.NormalizedLine(serverLine)
	if not line then
		return nil
	end
	local saved = lines[line.uid]
	if not saved or line.updatedAt > (tonumber(saved.updatedAt) or 0) then
		if saved then
			keepBought(line, saved)
		end
		lines[line.uid] = line
	elseif not saved.reagents then
		saved.reagents = line.reagents
	end
	lines[line.uid].onServer = true
	return line.uid
end

local function mergeServerGroup(groups, serverGroup)
	local uid = CartLogic.ValidUid(serverGroup.uid)
	if not uid then
		return
	end
	local group = groups[uid] or { uid = uid }
	groups[uid] = group
	group.name, group.dashboardId = textOrNil(serverGroup.name), serverGroup.dashboardId
	group.maxPriceRule, group.characterName = textOrNil(serverGroup.maxPriceRule), textOrNil(serverGroup.characterName)
	group.removedAt = wholeNumber(serverGroup.removedAt)
	local budgetUpdatedAt = wholeNumber(serverGroup.budgetUpdatedAt) or 0
	if group.budgetUpdatedAt == nil or budgetUpdatedAt > group.budgetUpdatedAt then
		group.budgetCopper, group.budgetUpdatedAt = positiveNumber(serverGroup.budgetCopper), budgetUpdatedAt
	end
end

-- Lines the server listed once and no longer lists (done or deleted there) leave, unless the game
-- changed them after the server wrote its cart.
local function dropUnlisted(lines, listed, writtenAt)
	for uid, line in pairs(lines) do
		if line.onServer and not listed[uid] and (tonumber(line.updatedAt) or 0) < writtenAt then
			lines[uid] = nil
		end
	end
end

-- The entries of a list in the server's file, skipping what is not a table.
local function tablesIn(list)
	local entries = {}
	for _, entry in ipairs(type(list) == "table" and list or {}) do
		if type(entry) == "table" then
			entries[#entries + 1] = entry
		end
	end
	return entries
end

-- Groups the server removed leave once no line names them (a line keeps its group's spend).
local function dropRemovedGroups(cart, removed)
	local named = {}
	for _, line in pairs(cart.lines) do
		named[line.groupUid or ""] = true
	end
	for uid in pairs(removed) do
		if not named[uid] then
			cart.groups[uid] = nil
		end
	end
end

--- Merges one cart of Data_Cart.lua (`{ marketKey, updatedAt, groups, lines, removed }`) into the
--- saved `cart`: newer server lines replace saved ones, new ones are added, removed uids (lines and
--- groups) are dropped and lines only the game has are kept. Group budgets follow the newer
--- `budgetUpdatedAt`.
function CartLogic.MergeServerCart(cart, serverCart)
	local listed, removed = {}, {}
	for _, serverLine in ipairs(tablesIn(serverCart.lines)) do
		local uid = mergeServerLine(cart.lines, serverLine)
		if uid then
			listed[uid] = true
		end
	end
	for _, uid in ipairs(type(serverCart.removed) == "table" and serverCart.removed or {}) do
		uid = CartLogic.ValidUid(uid)
		if uid then
			cart.lines[uid], removed[uid] = nil, true
		end
	end
	dropUnlisted(cart.lines, listed, tonumber(serverCart.updatedAt) or 0)
	for _, serverGroup in ipairs(tablesIn(serverCart.groups)) do
		mergeServerGroup(cart.groups, serverGroup)
	end
	dropRemovedGroups(cart, removed)
end

--- Removed lines older than TOMBSTONE_KEEP_SEC leave for good.
function CartLogic.PruneTombstones(store, now)
	for _, cart in pairs(type(store.carts) == "table" and store.carts or {}) do
		for uid, line in pairs(cart.lines or {}) do
			if line.removedAt and line.removedAt < now - CartLogic.TOMBSTONE_KEEP_SEC then
				cart.lines[uid] = nil
			end
		end
	end
end

--- Merges the Data_Cart payload (`{ carts = { … } }`) into `store`, one cart per market key.
--- Returns how many carts it brought.
function CartLogic.MergeServerCarts(store, payload, now)
	local merged = 0
	local carts = type(payload) == "table" and type(payload.carts) == "table" and payload.carts or {}
	for _, serverCart in ipairs(carts) do
		if type(serverCart) == "table" and type(serverCart.marketKey) == "string" then
			CartLogic.MergeServerCart(CartLogic.CartOf(store, serverCart.marketKey), serverCart)
			merged = merged + 1
		end
	end
	CartLogic.PruneTombstones(store, now)
	return merged
end

--- The market key of the server's cart for `realmName` (case, spaces, "-" and "'" aside) in region
--- `regionKey` (the key's part before ":"), or nil. A retail realm without a market file cannot
--- resolve its connected realm's key by itself, and realm names repeat across regions.
function CartLogic.MarketKeyForRealm(payload, realmName, regionKey)
	local function plain(name)
		return (tostring(name):gsub("[%s%-']", ""):lower())
	end
	for _, serverCart in ipairs(tablesIn(type(payload) == "table" and payload.carts)) do
		if serverCart.realmName and type(serverCart.marketKey) == "string" and plain(serverCart.realmName) == plain(realmName)
			and serverCart.marketKey:match("^[^:]*") == regionKey then
			return serverCart.marketKey
		end
	end
	return nil
end

--- Moves the lines and groups of the cart under `fromKey` into the one under `toKey` (made when
--- missing; its own entries win) and drops the cart under `fromKey`.
function CartLogic.MoveCart(store, fromKey, toKey)
	local from = store.carts[fromKey]
	if fromKey == toKey or type(from) ~= "table" then
		return
	end
	local to = CartLogic.CartOf(store, toKey)
	for _, field in ipairs({ "lines", "groups" }) do
		for uid, entry in pairs(type(from[field]) == "table" and from[field] or {}) do
			to[field][uid] = to[field][uid] or entry
		end
	end
	store.carts[fromKey] = nil
end

-- ---------- Changes in game ----------

--- A new uid for a line or group made in game, not yet in `taken` (a table keyed by uid).
function CartLogic.NewUid(taken, now, randomNumber)
	local uid
	repeat
		uid = string.format("g%x%x", math.floor(now), math.floor(randomNumber))
		randomNumber = randomNumber + 1
	until not taken[uid]
	return uid
end

local function sameThing(line, fields)
	return line.kind == fields.kind and line.itemId == fields.itemId and line.recipeId == fields.recipeId
		and line.petSpeciesId == fields.petSpeciesId
		and (line.characterName == fields.characterName or sameCharacter(line.characterName, fields.characterName))
end

--- Adds `fields` (`{ kind, itemId, recipeId, petSpeciesId, name, quantity, characterName,
--- maxPriceCopper }`) to `cart`. Like the website, an open line of the same thing for the same
--- character takes the quantity (up to MAX_QUANTITY) and a new max price. `opts`: `{ now, randomNumber }`.
--- Returns the line, or nil when `fields` has no item or quantity.
function CartLogic.AddLine(cart, fields, opts)
	local quantity, itemId = quantityOf(fields.quantity), positiveNumber(fields.itemId)
	if not (quantity and itemId) then
		return nil
	end
	local maxPriceCopper = positiveNumber(fields.maxPriceCopper)
	local line = { kind = LINE_KINDS[fields.kind] or "item", itemId = itemId, recipeId = positiveNumber(fields.recipeId),
		petSpeciesId = positiveNumber(fields.petSpeciesId), characterName = textOrNil(fields.characterName),
		name = textOrNil(fields.name), maxPriceCopper = maxPriceCopper }
	for _, saved in pairs(cart.lines) do
		if CartLogic.IsOpen(saved) and sameThing(saved, line) then
			saved.quantity = math.min(CartLogic.MAX_QUANTITY, saved.quantity + quantity)
			saved.maxPriceCopper = maxPriceCopper or saved.maxPriceCopper
			saved.updatedAt = opts.now
			return saved
		end
	end
	line.uid = CartLogic.NewUid(cart.lines, opts.now, opts.randomNumber or 0)
	line.quantity, line.bought, line.origin, line.updatedAt = quantity, 0, "game", opts.now
	cart.lines[line.uid] = line
	return line
end

--- Removes a line, keeping it as a tombstone so the website learns of it.
function CartLogic.RemoveLine(line, now)
	line.removedAt, line.updatedAt = now, now
end

--- Ticks a line off (`done`) or opens it again.
function CartLogic.SetDone(line, done, now)
	line.doneAt, line.updatedAt = done and now or nil, now
end

--- Removes every ticked-off line; returns how many.
function CartLogic.ClearDone(cart, now)
	local cleared = 0
	for _, line in pairs(cart.lines) do
		if line.removedAt == nil and line.doneAt ~= nil then
			CartLogic.RemoveLine(line, now)
			cleared = cleared + 1
		end
	end
	return cleared
end

-- ---------- Budgets and buying ----------

--- Copper the purchases in game of a group's lines cost, lines gone since included.
function CartLogic.GroupSpent(cart, groupUid)
	local group = groupUid and cart.groups[groupUid]
	return group and tonumber(group.spentCopper) or 0
end

--- Copper a group may still spend, never below 0; nil when the line has no group or the group no
--- budget (no limit).
function CartLogic.BudgetRoom(cart, groupUid)
	local group = groupUid and cart.groups[groupUid]
	local budget = group and tonumber(group.budgetCopper)
	if not budget then
		return nil
	end
	return math.max(0, budget - CartLogic.GroupSpent(cart, groupUid))
end

--- Sets a group's budget (copper, nil for no limit) and when it was set.
function CartLogic.SetBudget(group, copper, now)
	group.budgetCopper, group.budgetUpdatedAt = positiveNumber(copper), now
end

-- This character's lines before those for any character, then by uid so the order stays the same.
local function lineOrder(a, b)
	local aOwn, bOwn = a.characterName ~= nil, b.characterName ~= nil
	if aOwn ~= bOwn then
		return aOwn
	end
	return a.uid < b.uid
end

--- The open lines of `kind` for `itemId` (nil: every item) that `characterKey` gets: its own lines
--- first, then those for any character.
function CartLogic.LinesFor(cart, characterKey, kind, itemId)
	local lines = {}
	for _, line in pairs(cart.lines) do
		if CartLogic.IsOpen(line) and line.kind == kind and (itemId == nil or line.itemId == itemId)
			and CartLogic.IsForCharacter(line, characterKey) then
			lines[#lines + 1] = line
		end
	end
	table.sort(lines, lineOrder)
	return lines
end

-- The lower of two limits, where nil is no limit.
local function lowest(a, b)
	return a and b and math.min(a, b) or a or b
end

--- What the cart lets `characterKey` pay for `itemId` over its open lines whose group has budget
--- left: `{ maxEach, room }`, the lowest max price and budget left of those lines (nil: no limit);
--- `{ spent = true }` when every open line's group has spent its budget; nil without an open line.
function CartLogic.BuyLimit(cart, characterKey, itemId)
	local lines, limit = CartLogic.LinesFor(cart, characterKey, "item", itemId), nil
	for _, line in ipairs(lines) do
		local room = CartLogic.BudgetRoom(cart, line.groupUid)
		if room == nil or room > 0 then
			limit = limit or {}
			limit.maxEach, limit.room = lowest(limit.maxEach, line.maxPriceCopper), lowest(limit.room, room)
		end
	end
	return limit or (#lines > 0 and { spent = true } or nil)
end

--- The price `tiers` (`{ { unitPrice, quantity } }`, cheapest first) left once `units` are bought.
function CartLogic.TiersAfter(tiers, units)
	local rest = {}
	for _, tier in ipairs(tiers) do
		local quantity = tonumber(tier.quantity) or 0
		local taken = math.min(units, quantity)
		units = units - taken
		if quantity > taken then
			rest[#rest + 1] = { unitPrice = tier.unitPrice, quantity = quantity - taken }
		end
	end
	return rest
end

--- How many of `wanted` to buy from price `tiers` (`{ { unitPrice, quantity } }`, cheapest first)
--- at `maxEach` or less each (nil: any price) for `room` copper at most (nil: no limit). Returns
--- the units and what they cost.
function CartLogic.AffordableUnits(tiers, wanted, maxEach, room)
	local units, cost = 0, 0
	for _, tier in ipairs(tiers) do
		local price = tonumber(tier.unitPrice) or 0
		if units >= wanted or price <= 0 or (maxEach and price > maxEach) then
			break
		end
		local take = math.min(tonumber(tier.quantity) or 0, wanted - units)
		if room then
			take = math.min(take, math.floor((room - cost) / price))
		end
		if take <= 0 then
			break
		end
		units, cost = units + take, cost + take * price
	end
	return units, cost
end

local function creditLine(cart, line, units, paidEach, now)
	line.bought = (tonumber(line.bought) or 0) + units
	local group = line.groupUid and cart.groups[line.groupUid]
	if paidEach and group then
		group.spentCopper = (tonumber(group.spentCopper) or 0) + math.floor(units * paidEach + 0.5)
	end
	line.updatedAt = now
	line.doneAt = CartLogic.Remaining(line) == 0 and now or nil
end

--- Credits `quantity` bought of `itemId` to the open item lines `characterKey` gets (its own first),
--- each up to what it still needs; a line is done once all of it is bought. `paidCopper` (all of
--- the purchase, nil when unknown) counts toward the group budgets. A purchase the cart fitted
--- passes `lineUnits` and `lineCost`: only those units are credited, at that cost. Returns the
--- units credited.
function CartLogic.CreditPurchase(cart, purchase, now)
	local left = math.max(0, wholeNumber(purchase.quantity) or 0)
	local paidEach = purchase.paidCopper and left > 0 and purchase.paidCopper / left or nil
	if purchase.lineUnits then
		left = math.min(left, purchase.lineUnits)
		paidEach = purchase.lineUnits > 0 and purchase.lineCost / purchase.lineUnits or nil
	end
	local credited = 0
	for _, line in ipairs(CartLogic.LinesFor(cart, purchase.characterKey, "item", purchase.itemId)) do
		local units = math.min(left, CartLogic.Remaining(line))
		if units > 0 then
			creditLine(cart, line, units, paidEach, now)
			left, credited = left - units, credited + units
		end
	end
	return credited
end

-- ---------- Saved format ----------

local function noChange()
end

-- Format 1 (`done` ticks of the website's line ids) never shipped; format 2 is the carts per house.
CartLogic.STEPS = { noChange, noChange }
if Tradewright.SavedFormatLogic then
	Tradewright.SavedFormatLogic.STEPS.TradewrightCartDB = CartLogic.STEPS
end
