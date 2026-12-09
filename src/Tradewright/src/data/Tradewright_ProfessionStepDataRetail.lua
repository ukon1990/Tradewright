local _, Tradewright = ...

-- Retail: who teaches each expansion of a profession, by the skill line of that expansion; see
-- ProfessionStepLogic for the shape. `cap = 0`: the step of an expansion not learned yet. Only trainers
-- whose place is known; what else was found is in docs/research/profession-steps.md.
-- The War Within places are read off maps, so they can be a few yards out.
Tradewright.PROFESSION_STEPS.retail = {
	-- Midnight
	[2906] = { { cap = 0, kind = "trainer", name = "Midnight Alchemy", npcs = { { name = "Camberon", mapID = 2393, x = 0.47, y = 0.521 } } } },
	[2907] = { { cap = 0, kind = "trainer", name = "Midnight Blacksmithing", npcs = { { name = "Bemarrin", mapID = 2393, x = 0.437, y = 0.519 } } } },
	[2909] = { { cap = 0, kind = "trainer", name = "Midnight Enchanting", npcs = { { name = "Dolothos", mapID = 2393, x = 0.48, y = 0.539 } } } },
	[2910] = { { cap = 0, kind = "trainer", name = "Midnight Engineering", npcs = { { name = "Danwe", mapID = 2393, x = 0.436, y = 0.541 } } } },
	[2913] = { { cap = 0, kind = "trainer", name = "Midnight Inscription", npcs = { { name = "Zantasia", mapID = 2393, x = 0.469, y = 0.517 } } } },
	[2914] = { { cap = 0, kind = "trainer", name = "Midnight Jewelcrafting", npcs = { { name = "Amin", mapID = 2393, x = 0.48, y = 0.549 } } } },
	[2915] = { { cap = 0, kind = "trainer", name = "Midnight Leatherworking", npcs = { { name = "Talmar", mapID = 2393, x = 0.432, y = 0.559 } } } },
	[2918] = { { cap = 0, kind = "trainer", name = "Midnight Tailoring", npcs = { { name = "Galana", mapID = 2393, x = 0.481, y = 0.541 } } } },
	[2908] = { { cap = 0, kind = "trainer", name = "Midnight Cooking", npcs = { { name = "Sylann", mapID = 2393, x = 0.563, y = 0.699 } } } },
	[2916] = { { cap = 0, kind = "trainer", name = "Midnight Mining", npcs = { { name = "Belil", mapID = 2393, x = 0.426, y = 0.528 } } } },
	[2912] = { { cap = 0, kind = "trainer", name = "Midnight Herbalism", npcs = { { name = "Botanist Nathera", mapID = 2393, x = 0.482, y = 0.515 } } } },
	[2917] = { { cap = 0, kind = "trainer", name = "Midnight Skinning", npcs = { { name = "Tyn", mapID = 2393, x = 0.433, y = 0.556 } } } },
	[2911] = { { cap = 0, kind = "trainer", name = "Midnight Fishing", npcs = { { name = "Drathen", mapID = 2393, x = 0.447, y = 0.602 } } } },
	-- The War Within
	[2871] = { { cap = 0, kind = "trainer", name = "Khaz Algar Alchemy", npcs = { { name = "Tarig", mapID = 2339, x = 0.471, y = 0.705 } } } },
	[2872] = { { cap = 0, kind = "trainer", name = "Khaz Algar Blacksmithing", npcs = { { name = "Darean", mapID = 2339, x = 0.489, y = 0.633 } } } },
	[2874] = { { cap = 0, kind = "trainer", name = "Khaz Algar Enchanting", npcs = { { name = "Nagad", mapID = 2339, x = 0.538, y = 0.711 } } } },
	[2875] = { { cap = 0, kind = "trainer", name = "Khaz Algar Engineering", npcs = { { name = "Thermalseer Arhdas", mapID = 2339, x = 0.491, y = 0.559 } } } },
	[2878] = { { cap = 0, kind = "trainer", name = "Khaz Algar Inscription", npcs = { { name = "Brrigan", mapID = 2339, x = 0.486, y = 0.717 } } } },
	[2879] = { { cap = 0, kind = "trainer", name = "Khaz Algar Jewelcrafting", npcs = { { name = "Makir", mapID = 2339, x = 0.499, y = 0.714 } } } },
	[2880] = { { cap = 0, kind = "trainer", name = "Khaz Algar Leatherworking", npcs = { { name = "Marbb", mapID = 2339, x = 0.548, y = 0.594 } } } },
	[2883] = { { cap = 0, kind = "trainer", name = "Khaz Algar Tailoring", npcs = { { name = "Kotag", mapID = 2339, x = 0.55, y = 0.629 } } } },
	[2873] = { { cap = 0, kind = "trainer", name = "Khaz Algar Cooking", npcs = { { name = "Athodas", mapID = 2339, x = 0.4418, y = 0.4586 } } } },
	[2881] = { { cap = 0, kind = "trainer", name = "Khaz Algar Mining", npcs = { { name = "Tarib", mapID = 2339, x = 0.528, y = 0.528 } } } },
	[2877] = { { cap = 0, kind = "trainer", name = "Khaz Algar Herbalism", npcs = { { name = "Akdan", mapID = 2339, x = 0.45, y = 0.681 } } } },
	[2882] = { { cap = 0, kind = "trainer", name = "Khaz Algar Skinning", npcs = { { name = "Ginnad", mapID = 2339, x = 0.548, y = 0.571 } } } },
	[2876] = { { cap = 0, kind = "trainer", name = "Khaz Algar Fishing", npcs = { { name = "Drokar", mapID = 2339, x = 0.505, y = 0.277 } } } },
	-- Shadowlands
	[2750] = { { cap = 0, kind = "trainer", name = "Shadowlands Alchemy", npcs = { { name = "Elixirist Au'pyr", mapID = 1670, x = 0.396, y = 0.402 } } } },
	[2751] = { { cap = 0, kind = "trainer", name = "Shadowlands Blacksmithing", npcs = { { name = "Smith Au'berk", mapID = 1670, x = 0.404, y = 0.316 } } } },
	[2753] = { { cap = 0, kind = "trainer", name = "Shadowlands Enchanting", npcs = { { name = "Imbuer Au'vresh", mapID = 1670, x = 0.484, y = 0.259 } } } },
	[2757] = { { cap = 0, kind = "trainer", name = "Shadowlands Jewelcrafting", npcs = { { name = "Appraiser Au'vesk", mapID = 1670, x = 0.352, y = 0.418 } } } },
	[2758] = { { cap = 0, kind = "trainer", name = "Shadowlands Leatherworking", npcs = { { name = "Tanner Au'qil", mapID = 1670, x = 0.426, y = 0.268 } } } },
	[2759] = { { cap = 0, kind = "trainer", name = "Shadowlands Tailoring", npcs = { { name = "Stitcher Au'phes", mapID = 1670, x = 0.452, y = 0.316 } } } },
	[2752] = { { cap = 0, kind = "trainer", name = "Shadowlands Cooking", npcs = { { name = "Chef Au'krut", mapID = 1670, x = 0.466, y = 0.258 } } } },
}
