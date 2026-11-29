local _, Tradewright = ...

-- Protected items: rules that keep an item, or a minimum amount of it, out of mail and out of bulk
-- auction posting, for all characters or one. No WoW API here, so the offline tests can load this
-- file alone.
--
-- store = {
--   all         = { [itemID] = rule },
--   byCharacter = { [characterKey] = { [itemID] = rule } },
--   restockSent = { [characterKey] = { [itemID] = { quantity, before, at } } },
-- }
-- rule = { mail = true?, post = true?, keep = N?, restock = true? }
-- `mail` and `post` say what the item is protected from. Without `keep` every unit is protected;
-- with it only what is above `keep` may go. `restock` (character rules with a keep amount only) has
-- the bank character mail the character up to `keep`.
local ProtectionLogic = {}
Tradewright.ProtectionLogic = ProtectionLogic

ProtectionLogic.ALL = "all"
--- What KeepFor returns for an item protected without a keep amount: no unit may go.
ProtectionLogic.EVERY_UNIT = math.huge

-- A sent restock counts as on its way for at most this long: mail is returned after 30 days.
local RESTOCK_TRAVEL_SECONDS = 30 * 24 * 3600

local function scopeTable(store, scope, create)
	if scope == ProtectionLogic.ALL then
		if create then
			store.all = store.all or {}
		end
		return store.all
	end
	if create then
		store.byCharacter = store.byCharacter or {}
		store.byCharacter[scope] = store.byCharacter[scope] or {}
	end
	return store.byCharacter and store.byCharacter[scope]
end

local function wholeAmount(value)
	local amount = math.floor(tonumber(value) or 0)
	return amount > 0 and amount or nil
end

-- Saved booleans are true or absent, never false, so the saved file only holds what is set.
local function flag(value)
	return value and true or nil
end

-- A clean copy of `rule` with only the fields that mean something, or nil when it protects nothing.
local function normalizeRule(rule, scope)
	if not rule or not (rule.mail or rule.post) then
		return nil
	end
	local keep = wholeAmount(rule.keep)
	-- Restocking fills a character up to what mail keeps there: it needs a character, a keep amount
	-- and mail protection, or the restocked units would go straight back as surplus.
	local restock = scope ~= ProtectionLogic.ALL and keep ~= nil and rule.mail and rule.restock
	return { mail = flag(rule.mail), post = flag(rule.post), keep = keep, restock = flag(restock) }
end

--- The rule for `itemID` in `scope` ("all" or a character key), or nil.
function ProtectionLogic.GetRule(store, scope, itemID)
	local rules = store and scopeTable(store, scope, false)
	return rules and rules[tonumber(itemID)]
end

--- Saves `rule` for `itemID` in `scope`; a rule that protects from nothing removes it. Emptied
--- character tables are removed, so the saved file only holds real rules.
function ProtectionLogic.SetRule(store, scope, itemID, rule)
	itemID = tonumber(itemID)
	if not itemID then
		return
	end
	local clean = normalizeRule(rule, scope)
	local rules = scopeTable(store, scope, clean ~= nil)
	if not rules then
		return
	end
	rules[itemID] = clean
	if scope ~= ProtectionLogic.ALL and next(rules) == nil then
		store.byCharacter[scope] = nil
	end
end

--- How many of `itemID` `characterKey` keeps from `kind` ("mail" or "post"): nil when nothing
--- protects it, EVERY_UNIT when a rule without a keep amount does, else the highest keep amount.
function ProtectionLogic.KeepFor(store, characterKey, itemID, kind)
	local keep
	for _, scope in ipairs({ ProtectionLogic.ALL, characterKey }) do
		local rule = ProtectionLogic.GetRule(store, scope, itemID)
		if rule and rule[kind] then
			keep = math.max(keep or 0, rule.keep or ProtectionLogic.EVERY_UNIT)
		end
	end
	return keep
end

--- How many of `quantity` may go by `kind`, after what the rules keep.
function ProtectionLogic.Spare(store, characterKey, itemID, kind, quantity)
	local keep = ProtectionLogic.KeepFor(store, characterKey, itemID, kind) or 0
	return math.max(0, (tonumber(quantity) or 0) - keep)
end

