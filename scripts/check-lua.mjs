// Checks that a generated Lua file still loads: the game compiles a data file as one chunk, and a
// chunk with too many different constants is refused ("constant table overflow"). luac5.1 fails at
// the same point, so a build that would ship a file the game refuses stops here instead.
import { spawnSync } from "node:child_process";
import path from "node:path";

const LUAC = process.env.LUAC || "luac5.1";

export function assertLuaCompiles(file) {
  const result = spawnSync(LUAC, ["-p", file], { encoding: "utf8" });
  if (result.error) {
    console.error(`Could not run ${LUAC} to check ${path.basename(file)}: ${result.error.message}`);
    process.exit(1);
  }
  if (result.status !== 0) {
    console.error(`${path.basename(file)} does not compile, so the game would not load it:\n${result.stderr.trim()}`);
    process.exit(1);
  }
}
