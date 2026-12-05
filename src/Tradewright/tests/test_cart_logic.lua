-- Run with: lua5.1 tests/test_cart_logic.lua (from Tradewright root)
-- The cart shared with the website: merging the server's cart, tombstones, the copy strings,
-- purchases and group budgets, and the saved format.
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

local pe = {}
for _, file in ipairs({ "Tradewright_SavedFormatLogic.lua", "Tradewright_CartLogic.lua", "Tradewright_CartStringLogic.lua" }) do
	assert(loadfile(root .. "/src/util/" .. file))("Tradewright", pe)
end
local CL = pe.CartLogic
local SFL = pe.SavedFormatLogic

local ME, ALT = "Ane-Draenor", "Mirelle-Draenor"
local HERB, ORE = 210796, 210930

local function count(map)
	local n = 0
	for _ in pairs(map) do
		n = n + 1
	end
	return n
end

local function serverLine(fields)
	local line = { kind = "item", itemId = HERB, name = "Mycobloom", quantity = 20, bought = 0, origin = "web", updatedAt = 1000 }
	for key, value in pairs(fields) do
		line[key] = value
	end
	return line
end

-- Merging the server's cart
do
	local store = {}
	local cart = CL.CartOf(store, "3:1084")
	cart.lines.a1 = { uid = "a1", kind = "item", itemId = HERB, quantity = 20, bought = 5, origin = "web", updatedAt = 2000,
		onServer = true }
	cart.lines.full = { uid = "full", kind = "item", itemId = HERB, quantity = 3, bought = 3, doneAt = 1400, updatedAt = 1400 }
	cart.lines.a2 = { uid = "a2", kind = "item", itemId = ORE, quantity = 10, bought = 0, origin = "web", updatedAt = 500, onServer = true }
	cart.lines.g1 = { uid = "g1", kind = "item", itemId = ORE, quantity = 3, bought = 0, origin = "game", updatedAt = 3000 }
	cart.lines.gone = { uid = "gone", kind = "item", itemId = ORE, quantity = 3, bought = 0, origin = "web", updatedAt = 100, onServer = true }
	cart.lines.old = { uid = "old", kind = "item", itemId = ORE, quantity = 3, bought = 0, origin = "web", updatedAt = 100, onServer = true }
	local merged = CL.MergeServerCarts(store, { carts = {
		{ marketKey = "3:1084", updatedAt = 1500, removed = { "gone" },
			groups = { { uid = "grp", name = "Flips", budgetCopper = 200000, budgetUpdatedAt = 900, maxPriceRule = "rule" } },
			lines = {
				serverLine({ uid = "a1", quantity = 30, updatedAt = 1000 }),
				serverLine({ uid = "a2", itemId = ORE, quantity = 12, bought = 2, updatedAt = 1000, maxPriceCopper = 1500 }),
				serverLine({ uid = "a3", groupUid = "grp", quantity = 5, characterName = ALT, updatedAt = 1200 }),
				serverLine({ uid = "full", quantity = 3, bought = 1, updatedAt = 1450 }),
				serverLine({ uid = "bad id!", quantity = 5 }),
				serverLine({ uid = "a4", quantity = 0 }),
			} },
		{ updatedAt = 1 },
	} }, 4000)
	check("Merge: one cart per market key", merged == 1 and store.carts["3:1084"] == cart)
	check("Merge: a newer saved line beats an older server line", cart.lines.a1.quantity == 20 and cart.lines.a1.bought == 5)
	check("Merge: a newer server line replaces the saved one", cart.lines.a2.quantity == 12 and cart.lines.a2.bought == 2
		and cart.lines.a2.maxPriceCopper == 1500 and cart.lines.a2.onServer)
	check("Merge: new server lines are added", cart.lines.a3 and cart.lines.a3.characterName == ALT and cart.lines.a3.groupUid == "grp")
	check("Merge: lines without a good uid or quantity are skipped", cart.lines["bad id!"] == nil and cart.lines.a4 == nil)
	check("Merge: removed uids are dropped", cart.lines.gone == nil)
	check("Merge: game lines the server has not seen stay", cart.lines.g1 and cart.lines.g1.quantity == 3)
	check("Merge: a line the server stopped listing leaves", cart.lines.old == nil)
	check("Merge: a newer server line never lowers what was bought in game", cart.lines.full.bought == 3
		and cart.lines.full.doneAt == 1400)
	check("Merge: groups come with their budget", cart.groups.grp and cart.groups.grp.budgetCopper == 200000
		and cart.groups.grp.name == "Flips")

	cart.lines.a2.bought, cart.lines.a2.updatedAt = 6, 3000
	CL.SetBudget(cart.groups.grp, 150000, 2500)
	CL.MergeServerCarts(store, { carts = { { marketKey = "3:1084", updatedAt = 2000,
		groups = { { uid = "grp", name = "Flips renamed", budgetCopper = 200000, budgetUpdatedAt = 900 } },
		lines = { serverLine({ uid = "a2", itemId = ORE, quantity = 12, bought = 2, updatedAt = 1000 }),
			serverLine({ uid = "a1", quantity = 30, updatedAt = 2500 }), serverLine({ uid = "a3", updatedAt = 1200 }) } } } }, 4000)
	check("Merge: a line changed in game after the server wrote stays as it is", cart.lines.a2.bought == 6)
	check("Merge: a newer server line keeps what was bought in game", cart.lines.a1.quantity == 30 and cart.lines.a1.bought == 5)
	check("Merge: a budget set in game later stays; the name follows the server",
		cart.groups.grp.budgetCopper == 150000 and cart.groups.grp.name == "Flips renamed")
	CL.MergeServerCarts(store, { carts = { { marketKey = "3:1084", updatedAt = 2000,
		groups = { { uid = "grp", budgetCopper = 300000, budgetUpdatedAt = 2600 } } } } }, 4000)
	check("Merge: a newer server budget wins", cart.groups.grp.budgetCopper == 300000 and cart.groups.grp.budgetUpdatedAt == 2600)
	cart.lines.a1.bought = 30
	CL.MergeServerCarts(store, { carts = { { marketKey = "3:1084", lines = { serverLine({ uid = "a1", quantity = 30, updatedAt = 2700 }) } } } }, 4000)
	check("Merge: a line bought in full is done", cart.lines.a1.doneAt == 2700)
	cart.groups.old = { uid = "old" }
	cart.lines.named = { uid = "named", groupUid = "grp", kind = "item", itemId = ORE, quantity = 1, bought = 0, updatedAt = 1 }
	CL.MergeServerCarts(store, { carts = { { marketKey = "3:1084", updatedAt = 1, removed = { "old", "grp" } } } }, 4000)
	check("Merge: a removed group leaves once no line names it", cart.groups.old == nil and cart.groups.grp ~= nil)
	check("Merge: a malformed payload merges nothing", CL.MergeServerCarts(store, "nonsense", 4000) == 0
		and CL.MergeServerCarts(store, { carts = "x" }, 4000) == 0)
