import assert from "node:assert/strict";
import { test } from "node:test";
import { parseDice, randomRoll, rollD20, rollDice } from "../FireballServer/Sources/FireballCore/public/dice.js";

// Returns the given rolls in order.
const fixed = (...rolls) => () => rolls.shift();

test("parses dice", () => {
  assert.deepEqual(parseDice("2d6 + 3"), { dice: [{ count: 2, sides: 6, sign: 1 }], bonus: 3 });
  assert.deepEqual(parseDice("d20"), { dice: [{ count: 1, sides: 20, sign: 1 }], bonus: 0 });
  assert.deepEqual(parseDice("1D8-1d4−2"), {
    dice: [{ count: 1, sides: 8, sign: 1 }, { count: 1, sides: 4, sign: -1 }], bonus: -2,
  });
  assert.deepEqual(parseDice("-1"), { dice: [], bonus: -1 });
});

test("rejects anything else", () => {
  for (const text of ["", "d", "2d", "1d0", "1 +", "+ + 1", "abc", "1d6x", "1001d6", "1d1001", "1.5", "1e9"]) {
    assert.equal(parseDice(text), null, text);
  }
});

test("rolls and adds up", () => {
  const result = rollDice("2d6 - 1d4 + 3", { random: fixed(5, 2, 4) });
  assert.equal(result.total, 6);
  assert.deepEqual(result.groups.map((x) => x.rolls), [[5, 2], [4]]);
});

test("a critical hit doubles only the dice", () => {
  const result = rollDice("1d8 + 3", { critical: true, random: fixed(4, 6) });
  assert.equal(result.total, 13);
});

test("advantage and disadvantage", () => {
  assert.equal(rollD20(5, { mode: "advantage", random: fixed(3, 17) }).total, 22);
  assert.equal(rollD20(5, { mode: "disadvantage", random: fixed(3, 17) }).total, 8);
  assert.equal(rollD20(5, { random: fixed(20) }).isCritical, true);
  assert.equal(rollD20(5, { random: fixed(1) }).isMiss, true);
});

test("random rolls stay in range and hit every side", () => {
  const seen = new Set(Array.from({ length: 2000 }, () => randomRoll(20)));
  assert.deepEqual([...seen].sort((a, b) => a - b), Array.from({ length: 20 }, (_, i) => i + 1));
});