--- The keep amounts of the rules that protect from `kind` for `characterKey` with a keep amount:
--- { [itemID] = keep }. Items protected without a keep amount are left out.
function ProtectionLogic.KeepAmounts(store, characterKey, kind)
	local amounts = {}
	for _, scope in ipairs({ ProtectionLogic.ALL, characterKey }) do
		for itemID in pairs(scopeTable(store or {}, scope, false) or {}) do
			local keep = ProtectionLogic.KeepFor(store, characterKey, itemID, kind)
			if keep and keep < ProtectionLogic.EVERY_UNIT then
				amounts[itemID] = keep
			end
		end
	end
	return amounts
end

--- A copy of `rule` (nil for none) that protects from `kind` keeping `keep` (a number, or EVERY_UNIT
--- for every unit), or that no longer protects from `kind` when `keep` is nil. A rule has one keep
--- amount for both kinds, so a new amount on a rule that also protects from the other kind would
--- change that kind too: that is refused with nil.
function ProtectionLogic.WithKindKeep(rule, kind, keep)
	local changed = {}
	for field, value in pairs(rule or {}) do
		changed[field] = value
	end
	if keep == nil then
		changed[kind] = nil
		return changed
	end
	local amount = keep < ProtectionLogic.EVERY_UNIT and keep or nil
	local other = kind == "mail" and "post" or "mail"
	if changed[other] and changed.keep ~= amount then
		return nil
	end
	changed[kind], changed.keep = true, amount
	return changed
end

--- What a rule protects from, as one choice of the Protected items view: "mail", "post", "both" or "none".
function ProtectionLogic.ProtectedFrom(rule)
	if not rule then
		return "none"
	end
	return rule.mail and rule.post and "both" or rule.mail and "mail" or rule.post and "post" or "none"
end

--- The mail and post fields for one such choice: { mail, post }.
function ProtectionLogic.FromChoice(choice)
	return { mail = choice == "mail" or choice == "both", post = choice == "post" or choice == "both" }
end

--- The item a typed text names by ID ("12359") or by a pasted item link, else nil.
function ProtectionLogic.ParseItemInput(text)
	text = tostring(text or "")
	return tonumber(text:match("|Hitem:(%d+)") or text:match("^%s*(%d+)%s*$"))
end

