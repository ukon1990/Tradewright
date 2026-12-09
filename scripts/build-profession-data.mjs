#!/usr/bin/env node
// Builds what the leveling guide knows about Forever before the player has met anyone:
//   Tradewright_ProfessionStepData.lua   who or what lifts each profession's skill caps, and where
//   Tradewright_VendorRecipeData.lua     vendors and the recipes and crafting supplies they sell
// (both in src/Tradewright/src/data/).
//
// Read from the pages scripts/fetch-npc-pages.mjs saved (facts only: ids, places, prices), and from the
// game's tables on wago.tools for which spell a recipe item teaches. Retail's steps are not built
// here: see Tradewright_ProfessionStepDataRetail.lua.
//
//   node scripts/fetch-npc-pages.mjs && node scripts/build-profession-data.mjs

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { assertLuaCompiles } from "./check-lua.mjs";
import { fetchText, latestBuild, readTable } from "./wago.mjs";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const PAGES = path.join(ROOT, ".cache", "npc-pages");
const DATA = path.join(ROOT, "src", "Tradewright", "src", "data");
const LEARN_SPELL_EFFECT = 36;
const TEACHES_ON_USE = 6;

const SKILL_LINES = {
  alchemy: 171, blacksmithing: 164, cooking: 185, enchanting: 333, engineering: 202, "first-aid": 129, fishing: 356,
  herbalism: 182, leatherworking: 165, mining: 186, skinning: 393, tailoring: 197,
};

// Caps that no trainer lifts. NPCs are named by their page. The quests are the site's Classic ones:
// it could not test them on Forever.
const BOOKS_AND_QUESTS = {
  cooking: {
    150: { kind: "book", name: "Expert Cookbook", itemID: 16072, npcs: ["wulan", "shandrina"] },
    225: { kind: "quest", name: "Clamlette Surprise", questID: 6610, npcs: ["dirge-quikcleave"], items: [[12207, 12], [7974, 10], [8932, 20]] },
  },
  fishing: {
    150: { kind: "book", name: "Expert Fishing - The Bass and You", itemID: 16083, npcs: ["old-man-heming"] },
    225: { kind: "quest", name: "Nat Pagle, Angler Extreme", questID: 6607, npcs: ["nat-pagle"], items: [[16967, 1], [16968, 1], [16969, 1], [16970, 1]] },
  },
  "first-aid": {
    150: { kind: "book", name: "Expert First Aid - Under Wraps", itemID: 16084, npcs: ["balai-lokwein", "deneb-walker"] },
    225: [
      { kind: "quest", name: "Triage", questID: 6622, faction: "Horde", npcs: ["doctor-gregory-victor"] },
      { kind: "quest", name: "Triage", questID: 6624, faction: "Alliance", npcs: ["doctor-gustaf-vanhowzen"] },
    ],
  },
  enchanting: { 225: { kind: "trainer", name: "Artisan Enchanting", npcs: [{ name: "Annora", zone: "Uldaman" }] } },
};

