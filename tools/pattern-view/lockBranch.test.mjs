import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import vm from "node:vm";

const source = await readFile(new URL("./lockBranch.js", import.meta.url), "utf8");
const context = {};
vm.createContext(context);
vm.runInContext(source.replace(/^\.pragma\s+library\s*$/m, ""), context);

test("identifies the bottom output by name at physical and logical sizes", () => {
  assert.equal(context.isBottomScreen("DP-1", 1280, 960), true);
  assert.equal(context.isBottomScreen("DP-1", 800, 600), true);
  assert.equal(context.isBottomScreen("DSI-1", 1080, 1920), false);
  assert.equal(context.isBottomScreen("DSI-1", 675, 1200), false);
});

test("falls back to orientation while the screen name is unavailable", () => {
  assert.equal(context.isBottomScreen("", 1280, 960), true);
  assert.equal(context.isBottomScreen("", 800, 600), true);
  assert.equal(context.isBottomScreen("", 675, 1200), false);
  assert.equal(context.isBottomScreen("", 0, 0), false);
});
