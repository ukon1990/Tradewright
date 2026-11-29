-- Run with: lua5.1 tests/test_protection_logic.lua (from Tradewright root)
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
for _, file in ipairs({ "Tradewright_ProtectionLogic.lua", "Tradewright_MailLogic.lua" }) do
	local chunk, err = loadfile(root .. "/src/util/" .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
local PL, ML = pe.ProtectionLogic, pe.MailLogic
local ALL, EVERY = PL.ALL, PL.EVERY_UNIT

-- Which rules apply to a character
do
	local store = {}
	PL.SetRule(store, ALL, 10, { post = true })
	PL.SetRule(store, "Raider-Realm", 10, { mail = true, keep = 60 })
	PL.SetRule(store, ALL, 11, { mail = true, keep = 5 })
	PL.SetRule(store, "Raider-Realm", 11, { mail = true, keep = 20 })
	check("Rules: an all-characters rule applies to everyone", PL.KeepFor(store, "Alt-Realm", 10, "post") == EVERY)
	check("Rules: a character rule applies to that character only", PL.KeepFor(store, "Alt-Realm", 10, "mail") == nil
		and PL.KeepFor(store, "Raider-Realm", 10, "mail") == 60)
	check("Rules: of two keep amounts the higher one holds", PL.KeepFor(store, "Raider-Realm", 11, "mail") == 20
		and PL.KeepFor(store, "Alt-Realm", 11, "mail") == 5)
	check("Rules: spare is what is above the keep amount", PL.Spare(store, "Raider-Realm", 10, "mail", 84) == 24
		and PL.Spare(store, "Raider-Realm", 10, "post", 84) == 0 and PL.Spare(store, "Raider-Realm", 99, "mail", 7) == 7)
	local amounts = PL.KeepAmounts(store, "Raider-Realm", "mail")
	check("Rules: keep amounts leave out fully protected items", amounts[10] == 60 and amounts[11] == 20
		and PL.KeepAmounts(store, "Raider-Realm", "post")[10] == nil)
end

-- Saving and removing rules
do
	local store = {}
	PL.SetRule(store, "Raider-Realm", 10, { mail = true, keep = 12.7, restock = true })
	local rule = PL.GetRule(store, "Raider-Realm", 10)
	check("Save: keep amounts are whole numbers", rule.keep == 12 and rule.restock == true)
	PL.SetRule(store, ALL, 10, { mail = true, restock = true })
	check("Save: an all-characters rule never restocks", PL.GetRule(store, ALL, 10).restock == nil)
	PL.SetRule(store, "Raider-Realm", 11, { post = true, restock = true })
	check("Save: restock needs a keep amount", PL.GetRule(store, "Raider-Realm", 11).restock == nil)
	PL.SetRule(store, "Raider-Realm", 12, { post = true, keep = 20, restock = true })
	check("Save: restock needs mail protection, or the units would go back as surplus",
		PL.GetRule(store, "Raider-Realm", 12).restock == nil)
	PL.SetRule(store, "Raider-Realm", 12, nil)
	PL.SetRule(store, "Raider-Realm", 10, nil)
	PL.SetRule(store, "Raider-Realm", 11, { mail = false, post = false })
	check("Save: a rule that protects from nothing is removed with its empty character", store.byCharacter["Raider-Realm"] == nil)
	check("Save: rows list every rule", #PL.ListRules(store) == 1 and PL.ListRules(store)[1].scope == ALL)
	check("Choice: a rule reads back as the choice that made it", PL.ProtectedFrom(PL.FromChoice("both")) == "both"
		and PL.ProtectedFrom(PL.FromChoice("post")) == "post" and PL.ProtectedFrom(PL.FromChoice("none")) == "none"
		and PL.ProtectedFrom(nil) == "none")
end

-- Changing what one kind keeps
do
	local both = { mail = true, post = true, keep = 10 }
	check("Kind keep: a new amount for one kind of a rule protecting both is refused",
		PL.WithKindKeep(both, "post", 20) == nil and PL.WithKindKeep(both, "mail", EVERY) == nil)
	local mailOnly = PL.WithKindKeep(both, "post", nil)
	check("Kind keep: taking one kind out leaves the other with its amount", mailOnly.mail and not mailOnly.post and mailOnly.keep == 10)
	local same = PL.WithKindKeep({ mail = true, keep = 10 }, "post", 10)
	check("Kind keep: the same amount joins the other kind", same.mail and same.post and same.keep == 10)
	local every = PL.WithKindKeep({ post = true, keep = 5 }, "post", EVERY)
	check("Kind keep: every unit has no keep amount", every.post and every.keep == nil)
	check("Kind keep: works without a rule", PL.WithKindKeep(nil, "mail", 3).keep == 3)
	check("Kind keep: leaves the rule given alone", both.post == true)
end

-- Carrying over the keep amounts and Ignore rules saved before
do
	local store = {}
	local moved = PL.MoveOldMailKeeps(store, { ["Raider-Realm"] = { [10] = 60, [11] = 0 } })
		+ PL.MoveOldAuctionRules(store, { ["20"] = { ignore = true, reserveQty = 4 }, ["21"] = { reserveQty = 3 }, ["22"] = {} })
	check("Carry-over: counts what it moved", moved == 3, moved)
	check("Carry-over: a mail keep amount becomes a character mail rule",
		PL.GetRule(store, "Raider-Realm", 10).mail and PL.GetRule(store, "Raider-Realm", 10).keep == 60)
	check("Carry-over: Ignore becomes posting protection for all, whatever its keep", PL.KeepFor(store, "Any", 20, "post") == EVERY)
	check("Carry-over: a Sell tab keep becomes an all-characters keep", PL.KeepFor(store, "Any", 21, "post") == 3
		and PL.KeepFor(store, "Any", 21, "mail") == nil)
end

-- Restocking characters up to their keep amounts
do
	local store = {}
	PL.SetRule(store, "Raider-Realm", 1, { mail = true, post = true, keep = 60, restock = true })
	PL.SetRule(store, "Raider-Realm", 2, { mail = true, keep = 20, restock = true })
	PL.SetRule(store, "Raider-Realm", 3, { mail = true, keep = 5 })
	PL.SetRule(store, "Healer-Realm", 2, { mail = true, keep = 10, restock = true })
	PL.SetRule(store, "Bank-Realm", 1, { mail = true, keep = 100, restock = true })
	local holdings = {
		["Raider-Realm"] = { bags = { [1] = 84, [2] = 10 }, bank = { [2] = 4 }, seenAt = 100 },
		["Healer-Realm"] = { bags = {}, seenAt = 100 },
	}
	local plan = PL.BuildRestockPlan(store, holdings, { [1] = 500, [2] = 8, [3] = 50 }, "Bank-Realm")
	check("Restock: earlier characters are served first from what the bank can spare", #plan == 1
		and plan[1].characterKey == "Healer-Realm" and plan[1].items[1].quantity == 8)
	plan = PL.BuildRestockPlan(store, holdings, { [2] = 100 }, "Bank-Realm")
	check("Restock: one destination per character short of something, sorted, never the bank itself", #plan == 2
		and plan[1].characterKey == "Healer-Realm" and plan[2].characterKey == "Raider-Realm")
	check("Restock: sends the shortfall counting bags and bank", plan[2].items[1].itemID == 2 and plan[2].items[1].quantity == 6)
	check("Restock: nothing for items at their keep amount or without the tick", #plan[2].items == 1)

	PL.NoteRestockSent(store, "Raider-Realm", { itemID = 2, quantity = 6, before = 14 }, 200)
	plan = PL.BuildRestockPlan(store, holdings, { [2] = 100 }, "Bank-Realm")
	check("Restock: a restock on its way counts as held", #plan == 1 and plan[1].characterKey == "Healer-Realm")
	PL.ForgetArrivedRestocks(store, holdings, 300)
	check("Restock: not seen since it was sent, it is still on its way", store.restockSent["Raider-Realm"][2] ~= nil)
	holdings["Raider-Realm"] = { bags = { [1] = 84, [2] = 11 }, bank = { [2] = 4 }, seenAt = 350 }
	PL.ForgetArrivedRestocks(store, holdings, 350)
	check("Restock: looting one more meanwhile is not taking the restock", store.restockSent["Raider-Realm"] ~= nil)
	holdings["Raider-Realm"] = { bags = { [1] = 84, [2] = 16 }, bank = { [2] = 4 }, seenAt = 400 }
	PL.ForgetArrivedRestocks(store, holdings, 400)
	check("Restock: seen holding more, it has arrived", store.restockSent["Raider-Realm"] == nil)
	PL.NoteRestockSent(store, "Healer-Realm", { itemID = 2, quantity = 10, before = 0 }, 500)
	PL.ForgetArrivedRestocks(store, holdings, 500 + 31 * 24 * 3600)
	check("Restock: after 30 days it no longer counts", store.restockSent["Healer-Realm"] == nil)
end

-- Adding an item by typing
do
	check("Add: an item ID", PL.ParseItemInput(" 12359 ") == 12359)
	check("Add: a pasted item link", PL.ParseItemInput("|cffffffff|Hitem:15993::::::::60:::::|h[Thorium Grenade]|h|r") == 15993)
	check("Add: a name is no ID", PL.ParseItemInput("Thorium") == nil)
	local names = { [1] = "Thorium Bar", [2] = "Dense Thorium Shells", [3] = "Thorium Ore", [4] = "Runecloth" }
	local matches = PL.MatchItems({ 1, 2, 3, 4, 5 }, function(id) return names[id] end, "thor", 2)
	check("Search: names starting with the text first, then by name, up to the limit", #matches == 2
		and matches[1].itemID == 1 and matches[2].itemID == 3)
	check("Search: an empty text finds nothing", #PL.MatchItems({ 1 }, function(id) return names[id] end, "", 5) == 0)
end

-- Protected rows in the mail review
do
	local rows = ML.BuildReviewRows({ [1] = { quantity = 10, quality = 1, sellable = true, name = "A" },
		[2] = { quantity = 5, quality = 1, sellable = true, name = "B" } }, {}, {}, true, { [2] = true })
	ML.SendOnly(rows, function() return false end, "protected")
	local reasons = {}
	for _, row in ipairs(rows) do reasons[row.itemID] = row.reason end
	check("Review: protected rows send nothing", reasons[1] == "protected")
	check("Review: rows skipped by hand keep saying so", reasons[2] == "skipped")
end

if failed > 0 then
	print(failed .. " protection logic test(s) failed")
	os.exit(1)
end
print("All protection logic tests passed")
