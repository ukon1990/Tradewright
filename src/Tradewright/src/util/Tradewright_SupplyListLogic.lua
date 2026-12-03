local _, Tradewright = ...

-- The supply list: single items one character needs, got on any character and mailed to it. No WoW
-- API here, so the offline tests can load this file alone.
--
-- list = { rows = { row, … } }, saved account-wide.
-- row = { itemID, quantity, forCharacter, addedBy, addedAt, heldBefore, sent, onItsWay, stocked, stockedAt, source }
--   quantity    how many more the character wants
--   heldBefore  what it held (bags and bank) when the row was added: only what comes on top counts
--   sent        how many other characters mailed to it for this row, in all
--   onItsWay    of those, how many it has not been seen holding yet
--   stocked     how many it has been seen holding on top of heldBefore; it never goes down, so
--               using the items up later does not reopen the row
--   source      how the player wants to get it (SOURCES); nil takes the cheapest. Rows saved before it
--               existed have none, so they need no migration
-- Restock rows (RestockRows) have the same fields plus `restock = true`; they are worked out from
-- the protection rules each time and never saved. On the bank character they also carry
-- `mailedByRestock = true`: its own restock mail serves them, so they take nothing from its bags.
local SupplyListLogic = {}
Tradewright.SupplyListLogic = SupplyListLogic

-- Stocked-up rows stay on the list this long, so the player sees what came in.
SupplyListLogic.KEEP_STOCKED_SECONDS = 7 * 24 * 3600

local function count(value)
	return math.max(0, math.floor(tonumber(value) or 0))
end

--- How much of a row is taken care of: seen in its bags, or in the mail to it.
function SupplyListLogic.Done(row)
	return math.min(count(row.quantity), count(row.stocked) + count(row.onItsWay))
end

--- How many the character still waits for: not sent yet and not stocked up.
function SupplyListLogic.Outstanding(row)
	return math.max(0, count(row.quantity) - SupplyListLogic.Done(row))
end

function SupplyListLogic.IsStocked(row)
	return count(row.stocked) >= count(row.quantity)
end

--- The list's rows, made when missing.
function SupplyListLogic.Rows(list)
	list.rows = list.rows or {}
	return list.rows
end

local function openRowFor(list, itemID, forCharacter)
	for _, row in ipairs(SupplyListLogic.Rows(list)) do
		if row.itemID == itemID and row.forCharacter == forCharacter and not SupplyListLogic.IsStocked(row) then
			return row
		end
	end
	return nil
end

