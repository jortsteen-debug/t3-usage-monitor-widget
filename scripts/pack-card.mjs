// Collects what the card changes in T3 Code: node pack-card.mjs <our build> <T3 Code's own build> <output>
// Writes files.txt (SHA-256 and path of every file in our build) and files/ (those T3 Code doesn't have).
// The widget takes the other files from the T3 Code installation on the computer itself.
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const [ours, official, out] = process.argv.slice(2);
const hash = (file) => crypto.createHash("sha256").update(fs.readFileSync(file)).digest("hex");
const list = [];
let changed = 0;

for (const entry of fs.readdirSync(ours, { recursive: true, withFileTypes: true })) {
  if (!entry.isFile()) continue;
  const file = path.join(entry.parentPath, entry.name);
  const name = path.relative(ours, file).replaceAll("\\", "/");
  const sha = hash(file);
  list.push(`${sha}  ${name}`);
  const original = path.join(official, name);
  if (fs.existsSync(original) && hash(original) === sha) continue;
  changed++;
  const target = path.join(out, "files", name);
  fs.mkdirSync(path.dirname(target), { recursive: true });
  fs.copyFileSync(file, target);
}
fs.writeFileSync(path.join(out, "files.txt"), list.sort().join("\n") + "\n");
console.log(`${changed} of ${list.length} files differ from T3 Code's own build.`);
