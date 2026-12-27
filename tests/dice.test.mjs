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
  assert.equal(rollD20(5, { random: fixed(20) }).kept, 20);
});

test("low rolls can count as more", () => {
  const roll = (mode, ...rolls) => rollD20(3, { mode, minimum: 10, random: fixed(...rolls) });
  assert.deepEqual([roll("normal", 4).die, roll("normal", 4).total], [4, 13]);
  assert.equal(roll("normal", 15).total, 18);
  assert.equal(roll("disadvantage", 15, 2).total, 13);
});

test("changing the mode keeps the same dice", () => {
  const random = fixed(12, 5);
  const first = rollD20(2, { random });
  assert.equal(first.total, 14);
  const second = rollD20(2, { mode: "disadvantage", rolls: first.rolls, random });
  assert.deepEqual([second.rolls, second.kept], [[12, 5], 5]);
  assert.equal(rollD20(2, { mode: "advantage", rolls: second.rolls, random }).kept, 12);
  assert.equal(rollD20(2, { rolls: second.rolls, random }).kept, 12);
});

test("random rolls stay in range and hit every side", () => {
  const seen = new Set(Array.from({ length: 2000 }, () => randomRoll(20)));
  assert.deepEqual([...seen].sort((a, b) => a - b), Array.from({ length: 20 }, (_, i) => i + 1));
});