end

-- Tombstones and ticks
do
	local store = {}
	local cart = CL.CartOf(store, "3:1084")
	local line = CL.AddLine(cart, { itemId = HERB, quantity = 4, name = "Mycobloom" }, { now = 100, randomNumber = 7 })
	check("Add: a game line with a new uid", line.origin == "game" and CL.ValidUid(line.uid) and line.bought == 0 and line.updatedAt == 100)
	CL.RemoveLine(line, 200)
	check("Remove: the line stays as a tombstone", cart.lines[line.uid] and line.removedAt == 200 and line.updatedAt == 200
		and not CL.IsOpen(line))
	CL.PruneTombstones(store, 200 + CL.TOMBSTONE_KEEP_SEC - 1)
	check("Tombstone: kept for 30 days", cart.lines[line.uid] ~= nil)
	CL.PruneTombstones(store, 201 + CL.TOMBSTONE_KEEP_SEC)
	check("Tombstone: then it leaves", cart.lines[line.uid] == nil)

	local first = CL.AddLine(cart, { itemId = HERB, quantity = 4 }, { now = 300, randomNumber = 1 })
	local again = CL.AddLine(cart, { itemId = HERB, quantity = 6, maxPriceCopper = 900 }, { now = 310, randomNumber = 2 })
	local forAlt = CL.AddLine(cart, { itemId = HERB, quantity = 2, characterName = ALT }, { now = 320, randomNumber = 3 })
	check("Add: the same item for the same character adds to its open line", first == again and first.quantity == 10
		and first.maxPriceCopper == 900 and first.updatedAt == 310)
	check("Add: another character gets its own line", forAlt ~= first and count(cart.lines) == 2)
	check("Add: nothing without an item or a quantity", CL.AddLine(cart, { itemId = HERB, quantity = 0 }, { now = 1 }) == nil)
	CL.SetDone(first, true, 400)
	check("Done: a ticked line is no longer open", CL.IsDone(first) and not CL.IsOpen(first) and first.updatedAt == 400)
	check("Clear done: removes the ticked lines", CL.ClearDone(cart, 500) == 1 and first.removedAt == 500 and forAlt.removedAt == nil)
	check("NewUid: never a uid that is taken", CL.NewUid({ g64a = true }, 100, 10) == "g64b")
end

