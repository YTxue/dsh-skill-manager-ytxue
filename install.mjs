#!/usr/bin/env node
// dsh-skill-manager 跨平台安装脚本（纯 Node 20+，Windows / macOS / Linux 通用）
// 用法:
//   node install.mjs                          # 从插件包目录运行
//   node install.mjs --plugin-dir <路径> --profile web --dsh-home <路径>
// 行为: 复制插件到 <dshHome>/profiles/<profile>/node_modules/<name>
//       → 在 cordis.patch.yml 追加挂载条目（保留原内容、去重）
//       → 打印验证指引。等价于 Windows 下的 install.ps1。
import { cp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { existsSync } from "node:fs";
import { join, resolve } from "node:path";
import { homedir } from "node:os";

const args = process.argv.slice(2);
function opt(name, def) {
  const i = args.indexOf(name);
  return i >= 0 && args[i + 1] ? args[i + 1] : def;
}
const pluginDir = resolve(opt("--plugin-dir", process.cwd()));
const profileName = opt("--profile", "web");
const dshHome = resolve(opt("--dsh-home", process.env.DSH_HOME || join(homedir(), ".dsh")));

const pkgPath = join(pluginDir, "package.json");
if (!existsSync(pkgPath)) {
  console.error(`[ERROR] package.json not found at ${pluginDir}`);
  process.exit(1);
}
const pkg = JSON.parse(await readFile(pkgPath, "utf8"));
const name = pkg.name;
if (!name) {
  console.error(`[ERROR] cannot read plugin name from ${pkgPath}`);
  process.exit(1);
}

const profileDir = join(dshHome, "profiles", profileName);
if (!existsSync(profileDir)) {
  console.error(`[ERROR] profile not found: ${profileDir} (start DSH once to create it)`);
  process.exit(1);
}

// 1) 复制插件包到 profile 依赖树（排除 .git / publish / node_modules）
const dest = join(profileDir, "node_modules", name);
if (resolve(pluginDir) !== resolve(dest)) {
  await mkdir(join(profileDir, "node_modules"), { recursive: true });
  if (existsSync(dest)) await rm(dest, { recursive: true, force: true });
  await cp(pluginDir, dest, {
    recursive: true,
    filter: (src) => {
      const base = src.split(/[\\/]/).pop();
      return !(base === ".git" || base === "publish" || base === "node_modules");
    },
  });
  console.log(`[OK] copied plugin to ${dest}`);
} else {
  console.log(`[SKIP] plugin already at install destination: ${dest}`);
}

// 2) 挂载 loader 条目（用户 patch 层，追加 + 去重）
const patchFile = join(profileDir, "cordis.patch.yml");
const entry = `- insert:\n    - id: ${name}\n      name: '${name}'\n`;
let needsAppend = true;
if (existsSync(patchFile)) {
  const raw = await readFile(patchFile, "utf8");
  if (raw.includes(`id: ${name}`)) needsAppend = false;
}
if (needsAppend) {
  if (existsSync(patchFile)) {
    const existing = (await readFile(patchFile, "utf8")).trimEnd();
    await writeFile(patchFile, existing === "[]" || existing === "" ? entry : `${existing}\n\n${entry}`, "utf8");
  } else {
    await writeFile(patchFile, entry, "utf8");
  }
  console.log(`[OK] mounted '${name}' into ${patchFile}`);
} else {
  console.log(`[SKIP] '${name}' already mounted in ${patchFile}`);
}

console.log("\n[DONE] dsh-skill-manager installed. Next steps:");
console.log(`  1. Verify: dsh --profile ${profileName} --dump-config  (should contain '- id: ${name}')`);
console.log("  2. Restart DSH completely, then open Settings -> Skill Manager.");
console.log(`  Logs: ${join(dshHome, "skill-manager.log")}  |  check state: ${join(dshHome, "skill-manager.checked.json")}`);
