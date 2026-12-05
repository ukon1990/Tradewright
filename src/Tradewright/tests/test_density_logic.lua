-- Run with: lua5.1 tests/test_density_logic.lua (from Tradewright root)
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
for _, file in ipairs({ "Tradewright_SourceLogic.lua", "Tradewright_NpcInfoLogic.lua", "Tradewright_DensityLogic.lua", "Tradewright_SourceShipping.lua" }) do
	local chunk, err = loadfile(root .. "/src/util/" .. file)
	assert(chunk, err)
	chunk("Tradewright", pe)
end
local SL, DL = pe.SourceLogic, pe.DensityLogic

local RIVERGLADES, ELSEWHERE = 2548, 1412
local HUNTRESS, CRAWLER, MONK = 259055, 263300, 4540
local MONASTERY = 189

-- Seen at once, outdoors
do
	local counts = DL.CountByNpc({ nameplate1 = HUNTRESS, nameplate2 = HUNTRESS, nameplate3 = CRAWLER })
	check("Count: nameplates per NPC", counts[HUNTRESS] == 2 and counts[CRAWLER] == 1)

	local store = SL.EnsureStore(nil, "me")
	check("Seen at once: a first count is kept", DL.RecordSeenAtOnce(store, HUNTRESS, RIVERGLADES, 4))
	check("Seen at once: a smaller one is not", not DL.RecordSeenAtOnce(store, HUNTRESS, RIVERGLADES, 3)
		and DL.SeenAtOnce({ store }, HUNTRESS, RIVERGLADES) == 4)
	DL.RecordSeenAtOnce(store, HUNTRESS, RIVERGLADES, 6)
	DL.RecordSeenAtOnce(store, HUNTRESS, ELSEWHERE, 9)
	check("Seen at once: the most per map", DL.SeenAtOnce({ store }, HUNTRESS, RIVERGLADES) == 6)
	check("Seen at once: any map when none is given", DL.SeenAtOnce({ store }, HUNTRESS) == 9)
	check("Seen at once: never seen", DL.SeenAtOnce({ store }, CRAWLER, RIVERGLADES) == nil)

	local shipped = SL.ShipStore(nil, store)
	check("Ship: the count goes with the NPC", DL.SeenAtOnce({ shipped }, HUNTRESS, RIVERGLADES) == 6)
	local other = SL.EnsureStore(nil, "them")
	DL.RecordSeenAtOnce(other, HUNTRESS, RIVERGLADES, 5)
	SL.ShipStore(shipped, other)
	check("Ship: the larger count wins", DL.SeenAtOnce({ shipped }, HUNTRESS, RIVERGLADES) == 6)

	SL.Prune(store, shipped)
	check("Prune: an NPC known only by counts the shipped data meets is dropped", store.npcs[HUNTRESS] == nil)
	DL.RecordSeenAtOnce(other, HUNTRESS, RIVERGLADES, 8)
	SL.Prune(other, shipped)
	check("Prune: a larger own count stays", other.npcs[HUNTRESS] ~= nil and DL.SeenAtOnce({ shipped, other }, HUNTRESS, RIVERGLADES) == 8)
end