-- Purchases, budgets and the next line to buy
do
	local cart = CL.CartOf({}, "3:1084")
	cart.groups.grp = { uid = "grp", budgetCopper = 10000 }
	cart.lines.any = { uid = "any", kind = "item", itemId = HERB, quantity = 10, bought = 0, updatedAt = 0 }
	cart.lines.mine = { uid = "mine", kind = "item", itemId = HERB, quantity = 3, bought = 0, characterName = ME, groupUid = "grp",
		maxPriceCopper = 1500, updatedAt = 0 }
	cart.lines.alt = { uid = "alt", kind = "item", itemId = HERB, quantity = 5, bought = 0, characterName = ALT, updatedAt = 0 }
	cart.lines.craft = { uid = "craft", kind = "craft", itemId = HERB, recipeId = 1, quantity = 5, bought = 0, updatedAt = 0 }
	local lines = CL.LinesFor(cart, "ane-draenor", "item", HERB)
	check("Lines: this character's first, then any character's, never another's", #lines == 2 and lines[1].uid == "mine"
		and lines[2].uid == "any")
	check("Budget: the whole budget is left before buying", CL.BudgetRoom(cart, "grp") == 10000 and CL.BudgetRoom(cart, nil) == nil)
	local credited = CL.CreditPurchase(cart, { characterKey = ME, itemId = HERB, quantity = 5, paidCopper = 6000 }, 50)
	check("Purchase: credits this character's line first, then any character's", credited == 5 and cart.lines.mine.bought == 3
		and cart.lines.any.bought == 2 and cart.lines.alt.bought == 0)
	check("Purchase: a line is done once all of it is bought", CL.IsDone(cart.lines.mine) and cart.lines.mine.doneAt == 50
		and not CL.IsDone(cart.lines.any) and cart.lines.any.updatedAt == 50)
	check("Purchase: what it cost counts for the group", cart.groups.grp.spentCopper == 3600 and CL.GroupSpent(cart, "grp") == 3600
		and CL.BudgetRoom(cart, "grp") == 6400)
	check("Purchase: never more than the lines need", CL.CreditPurchase(cart, { characterKey = ME, itemId = HERB, quantity = 50 }, 60) == 8
		and cart.lines.any.bought == 10)
	CL.MergeServerCart(cart, { updatedAt = 100, lines = {}, removed = { "mine" } })
	check("Budget: a bought line the website drops keeps its spend", cart.lines.mine == nil and CL.BudgetRoom(cart, "grp") == 6400)

	cart.lines.mine2 = { uid = "mine2", kind = "item", itemId = HERB, quantity = 3, bought = 0, characterName = ME, groupUid = "grp",
		maxPriceCopper = 1500, updatedAt = 0 }
	cart.lines.cheap = { uid = "cheap", kind = "item", itemId = HERB, quantity = 3, bought = 0, maxPriceCopper = 900, updatedAt = 0 }
	local limit = CL.BuyLimit(cart, ME, HERB)
	check("Limit: the lowest max and budget of the open lines", limit.maxEach == 900 and limit.room == 6400)
	cart.groups.grp.budgetCopper = 3600
	cart.lines.cheap.removedAt = 1
	check("Limit: spent when every group's budget is spent", CL.BuyLimit(cart, ME, HERB).spent == true)
	check("Limit: none without open lines", CL.BuyLimit(cart, ME, ORE) == nil)

	local tiers = { { unitPrice = 100, quantity = 5 }, { unitPrice = 200, quantity = 5 }, { unitPrice = 900, quantity = 50 } }
	local bought, cost = CL.AffordableUnits(tiers, 8, nil, nil)
	check("Affordable: cheapest first", bought == 8 and cost == 1100)
	bought, cost = CL.AffordableUnits(tiers, 20, 500, nil)
	check("Affordable: stops at the max price", bought == 10 and cost == 1500)
	bought, cost = CL.AffordableUnits(tiers, 20, nil, 1000)
	check("Affordable: stops at the budget", bought == 7 and cost == 900)
	bought = CL.AffordableUnits(CL.TiersAfter(tiers, 7), 5, 500, nil)
	check("Affordable: after units bought for something else", bought == 3)
end