--- Adds `entry` = { itemID, quantity, forCharacter, addedBy, now, heldBefore } to the open row of
--- that item and character, or as a new row. Returns the row, or nil for an empty entry.
function SupplyListLogic.Add(list, entry)
	local itemID, quantity = tonumber(entry.itemID), count(entry.quantity)
	if not itemID or quantity == 0 or not entry.forCharacter then
		return nil
	end
	local row = openRowFor(list, itemID, entry.forCharacter)
	if row then
		row.quantity = row.quantity + quantity
		return row
	end
	row = { itemID = itemID, quantity = quantity, forCharacter = entry.forCharacter, addedBy = entry.addedBy,
		addedAt = count(entry.now), heldBefore = count(entry.heldBefore), sent = 0, onItsWay = 0, stocked = 0 }
	local rows = SupplyListLogic.Rows(list)
	rows[#rows + 1] = row
	return row
end

function SupplyListLogic.Remove(list, row)
	local rows = SupplyListLogic.Rows(list)
	for index = #rows, 1, -1 do
		if rows[index] == row then
			table.remove(rows, index)
		end
	end
end

--- Marks a row as stocked up by hand (the player got it some other way).
function SupplyListLogic.MarkDone(row, now)
	row.stocked, row.stockedAt = row.quantity, count(now)
end

--- `characterKey` was seen holding heldOf(itemID) (bags, bank, and its mailbox while open). Raises
--- `stocked` on its rows, oldest first; what came counts first against what is on its way. Returns
--- the rows that became stocked up now.
function SupplyListLogic.NoteHeld(list, characterKey, heldOf, now)
	local stockedNow, extraByItem = {}, {}
	for _, row in ipairs(SupplyListLogic.Rows(list)) do
		if row.forCharacter == characterKey and not SupplyListLogic.IsStocked(row) then
			local extra = extraByItem[row.itemID] or math.max(0, count(heldOf(row.itemID)) - row.heldBefore)
			local seen = math.min(row.quantity, extra)
			extraByItem[row.itemID] = extra - seen
			if seen > count(row.stocked) then
				row.onItsWay = math.max(0, count(row.onItsWay) - (seen - count(row.stocked)))
				row.stocked = seen
				if SupplyListLogic.IsStocked(row) then
					row.stockedAt = count(now)
					stockedNow[#stockedNow + 1] = row
				end
			end
		end
	end
	return stockedNow
end

--- `quantity` of `itemID` went by mail to `characterKey`: counts it as sent on its rows, oldest
--- first, up to what each still wants. Returns what no row took.
function SupplyListLogic.NoteSent(list, characterKey, itemID, quantity)
	local left = count(quantity)
	for _, row in ipairs(SupplyListLogic.Rows(list)) do
		if left == 0 then
			break
		end
		if row.forCharacter == characterKey and row.itemID == itemID then
			local take = math.min(left, SupplyListLogic.Outstanding(row))
			row.sent = count(row.sent) + take
			row.onItsWay = count(row.onItsWay) + take
			left = left - take
		end
	end
	return left
end

--- Drops rows stocked up more than KEEP_STOCKED_SECONDS ago. Returns how many went.
function SupplyListLogic.PruneStocked(list, now)
	local rows, dropped = SupplyListLogic.Rows(list), 0
	for index = #rows, 1, -1 do
		local row = rows[index]
		if SupplyListLogic.IsStocked(row) and now - count(row.stockedAt) > SupplyListLogic.KEEP_STOCKED_SECONDS then
			table.remove(rows, index)
			dropped = dropped + 1
		end
	end
	return dropped
end

-- Rows this character can mail items to: another character's, not served by the restock mail.
local function mailableTo(row, currentKey)
	return row.forCharacter ~= currentKey and not row.mailedByRestock
end

--- Shares what this character carries (bagCountOf(itemID), mailable units only) among the rows of
--- other characters, oldest first: row.here is how many of its items are ready to mail from here.
--- Rows for this character, and rows its restock mail serves, get here = 0. Returns `rows`.
function SupplyListLogic.ShareBags(rows, currentKey, bagCountOf)
	local left = {}
	for _, row in ipairs(rows) do
		row.here = 0
		if mailableTo(row, currentKey) then
			left[row.itemID] = left[row.itemID] or count(bagCountOf(row.itemID))
			row.here = math.min(left[row.itemID], SupplyListLogic.Outstanding(row))
			left[row.itemID] = left[row.itemID] - row.here
		end
	end
	return rows
end

--- "open", "partly" (some ready here, stocked or in the mail), "sent" (the rest is all in the mail)
--- or "stocked".
function SupplyListLogic.Status(row)
	if SupplyListLogic.IsStocked(row) then
		return "stocked"
	elseif SupplyListLogic.Outstanding(row) == 0 then
		return "sent"
	elseif count(row.here) > 0 or SupplyListLogic.Done(row) > 0 then
		return "partly"
	end
	return "open"
end

--- What the cart and vendors should see per item for the rows not yet stocked up:
--- { [itemID] = { quantity, forCharacters = { characterKey, … } } }. A row for another character
--- needs its outstanding count in this character's bags; rows for this character want that many
--- more than it holds now (heldOf, added once per item), as the cart takes what it holds off the need.
--- `isBought(row)`, optional, leaves out rows that are not bought (SupplyListLogic.IsBought).
function SupplyListLogic.CartNeeds(rows, currentKey, heldOf, isBought)
	local needs = {}
	for _, row in ipairs(rows) do
		local still = SupplyListLogic.Outstanding(row)
		if still > 0 and (not isBought or isBought(row)) then
			local need = needs[row.itemID] or { quantity = 0, forCharacters = {} }
			if row.forCharacter == currentKey and not need.countsHeld then
				need.quantity, need.countsHeld = need.quantity + count(heldOf(row.itemID)), true
			end
			need.quantity = need.quantity + still
			need.forCharacters[#need.forCharacters + 1] = row.forCharacter
			needs[row.itemID] = need
		end
	end
	return needs
end

--- Lines for MailLogic.BuildMailPlan: per item, an allocation per other character that still
--- wants it. `names[itemID]` labels the line.
function SupplyListLogic.MailLines(rows, currentKey, names)
	local lines, byItem = {}, {}
	for _, row in ipairs(rows) do
		local still = SupplyListLogic.Outstanding(row)
		if mailableTo(row, currentKey) and still > 0 then
			local line = byItem[row.itemID]
			if not line then
				line = { itemID = row.itemID, name = names and names[row.itemID], allocations = {} }
				byItem[row.itemID] = line
				lines[#lines + 1] = line
			end
			line.allocations[#line.allocations + 1] = { characterKey = row.forCharacter, mailQuantity = still }
		end
	end
	table.sort(lines, function(a, b) return a.itemID < b.itemID end)
	return lines
end

local function restockShortfalls(context, characterKey, rules)
	local shortfalls = {}
	for itemID, rule in pairs(rules) do
		if rule.restock and rule.keep then
			local short = rule.keep - context.heldWithRestocks(characterKey, itemID)
			if short > 0 then
				shortfalls[#shortfalls + 1] = { itemID = itemID, short = short }
			end
		end
	end
	table.sort(shortfalls, function(a, b) return a.itemID < b.itemID end)
	return shortfalls
end

--- Supply rows for the restock rules the bank character cannot fill. `context`:
---   byCharacter       protection rules per character (ProtectionLogic store.byCharacter)
---   heldWithRestocks  function(characterKey, itemID): held plus restocks on their way
---   bankKey           the bank character, or nil
---   bankSpare         function(itemID): what the bank character can give (bags and bank, over its own keep)
--- Characters are served in name order from the bank character's spare, as the restock mail does.
function SupplyListLogic.RestockRows(context)
	local keys, rows, left = {}, {}, {}
	for characterKey in pairs(context.byCharacter or {}) do
		keys[#keys + 1] = characterKey
	end
	table.sort(keys)
	for _, characterKey in ipairs(keys) do
		for _, shortfall in ipairs(restockShortfalls(context, characterKey, context.byCharacter[characterKey])) do
			local itemID = shortfall.itemID
			local fromBank = 0
			if context.bankKey and characterKey ~= context.bankKey then
				left[itemID] = left[itemID] or count(context.bankSpare(itemID))
				fromBank = math.min(left[itemID], shortfall.short)
				left[itemID] = left[itemID] - fromBank
			end
			if shortfall.short > fromBank then
				rows[#rows + 1] = { itemID = itemID, quantity = shortfall.short - fromBank, forCharacter = characterKey,
					restock = true, heldBefore = 0, sent = 0, stocked = 0 }
			end
		end
	end
	return rows
end

-- Ways to get a row's item that the player can pick in the Supplies tab; a row without `source`
-- takes the cheapest (BestPlace).
SupplyListLogic.SOURCES = { "craft", "auction", "vendor", "character" }

local SOURCE_KNOWN = { craft = true, auction = true, vendor = true, character = true }

-- The other character holding the most of a row's item, or nil.
local function biggestHolder(row, holders)
	local best
	for _, holder in ipairs(holders or {}) do
		if holder.characterKey ~= row.forCharacter and holder.quantity > 0 and (not best or holder.quantity > best.quantity) then
			best = holder
		end
	end
	return best
end

local function craftOption(facts)
	if not facts.crafter then
		return { kind = "craft", available = false, reason = "noRecipe" }
	end
	return { kind = "craft", available = true, price = facts.craftCost, characterKey = facts.crafter,
		atLeast = facts.craftMissingPrice == true }
end

local function holderOption(row, facts)
	local holder = biggestHolder(row, facts.holders)
	if not holder then
		return { kind = "character", available = false, reason = "noneHeld" }
	end
	return { kind = "character", available = true, price = 0, characterKey = holder.characterKey, quantity = holder.quantity }
end

local function sourceOption(kind, row, facts)
	if kind == "craft" then
		return craftOption(facts)
	elseif kind == "character" then
		return holderOption(row, facts)
	elseif kind == "auction" then
		local known = facts.auctionPrice ~= nil
		return { kind = "auction", available = known, price = facts.auctionPrice, reason = not known and "noPrice" or nil }
	end
	local sold = facts.soldByVendor == true
	return { kind = "vendor", available = sold, price = facts.vendorPrice, reason = not sold and "noVendor" or nil }
end

--- Every way to get a row's item, in SOURCES order: { kind, available, price?, characterKey?,
--- quantity?, atLeast?, reason? }. `atLeast`: a craft with a material without a price, so `price`
--- counts only the priced ones. `reason` says why an option is not available: noRecipe, noPrice,
--- noVendor, noneHeld.
--- facts = { holders = { { characterKey, quantity } }, soldByVendor, vendorPrice, auctionPrice,
---           craftCost, crafter, craftMissingPrice }.
function SupplyListLogic.SourceOptions(row, facts)
	local options = {}
	for _, kind in ipairs(SupplyListLogic.SOURCES) do
		options[#options + 1] = sourceOption(kind, row, facts)
	end
	return options
end

local function byKind(options)
	local keyed = {}
	for _, option in ipairs(options) do
		keyed[option.kind] = option
	end
	return keyed
end

-- A vendor unless the auction house is known to be cheaper; the auction house when no vendor sells it.
local function cheaperShop(vendor, auction)
	if vendor.available and not (vendor.price and auction.available and auction.price < vendor.price) then
		return vendor
	end
	return auction.available and auction or nil
end

-- The cheaper shop, or a craft when its full cost is known and below the shop's price.
local function cheapestShop(options)
	local shop, craft = cheaperShop(options.vendor, options.auction), options.craft
	local craftPriced = craft.available and craft.price and not craft.atLeast
	if craftPriced and (not shop or (shop.price and craft.price < shop.price)) then
		return craft
	end
	return shop
end

--- Where to get the rest of a row, first match wins: "here" (ready in these bags), the source the
--- player picked (`row.source`, marked `chosen`) when it is available, "character" (another character
--- holds some; the one with most), then the cheapest of "vendor", "auction" and "craft".
--- facts: as SourceOptions. Returns a SourceOptions entry or { kind = "here", quantity }, or nil when
--- nothing is known.
function SupplyListLogic.BestPlace(row, facts)
	if count(row.here) > 0 then
		return { kind = "here", quantity = row.here }
	end
	local options = byKind(SupplyListLogic.SourceOptions(row, facts))
	local chosen = row.source and options[row.source]
	if chosen and chosen.available then
		chosen.chosen = true
		return chosen
	end
	if options.character.available then
		return options.character
	end
	return cheapestShop(options)
end

--- Sets the source the player picked for a row; nil or an unknown kind goes back to the cheapest.
function SupplyListLogic.SetSource(row, kind)
	row.source = SOURCE_KNOWN[kind] and kind or nil
end

--- Whether the auction cart and the vendor window buy a row's item: not when it is crafted, or when
--- the player picked another character to send it.
function SupplyListLogic.IsBought(row, place)
	if not place then
		return true
	end
	return not (place.kind == "craft" or (place.kind == "character" and row.source == "character"))
end

--- The price of one from the cheaper of the vendor and the auction house, or nil when neither has one.
function SupplyListLogic.ShopPrice(facts)
	local vendor = facts.soldByVendor and facts.vendorPrice or nil
	local auction = facts.auctionPrice
	if vendor and auction then
		return math.min(vendor, auction)
	end
	return vendor or auction
end

--- What crafting saves on one unit against SupplyListLogic.ShopPrice, when `place` is a craft with a
--- full price and either shop has one; nil otherwise.
function SupplyListLogic.CraftSaving(place, facts)
	if not (place and place.kind == "craft" and place.price and not place.atLeast) then
		return nil
	end
	local shop = SupplyListLogic.ShopPrice(facts)
	return shop and math.max(0, shop - place.price) or nil
end

--- Reads "/tw supplies add <item> [count] [character]": the item as a link or an item ID, then an
--- optional count and the first name of a character. Returns { itemID, quantity, characterName },
--- with quantity 1 and characterName nil when not given, or nil without an item.
function SupplyListLogic.ParseAddCommand(text)
	text = tostring(text or "")
	local itemID, rest = text:match("|Hitem:(%d+).-|h|r(.*)$")
	if not itemID then
		itemID, rest = text:match("^%s*(%d+)(.*)$")
	end
	if not itemID then
		return nil
	end
	local quantity, characterName = rest:match("^%s*(%d*)%s*(%S*)")
	return { itemID = tonumber(itemID), quantity = tonumber(quantity) or 1,
		characterName = characterName ~= "" and characterName or nil }
end
