import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { improvement, learningStyles, moveLevels, progressions, spellcastingFeature, subclassChoice } from "../FireballServer/Sources/FireballCore/public/classes.js";
import { addPart, assignIDs, blankCase, blankEntry, copyOf, dropUnfinished, entryType, formulaParts, grant, isSimilar, issueText, issueTexts, isUsed, kinds, partsOf, madeFrom, scaleIDs, templates, title } from "../FireballServer/Sources/FireballCore/public/schema.js";

// The SRD, and any other books that are here.
const content = new URL("../packs/", import.meta.url);
const packs = readdirSync(content).filter((x) => x.endsWith(".json"))
  .map((x) => JSON.parse(readFileSync(new URL(x, content))));

// Everything in a value that its type doesn't describe.
function problems(value, type, path) {
  const fieldProblems = (fields, extra = []) => Object.entries(value).flatMap(([key, child]) => {
    if (extra.includes(key)) return [];
    const field = fields.find((x) => x.key === key);
    if (!field && fields.some((x) => x.type.is === "when" && x.type.fields.includes(key))) return [];
    return field ? problems(child, field.type, `${path}.${key}`) : [`${path}.${key} is unknown`];
  }).concat(fields.filter((x) => !x.optional && x.type.is !== "when" && x.type.is !== "flag" && !Array.isArray(value[x.key]) && value[x.key] === undefined
    && !["list", "progression", "picks", "checks"].includes(x.type.is)).map((x) => `${path}.${x.key} is missing`));
  const check = (isValid) => (isValid ? [] : [`${path} is ${JSON.stringify(value)}`]);
  switch (type.is) {
    case "object": return fieldProblems(type.fields, ["kind"].filter(() => path.endsWith(".details")));
    case "union": {
      const known = type.cases[value[type.key]];
      return known ? fieldProblems([...known.fields, ...type.common], [type.key]) : check(false);
    }
    case "list": case "progression": return value.flatMap((x, index) => problems(x, type.of(), `${path}[${index}]`));
    case "select": return check(type.options.some((x) => x.value === value));
    case "checks": return check(value.every((x) => type.options.some((y) => y.value === x)));
    case "picks": return check(value.every((x) => typeof x === "string"));
    case "integer": case "money": return check(Number.isInteger(value));
    case "decimal": return check(typeof value === "number");
    case "flag": return check(typeof value === "boolean");
    case "formula": return check(typeof value === "string" && (type.allowsDice || !/\dd\d/.test(value)));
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
  assert.equal(perExtra.when({ kind: "classFeature", entry }, damage), false);
  cost.maximumAmount = "3";
  assert.equal(perExtra.when({ kind: "classFeature", entry }, damage), true);
  assert.equal(perExtra.when({ kind: "classFeature", entry }, { amount: "1d6" }), false);
});

test("new feats can be picked", () => assert.deepEqual(blankEntry("feat", "x").tags, ["general-feat"]));

test("every template fits its form", () => {
  for (const template of templates.flatMap((x) => x.items)) {
    const { id, ...entry } = blankEntry(template.kind, "x", template);
    const wrong = problems({ ...entry, name: "x", text: "x" }, entryType(template.kind), template.id).filter((x) => !x.endsWith("is missing"));
    assert.deepEqual(wrong, []);
  }
});

