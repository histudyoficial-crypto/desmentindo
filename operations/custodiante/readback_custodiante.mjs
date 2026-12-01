#!/usr/bin/env node
// Readback byte a byte do pacote publicado: para cada arquivo do pacote (exceto dotfiles, que o servidor não serve),
// GET <base>/<arquivo> e compara o sha256. Saída: JSON com totais e divergências; código 1 se houver divergência.
//   node tools/readback_custodiante.mjs --dir <pacote> --base <url> [--json <arquivo>]
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
const arg = (k, d) => { const i = process.argv.indexOf(k); return i > 0 ? process.argv[i + 1] : d; };
const dir = arg("--dir"), base = (arg("--base") || "").replace(/\/$/, ""), out = arg("--json");
if (!dir || !base) { console.error("uso: --dir <pacote> --base <url> [--json f]"); process.exit(2); }
const files = [];
(function walk(d, rel) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const r = rel ? `${rel}/${e.name}` : e.name; if (e.isDirectory()) walk(path.join(d, e.name), r); else files.push(r); } })(dir, "");
const sha = (b) => crypto.createHash("sha256").update(b).digest("hex");
const res = { base, files: 0, checked: 0, skippedDotfiles: 0, mismatches: [], errors: [] };
const queue = files.sort(); let i = 0;
async function worker() {
  while (i < queue.length) {
    const f = queue[i++]; res.files++;
    if (f.split("/").some((s) => s.startsWith("."))) { res.skippedDotfiles++; continue; }
    const url = `${base}/${f.split("/").map(encodeURIComponent).join("/")}?cb=${Date.now()}`;
    try {
      const r = await fetch(url, { headers: { "Cache-Control": "no-cache" } });
      const body = Buffer.from(await r.arrayBuffer());
      if (r.status !== 200) res.errors.push({ file: f, status: r.status });
      else if (sha(body) !== sha(fs.readFileSync(path.join(dir, f)))) res.mismatches.push(f);
      else res.checked++;
    } catch (e) { res.errors.push({ file: f, error: String(e).slice(0, 120) }); }
  }
}
await Promise.all(Array.from({ length: 6 }, worker));
if (out) fs.writeFileSync(out, JSON.stringify(res, null, 2));
console.log(`readback: ${res.checked}/${res.files - res.skippedDotfiles} idênticos, ${res.mismatches.length} divergentes, ${res.errors.length} erros (${res.skippedDotfiles} dotfiles não verificáveis por HTTP)`);
process.exit(res.mismatches.length || res.errors.length ? 1 : 0);