-- Copy strings
do
	local text = "  TW2:retail:3:3%3A1084:grp,2000000,Flips under 70%25;bad|"
		.. "a1,grp,i,19019,,,20,Ane-Draenor,120000;c2,,c,211878,430345,,5,,;x,,i,0,,,1,,;short,i\n"
	local parsed = CL.ParseCartString(text)
	check("TW2: header", parsed and parsed.version == 2 and parsed.gameVersion == "retail" and parsed.region == 3
		and parsed.marketKey == "3:1084")
	check("TW2: groups, escaped names", #parsed.groups == 1 and parsed.groups[1].name == "Flips under 70%"
		and parsed.groups[1].budgetCopper == 2000000)
	local item, craft = parsed.lines[1], parsed.lines[2]
	check("TW2: an item line", item.uid == "a1" and item.groupUid == "grp" and item.kind == "item" and item.itemId == 19019
		and item.quantity == 20 and item.characterName == "Ane-Draenor" and item.maxPriceCopper == 120000)
	check("TW2: a craft line", craft.kind == "craft" and craft.recipeId == 430345 and craft.characterName == nil
		and craft.maxPriceCopper == nil and craft.groupUid == nil)
	check("TW2: unreadable lines are counted", #parsed.lines == 2 and parsed.skipped == 2)

	local pasted = CL.ParseCartString("TW2:retail:3:3%3A1084:||b91e,,c,14146,10440,,1,,6059172")
	check("TW2: a pasted \"||\" (EditBox escape) is the separator", pasted and #pasted.lines == 1 and pasted.skipped == 0
		and pasted.lines[1].uid == "b91e")

	local old = CL.ParseCartString("TW1:retail:3:argent-dawn:i,210930,,,20,Ane-Dr%C3%A5enor,123200,7;c,222,450,,2,,,8")
	check("TW1: still read", old and old.version == 1 and old.realmSlug == "argent-dawn" and #old.lines == 2)
	check("TW1: UTF-8 stays", old.lines[1].characterName == "Ane-Dråenor"
		and old.lines[2].kind == "craft" and old.lines[2].recipeId == 450)
	check("TW1: an empty cart", #CL.ParseCartString("TW1:retail:3:argent-dawn:").lines == 0)
	check("Strings: anything else is no cart string", CL.ParseCartString("hello") == nil and CL.ParseCartString("TW3:x:1:y:") == nil
		and CL.ParseCartString(nil) == nil)

	local unknown = CL.UnknownCharacters(parsed, { ["mirelle-draenor"] = true })
	check("Paste: names characters not on this account", #unknown == 1 and unknown[1] == "Ane-Draenor")

	local cart = CL.CartOf({}, "3:1084")
	cart.lines.c2 = { uid = "c2", kind = "craft", itemId = 211878, recipeId = 430345, quantity = 1, bought = 0, origin = "web",
		removedAt = 5, updatedAt = 5 }
	cart.lines.keep = { uid = "keep", kind = "item", itemId = HERB, quantity = 1, bought = 0, origin = "web", updatedAt = 5 }
	local added, updated = CL.MergePaste(cart, parsed, { now = 900, nameOf = function() return "Named" end,
		known = { ["mirelle-draenor"] = true } })
	check("Paste: adds new lines by uid as game lines", added == 1 and cart.lines.a1.origin == "game" and cart.lines.a1.name == "Named"
		and cart.lines.a1.updatedAt == 900)
	check("Paste: a character not on this account becomes any character", cart.lines.a1.characterName == nil)
	check("Paste: a known uid takes the string's fields and keeps its origin", updated == 1 and cart.lines.c2.quantity == 5
		and cart.lines.c2.origin == "web" and cart.lines.c2.removedAt == nil and cart.lines.c2.updatedAt == 900)
	check("Paste: lines the string does not name stay", cart.lines.keep ~= nil)
	check("Paste: groups by uid with their budget", cart.groups.grp and cart.groups.grp.budgetCopper == 2000000
		and cart.groups.grp.budgetUpdatedAt == 900)
	cart.lines.c2.characterName, cart.lines.c2.bought = ME, 5
	added, updated = CL.MergePaste(cart, CL.ParseCartString(text), { now = 950, known = { ["mirelle-draenor"] = true } })
	check("Paste again: an unchanged line keeps its time", added == 0 and cart.lines.a1.updatedAt == 900)
	check("Paste again: an unknown character on a known line becomes any character", updated == 1
		and cart.lines.c2.characterName == nil)
	check("Paste again: a line bought in full is done", cart.lines.c2.doneAt == 950)
	added = CL.MergePaste(cart, old, { now = 990 })
	check("Paste TW1: its lines come in as new lines with new uids", added == 2 and cart.lines["7"] == nil)
end

-- Saved format
do
	local saved = { formatVersion = 1 }
	local result = SFL.Migrate(saved, SFL.STEPS.TradewrightCartDB)
	check("Format: version 1 becomes version 2", #result.ran == 1 and saved.formatVersion == 2)
	local fresh = {}
	SFL.Stamp(fresh, SFL.STEPS.TradewrightCartDB)
	check("Format: a new cart file starts at version 2", fresh.formatVersion == 2)
end

if failed > 0 then
	print(failed .. " cart logic test(s) failed")
	os.exit(1)
end
print("All cart logic tests passed")