--- Up to `limit` of `itemIDs` whose name (`nameOf(itemID)`, nil when not known) contains `query`,
--- names starting with it first, then by name: { { itemID, name } }.
function ProtectionLogic.MatchItems(itemIDs, nameOf, query, limit)
	query = tostring(query or ""):lower()
	local matches = {}
	if query == "" then
		return matches
	end
	for _, itemID in ipairs(itemIDs) do
		local name = nameOf(itemID)
		local at = name and name:lower():find(query, 1, true)
		if at then
			matches[#matches + 1] = { itemID = itemID, name = name, starts = at == 1 }
		end
	end
	table.sort(matches, function(a, b)
		if a.starts ~= b.starts then
			return a.starts
		end
		return a.name < b.name
	end)
	for index = #matches, (limit or #matches) + 1, -1 do
		matches[index] = nil
	end
	return matches
end

--- Every rule as a row: { itemID, scope, mail, post, keep, restock }, in no set order.
function ProtectionLogic.ListRules(store)
	local rows = {}
	local function add(scope, rules)
		for itemID, rule in pairs(rules or {}) do
			rows[#rows + 1] = { itemID = itemID, scope = scope, mail = rule.mail == true, post = rule.post == true,
				keep = rule.keep, restock = rule.restock == true }
		end
	end
	add(ProtectionLogic.ALL, store and store.all)
	for characterKey, rules in pairs(store and store.byCharacter or {}) do
		add(characterKey, rules)
	end
	return rows
end

--- Moves the mail keep amounts saved before protection rules existed into `store`:
--- keepByCharacter[characterKey][itemID] = n becomes that character's mail rule keeping n. Returns
--- how many rules were made. The caller clears the old table.
function ProtectionLogic.MoveOldMailKeeps(store, keepByCharacter)
	local moved = 0
	for characterKey, keeps in pairs(keepByCharacter or {}) do
		for itemID, keep in pairs(keeps) do
			if wholeAmount(keep) then
				ProtectionLogic.SetRule(store, characterKey, itemID, { mail = true, keep = keep })
				moved = moved + 1
			end
		end
	end
	return moved
end

--- Moves the Sell tab's Ignore and Keep rules saved before protection rules existed into `store`:
--- byItemID["id"] = { ignore, reserveQty } becomes an all-characters posting rule. Returns how many
--- rules were made. The caller clears the old table.
function ProtectionLogic.MoveOldAuctionRules(store, auctionRules)
	local moved = 0
	for key, rule in pairs(auctionRules or {}) do
		local keep = wholeAmount(rule.reserveQty)
		if rule.ignore == true or keep then
			ProtectionLogic.SetRule(store, ProtectionLogic.ALL, key, { post = true, keep = rule.ignore ~= true and keep or nil })
			moved = moved + 1
		end
	end
	return moved
end

--- What a character's saved holdings ({ bags, bank }) count of an item, bags and bank together.
function ProtectionLogic.HeldBy(record, itemID)
	return record and ((record.bags and record.bags[itemID] or 0) + (record.bank and record.bank[itemID] or 0)) or 0
end
local heldBy = ProtectionLogic.HeldBy

-- A restock is on its way until the character has been seen holding what it had plus the restock,
-- or until the mail would have been returned. Mail waits in the mailbox, which holdings do not
-- count, so a character that loots one more meanwhile has not yet taken the restock.
local function stillTravelling(sent, record, itemID, now)
	if now - sent.at > RESTOCK_TRAVEL_SECONDS then
		return false
	end
	local seenAfter = record and (tonumber(record.seenAt) or 0) > sent.at
	return not (seenAfter and heldBy(record, itemID) >= sent.before + sent.quantity)
end

--- Notes a restock mailed to `characterKey`, so it counts as held until it arrives.
--- item = { itemID, quantity, before }, `before` being what the character held then.
function ProtectionLogic.NoteRestockSent(store, characterKey, item, now)
	store.restockSent = store.restockSent or {}
	store.restockSent[characterKey] = store.restockSent[characterKey] or {}
	local sent = store.restockSent[characterKey]
	local earlier = sent[item.itemID] or { quantity = 0, before = item.before }
	sent[item.itemID] = { quantity = earlier.quantity + item.quantity, before = earlier.before, at = now }
end

--- Forgets the restocks that arrived or were returned. holdings[characterKey] = { bags, bank, seenAt }.
function ProtectionLogic.ForgetArrivedRestocks(store, holdings, now)
	for characterKey, sent in pairs(store.restockSent or {}) do
		for itemID, entry in pairs(sent) do
			if not stillTravelling(entry, holdings[characterKey], itemID, now) then
				sent[itemID] = nil
			end
		end
		if next(sent) == nil then
			store.restockSent[characterKey] = nil
		end
	end
end

--- What a character holds of an item as last saved, plus restocks still on their way to it.
function ProtectionLogic.HeldWithRestocks(store, holdings, characterKey, itemID)
	local sent = store.restockSent and store.restockSent[characterKey]
	local travelling = sent and sent[itemID] and sent[itemID].quantity or 0
	return heldBy(holdings[characterKey], itemID) + travelling
end

local function restockLines(store, holdings, characterKey, rules)
	local lines = {}
	for itemID, rule in pairs(rules) do
		if rule.restock and rule.keep then
			local short = rule.keep - ProtectionLogic.HeldWithRestocks(store, holdings, characterKey, itemID)
			if short > 0 then
				lines[#lines + 1] = { itemID = itemID, short = short }
			end
		end
	end
	table.sort(lines, function(a, b) return a.itemID < b.itemID end)
	return lines
end

--- What the bank character `fromKey` mails to restock the others up to their keep amounts:
--- { { characterKey, items = { { itemID, quantity } }, totalQuantity } }, sorted by character.
--- spare[itemID] is what the bank character can give; earlier characters are served first.
function ProtectionLogic.BuildRestockPlan(store, holdings, spare, fromKey)
	local left, plan, keys = {}, {}, {}
	for characterKey in pairs(store.byCharacter or {}) do
		if characterKey ~= fromKey then
			keys[#keys + 1] = characterKey
		end
	end
	table.sort(keys)
	for _, characterKey in ipairs(keys) do
		local dest = { characterKey = characterKey, items = {}, totalQuantity = 0 }
		for _, line in ipairs(restockLines(store, holdings, characterKey, store.byCharacter[characterKey])) do
			left[line.itemID] = left[line.itemID] or tonumber(spare[line.itemID]) or 0
			local give = math.min(line.short, left[line.itemID])
			if give > 0 then
				left[line.itemID] = left[line.itemID] - give
				dest.items[#dest.items + 1] = { itemID = line.itemID, quantity = give }
				dest.totalQuantity = dest.totalQuantity + give
			end
		end
		if #dest.items > 0 then
			plan[#plan + 1] = dest
		end
	end
	return plan
end
