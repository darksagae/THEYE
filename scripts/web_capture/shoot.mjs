/**
 * Signs in to a running product web and photographs the paths given.
 *
 *   node shoot.mjs <port> <prefix> <outDir> <light|dark> <path>...
 *
 * It drives Chromium over the DevTools protocol rather than using the
 * `--screenshot` flag, for one reason: the flag cannot carry a cookie, so
 * every frame it took was of the sign-in form.
 */
import { spawn } from "node:child_process";
import { writeFileSync } from "node:fs";

const [, , port, prefix, out, mode, ...paths] = process.argv;

const login = await fetch(`http://localhost:${port}/api/auth/login`, {
  method: "POST",
  headers: { "content-type": "application/json" },
  body: JSON.stringify({ identifier: "miriam", password: "counter" }),
});
const cookie = (login.headers.getSetCookie?.() ?? [])
  .find((c) => c.startsWith("theye_web="))
  ?.split(";")[0];
if (!cookie) { console.error("no cookie", await login.text()); process.exit(1); }
const value = cookie.slice("theye_web=".length);

const chrome = spawn("/opt/pw-browsers/chromium-1194/chrome-linux/chrome", [
  "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
  "--remote-debugging-port=9344", "--window-size=1400,1000", "about:blank",
]);
await new Promise((r) => setTimeout(r, 2500));
const list = await (await fetch("http://127.0.0.1:9344/json/list")).json();
const target = list.find((t) => t.type === "page");
const sock = new globalThis.WebSocket(target.webSocketDebuggerUrl);
let id = 0; const pending = new Map();
sock.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) pending.get(m.id)(m); };
await new Promise((r) => (sock.onopen = r));
const send = (method, params = {}) => new Promise((res) => { const n = ++id; pending.set(n, res); sock.send(JSON.stringify({ id: n, method, params })); });

await send("Page.enable");
await send("Network.enable");
await send("Network.setCookie", { name: "theye_web", value, domain: "localhost", path: "/" });
// The whole point of the theme system is that there are two of these. Chromium
// reports light unless told otherwise, so a single pass would only ever
// photograph half of what was built.
// The webs pull IBM Plex from Google Fonts. In a sandbox without egress that
// request does not fail fast — it hangs until the load event gives up, and a
// four-page pass went from seconds to minutes. Every face has a real fallback
// stack, so blocking them costs the frames nothing but the exact letterforms.
await send("Network.setBlockedURLs", {
  urls: ["*fonts.googleapis.com*", "*fonts.gstatic.com*"],
});
await send("Emulation.setEmulatedMedia", {
  features: [{ name: "prefers-color-scheme", value: mode }],
});

for (const p of paths) {
  await send("Page.navigate", { url: `http://localhost:${port}${p}` });
  await new Promise((r) => setTimeout(r, 2200));
  const shot = await send("Page.captureScreenshot", {});
  if (!shot.result) { console.error(prefix, p, "no shot"); continue; }
  const slug = p === "/" ? "home" : p.replace(/\//g, "");
  writeFileSync(`${out}/${prefix}_${slug}-${mode}.png`, Buffer.from(shot.result.data, "base64"));
  console.log(`${prefix}_${slug}-${mode}`);
}
chrome.kill();
process.exit(0);
