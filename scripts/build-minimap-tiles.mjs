#!/usr/bin/env node
// Builds the minimap tiles of each open-world continent on Forever
// (src/Tradewright/src/data/Tradewright_MinimapTileData.lua), so the Routes side pane can draw a
// map of any zone. The game gives addons no list of them.
//
// The game's own files state it: the Map table names each continent's WDT file, and a WDT's MAID
// chunk lists, for each of its 64 × 64 tiles, the file ids of that tile's textures, the minimap
// texture last. Both are read from wago.tools, for the latest Forever build unless one is named.
// Rerun after a patch that changes the world.
//
//   node scripts/build-minimap-tiles.mjs
//   node scripts/build-minimap-tiles.mjs --build 1.60.1.71139

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { assertLuaCompiles } from "./check-lua.mjs";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const OUTPUT = path.join(ROOT, "src", "Tradewright", "src", "data", "Tradewright_MinimapTileData.lua");
const PRODUCT = "wowf";
const BUILDS_URL = "https://wago.tools/api/builds";
const MAP_TABLE_URL = "https://wago.tools/db2/Map/csv";
const FILE_URL = "https://wago.tools/api/casc";
// Map table: InstanceType 0 is the open world, MapType 1 a map players are in (not a test map).
const OPEN_WORLD = "0";
const PLAYED_MAP = "1";
const TILES_PER_SIDE = 64;
// A MAID entry is eight file ids; the minimap texture is the last.
const MAID_ENTRY_BYTES = 32;
const MINIMAP_ENTRY_OFFSET = 28;

function optionValue(args, name) {
  const index = args.indexOf(name);
  return index >= 0 ? args[index + 1] : undefined;
}

async function fetchOk(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`${url}: HTTP ${response.status}`);
  return response;
}

async function latestBuild() {
  const builds = await (await fetchOk(BUILDS_URL)).json();
  const latest = builds[PRODUCT] && builds[PRODUCT][0];
  if (!latest) throw new Error(`wago.tools lists no ${PRODUCT} build`);
  return latest.version;
}

// One CSV line into cells; text cells may be quoted and hold commas or doubled quotes.
function csvCells(line) {
  const cells = [];
  let cell = "", quoted = false;
  for (let i = 0; i < line.length; i += 1) {
    const char = line[i];
    if (quoted && char === '"' && line[i + 1] === '"') {
      cell += '"';
      i += 1;
    } else if (char === '"') {
      quoted = !quoted;
    } else if (char === "," && !quoted) {
      cells.push(cell);
      cell = "";
    } else {
      cell += char;
    }
  }
  cells.push(cell);
  return cells;
}

// The continents players walk on: `[{ id, name, wdtFileID }]`.
async function openWorldMaps(build) {
  const csv = await (await fetchOk(`${MAP_TABLE_URL}?build=${encodeURIComponent(build)}`)).text();
  const lines = csv.split(/\r?\n/).filter((line) => line !== "");
  const header = csvCells(lines[0]);
  const column = (name) => {
    const index = header.indexOf(name);
    if (index < 0) throw new Error(`Map export has no column ${name}`);
    return index;
  };
  const [id, name, instanceType, mapType, wdt] = ["ID", "MapName_lang", "InstanceType", "MapType", "WdtFileDataID"].map(column);
  return lines.slice(1).map(csvCells)
    .filter((cells) => cells[instanceType] === OPEN_WORLD && cells[mapType] === PLAYED_MAP && Number(cells[wdt]) > 0)
    .map((cells) => ({ id: Number(cells[id]), name: cells[name], wdtFileID: Number(cells[wdt]) }));
}

// The chunks of a WDT file by id. Chunk ids are stored back to front ("REVM" for MVER).
function wdtChunks(bytes) {
  const chunks = new Map();
  for (let offset = 0; offset + 8 <= bytes.length;) {
    const id = bytes.toString("ascii", offset, offset + 4).split("").reverse().join("");
    const size = bytes.readUInt32LE(offset + 4);
    chunks.set(id, bytes.subarray(offset + 8, offset + 8 + size));
    offset += 8 + size;
  }
  return chunks;
}

// `{ [y * 64 + x]: minimap texture file id }` for the tiles a continent has.
async function minimapTiles(build, wdtFileID) {
  const bytes = Buffer.from(await (await fetchOk(`${FILE_URL}/${wdtFileID}?version=${encodeURIComponent(build)}`)).arrayBuffer());
  const maid = wdtChunks(bytes).get("MAID");
  const tiles = new Map();
  if (!maid) return tiles;
  for (let index = 0; index < TILES_PER_SIDE * TILES_PER_SIDE; index += 1) {
    const fileID = maid.readUInt32LE(index * MAID_ENTRY_BYTES + MINIMAP_ENTRY_OFFSET);
    if (fileID > 0) tiles.set(index, fileID);
  }
  return tiles;
}

function luaSource(build, continents) {
  const blocks = continents.map(({ map, tiles }) => {
    const rows = [...tiles.keys()].sort((a, b) => a - b).map((index) => `\t\t[${index}] = ${tiles.get(index)},`);
    return [`\t[${map.id}] = { -- ${map.name}`, ...rows, "\t},"].join("\n");
  });
  return [
    "local _, Tradewright = ...",
    "",
    "-- Minimap tile textures of each Forever continent: [continent map id] = { [y * 64 + x] = file id },",
    "-- x and y the tile's column and row in the continent's 64 × 64 grid. Taken from the game's own map",
    `-- files (build ${build}). Generated by scripts/build-minimap-tiles.mjs (npm run minimap:build); do not`,
    "-- edit by hand.",
    "Tradewright.MINIMAP_TILE_DATA = {",
    ...blocks,
    "}",
    "",
  ].join("\n");
}

const build = optionValue(process.argv.slice(2), "--build") || await latestBuild();
const continents = [];
for (const map of await openWorldMaps(build)) {
  const tiles = await minimapTiles(build, map.wdtFileID);
  if (tiles.size) continents.push({ map, tiles });
  console.log(`${map.name} (${map.id}): ${tiles.size} tiles`);
}
if (!continents.length) {
  console.error("No continent has minimap tiles in this build; the data file is left as it was.");
  process.exit(1);
}
fs.writeFileSync(OUTPUT, luaSource(build, continents));
assertLuaCompiles(OUTPUT);
console.log(`${continents.length} continents written to ${path.relative(ROOT, OUTPUT)}`);
