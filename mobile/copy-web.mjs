// Copie le site (dossier parent) dans l'app iPhone. À relancer avant chaque nouvelle version : npm run sync
import { cpSync, mkdirSync, rmSync, readdirSync } from "node:fs";
rmSync("www", { recursive: true, force: true }); mkdirSync("www");
for (const f of readdirSync("..")) if (/\.(html|png|woff2|json|js)$/.test(f) && f !== "sw.js" && f !== "vercel.json") cpSync("../" + f, "www/" + f);
console.log("Site copié dans www/");
