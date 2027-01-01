// Puts the usage card into a clean T3 Code checkout: node apply-card.mjs <checkout>
// Finds its two insertion points by what they are, not by line numbers, so most T3 Code updates
// don't need a new patch. Exits with an error when a spot is missing or ambiguous.
import fs from "node:fs";
import path from "node:path";

const checkout = process.argv[2];
if (!checkout) throw new Error("Usage: node apply-card.mjs <checkout>");
const here = import.meta.dirname;
const sidebar = path.join(checkout, "apps/web/src/components/sidebar");
const translations = path.join(checkout, "apps/web/src/i18n/translations");

function insertBefore(source, pattern, text, what) {
  const matches = [...source.matchAll(pattern)];
  if (matches.length !== 1) {
    throw new Error(`Expected one ${what} in SidebarChrome.tsx, found ${matches.length}.`);
  }
  return source.slice(0, matches[0].index) + text + source.slice(matches[0].index);
}

const chromePath = path.join(sidebar, "SidebarChrome.tsx");
let chrome = fs.readFileSync(chromePath, "utf8").replaceAll("\r\n", "\n");
if (chrome.includes("SidebarUsageCard")) throw new Error("This checkout already has the card.");
chrome = insertBefore(
  chrome,
  /^import \{[^}]*\bSidebarUpdatePill\b[^}]*\} from "\.\/SidebarUpdatePill";$/gm,
  `import { SidebarUsageCard } from "./SidebarUsageCard";\n`,
  "SidebarUpdatePill import",
);
// The wrapper around the footer's buttons can be a window drag area, so the card goes above it.
chrome = insertBefore(
  chrome,
  /^ *<div[^\n]*drag-region[^\n]*>\n *<SidebarUtilityMenu \/>/gm,
  "      <SidebarUsageCard />\n",
  "footer button row",
);

for (const file of ["SidebarUsageCard.tsx", "SidebarUsageCardGlass.tsx", "SidebarUsageCardGlass.css"]) {
  fs.copyFileSync(path.join(here, file), path.join(sidebar, file));
}
fs.writeFileSync(chromePath, chrome);

// Append to the catalogs as text to keep T3 Code's own entries and order untouched.
const catalog = JSON.parse(fs.readFileSync(path.join(here, "translations.json"), "utf8"));
for (const [locale, entries] of Object.entries(catalog)) {
  const file = path.join(translations, `${locale}.json`);
  if (!fs.existsSync(file)) continue;
  const raw = fs.readFileSync(file, "utf8").trimEnd();
  const current = JSON.parse(raw);
  const added = Object.entries(entries).filter(([key]) => !(key in current));
  if (added.length === 0) continue;
  const lines = added.map(([key, value]) => `  ${JSON.stringify(key)}: ${JSON.stringify(value)}`);
  const next = `${raw.slice(0, -1).trimEnd()},\n${lines.join(",\n")}\n}\n`;
  JSON.parse(next);
  fs.writeFileSync(file, next);
}
console.log("Card applied.");
