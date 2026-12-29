import assert from "node:assert/strict";
import { test } from "node:test";
import { coinsText } from "../FireballServer/Sources/FireballCore/public/sheet.js";

test("lists the coins there are, from the most valuable", () => {
  const none = { platinum: 0, gold: 0, electrum: 0, silver: 0, copper: 0 };
  assert.equal(coinsText(none), "0 GP");
  assert.equal(coinsText({ ...none, copper: 250, electrum: 2, platinum: 1 }), "1 PP, 2 EP, 250 CP");
});
