import assert from "node:assert/strict";
import { test } from "node:test";
import { endedInfusions, nestFeatures } from "../FireballServer/Sources/FireballCore/public/sheet.js";

test("features nest under what picked them", () => {
  const names = (list) => list.map((x) => [x.id, names(x.children)]);
  const features = [{ id: "a", parent: null }, { id: "c", parent: "b" }, { id: "b", parent: "a" }, { id: "d", parent: "gone" }, { id: "e", parent: "a" }];
  assert.deepEqual(names(nestFeatures(features)), [["a", [["b", [["c", []]]], ["e", []]]], ["d", []]]);
  assert.equal(features[0].children, undefined);
  assert.deepEqual(names(nestFeatures([{ id: "a", parent: "a" }])), [["a", []]]);
});

test("one more infusion ends the same one, or the oldest", () => {
  const infused = ["a", "b", "c"].map((id) => ({ id: `item-${id}`, infusion: { feature: { id } } }));
  const ended = (...rest) => endedInfusions(infused, ...rest).map((x) => x.infusion.feature.id);
  assert.deepEqual(ended("d", 4), []);
  assert.deepEqual(ended("d", 3), ["a"]);
  assert.deepEqual(ended("b", 3), ["b"]);
  assert.deepEqual(ended("b", 2), ["a", "b"]);
  assert.deepEqual(ended("d", 2), ["a", "b"]);
  assert.deepEqual(ended("d", 3, "item-b"), ["b"]);
  assert.deepEqual(ended("d", 2, "item-c"), ["a", "c"]);
});