-- Seen places and different ones seen
do
	local sightings = {}
	check("Window: different guids count", DL.CountInWindow(sightings, "a", 0) == 1 and DL.CountInWindow(sightings, "b", 10) == 2)
	check("Window: the same guid counts once", DL.CountInWindow(sightings, "a", 20) == 2)
	check("Window: ones seen too long ago are forgotten", DL.CountInWindow(sightings, "c", 15 + DL.SEEN_WINDOW_SEC) == 2
		and sightings.b == nil)

	local store = SL.EnsureStore(nil, "me")
	check("Seen place: a first place is kept", DL.RecordSeenPlace(store, HUNTRESS, "Wildplains Huntress", { mapID = RIVERGLADES, x = 0.40, y = 0.40 }))
	check("Seen place: one nearby is not kept twice", not DL.RecordSeenPlace(store, HUNTRESS, nil, { mapID = RIVERGLADES, x = 0.401, y = 0.401 }))
	DL.RecordSeenPlace(store, HUNTRESS, nil, { mapID = RIVERGLADES, x = 0.60, y = 0.60 })
	SL.RememberNpc(store, { npcID = HUNTRESS, name = "Wildplains Huntress", place = { mapID = RIVERGLADES, x = 0.60, y = 0.60 } })
	local seen = DL.SeenPlaces({ store }, HUNTRESS)
	check("Seen places: apart from the looted ones", #seen == 1 and seen[1][2] == 0.4 and #store.npcs[HUNTRESS].places == 1)
	check("Seen place: the name is kept", store.npcs[HUNTRESS].name == "Wildplains Huntress")
	DL.RecordSeenPlace(store, CRAWLER, "Sand Crawler", { mapID = ELSEWHERE, x = 0.5, y = 0.5 })
	local onMap = DL.NpcsSeen({ store }, RIVERGLADES)
	check("Npcs seen: per map", onMap[HUNTRESS] == "Wildplains Huntress" and onMap[CRAWLER] == nil and DL.NpcsSeen({ store })[CRAWLER] == "Sand Crawler")

	check("Seen in window: a new most is kept", DL.RecordSeenInWindow(store, HUNTRESS, RIVERGLADES, 23)
		and not DL.RecordSeenInWindow(store, HUNTRESS, RIVERGLADES, 20) and DL.SeenInWindow({ store }, HUNTRESS, RIVERGLADES) == 23)

	local shipped = SL.ShipStore(nil, store)
	check("Ship: seen places and counts go with the NPC", #DL.SeenPlaces({ shipped }, HUNTRESS) == 1
		and DL.SeenInWindow({ shipped }, HUNTRESS) == 23 and DL.NpcsSeen({ shipped })[CRAWLER] == "Sand Crawler")
	SL.Prune(store, shipped)
	check("Prune: seen data the shipped data holds is dropped", store.npcs[HUNTRESS] == nil and store.npcs[CRAWLER] == nil)
	local other = SL.EnsureStore(nil, "them")
	DL.RecordSeenPlace(other, HUNTRESS, nil, { mapID = RIVERGLADES, x = 0.80, y = 0.80 })
	DL.RecordSeenPlace(other, HUNTRESS, nil, { mapID = RIVERGLADES, x = 0.40, y = 0.40 })
	SL.Prune(other, shipped)
	check("Prune: another player's seen places are their own data and stay", #other.npcs[HUNTRESS].seenPlaces == 2)
	shipped.collected.them = 0
	SL.Prune(other, shipped)
	check("Prune: the shipped data's collector keeps only a new seen place", #other.npcs[HUNTRESS].seenPlaces == 1
		and other.npcs[HUNTRESS].seenPlaces[1][2] == 0.8)
end

-- Datasets are never added together: an NPC's seen data comes from the store that knows it best.
do
	local function npcStore(collector, places, seenAtOnce)
		local store = SL.EnsureStore(nil, collector)
		for index = 1, places do
			SL.RememberNpc(store, { npcID = HUNTRESS, name = collector, place = { mapID = RIVERGLADES, x = index / 10, y = 0.5 } })
		end
		DL.RecordSeenAtOnce(store, HUNTRESS, RIVERGLADES, seenAtOnce)
		DL.RecordSeenPlace(store, HUNTRESS, nil, { mapID = RIVERGLADES, x = 0.9, y = 0.9 })
		return store
	end
	local shipped, community, own = npcStore("shipped", 1, 9), npcStore("community", 3, 7), npcStore("own", 2, 4)
	check("Strongest: the store with the most places answers, never the largest of all",
		DL.SeenAtOnce({ shipped, community, own }, HUNTRESS, RIVERGLADES) == 7)
	check("Strongest: own data that knows more wins", DL.SeenAtOnce({ shipped, community, npcStore("own", 5, 4) }, HUNTRESS) == 4)
	check("Strongest: a tie goes to the own data", DL.SeenAtOnce({ shipped, community, npcStore("own", 3, 2) }, HUNTRESS) == 2)
	check("Strongest: seen places of one store", #DL.SeenPlaces({ shipped, community, own }, HUNTRESS) == 1)
	check("Strongest: an NPC seen in one store only", DL.NpcsSeen({ SL.EnsureStore(nil, "x"), own }, RIVERGLADES)[HUNTRESS] == "own")
	check("Strongest: the name of the chosen store", DL.NpcsSeen({ shipped, community, own }, RIVERGLADES)[HUNTRESS] == "community")
	-- The same NPC with three places in the own and the community data: three places, not six.
	local twin = npcStore("own", 3, 7)
	check("Strongest: the same three places in two datasets stay three", #SL.Npc({ community, twin }, HUNTRESS).places == 3)
end

-- Dungeon runs
do
	local run = { instanceID = MONASTERY, character = "me", lastSeenAt = 100 }
	check("Run: the same dungeon, soon after, goes on", DL.ContinuesRun(run, MONASTERY, "me", 300))
	check("Run: a long break starts a new run", not DL.ContinuesRun(run, MONASTERY, "me", 100 + DL.RUN_CONTINUE_SEC + 1))
	check("Run: another dungeon or character starts a new run", not DL.ContinuesRun(run, 33, "me", 200)
		and not DL.ContinuesRun(run, MONASTERY, "alt", 200) and not DL.ContinuesRun(nil, MONASTERY, "me", 0))
	check("Copy: the zone part of a creature guid", DL.CopyOfGUID("Creature-0-4460-189-2210-4540-000012AB34") == "2210"
		and DL.CopyOfGUID("Player-4460-0001") == nil)

	local store = SL.EnsureStore(nil, "me")
	check("Dungeon: never run", DL.Dungeon({ store }, MONASTERY) == nil)
	for runNumber = 1, 2 do
		DL.RecordRunStart(store, MONASTERY, "Scarlet Monastery")
		for _ = 1, runNumber == 1 and 14 or 12 do
			DL.RecordSeen(store, MONASTERY, MONK)
		end
		for _ = 1, 9 do
			DL.RecordLooted(store, MONASTERY, MONK)
		end
	end
	DL.RecordLooted(store, MONASTERY, CRAWLER)
	local dungeon = DL.Dungeon({ store }, MONASTERY)
	check("Dungeon: runs and mobs a run", dungeon.runs == 2 and dungeon.name == "Scarlet Monastery"
		and dungeon.byNpc[MONK].seenPerRun == 13 and dungeon.byNpc[MONK].lootedPerRun == 9)
	check("Dungeon: a mob looted but never seen has no seen count", dungeon.byNpc[CRAWLER].seenPerRun == nil
		and dungeon.byNpc[CRAWLER].lootedPerRun == 0.5)
	check("Dungeons: listed by name", DL.Dungeons({ store })[1].name == "Scarlet Monastery")
	check("Dungeon name: as the run recorded it", DL.DungeonName({ store }, MONASTERY) == "Scarlet Monastery"
		and DL.DungeonName({ store }, 1) == nil)

	-- A mob two dungeons share goes with the one it was looted most in; the lower id wins a tie.
	local GRAVEYARD, LIBRARY = 1001, 1002
	local other = SL.EnsureStore(nil, "other")
	for _ = 1, 3 do
		DL.RecordLooted(other, GRAVEYARD, CRAWLER)
	end
	DL.RecordLooted(other, LIBRARY, HUNTRESS)
	DL.RecordLooted(other, GRAVEYARD, HUNTRESS)
	local dungeonOf = DL.DungeonByNpc({ store, other })
	check("Dungeon of a mob: where it was looted", dungeonOf[MONK] == MONASTERY)
	check("Dungeon of a mob: most loots win over stores", dungeonOf[CRAWLER] == GRAVEYARD)
	check("Dungeon of a mob: a tie goes to the lower id", dungeonOf[HUNTRESS] == GRAVEYARD)
	check("Dungeon of a mob: never looted in one", DL.DungeonByNpc({ SL.EnsureStore(nil, "x") })[MONK] == nil)

	check("Seal: an epoch with only dungeon counts is closed", SL.Seal(store) == 1)
	local shipped = SL.ShipStore(nil, store)
	SL.ShipStore(shipped, store)
	check("Ship: dungeon counts of a closed epoch are added once", DL.Dungeon({ shipped }, MONASTERY).runs == 2
		and DL.Dungeon({ shipped }, MONASTERY).byNpc[MONK].seenPerRun == 13 and shipped.instances[MONASTERY] == "Scarlet Monastery")
	check("Dungeon: the same runs in two datasets are not doubled", DL.Dungeon({ shipped, store }, MONASTERY).runs == 2
		and DL.Dungeon({ shipped, store }, MONASTERY).byNpc[MONK].lootedPerRun == 9)
	check("Dungeon of a mob: loots of one dataset", DL.DungeonByNpc({ shipped, store })[MONK] == MONASTERY)
	local more = SL.EnsureStore(nil, "more")
	for _ = 1, 3 do
		DL.RecordRunStart(more, MONASTERY, "Scarlet Monastery")
		DL.RecordLooted(more, MONASTERY, MONK)
	end
	local strongest = DL.Dungeon({ shipped, more, store }, MONASTERY)
	check("Dungeon: the dataset with the most runs answers alone", strongest.runs == 3 and strongest.byNpc[MONK].lootedPerRun == 1
		and strongest.byNpc[MONK].seenPerRun == nil)
	SL.Prune(store, shipped)
	check("Prune: shipped dungeon counts and names are dropped", store.dungeons[1] == nil and store.instances[MONASTERY] == nil
		and DL.Dungeon({ shipped, store }, MONASTERY).runs == 2)
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All density logic checks passed")
