import { test } from "node:test";
import assert from "node:assert/strict";
import { slotText } from "../FireballServer/Sources/FireballCore/public/build.js";

test("says how spell slots went up", () => {
  const change = (slotLevel, from, to) => ({ slotLevel, from, to });
  assert.equal(slotText(false, [change(1, 3, 4), change(2, 0, 2)]), "Spell slots: 1st 3 → 4, 2nd 0 → 2");
  assert.equal(slotText(true, [change(1, 2, 0), change(2, 0, 2)]), "Pact slots: 1st → 2nd level");
  assert.equal(slotText(true, [change(5, 2, 3)]), "Pact slots: 2 → 3");
});
