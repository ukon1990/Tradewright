-- Run with: lua5.1 tests/test_npc_info_logic.lua (from Tradewright root)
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
local SL, NI = pe.SourceLogic, pe.NpcInfoLogic

local WOLF, VENDOR = 525, 3007
local BUILD, NEXT_BUILD = 60100, 60200
local HOSTILE, FRIENDLY = 2, 5

local function newNpc(store, npcID)
	SL.RememberNpc(store, { npcID = npcID, name = "Mangy Wolf" })
	return store.npcs[npcID]
end

local function reading(fields)
	local base = { build = BUILD, version = "1.16.1", faction = "Horde", level = 2, health = 50 }
	for key, value in pairs(fields or {}) do
		base[key] = value
	end
	return base
end

-- The facts saved for `npc`, through its profile.
local function factsOf(store, npc)
	return NI.ProfileOf(store, npc.profile) or {}
end

local WOLF_FACTS = { reaction = HOSTILE, class = NI.CLASS_CODES.elite, type = 1, family = 1, skin = NI.SKIN_CODES.leather }

-- Texts and builds are kept once
do
	local store = SL.EnsureStore(nil, "me")
	local first = NI.InternText(store, "Weapon Merchant")
	check("Text: same text, same index", NI.InternText(store, "Weapon Merchant") == first and #store.texts == 1)
	check("Text: none for empty", NI.InternText(store, "") == nil and NI.InternText(store, nil) == nil)
	local build = NI.InternBuild(store, BUILD, "1.16.1")
	check("Build: kept once", NI.InternBuild(store, BUILD, "1.16.1") == build and #store.builds == 1)
	local number, version = NI.BuildOf(store, build)
	check("Build: read back", number == BUILD and version == "1.16.1")
end

-- Difficulty keys and source keys
do
	check("Difficulty: none outside instances", NI.DifficultyKey(nil) == nil and NI.DifficultyKey(0) == nil)
	check("Difficulty: heroic is its id", NI.DifficultyKey(2) == 2)
	check("Difficulty: keystone carries its level", NI.DifficultyKey(8, 12) == "8:12")
	local kind, id, difficulty = SL.ParseSourceKey(SL.SourceKey("kill", WOLF, "8:12"))
	check("Source key: keystone round trip", kind == "kill" and id == WOLF and difficulty == "8:12")
	kind, id, difficulty = SL.ParseSourceKey(SL.SourceKey("kill", WOLF, 2))
	check("Source key: heroic round trip", kind == "kill" and id == WOLF and difficulty == 2)
	check("Source key: open world unchanged", SL.SourceKey("kill", WOLF) == "n525" and select(3, SL.ParseSourceKey("n525")) == nil)
end

-- Ranges only widen
do
	local store = SL.EnsureStore(nil, "me")
	local npc = newNpc(store, WOLF)
	check("Level: first reading written", NI.Merge(store, npc, reading()) and npc.level == 2 and npc.levelMin == nil)
	check("Health: one level and one value is saved as hp", npc.hp == 50 and npc.health == nil)
	check("Level: same reading writes nothing", not NI.Merge(store, npc, reading(), NI.Details({ store }, WOLF)))
	check("Level: a new one widens", NI.Merge(store, npc, reading({ level = 4, health = 70 }), NI.Details({ store }, WOLF))
		and npc.level == nil and npc.levelMin == 2 and npc.levelMax == 4)
	check("Level: inside the range writes nothing", not NI.Merge(store, npc, { build = BUILD, level = 3 }, NI.Details({ store }, WOLF)))
	check("Health: a second level moves hp into the table", npc.hp == nil and npc.health[2] == 50 and npc.health[4] == 70)
	NI.Merge(store, npc, reading({ health = 55 }), NI.Details({ store }, WOLF))
	check("Health: becomes a range", type(npc.health[2]) == "table" and npc.health[2][1] == 50 and npc.health[2][2] == 55)
	NI.Merge(store, npc, reading({ difficulty = 2, health = 900 }), NI.Details({ store }, WOLF))
	check("Health: kept per difficulty inside instances", npc.healthIn[2][2] == 900 and npc.health[2][2] == 55)
end

-- Facts are read once per build
do
	local store = SL.EnsureStore(nil, "me")
	local npc = newNpc(store, WOLF)
	check("Facts: needed when never read", NI.NeedsFacts(nil, BUILD, "Horde"))
	NI.Merge(store, npc, reading({ facts = WOLF_FACTS }), NI.Details({ store }, WOLF))
	local known = NI.Details({ store }, WOLF)
	check("Facts: written", factsOf(store, npc).class == 1 and factsOf(store, npc).skin == 1 and known.build == BUILD)
	check("Facts: not needed again in the same build", not NI.NeedsFacts(known, BUILD, "Horde"))
	check("Facts: needed by the other faction", NI.NeedsFacts(known, BUILD, "Alliance"))
	check("Facts: needed in a new build", NI.NeedsFacts(known, NEXT_BUILD, "Horde"))
	check("Facts: the same facts again write nothing", not NI.Merge(store, npc, reading({ facts = WOLF_FACTS }), known))
	NI.Merge(store, npc, reading({ faction = "Alliance", facts = { reaction = FRIENDLY } }), known)
	known = NI.Details({ store }, WOLF)
	local reaction = factsOf(store, npc).reaction
	check("Reaction: kept per faction", NI.ReactionTo(reaction, "Horde") == HOSTILE
		and NI.ReactionTo(reaction, "Alliance") == FRIENDLY and reaction == 52)
	check("Facts: a new build marks the record", NI.Merge(store, npc, reading({ build = NEXT_BUILD, facts = WOLF_FACTS }), known)
		and NI.Details({ store }, WOLF).build == NEXT_BUILD)
end

-- Titles and races are texts
do
	local store = SL.EnsureStore(nil, "me")
	local npc = newNpc(store, VENDOR)
	NI.Merge(store, npc, reading({ facts = { title = "Weapon Merchant", race = "Tauren", reaction = FRIENDLY } }))
	local details = NI.Details({ store }, VENDOR)
	check("Title: stored as an index, read back as text", type(store.profiles[npc.profile].title) == "number" and details.title == "Weapon Merchant")
	check("Race: read back", details.race == "Tauren")
end

-- NPCs with the same facts share one profile
do
	local store = SL.EnsureStore(nil, "me")
	local mangy, timber = newNpc(store, WOLF), newNpc(store, 69)
	NI.Merge(store, mangy, reading({ facts = WOLF_FACTS }))
	NI.Merge(store, timber, reading({ facts = WOLF_FACTS, level = 5, health = 120 }))
	check("Profile: shared", mangy.profile == timber.profile and #store.profiles == 1)
	NI.Merge(store, timber, reading({ faction = "Alliance", facts = { reaction = HOSTILE } }), NI.Details({ store }, 69))
	check("Profile: a fact one NPC differs in gives it its own", mangy.profile ~= timber.profile and #store.profiles == 2)
end

-- An NPC saved before these fields gets them when met again, and only them
do
	local store = SL.EnsureStore({ npcs = { [WOLF] = { name = "Mangy Wolf", faction = "Horde", places = { { 1412, 0.5, 0.5 } } } } }, "me")
	local npc = store.npcs[WOLF]
	local known = NI.Details({ store }, WOLF)
	check("Backfill: an old record needs facts", NI.NeedsFacts(known, BUILD, "Horde"))
	NI.Merge(store, npc, reading({ facts = WOLF_FACTS }), known)
	check("Backfill: filled, the rest untouched", npc.level == 2 and factsOf(store, npc).class == 1 and npc.name == "Mangy Wolf" and #npc.places == 1)
end

-- What the shipped data says is not saved again
do
	local shipped = SL.EnsureStore(nil)
	local collector = SL.EnsureStore(nil, "them")
	local npc = newNpc(collector, WOLF)
	NI.Merge(collector, npc, reading({ facts = { title = "Pack Leader", class = 1, reaction = HOSTILE } }))
	SL.ShipStore(shipped, collector)
	local target = shipped.npcs[WOLF]
	check("Ship: facts and texts re-indexed", NI.Details({ shipped }, WOLF).title == "Pack Leader" and factsOf(shipped, target).class == 1)
	check("Ship: build kept", NI.Details({ shipped }, WOLF).build == BUILD)

	local mine = SL.EnsureStore(nil, "me")
	local own = newNpc(mine, WOLF)
	check("Details: a tie goes to the own data, never mixed", NI.Details({ shipped, mine }, WOLF).title == nil)
	SL.AddPlace(shipped.npcs[WOLF].places, { mapID = 1412, x = 0.5, y = 0.5 })
	check("Details: a stronger dataset answers alone", NI.Details({ shipped, mine }, WOLF).title == "Pack Leader")
	SL.AddPlaces(own.places, { { 1412, 0.1, 0.1 }, { 1412, 0.2, 0.2 } })
	check("Details: stronger own data answers alone", NI.Details({ shipped, mine }, WOLF).title == nil)
	local known = NI.Details({ shipped }, WOLF)
	check("Merge: what the given details know writes nothing", not NI.Merge(mine, own, reading({ facts = { class = 1, reaction = HOSTILE } }), known))
	NI.Merge(mine, own, reading({ level = 5, health = 90 }), known)
	own.places = {}
	check("Prune: a record with something new stays", NI.Prune(mine, own, shipped, target))

	local copy = SL.EnsureStore(nil, "me")
	local same = newNpc(copy, WOLF)
	same.places = {}
	NI.Merge(copy, same, reading({ facts = { title = "Pack Leader", class = 1, reaction = HOSTILE } }))
	check("Prune: a record the shipped data covers is empty", not NI.Prune(copy, same, shipped, target)
		and same.profile == nil and same.level == nil and same.hp == nil and same.health == nil)
end

-- Older shipped data does not take over newer facts
do
	local shipped = SL.EnsureStore(nil)
	local newer = SL.EnsureStore(nil, "a")
	NI.Merge(newer, newNpc(newer, WOLF), reading({ build = NEXT_BUILD, facts = { class = 2 } }))
	SL.ShipStore(shipped, newer)
	local older = SL.EnsureStore(nil, "b")
	NI.Merge(older, newNpc(older, WOLF), reading({ facts = { class = 1 } }))
	SL.ShipStore(shipped, older)
	check("Ship: an older build's facts are left out", factsOf(shipped, shipped.npcs[WOLF]).class == 2)
end

-- Saved data in an odd shape is read past, not raised on
do
	local store = SL.EnsureStore({ npcs = { [WOLF] = { name = "Mangy Wolf", places = {}, profile = 9, level = "x", hp = 5 } },
		texts = { 12 }, profiles = { "broken" } }, "me")
	local ok = pcall(NI.Details, { store }, WOLF)
	check("Odd data: Details does not raise", ok)
	ok = pcall(NI.Merge, store, store.npcs[WOLF], reading(), NI.Details({ store }, WOLF))
	check("Odd data: Merge does not raise", ok)
	check("Odd data: a text that is no text reads as none", NI.TextOf(store, 1) == nil)
	local shipped = SL.EnsureStore({ npcs = { [WOLF] = { name = "Mangy Wolf", places = {}, profile = 1 } }, profiles = { "broken" } })
	check("Odd data: Prune at login does not raise", pcall(SL.Prune, store, shipped))
end

if failed > 0 then
	print(failed .. " check(s) failed")
	os.exit(1)
end
print("All NPC info logic checks passed")
