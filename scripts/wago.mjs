// Reading the game's data tables from wago.tools, shared by the build scripts that make shipped data files.

const BUILDS_URL = "https://wago.tools/api/builds";

export function optionValue(args, name) {
  const index = args.indexOf(name);
  return index >= 0 ? args[index + 1] : undefined;
}

export async function fetchText(url) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`${url}: HTTP ${response.status}`);
  return response.text();
}

export async function latestBuild(product) {
  const builds = JSON.parse(await fetchText(BUILDS_URL));
  const version = builds[product]?.[0]?.version;
  if (!version) throw new Error(`wago.tools lists no build of ${product}`);
  return version;
}

// Item names hold commas and quotes, so the export is read with quoting rules.
export function parseCsv(text) {
  const rows = [];
  let row = [];
  let cell = "";
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const char = text[i];
    if (quoted) {
      if (char === '"' && text[i + 1] === '"') { cell += '"'; i++; }
      else if (char === '"') quoted = false;
      else cell += char;
    } else if (char === '"') quoted = true;
    else if (char === ",") { row.push(cell); cell = ""; }
    else if (char === "\n" || char === "\r") {
      if (char === "\r" && text[i + 1] === "\n") i++;
      row.push(cell); rows.push(row); row = []; cell = "";
    } else cell += char;
  }
  if (cell !== "" || row.length) { row.push(cell); rows.push(row); }
  return rows.filter((cells) => cells.length > 1);
}

// The rows of a table as objects holding only the named columns.
export function readTable(csv, columns) {
  const [header, ...rows] = parseCsv(csv);
  const indexes = columns.map((name) => {
    const index = header.indexOf(name);
    if (index < 0) throw new Error(`Export has no column ${name}`);
    return index;
  });
  return rows.map((cells) => Object.fromEntries(columns.map((name, n) => [name, Number(cells[indexes[n]])])));
}
