#!/usr/bin/env node
// Saves the Forever pages of wow-professions.com that build-vendor-data.mjs reads to .cache/ (untracked).
//
// Each page is read once and slowly, only pages the sitemap lists are read, and the first refusal
// stops it: the site can be read freely but does not offer its pages for bulk use.
//
//   node scripts/fetch-npc-pages.mjs

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { fetchText } from "./wago.mjs";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const CACHE = path.join(ROOT, ".cache", "npc-pages");
const SITEMAP = "https://www.wow-professions.com/sitemap.xml";
const PAUSE_MS = 2000;
const WANTED = /^(npc\/[\w-]+|[\w-]+-(trainers|leveling-guide|specialization|leatherworking|engineering))$/;

const urls = [...(await fetchText(SITEMAP)).matchAll(/<loc>([^<]+)<\/loc>/g)]
  .map(([, url]) => url)
  .filter((url) => WANTED.test(url.split("/forever/")[1] ?? ""));
fs.mkdirSync(CACHE, { recursive: true });
let saved = 0;
for (const url of urls) {
  const file = path.join(CACHE, url.split("/forever/")[1].replace("/", "--") + ".html");
  if (fs.existsSync(file)) continue;
  const html = await fetchText(url);
  if (!html.includes("<h1")) throw new Error(`${url}: not a guide page, stopping`);
  fs.writeFileSync(file, html);
  saved++;
  await new Promise((resolve) => setTimeout(resolve, PAUSE_MS));
}
console.log(`${saved} pages saved, ${urls.length} listed`);
