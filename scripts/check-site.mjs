import assert from "node:assert/strict";
import { readFile, readdir, lstat } from "node:fs/promises";
import { dirname, resolve, relative, extname } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "../site");
const allowed = new Set([".html", ".css", ".js", ".svg", ".jpg", ".png", ".txt", ".xml"]);
async function checkFiles(directory) {
  for (const name of await readdir(directory)) {
    const path = resolve(directory, name);
    const stat = await lstat(path);
    assert(!stat.isSymbolicLink(), `Do not publish symlinks: ${path}`);
    if (stat.isDirectory()) {
      await checkFiles(path);
    } else {
      assert(stat.isFile(), `Not a regular file: ${path}`);
      assert(
        allowed.has(extname(name)) || [".nojekyll", "CNAME"].includes(name),
        `Unexpected public file: ${path}`,
      );
    }
  }
}
await checkFiles(root);
const html = await readFile(resolve(root, "index.html"), "utf8");
assert(html.includes('lang="en"'), "Declare the page language");
assert(html.includes('name="viewport"'), "Keep the page responsive");
assert(!/<(?:iframe|form|object|embed)\b/i.test(html), "No embeds or data collection");
assert(!/\son\w+\s*=|\sstyle\s*=/i.test(html), "No inline handlers or styles");
for (const script of html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)) {
  assert.equal(script[1].trim(), "", "No inline scripts");
}
const policy = html.match(/http-equiv="Content-Security-Policy" content="([^"]+)"/)?.[1];
assert(policy, "Set a content security policy");
for (const directive of [
  "default-src 'none'", "script-src 'self'", "style-src 'self'",
  "connect-src 'none'", "object-src 'none'", "base-uri 'none'", "form-action 'none'",
]) {
  assert(policy.split(";").some((value) => value.trim() === directive), `Missing ${directive}`);
}
assert(!/unsafe-inline|unsafe-eval/.test(policy), "Keep CSP strict");
const ids = [...html.matchAll(/\bid="([^"]+)"/g)].map((match) => match[1]);
assert.equal(ids.length, new Set(ids).size, "IDs must be unique");
for (const match of html.matchAll(/\b(?:href|src)="([^"]+)"/g)) {
  const url = match[1];
  if (url.startsWith("https://")) {
    assert.equal(match[0].slice(0, 4), "href", "Serve all resources locally");
    continue;
  }
  assert(!/^[a-z]+:|^\/\//i.test(url), `Unsafe URL: ${url}`);
  const [file, fragment] = url.split("#");
  if (fragment && !file) assert(ids.includes(fragment), `Missing anchor: ${fragment}`);
  if (!file || file === "./") continue;
  const path = resolve(root, file);
  assert(!relative(root, path).startsWith(".."), `Resource outside site: ${file}`);
  assert((await lstat(path)).isFile(), `Missing resource: ${file}`);
}
for (const image of html.matchAll(/<img\b[^>]*>/g)) {
  assert(/\balt="/.test(image[0]), "Images need text alternatives");
  assert(/\bwidth="\d+"/.test(image[0]) && /\bheight="\d+"/.test(image[0]), "Reserve image space");
}
assert.equal((await readFile(resolve(root, "CNAME"), "utf8")).trim(), "terminal.ottnolabs.com");
console.log("Website checks passed: local assets, anchors, public files, accessibility markup, CSP.");
