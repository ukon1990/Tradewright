#!/usr/bin/env node
// Build the release zips, each with its addon folders at the root, holding the same files a local deploy copies:
// dist/Tradewright-<version>.zip (CurseForge and GitHub: without the app-only addons) and
// dist/Tradewright-<version>-app.zip (the desktop app's S3 feed: every addon).
//
//   node scripts/package.mjs

import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { APP_ONLY, ROOT, TOC_VERSION, copyAddon, listAddons, listTocs, readJson } from "./addon-files.mjs";

const version = readJson("package.json").version;
const addons = listAddons();

// `npm run release` keeps these equal. A zip named 1.0.0 whose TOCs say something else would show the wrong version in game.
const wrong = [];
for (const toc of listTocs()) {
  const found = fs.readFileSync(toc, "utf8").match(TOC_VERSION)?.[1];
  if (found !== version) wrong.push(`${path.basename(toc)}: ${found ?? "no version"}`);
}
if (wrong.length) {
  console.error(`package.json says ${version}, but:\n  ${wrong.join("\n  ")}`);
  process.exit(1);
}

const dist = path.join(ROOT, "dist");
const staging = path.join(dist, "staging");
fs.rmSync(staging, { recursive: true, force: true });
fs.mkdirSync(staging, { recursive: true });
for (const addon of addons) copyAddon(addon, staging);

const zips = [
  [`Tradewright-${version}.zip`, addons.filter((addon) => !APP_ONLY.includes(addon))],
  [`Tradewright-${version}-app.zip`, addons],
];
for (const [name, members] of zips) {
  const zip = path.join(dist, name);
  fs.rmSync(zip, { force: true });
  execFileSync("zip", ["-r", "-q", "-X", zip, ...members], { cwd: staging, stdio: "inherit" });
  console.log(`${path.relative(ROOT, zip)}  (${members.length} addons, ${(fs.statSync(zip).size / 1024).toFixed(0)} kB)`);
}
fs.rmSync(staging, { recursive: true, force: true });
