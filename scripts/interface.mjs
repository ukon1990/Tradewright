#!/usr/bin/env node
// Write the interface numbers from package.json ("interface": retail and forever) into the
// Interface line of every TOC. package.json is the one place to change them after a game patch;
// `npm test` fails when a TOC differs.
//
//   npm run interface

import fs from "node:fs";
import path from "node:path";
import { ROOT, TOC_INTERFACE, listTocs, readJson, tocFlavor } from "./addon-files.mjs";

const interfaces = readJson("package.json").interface;
let changed = 0;
for (const toc of listTocs()) {
  const line = `## Interface: ${interfaces[tocFlavor(toc)].join(", ")}`;
  const before = fs.readFileSync(toc, "utf8");
  if (!TOC_INTERFACE.test(before)) {
    console.error(`${path.relative(ROOT, toc)} has no Interface line.`);
    process.exit(1);
  }
  const after = before.replace(TOC_INTERFACE, line);
  if (after !== before) {
    fs.writeFileSync(toc, after);
    changed += 1;
  }
}
console.log(`retail ${interfaces.retail.join(", ")}, forever ${interfaces.forever.join(", ")}: ${changed} TOC(s) changed`);
