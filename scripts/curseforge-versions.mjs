#!/usr/bin/env node
// Print the CurseForge game version ids a release is uploaded for, comma-separated.
// They are the retail versions in the Mainline TOC's Interface line (120001 is "12.0.1"), unless
// CF_GAME_VERSION_IDS names them. Forever's interface numbers (16001…) do not follow that scheme,
// so its CurseForge versions can only be given through CF_GAME_VERSION_IDS.
//
//   CF_API_KEY=… node scripts/curseforge-versions.mjs

import fs from "node:fs";
import path from "node:path";
import { ROOT } from "./addon-files.mjs";

if (process.env.CF_GAME_VERSION_IDS) {
  console.log(process.env.CF_GAME_VERSION_IDS);
  process.exit(0);
}

/** 120001 → "12.0.1": two digits each for minor and patch. */
function versionName(interfaceVersion) {
  const n = Number(interfaceVersion);
  return `${Math.floor(n / 10000)}.${Math.floor(n / 100) % 100}.${n % 100}`;
}

const toc = fs.readFileSync(path.join(ROOT, "src/Tradewright/Tradewright_Mainline.toc"), "utf8");
const wanted = toc.match(/^## Interface:\s*(.+)$/m)[1].split(",").map((v) => versionName(v.trim()));

const response = await fetch("https://wow.curseforge.com/api/game/versions", {
  headers: { "X-Api-Token": process.env.CF_API_KEY },
});
if (!response.ok) {
  console.error(`CurseForge game versions: HTTP ${response.status}`);
  process.exit(1);
}
const versions = await response.json();
const found = versions.filter((v) => wanted.includes(v.name));

// Shown in the log so the Forever ids can be picked for CF_GAME_VERSION_IDS.
const older = versions.filter((v) => v.name.startsWith("1.")).map((v) => `${v.id} ${v.name}`);
console.error(`CurseForge 1.x versions: ${older.join(", ") || "none"}`);
console.error(`Uploading for: ${found.map((v) => `${v.id} ${v.name}`).join(", ") || "nothing"} (wanted ${wanted.join(", ")})`);

if (found.length === 0) process.exit(1);
console.log(found.map((v) => v.id).join(","));
