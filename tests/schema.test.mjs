import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { improvement, learningStyles, moveLevels, progressions, spellcastingFeature, subclassChoice } from "../FireballServer/Sources/FireballCore/public/classes.js";
import { assignIDs, blankCase, blankEntry, copyOf, entryGrants, entryType, grant, isSimilar, isUsed, kinds, partsOf, scaleIDs, templates, title, wholeEffect } from "../FireballServer/Sources/FireballCore/public/schema.js";

// The SRD, and any other books that are here.
const content = new URL("../content/", import.meta.url);
const packs = readdirSync(content).filter((x) => x.endsWith(".json"))
  .map((x) => JSON.parse(readFileSync(new URL(x, content))));

// Everything in a value that its type doesn't describe.
function problems(value, type, path) {
  const fieldProblems = (fields, extra = []) => Object.entries(value).flatMap(([key, child]) => {
    if (extra.includes(key)) return [];
    const field = fields.find((x) => x.key === key);
    return field ? problems(child, field.type, `${path}.${key}`) : [`${path}.${key} is unknown`];
  }).concat(fields.filter((x) => !x.optional && x.type.is !== "flag" && !Array.isArray(value[x.key]) && value[x.key] === undefined
    && !["list", "benefits", "progression", "picks", "checks"].includes(x.type.is)).map((x) => `${path}.${x.key} is missing`));
  const check = (isValid) => (isValid ? [] : [`${path} is ${JSON.stringify(value)}`]);
  switch (type.is) {
    case "object": return fieldProblems(type.fields, ["kind"].filter(() => path.endsWith(".details")));
    case "union": {
      const known = type.cases[value[type.key]];
      return known ? fieldProblems([...known.fields, ...type.common], [type.key]) : check(false);
    }
    case "list": case "benefits": case "progression": return value.flatMap((x, index) => problems(x, type.of(), `${path}[${index}]`));
    case "select": return check(type.options.some((x) => x.value === value));
    case "checks": return check(value.every((x) => type.options.some((y) => y.value === x)));
    case "picks": return check(value.every((x) => typeof x === "string"));
    case "integer": case "money": return check(Number.isInteger(value));
    case "decimal": return check(typeof value === "number");
    case "flag": return check(typeof value === "boolean");
    case "levels": return check(Object.keys(value).every((x) => Number(x) > 0));
    default: return check(typeof value === "string");
  }
}

test("the forms cover everything in the content", () => {
  for (const { id, ...entry } of packs.flatMap((x) => x.entries)) {
    assert.deepEqual(problems(entry, entryType(entry.details.kind), id), []);
  }
});

test("every kind and grant can start blank", () => {
  for (const { value } of kinds) assert.equal(blankEntry(value, "x").details.kind, value);
  for (const type of Object.keys(grant.cases)) {
    const value = blankCase(grant, type);
    assert.equal(value.type, type);
    assert.equal(title(value, grant, (x) => x), grant.cases[type].label);
  }
});

test("extra damage is only offered where something can be extra", () => {
  const action = grant.cases.action.fields;
  const perExtra = action.find((x) => x.key === "damage").type.of().fields.find((x) => x.key === "perExtra");
  const damage = { amount: "1d6" };
  const cost = { resource: "charges", amount: "1" };
  const entry = { grants: [{ type: "effect", grants: [{ type: "action", costs: [cost], damage: [damage] }] }] };
  assert.equal(perExtra.when({ kind: "spell", entry }, damage), true);
  assert.equal(perExtra.when({ kind: "feature", entry }, damage), false);
  cost.maximumAmount = "3";
  assert.equal(perExtra.when({ kind: "feature", entry }, damage), true);
  assert.equal(perExtra.when({ kind: "feature", entry }, { amount: "1d6" }), false);
});

test("new feats can be picked", () => assert.deepEqual(blankEntry("feat", "x").tags, ["general-feat"]));

test("every template fits its form", () => {
  for (const template of templates.flatMap((x) => x.items)) {
    const { id, ...entry } = blankEntry(template.kind, "x", template);
    const wrong = problems({ ...entry, name: "x", text: "x" }, entryType(template.kind), template.id).filter((x) => !x.endsWith("is missing"));
    assert.deepEqual(wrong, []);
  }
  assert.equal(blankEntry("gear", "x", templates[0].items[0]).details.rarity, "uncommon");
});

test("what classes start with fits the forms", () => {
  for (const x of [improvement(4), subclassChoice(3)]) assert.deepEqual(problems(x, grant, x.id), []);
  for (const slots of Object.keys(progressions)) {
    for (const style of Object.keys(learningStyles)) {
      const { id, ...feature } = spellcastingFeature({ id: "x", slots, style, ability: "wis", tag: "cleric-spell", hasCantrips: true });
      assert.deepEqual(problems(feature, entryType("feature"), `${slots} ${style}`), []);
      const used = JSON.stringify(feature.grants).match(/scale\([\w-]+\)/g).map((x) => x.slice(6, -1));
      assert.deepEqual(used.filter((x) => !feature.scaling.some((y) => y.id === x)), []);
    }
  }
});

