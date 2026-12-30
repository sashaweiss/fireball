import assert from "node:assert/strict";
import { test } from "node:test";
import {
  blockNames, completeLayout, moveBlock, pageColumns,
} from "../FireballServer/Sources/FireballCore/public/layout.js";

const everyBlock = Object.keys(blockNames).sort();

test("every layout has every block once", () => {
  const odd = { left: ["notes", "notes", "pets", "toString"], middle: ["spells", "notes"], right: [] };
  for (const saved of [undefined, { left: [], middle: [], right: [] }, odd]) {
    for (const isSingleColumn of [false, true]) {
      assert.deepEqual(pageColumns(saved, isSingleColumn).flat().sort(), everyBlock);
    }
  }
});

test("adds missing blocks to their usual columns", () => {
  assert.deepEqual(completeLayout({ left: ["spells"], middle: ["skills"], right: ["notes"] }), {
    left: ["spells", "abilities", "proficiencies"],
    middle: ["skills", "effects", "attacks", "modifiers", "actions", "resources"],
    right: ["notes", "features", "inventory"],
  });
});

test("moves blocks", () => {
  const layout = completeLayout();
  assert.deepEqual(moveBlock(layout, "skills", "left", 0).left, ["skills", "abilities", "proficiencies"]);
  assert.deepEqual(moveBlock(layout, "abilities", "left", 1).left, ["skills", "abilities", "proficiencies"]);
  const moved = moveBlock(layout, "spells", "right", 9);
  assert.deepEqual(moved.right, ["features", "inventory", "notes", "spells"]);
  assert.deepEqual(moved.middle, ["effects", "attacks", "modifiers", "actions", "resources"]);
});
