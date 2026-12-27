import assert from "node:assert/strict";
import { test } from "node:test";
import { Catalog, byLevel, bySection, find } from "../FireballServer/Sources/FireballCore/public/picker.js";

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

test("choices that share the start of their name go in a section after the others", () => {
  const sections = (list) => bySection(list.map((name) => ({ name }))).map((x) => [x.name, x.section]);
  assert.deepEqual(sections(["Copy: Boots", "Copy: Cap", "Odd: One", "Zap"]), [["Odd: One", undefined], ["Zap", undefined], ["Copy: Boots", "Copy"], ["Copy: Cap", "Copy"]]);
  assert.deepEqual(sections(["Copy: Boots", "Copy: Cap"]), [["Copy: Boots", undefined], ["Copy: Cap", undefined]]);
});

test("finds what a part of a copy stands in for", () => {
  const catalog = new Catalog();
  catalog.entries = [{ id: "ki", resources: [{ id: "points", name: "Ki Points" }], effects: [], scaling: [] }];
  assert.equal(catalog.originalPart("points", ["gone", "ki"]), "Ki Points");
  assert.equal(catalog.originalPart("other", ["ki"]), undefined);
  assert.equal(catalog.originalPart("points"), undefined);
});