test("the menu has every grant", () => {
  const types = grant.menu({ kind: "race" }).flatMap((x) => x.items).map((x) => x.type);
  assert.deepEqual([...new Set(types)].sort(), Object.keys(grant.cases).sort());
});

test("parts get unique IDs from their names, once", () => {
  const entry = { id: "", name: "Entry", grants: [
    { type: "resource", id: "", name: "Fire Pool" }, { type: "resource", id: "", name: "Fire pool!" },
    { type: "action", id: "kept", name: "Renamed" },
    { type: "choice", id: "", name: "", from: { type: "options", options: [{ id: "", name: "Élan" }] } },
  ] };
  assignIDs(entry, { onlyNamed: true });
  assert.deepEqual(entry.grants.map((x) => x.id), ["fire-pool", "fire-pool-2", "kept", ""]);
  assert.equal(entry.grants[3].from.options[0].id, "elan");
  assignIDs(entry);
  assert.equal(entry.grants[3].id, "part");
  assert.equal(entry.id, "");
});

test("copies say what they're copied from, nearest first", () => {
  const first = copyOf({ id: "srd:feature/ki", name: "Ki", grants: [{ type: "resource" }] }, "a");
  assert.deepEqual(first, { id: "a", name: "Ki", grants: [{ type: "resource" }], copiedFrom: ["srd:feature/ki"] });
  assert.deepEqual(copyOf(first, "b").copiedFrom, ["a", "srd:feature/ki"]);
  assert.notEqual(copyOf(first, "b").grants, first.grants);
});

test("offers similar entries to start from", () => {
  const similar = (entry) => templates.flatMap((x) => x.items).filter((x) => isSimilar(entry, x)).map((x) => x.id);
  assert.deepEqual(similar({ kind: "variant", itemKind: "weapon", isMagic: true }), ["magic-weapon"]);
  assert.deepEqual(similar({ kind: "armor", itemKind: "armor", isMagic: false }), ["armor"]);
  assert.deepEqual(similar({ kind: "gear", itemKind: "gear", isMagic: true }), ["wondrous"]);
  assert.deepEqual(similar({ kind: "feat", isMagic: false }), ["feat"]);
});

test("finds what's inside an entry", () => {
  const effect = { type: "effect", id: "raging", name: "While raging", isForOthers: false, outlastsRest: true, grants: [
    { type: "resource", id: "points", name: "Points", maximum: "scale(growing) + scale(a#b)" }, { type: "entry", entry: "x" },
  ] };
  const feature = { id: "f", name: "F", grants: [effect], scaling: [{ id: "growing", name: "Points", values: { 1: "2", 5: "3" } }] };
  assert.deepEqual(entryGrants(feature).map((x) => x.entry), ["x"]);
  const parts = partsOf(feature);
  assert.deepEqual([parts.resources, parts.effects, parts.scaling].map((x) => x.map((y) => y.id)), [["points"], ["raging"], ["growing"]]);
  assert.deepEqual(scaleIDs("scale(growing) + scale( a#b ) + scale(growing)"), ["growing", "a#b"]);
  assert.equal(isUsed(feature, "growing"), true);
  assert.equal(isUsed(feature, "growing", 2), false);
  assert.equal(wholeEffect(feature), effect);
  // Rage has uses and an action too, and other effects end with a rest.
  assert.equal(wholeEffect({ grants: [effect, effect.grants[0]] }), undefined);
  assert.equal(wholeEffect({ grants: [{ ...effect, outlastsRest: false }] }), undefined);
  assert.equal(wholeEffect({ grants: [] }), undefined);
});

test("moves a subclass's levels to another class's", () => {
  const move = (levels, from, to) => {
    const grants = levels.map((level) => (level === undefined ? {} : { level }));
    const moved = moveLevels(grants, from, to);
    return [grants.map((x) => x.level), moved];
  };
  const [fighter, monk, cleric] = [[3, 7, 10, 15, 18], [3, 6, 11, 17], [1, 2, 6, 8, 17]];
  // What's past the other class's last level stays.
  assert.deepEqual(move([3, 7, 10, 15, 18, undefined], fighter, monk), [[3, 6, 11, 17, 18, undefined], [[7, 6], [10, 11], [15, 17]]]);
  // Spells keep their own levels, but not before there's a subclass.
  assert.deepEqual(move([1, 1, 2, 3, 5, 17], cleric, [4, 7, 15, 20]), [[4, 4, 7, 4, 5, 20], [[1, 4], [2, 7], [3, 4], [17, 20]]]);
  assert.deepEqual(move([3, 6], monk, monk), [[3, 6], []]);
});
