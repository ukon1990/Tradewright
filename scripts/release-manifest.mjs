#!/usr/bin/env node
// Write dist/manifest.json for the release zips that `npm run package` built: what the Tradewright
// desktop app reads to install and update the pack (format in the website repository's
// docs/desktop-app.md, "Addon manifest"). The release workflow uploads them next to each other.
// `zip`, `sha256` and `folders` describe the app zip and keep their shape: installed apps read them.
//
//   node scripts/release-manifest.mjs

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { ROOT, listAddons, readJson } from "./addon-files.mjs";

const { version, interface: interfaces } = readJson("package.json");

function describeZip(name) {
  const zip = path.join(ROOT, "dist", name);
  if (!fs.existsSync(zip)) {
    console.error(`${path.relative(ROOT, zip)} is missing. Run npm run package first.`);
    process.exit(1);
  }
  const bytes = fs.readFileSync(zip);
  return { name, sha256: crypto.createHash("sha256").update(bytes).digest("hex"), size: bytes.length };
}

// The app's zip: every addon, Tradewright_Data included. The plain zip leaves out the app-only addons (package.mjs).
const appZip = describeZip(`Tradewright-${version}-app.zip`);
const plainZip = describeZip(`Tradewright-${version}.zip`);

// The app replaces exactly these folders, the ones the zip holds.
const folders = listAddons().sort();
const manifest = {
  version,
  publishedAt: new Date().toISOString().replace(/\.\d{3}Z$/, "Z"),
  zip: appZip.name,
  sha256: appZip.sha256,
  zipSize: appZip.size,
  folders,
  plainZip,
  interface: { retail: interfaces.retail, forever: interfaces.forever },
};
const out = path.join(ROOT, "dist", "manifest.json");
fs.writeFileSync(out, `${JSON.stringify(manifest, null, 2)}\n`);
console.log(`${path.relative(ROOT, out)}  (${version}, ${folders.length} folders)`);
