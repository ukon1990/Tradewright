#!/usr/bin/env node
// Write dist/manifest.json for the release zip that `npm run package` built: what the Tradewright
// desktop app reads to install and update the pack (format in the website repository's
// docs/desktop-app.md, "Addon manifest"). The release workflow uploads both next to each other.
//
//   node scripts/release-manifest.mjs

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { ROOT, listAddons, readJson } from "./addon-files.mjs";

const { version, interface: interfaces } = readJson("package.json");
// The app's zip: every addon, Tradewright_Data included (package.mjs).
const zipName = `Tradewright-${version}-app.zip`;
const zip = path.join(ROOT, "dist", zipName);
if (!fs.existsSync(zip)) {
  console.error(`${path.relative(ROOT, zip)} is missing. Run npm run package first.`);
  process.exit(1);
}

// The app replaces exactly these folders, the ones the zip holds.
const folders = listAddons().sort();
const manifest = {
  version,
  publishedAt: new Date().toISOString().replace(/\.\d{3}Z$/, "Z"),
  zip: zipName,
  sha256: crypto.createHash("sha256").update(fs.readFileSync(zip)).digest("hex"),
  folders,
  interface: { retail: interfaces.retail, forever: interfaces.forever },
};
const out = path.join(ROOT, "dist", "manifest.json");
fs.writeFileSync(out, `${JSON.stringify(manifest, null, 2)}\n`);
console.log(`${path.relative(ROOT, out)}  (${version}, ${folders.length} folders)`);
