import assert from "node:assert/strict";
import { test } from "node:test";
import { byLevel, find } from "../FireballServer/Sources/FireballCore/public/picker.js";

const spells = [["Aid", 2], ["Bless", 1], ["Command", 1], ["Lost (missing)"], ["Wall of Fire", 4], ["Fire Bolt", 0]]
  .map(([name, spellLevel]) => ({ name, spellLevel }));
const names = (choices) => choices.map((x) => x.name);

test("sorts spells by level, then name", () => {
  assert.deepEqual(names(byLevel(spells)), ["Fire Bolt", "Bless", "Command", "Aid", "Wall of Fire", "Lost (missing)"]);
});

test("searching finds the best match first, however it's sorted", () => {
  assert.deepEqual(names(find(byLevel(spells), "wall")), ["Wall of Fire"]);
  assert.deepEqual(names(find([...byLevel(spells)].reverse(), "fire")), ["Fire Bolt", "Wall of Fire"]);
});