const readPage = (name) => fs.readFileSync(path.join(PAGES, `${name}.html`), "utf8");
const plainText = (html) => html.replace(/<[^>]*>/g, "").replace(/&#0?39;|&rsquo;/g, "'").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim();
const fraction = (percent) => Math.round(Number(percent) * 10) / 1000;

function copperOf(html) {
  const coins = { goldmoney: 10000, silvermoney: 100, coppermoney: 1 };
  return [...html.matchAll(/class="(gold|silver|copper)money">([\d,]+)/g)]
    .reduce((sum, [, coin, amount]) => sum + coins[`${coin}money`] * Number(amount.replace(/,/g, "")), 0);
}

function waypointsIn(html) {
  return [...html.matchAll(/data-clipboard-text="\/way #(\d+) ([\d.]+),? ([\d.]+) ([^"]+)"/g)]
    .map(([, mapID, x, y, name]) => ({ name: plainText(name), mapID: Number(mapID), x: fraction(x), y: fraction(y) }));
}

const tableRows = (html) => [...html.matchAll(/<tr[^>]*>([\s\S]*?)<\/tr>/g)].map(([, row]) => [...row.matchAll(/<td[^>]*>([\s\S]*?)<\/td>/g)].map(([, cell]) => cell))
  .filter((cells) => cells.length);

// ---------- NPC pages ----------

function readNpc(slug) {
  const html = readPage(`npc--${slug}`);
  const article = html.slice(html.indexOf("<h1"));
  const about = plainText(html.match(/<meta name="description" content="([^"]*)"/)?.[1] ?? "");
  const [place] = waypointsIn(article);
  const recipes = [], supplies = [];
  for (const [, title, body] of article.matchAll(/<h3[^>]*>([\s\S]*?)<\/h3>([\s\S]*?)<\/table>/g)) {
    if (!/sold by|also sells/i.test(title)) continue;
    for (const cells of tableRows(body)) {
      const itemID = Number(cells[0].match(/item=(\d+)/)?.[1]);
      const price = copperOf(cells.at(-1));
      // The guide counts a vendor recipe as within reach; one that asks for reputation or a currency is not.
      const outOfReach = cells.slice(1).some((cell) => /Friendly|Honored|Revered|Exalted|currency=/.test(cell));
      if (!itemID || !price || outOfReach) continue;
      if (/Recipes sold by/.test(title)) recipes.push({ itemID, price, skill: Number(cells.slice(1).join().match(/\((\d+)\)/)?.[1]) || undefined });
      else supplies.push({ itemID, price });
    }
  }
  return { ...place, faction: about.match(/ is an? (Horde|Alliance) /)?.[1], recipes, supplies };
}

// ---------- Skill caps ----------

// The trainers of one part of a page, with the faction whose tab lists them; in both tabs is none.
function trainersIn(section) {
  const byName = new Map();
  for (const [index, tab] of section.split(/<div class="tab-content is-/).entries()) {
    const faction = index === 0 ? undefined : tab.startsWith("horde") ? "Horde" : "Alliance";
    for (const npc of waypointsIn(tab)) {
      const known = byName.get(npc.name);
      byName.set(npc.name, known ? { ...known, faction: known.faction === faction ? faction : undefined } : { ...npc, faction });
    }
  }
  return [...byName.values()];
}

// A section covers a cap when its heading's range starts at or below it and goes past it: "(75-150)", "(1-300)".
// Where several do, the one that ends last: "junior" trainers stop at 75.
function trainersLifting(html, cap) {
  return html.split("<h2").slice(1).flatMap((section) => {
    const [, from, to] = section.slice(0, section.indexOf("</h2")).match(/\((\d+)-(\d+)\)/) ?? [];
    return Number(from) <= cap && Number(to) > cap ? trainersIn(section) : [];
  });
}

function stepsOf(profession) {
  const html = readPage(`${profession}-trainers`);
  return tableRows(html).filter((cells) => /^(Journeyman|Expert|Artisan) /.test(plainText(cells[0]))).flatMap((cells) => {
    const [name, skill, level, newCap] = cells.map(plainText);
    const cap = Number(newCap) - 75;
    const rank = { cap, kind: "trainer", name, skillRequired: Number(skill) || undefined, level: Number(level) || undefined, cost: copperOf(cells[4]) || undefined };
    const special = [BOOKS_AND_QUESTS[profession]?.[cap] ?? { npcs: trainersLifting(html, cap) }].flat();
    return special.map((own) => ({ ...rank, ...own, npcs: own.npcs.map((npc) => (typeof npc === "string" ? readNpc(npc) : npc)) }));
  });
}

// ---------- Recipes ----------

// `{ [recipe item]: the crafting spell it teaches }`. Some items name the spell outright, others a
// spell that teaches it.
async function taughtSpells() {
  const table = async (name, columns) => readTable(await fetchText(`https://wago.tools/db2/${name}/csv?build=${await latestBuild("wowf")}`), columns);
  const effects = new Map((await table("ItemEffect", ["ID", "TriggerType", "SpellID"])).map((effect) => [effect.ID, effect]));
  const learned = new Map((await table("SpellEffect", ["SpellID", "Effect", "EffectTriggerSpell"]))
    .filter((effect) => effect.Effect === LEARN_SPELL_EFFECT && effect.EffectTriggerSpell)
    .map((effect) => [effect.SpellID, effect.EffectTriggerSpell]));
  const taught = new Map();
  for (const link of await table("ItemXItemEffect", ["ItemEffectID", "ItemID"])) {
    const effect = effects.get(link.ItemEffectID);
    const spell = effect && (effect.TriggerType === TEACHES_ON_USE ? effect.SpellID : learned.get(effect.SpellID));
    if (spell) taught.set(link.ItemID, spell);
  }
  return taught;
}

// Supplies the pack already counts as sold in endless supply. The pages do not say how many a vendor
// holds, so any other goods could pass for a steady source of a reagent.
function endlessSupplies() {
  const source = fs.readFileSync(path.join(ROOT, "src", "Tradewright", "src", "util", "Tradewright_VendorLogic.lua"), "utf8");
  const known = source.slice(source.indexOf("VendorLogic.KNOWN = {"), source.indexOf("\n}", source.indexOf("VendorLogic.KNOWN = {")));
  return new Set([...known.matchAll(/\[(\d+)\] =/g)].map(([, id]) => Number(id)));
}

// ---------- Lua ----------

const luaKey = (key) => (/^[A-Za-z_]\w*$/.test(key) ? key : `[${/^\d+$/.test(key) ? key : JSON.stringify(key)}]`);
function lua(value) {
  if (Array.isArray(value)) return `{ ${value.map(lua).join(", ")} }`;
  if (value && typeof value === "object") {
    return `{ ${Object.entries(value).filter(([, v]) => v !== undefined).map(([k, v]) => `${luaKey(k)} = ${lua(v)}`).join(", ")} }`;
  }
  return JSON.stringify(value);
}
const luaRows = (object, indent) => Object.entries(object).map(([key, value]) => `${indent}${luaKey(key)} = ${lua(value)},`).join("\n");

function write(file, body) {
  const output = path.join(DATA, file);
  fs.writeFileSync(output, `local _, Tradewright = ...\n\n-- Generated by scripts/build-profession-data.mjs (npm run professions:build); do not edit by hand.\n${body}`);
  assertLuaCompiles(output);
}

const npcFields = ({ name, faction, zone, mapID, x, y }) => ({ name, faction, zone, mapID, x, y });
const stepLine = ({ npcs, items, ...step }) => `\t\t\t${lua({
  ...step, items: items?.map(([itemID, quantity]) => ({ itemID, quantity })), npcs: npcs.map(npcFields) })},`;

function writeSteps() {
  const blocks = Object.entries(SKILL_LINES).map(([profession, skillLine]) =>
    `\t\t[${skillLine}] = { -- ${profession}\n${stepsOf(profession).map(stepLine).join("\n")}\n\t\t},`);
  write("Tradewright_ProfessionStepData.lua", `-- What lifts each skill cap, by skill line; see ProfessionStepLogic for the shape.
-- Places and prices from wow-professions.com; the quests at 225 are not yet confirmed on Forever.
Tradewright.PROFESSION_STEPS = {
	forever = {
${blocks.join("\n")}
	},
	retail = {},
}
`);
}

async function writeVendors() {
  const taught = await taughtSpells(), endless = endlessSupplies();
  const npcs = {}, sold = {}, recipeItemBySpell = {}, recipeSkill = {}, unlinked = new Set();
  for (const file of fs.readdirSync(PAGES).filter((name) => name.startsWith("npc--"))) {
    const npc = readNpc(file.slice(5, -5));
    const goods = [...npc.recipes, ...npc.supplies.filter((item) => endless.has(item.itemID))];
    if (!npc.name || !goods.length) continue;
    const key = `name:${npc.name}`;
    npcs[key] = { name: npc.name, faction: npc.faction, places: [[npc.mapID, npc.x, npc.y]] };
    for (const { itemID, price } of goods) (sold[itemID] ??= {})[key] = { price };
    for (const { itemID, skill } of npc.recipes) {
      if (skill) recipeSkill[itemID] = skill;
      if (taught.has(itemID)) recipeItemBySpell[taught.get(itemID)] = itemID;
      else unlinked.add(itemID);
    }
  }
  write("Tradewright_VendorRecipeData.lua", `-- Forever's vendors with the recipes and crafting supplies they sell, as a sightings store
-- (SourceLogic), plus the recipe item that teaches each crafting spell and the skill it asks for.
-- Vendors are keyed by name: the pages give no NPC ids. From wow-professions.com.
Tradewright.VENDOR_DATA = {
	npcs = {\n${luaRows(npcs, "\t\t")}\n	},
	sold = {\n${luaRows(sold, "\t\t")}\n	},
	recipeItemBySpell = {\n${luaRows(recipeItemBySpell, "\t\t")}\n	},
	recipeSkill = {\n${luaRows(recipeSkill, "\t\t")}\n	},
}
`);
  console.log(`${Object.keys(npcs).length} vendors, ${Object.keys(sold).length} items, ${Object.keys(recipeItemBySpell).length} recipes`);
  if (unlinked.size) console.log(`Recipe items whose spell is not known: ${[...unlinked].join(", ")}`);
}

writeSteps();
await writeVendors();
