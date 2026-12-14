// Clean slate after a reboot.
//
// herdr keeps every space, tab and pane across a reboot, but the programs in them are gone:
// the core recovers each lost terminal as a bare shell in its last folder (its original
// command is never run again). So after a reboot you'd get all your old Claude and TUI panes
// back as empty shells. This ends those shells once per boot, when herdr starts; a terminal
// ending closes its pane, an empty tab closes, and an empty space closes too (it stays in
// recent). Mod panes, other machines' terminals and anything started since boot are left alone.
//
// A recovered terminal is one on this computer that is still live but was created before the
// current boot (the core keeps its original creation time), with a plain shell in front.
import { hc, exec, checking } from "herdr";

const SHELLS = new Set(["fish", "bash", "zsh", "sh", "dash", "nu"]);
const KEY = "rebootCleanup.boot";

async function bootTime() {
  const r = await exec("cat", ["/proc/stat"]);
  const m = /^btime (\d+)$/m.exec(r.stdout ?? "");
  return m ? Number(m[1]) * 1000 : null;
}

async function json(args) {
  const r = await hc([...args, "--json"]);
  return r.code === 0 ? JSON.parse(r.stdout) : null;
}

// Local terminals made before this boot, with their details (pid, foreground, created_ms).
async function preBoot(boot) {
  const ls = await json(["ls"]);
  const local = (ls?.terminals ?? []).filter((t) => t.state === "live" && !t.address.includes("/"));
  const got = await Promise.all(local.map((t) => json(["get", t.address]).catch(() => null)));
  return got.filter((t) => t && t.state === "live" && t.created_ms < boot);
}

// `cx`: the AsyncContext of the cx.spawn this runs in (mods have no setTimeout).
export async function cleanAfterReboot(cx) {
  const sleep = (ms) => new Promise((r) => cx.timer.after(ms, () => r()));
  if (checking()) return;
  const boot = await bootTime();
  if (!boot) return;
  const last = localStorage.getItem(KEY);
  if (last === String(boot)) return; // already done for this boot
  localStorage.setItem(KEY, String(boot));
  if (last === null) return; // first run after install: start from the next reboot

  // Recovery happens after a grace delay: wait until every old terminal has a program again.
  let old = [];
  for (let i = 0; i < 10; i++) {
    old = await preBoot(boot);
    if (old.every((t) => t.pid)) break;
    await sleep(2000);
  }
  const shells = old.filter((t) => t.pid && SHELLS.has(t.foreground?.name));
  for (const t of shells) await hc(["kill", t.address]).catch(() => {});
  if (shells.length) console.log(`reboot-cleanup: closed ${shells.length} recovered shell(s)`);
}