test("what classes start with fits the forms", () => {
  for (const x of [improvement(4), subclassChoice(3)]) assert.deepEqual(problems(x, grant, x.id), []);
  for (const slots of Object.keys(progressions)) {
    for (const style of Object.keys(learningStyles)) {
      const { id, ...feature } = spellcastingFeature({ id: "x", slots, style, ability: "wis", tag: "cleric-spell", hasCantrips: true });
      assert.deepEqual(problems(feature, entryType("classFeature"), `${slots} ${style}`), []);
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

test("drops numbers with no values that nothing uses", () => {
  const entry = { ...blankEntry("spell", "x"), grants: [{ type: "action", id: "cast", damage: [{ amount: "scale(b)" }] }] };
  entry.scaling = [
    { id: "a", name: "A", values: {} }, { id: "b", name: "B", values: {} }, { id: "c", name: "C", values: { 1: "1d6" } },
  ];
  const { scaling } = entry;
  dropUnfinished(entry);
  assert.equal(entry.scaling, scaling);
  assert.deepEqual(scaling.map((x) => x.id), ["b", "c"]);
});

test("copies say what they're copied from, nearest first", () => {
  const first = copyOf({ id: "srd:feature/ki", name: "Ki", grants: [{ type: "resource" }] }, "a");
  assert.deepEqual(first, { id: "a", name: "Ki", grants: [{ type: "resource" }], copiedFrom: ["srd:feature/ki"] });
  assert.deepEqual(copyOf(first, "b").copiedFrom, ["a", "srd:feature/ki"]);
  assert.notEqual(copyOf(first, "b").grants, first.grants);
});

test("offers similar entries to start from", () => {
  const similar = (entry) => templates.flatMap((x) => x.items).filter((x) => isSimilar(entry, x)).map((x) => x.id);
  assert.deepEqual(similar({ kind: "variant", itemKind: "weapon" }), ["weapon"]);
  assert.deepEqual(similar({ kind: "armor", itemKind: "armor" }), ["armor"]);
  assert.deepEqual(similar({ kind: "feat" }), ["feat"]);
});

test("makes one kind of a magic weapon", () => {
  const variant = { id: "tongue", name: "Tongue", text: "Hot.", grants: [{ type: "hitDamage" }], details: {
    kind: "variant", bases: { kind: "weapon" }, magicBonus: 1, removedProperty: "loading", item: { rarity: "rare", requiresAttunement: true },
  } };
  const base = { id: "bow", name: "Bow", grants: [], details: { kind: "weapon", properties: ["loading", "heavy"], item: { weight: 3, costInCopper: 50 } } };
  assert.deepEqual(madeFrom(variant, base, "x"), { id: "x", name: "Tongue (Bow)", text: "Hot.", grants: [{ type: "hitDamage" }], copiedFrom: ["tongue"], details: {
    kind: "weapon", properties: ["heavy"], baseWeapon: "Bow", magicBonus: 1, item: { weight: 3, rarity: "rare", requiresAttunement: true },
  } });
  assert.equal(base.details.baseWeapon, undefined);
  const robe = madeFrom(variant, { name: "Robes", details: { kind: "gear", weight: 4 } }, "x");
  assert.deepEqual([robe.details.rarity, robe.details.weight], ["rare", 4]);
});

test("finds what's inside an entry", () => {
  const effect = { type: "effect", id: "raging", name: "While raging", grants: [
    { type: "resource", id: "points", name: "Points", maximum: "scale(growing) + scale(a#b)" },
  ] };
  const feature = { id: "f", name: "F", grants: [effect], scaling: [{ id: "growing", name: "Points", values: { 1: "2", 5: "3" } }] };
  const parts = partsOf(feature);
  assert.deepEqual([parts.resources, parts.effects, parts.scaling].map((x) => x.map((y) => y.id)), [["points"], ["raging"], ["growing"]]);
  assert.deepEqual(scaleIDs("scale(growing) + scale( a#b ) + scale(growing)"), ["growing", "a#b"]);
  assert.equal(isUsed(feature, "growing"), true);
});

test("titles say what limits a benefit", () => {
  const value = { type: "resistance", damageType: "cold", level: 3, conditions: ["notUsingShield"], isSituational: true };
  assert.equal(title(value, grant, (x) => x), "Level 3: Resistance to cold (not using shield, see description)");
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

test("says what's wrong with the form's names", () => {
  const text = (path, message, kind = "gear", name = "Lamp") => issueText({ path, message, entry: { name, kind } });
  assert.equal(text("entries[0].details.damage.amount", "missing", "weapon"), "Lamp: Damage is missing");
  assert.equal(text("entries[0].details.damage.type", "missing", "weapon"), "Lamp: Damage type is missing");
  assert.equal(text("entries[0].grants[2].damage[0].amount", "missing"), "Lamp, benefit 3: Damage amount is missing");
  assert.equal(text("entries[0].grants[1].save.dc", "can't contain dice"), "Lamp, benefit 2: Saving throw DC can't contain dice");
  assert.equal(text("entries[0].grants[1].level", "must be 1 to 20"), "Lamp, benefit 2: Level must be 1 to 20");
  assert.equal(text("entries[0].name", "missing", "gear", null), "Entry 1: Name is missing");
  assert.equal(text("entries[3].details.weight", "must be a number"), "Lamp: Weight in pounds must be a number");
  assert.equal(text("entries[0].details.wieght", "unknown field"), "Lamp: Fireball doesn't have a field called “wieght”");
  // An entry's own, and a character's.
  assert.equal(issueText({ path: "details.hitDie", message: "missing" }, "class"), "Sides of its Hit Die is missing");
  assert.equal(issueText({ path: "grants[0]", message: "matches no items" }, "feat"), "Benefit 1: Matches no items");
  assert.equal(issueText({ path: "grants[0].from.options[1].grants[0].healing.amount", message: "missing" }, "feat"), "Benefit 1: Healing amount is missing");
  assert.equal(issueText({ path: "grants[0].amount", message: "missing" }), "Benefit 1: Amount is missing");
  assert.equal(issueText({ path: "", message: "this would break Reef" }), "This would break Reef");
  assert.equal(issueText({ path: "schemaVersion", message: "missing" }), "It isn't a Fireball file");
  assert.equal(issueTexts(Array(7).fill({ path: "name", message: "missing" })).at(-1), "2 more");
});

test("has a name for every field of every kind", () => {
  for (const { value: kind } of kinds) {
    const visit = (type, path, depth) => {
      if (!type || depth > 6) return;
      if (type.is === "list" || type.is === "progression") visit(type.of(), `${path}[0]`, depth + 1);
      const fields = type.is === "union" ? [...type.common, ...Object.values(type.cases).flatMap((x) => x.fields)] : type.fields ?? [];
      for (const x of fields.filter((y) => typeof y !== "string")) {
        const inner = path ? `${path}.${x.key}` : x.key;
        const text = issueText({ path: inner, message: "missing" }, kind);
        assert.ok(/^(Benefit 1: )?[A-Z].* is missing$/.test(text), `${inner}: ${text}`);
        assert.doesNotMatch(text, /undefined|\[|=>/);
        visit(x.type, inner, depth + 1);
      }
    };
    visit(entryType(kind), "", 0);
  }
});

test("formula help only offers what the field can have", () => {
  const entry = { scaling: [{ id: "die", name: "Die", values: { 1: "1d6" } }, { id: "bonus", name: "Bonus", values: { 1: "2" } }] };
  const parts = (type, kind = "classFeature") => formulaParts(type, { kind, entry }).flatMap((x) => x.parts);
  const number = parts({});
  assert.ok(number.includes("scale(bonus)") && number.includes("classLevel"));
  assert.ok(!number.some((x) => ["1d6", "scale(die)", "spellDC"].includes(x)));
  assert.ok(["1d6", "scale(die)"].every((x) => parts({ allowsDice: true }).includes(x)));
  assert.ok(parts({ allowsSaveDC: true }).includes("spellDC"));
  assert.ok(!parts({}, "gear").includes("classLevel"));
  assert.ok(!parts({ allowsDice: true, isGrowing: true }).some((x) => /mod|speed|scale|attuned/.test(x)));
});

test("adds parts to formulas", () => {
  assert.equal(addPart("", "prof"), "prof");
  assert.equal(addPart("8 ", "prof"), "8 + prof");
  assert.equal(addPart("2 *", "prof"), "2 * prof");
  assert.equal(addPart("8 + ", "prof"), "8 + prof");
});
