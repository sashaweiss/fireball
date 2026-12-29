import assert from "node:assert/strict";
import { test } from "node:test";
import { trackCharacter } from "../FireballServer/Sources/FireballCore/public/back.js";

test("Content remembers the character that the player came from", () => {
  const stored = new Map();
  globalThis.sessionStorage = {
    setItem: (key, value) => stored.set(key, value), removeItem: (key) => stored.delete(key),
  };
  const visit = (pathname) => {
    globalThis.location = { pathname };
    trackCharacter();
    return [...stored.values()][0];
  };
  assert.equal(visit("/content"), undefined);
  assert.equal(visit("/characters/a"), "/characters/a");
  assert.equal(visit("/content/new"), "/characters/a");
  assert.equal(visit("/content/edit/b"), "/characters/a");
  assert.equal(visit("/characters/c/build"), "/characters/c/build");
  assert.equal(visit("/content/packs"), "/characters/c/build");
  assert.equal(visit("/"), undefined);
  assert.equal(visit("/content"), undefined);
  visit("/characters/a");
  assert.equal(visit("/characters"), undefined);
  assert.equal(visit("/characters/"), undefined);
  delete globalThis.location;
  delete globalThis.sessionStorage;
});
