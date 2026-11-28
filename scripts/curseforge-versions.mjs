#!/usr/bin/env node
// Print the CurseForge game version ids a release is uploaded for, comma-separated.
// One per flavor, retail and Forever: the newest of its interface numbers in package.json that
// CurseForge lists (120107 is "12.1.7", 16001 is "1.60.1"), since a release is built for the live
// patch. CF_GAME_VERSION_IDS replaces the lookup.
//
//   CF_API_KEY=… node scripts/curseforge-versions.mjs

import { readJson } from "./addon-files.mjs";

if (process.env.CF_GAME_VERSION_IDS) {
  console.log(process.env.CF_GAME_VERSION_IDS);
  process.exit(0);
}

/** 120001 → "12.0.1": two digits each for minor and patch. */
function versionName(interfaceVersion) {
  const n = Number(interfaceVersion);
  return `${Math.floor(n / 10000)}.${Math.floor(n / 100) % 100}.${n % 100}`;
}

const response = await fetch("https://wow.curseforge.com/api/game/versions", {
  headers: { "X-Api-Token": process.env.CF_API_KEY },
});
if (!response.ok) {
  console.error(`CurseForge game versions: HTTP ${response.status}`);
  process.exit(1);
}
const versions = await response.json();

// A patch only just out may not be on CurseForge yet; an older listed number is used then.
const found = [];
for (const [flavor, numbers] of Object.entries(readJson("package.json").interface)) {
  const names = [...numbers].sort((a, b) => b - a).map(versionName);
  const newest = names.map((name) => versions.find((v) => v.name === name)).find(Boolean);
  if (!newest) {
    console.error(`CurseForge lists none of the ${flavor} versions: ${names.join(", ")}`);
    process.exit(1);
  }
  found.push(newest);
}
console.error(`Uploading for: ${found.map((v) => `${v.id} ${v.name}`).join(", ")}`);
console.log(found.map((v) => v.id).join(","));
