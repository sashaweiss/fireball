// Describes the content format, for `form.js` to build forms from. Each field
// has a `key` in the JSON, a `label`, and a type. A field is hidden if `when`
// says so, unless it already has a value. False and empty lists don't count.
// `isUnused` hides it even then. `isLive` checks `when` after every change.
// `isCollapsed` puts it away while it's empty. `empty` names a menu's blank
// row. A label or hint can depend on the same things as `when`.

export const capitalize = (text) => text && text[0].toUpperCase() + text.slice(1);
// "bonusAction" to "Bonus action".
const words = (name) => capitalize(name.replace(/[A-Z]/g, (letter) => ` ${letter.toLowerCase()}`));
const options = (...values) => values.map((value) => ({ value, name: words(value) }));
const named = (names) => Object.entries(names).map(([value, name]) => ({ value, name }));

export const abilities = named({
  str: "Strength", dex: "Dexterity", con: "Constitution", int: "Intelligence", wis: "Wisdom", cha: "Charisma",
});
export const damageTypes = options(
  "acid", "bludgeoning", "cold", "fire", "force", "lightning", "necrotic", "piercing", "poison", "psychic", "radiant",
  "slashing", "thunder",
);
const statusConditions = options(
  "blinded", "charmed", "deafened", "exhaustion", "frightened", "grappled", "incapacitated", "invisible", "paralyzed",
  "petrified", "poisoned", "prone", "restrained", "stunned", "unconscious",
);
const ranges = options("melee", "ranged");
const weaponCategories = options("simple", "martial");
const armorCategories = options("light", "medium", "heavy", "shield");
const weaponProperties = [
  ...options("ammunition", "finesse", "heavy", "light", "loading", "reach", "thrown"),
  { value: "twoHanded", name: "Two-Handed" },
];
export const kinds = named({
  weapon: "Weapon", armor: "Armor", gear: "Gear or wondrous item", variant: "Magic weapon or armor", spell: "Spell",
  class: "Class", subclass: "Subclass", classFeature: "Class feature", race: "Race", subrace: "Subrace", racialTrait: "Racial trait",
  background: "Background", backgroundFeature: "Background feature", feat: "Feat",
  rule: "Rule",
});
// What the "New" menu offers.
export const templates = [
  { label: "Items", items: [
    { id: "weapon", kind: "weapon", name: "Weapon" }, { id: "armor", kind: "armor", name: "Armor or shield" }, { id: "gear", kind: "gear", name: "Gear or wondrous item" },
  ] },
  { label: "Classes", items: ["class", "subclass", "classFeature"] },
  { label: "Races", items: ["race", "subrace", "racialTrait"] },
  { label: "Backgrounds", items: ["background", "backgroundFeature"] },
  { label: "Other", items: ["feat", "spell", "rule"] },
].map(({ label, items }) => ({
  label, items: items.map((x) => (typeof x === "string" ? { id: x, kind: x, name: kinds.find((y) => y.value === x).name } : x)),
}));

// Whether an entry, as the content list has it, is like what a template makes.
export const isSimilar = (entry, { kind }) => entry.kind === kind || entry.itemKind === kind;

// What an entry has that others can refer to.
export function partsOf(entry) {
  const parts = { resources: [], effects: [], choices: [], scaling: (entry.scaling ?? []).filter((x) => x.id) };
  const visit = (value) => {
    if (!value || typeof value !== "object") return;
    if (value.id) parts[{ resource: "resources", effect: "effects", choice: "choices" }[value.type]]?.push(value);
    Object.values(value).forEach((child) => visit(child));
  };
  visit(entry.grants);
  return parts;
}

// `copiedFrom` lets it stand in for the original, such as a copy of Ki for
// features that spend Ki.
export const copyOf = (entry, id) => structuredClone({ ...entry, id, copiedFrom: [entry.id, ...(entry.copiedFrom ?? [])] });

// A weapon or armor with some of its own kind's magic, such as a Flame Tongue
// that's a longsword.
export function madeFrom(variant, base, id) {
  const { magicBonus, removedProperty, item } = variant.details;
  const details = structuredClone(base.details);
  // Ordinary gear has these on its own.
  const own = details.item ?? details;
  Object.assign(own, item, { weight: item.weight ?? own.weight });
  if (own.weight === undefined) delete own.weight;
  if (item.costInCopper === undefined) delete own.costInCopper;
  if (magicBonus !== undefined) details.magicBonus = magicBonus;
  if (removedProperty && details.properties) details.properties = details.properties.filter((x) => x !== removedProperty);
  if (details.kind === "weapon") details.baseWeapon ??= base.name;
  return { ...copyOf(variant, id), name: `${variant.name} (${base.name})`, details };
}

// What can go in an inventory.
export const itemKinds = ["weapon", "armor", "gear", "variant"];

// MARK: Types

const text = { is: "text" };
const markdown = { is: "markdown" };
// Which formulas can have dice is up to `FormulaUse` in ContentValidator.swift.
const formula = { is: "formula" };
const dice = { is: "formula", allowsDice: true };
const saveDC = { is: "formula", allowsSaveDC: true };
const integer = { is: "integer" };
const decimal = { is: "decimal" };
const money = { is: "money" };
const flag = { is: "flag" };
const partID = { is: "partID" };
const tags = { is: "picks", from: { source: "tags" } };
const proficiency = { is: "pick", from: { source: "proficiencies" } };
const proficiencies = { is: "picks", from: { source: "proficiencies" } };
const stat = { is: "pick", from: { source: "stats" } };
const roll = { is: "pick", from: { source: "rolls" } };
const select = (choices) => ({ is: "select", options: choices });
const checks = (choices) => ({ is: "checks", options: choices });
const entry = (...only) => ({ is: "pick", from: { source: "entries", kinds: only } });
const entries = (...only) => ({ is: "picks", from: { source: "entries", kinds: only } });
const part = (kind) => ({ is: "pick", from: { source: "parts", kind } });
const object = (...fields) => ({ is: "object", fields });
// `of` is a function so that types can contain themselves.
const list = (of, noun) => ({ is: "list", of, noun });
// An object whose fields depend on `key`. All cases can have the common fields.
const union = (key, cases, common = []) => ({ is: "union", key, cases, common });

const field = (key, label, type, rest = {}) => ({ key, label, type, ...rest });
const optional = (key, label, type, rest = {}) => field(key, label, type, { ...rest, optional: true });

const id = field("id", "ID", partID);
const name = field("name", "Name", text);

// Casting a spell uses a slot already.
const isNotSpell = ({ kind }) => kind !== "spell";

// What an action or spell can spend besides uses.
const spellSlot = (...fields) => optional("spellSlot", "Spends a spell slot", object(
  field("minimumLevel", "Lowest level", integer, { initial: 1 }), ...fields,
  field("isPactOnly", "Only Pact Magic slots", flag),
), { when: isNotSpell });

// MARK: Actions and choices

// Whether an action's costs let the player spend more. `value` is some of its
// damage or healing.
const canSpendMore = (entry, value) => {
  const visit = (x) => x && typeof x === "object" && (
    (x.type === "action" && (x.damage?.includes(value) || x.healing === value || x.regains?.includes(value)) && (x.spellSlot || x.costs?.some((cost) => cost.maximumAmount)))
    || Object.values(x).some((child) => visit(child)));
  return Boolean(visit(entry.grants));
};

const costs = list(() => object(
  field("resource", "Uses", part("resources")),
  field("amount", "Amount", formula, { initial: "1" }),
  optional("maximumAmount", "Up to", formula, { hint: "Leave empty to always use the amount" }),
), "cost");

const perExtra = (type) => optional("perExtra", ({ kind }) => (kind === "spell" ? "For each higher slot level" : "For each extra use or slot level"), type, {
  isLive: true,
  when: ({ kind, entry: root }, value) => kind === "spell" || canSpendMore(root, value),
});

const action = [
  id, name,
  field("activation", "Takes", select(named({
    action: "An action", bonusAction: "A bonus action", reaction: "A reaction", free: "Other", minutes: "Minutes or more",
  })), { initial: "action" }),
  field("costs", "Costs", costs, { when: isNotSpell }), spellSlot(optional("maximumCounted", "Highest level that adds more", integer)),
  optional("attack", "Attack roll", object(
    field("kind", "Kind", select(named({ weapon: "Weapon", spell: "Spell", unarmed: "Unarmed Strike" })), {
      initial: "weapon", rerenders: true,
    }),
    field("range", "Range", select(ranges), { initial: "melee", isUnused: (value) => value.kind === "unarmed" }),
    optional("ability", "Can also use", select(abilities), { when: (_, value) => value.kind === "weapon" }),
    optional("bonus", "Fixed bonus", formula, { hint: "Leave empty for the character's own" }),
    optional("count", "How many attacks", formula, { hint: "Leave empty for one" }),
  )),
  optional("save", "Saving throw", object(
    field("ability", "Ability", select(abilities), { initial: "dex" }),
    field("dc", "DC", saveDC, { hint: "Such as 15, spellDC, or 8 + prof + mod(str)" }),
    field("isHalfOnSuccess", "Half damage on a success", flag),
  )),
  field("damage", "Damage", list(() => object(
    field("amount", "Amount", dice),
    optional("type", "Type", select(damageTypes)),
    perExtra(dice),
  ), "damage")),
  optional("healing", "Healing", object(
    field("amount", "Amount", dice),
    perExtra(dice),
    field("isTemporary", "Temporary hit points instead", flag),
  )),
  optional("roll", "Other dice", dice, { hint: "Such as a Bardic Inspiration die" }),
  optional("effect", "Turns on", part("effects"), {}),
  field("regains", "Regains uses", list(() => object(
    field("resource", "Of", part("resources")), field("amount", "Amount", formula, { initial: "1" }), perExtra(formula),
  ), "resource"), { when: isNotSpell }),
  optional("regainsSlots", "Regains spell slots", object(
    field("maximumLevel", "Highest level", formula, { initial: "5" }),
    optional("totalLevels", "Levels in total", formula, { hint: "Such as half(classLevel). Leave empty for one slot" }),
    field("isPactOnly", "Only Pact Magic slots", flag),
  ), { when: isNotSpell }),
  field("consumesItem", "Uses up the item", flag, { when: ({ kind }) => itemKinds.includes(kind) }),
];

const schools = options(
  "abjuration", "conjuration", "divination", "enchantment", "evocation", "illusion", "necromancy", "transmutation",
);
const isSpellFilter = (value) => value.kind === "spell";
const choiceSource = union("type", {
  entries: {
    label: "Anything with a tag",
    fields: [
      field("kind", "Kind", select(kinds), { initial: "feat", rerenders: true }),
      field("tags", "Tagged with any of", tags, { hint: "Leave empty for all of them" }),
      optional("minimumSpellLevel", "Lowest spell level", formula, { when: (_, value) => isSpellFilter(value), hint: "Leave empty for any" }),
      optional("maximumSpellLevel", "Highest spell level", formula, { when: (_, value) => isSpellFilter(value), hint: "Leave empty for any" }),
      optional("castingCosts", "Can be cast without a spell slot", costs, { when: (_, value) => isSpellFilter(value) }),
      optional("castingLevel", "Cast at level", formula, { when: (_, value) => isSpellFilter(value) && value.castingCosts, hint: "Leave empty for the spell's own" }),
      field("schools", "Schools", checks(schools), { when: (_, value) => isSpellFilter(value), hint: "Leave empty for all" }),
      field("isRitualOnly", "Only as Rituals, like a spellbook", flag, { when: (_, value) => isSpellFilter(value) }),
      field("pickedFor", "Only what's picked for", { is: "picks", from: { source: "parts", kind: "choices" } }, { hint: "Leave empty for no limit" }),
    ],
  },
  proficiencies: { label: "Proficiencies", fields: [field("proficiencies", "Any of", proficiencies)] },
  expertise: { label: "Expertise in a proficiency they have", fields: [field("proficiencies", "Any of", proficiencies)] },
  spellcastingAbility: {
    label: "The ability for this entry's spells", fields: [field("abilities", "Any of", checks(abilities))],
  },
  abilityScores: {
    label: "Ability score increases",
    fields: [
      field("abilities", "Any of", checks(abilities)),
      field("maximumEach", "Most for each", integer, { initial: 2 }),
      field("maximumScore", "Up to a score of", integer, { initial: 20 }),
    ],
  },
  options: {
    label: "A list of options",
    fields: [field("options", "Options", list(() => option, "option"))],
  },
});

// MARK: Grants

const featureKinds = ["classFeature", "racialTrait", "backgroundFeature"];
// Levels only mean something here for these.
const levelKinds = ["class", "subclass", "race", "subrace", "feat", ...featureKinds];
export const hasLevels = ({ kind }) => levelKinds.includes(kind);
// Whether those are usually levels in a class.
export const usesClassLevels = ({ kind }) => ["class", "subclass", "classFeature"].includes(kind);

// Only where the class page puts them.
const classUse = optional("classUse", "Applies to", select(named({ first: "A character's first class", additional: "Multiclassing into it" })), { when: () => false });
const when = { is: "when", fields: ["level", "usesCharacterLevel", "conditions", "isSituational"] };
const common = [
  classUse, { key: "when", label: "When", type: when, when: ({ kind }, value) => hasLevels({ kind }) || canBeLimited(value) },
];
// The sheet checks these itself.
export const conditions = options("wearingArmor", "notWearingArmor", "notWearingHeavyArmor", "notUsingShield", "slowedByArmor");
// What can depend on more than the level.
export const canBeLimited = ({ type }) => ["modifier", "proficiency", "expertise", "resistance", "immunity", "conditionImmunity", "rollMode",
  "rollBonus", "rollMinimum", "spellBonus", "hitDamage", "unarmedStrike", "weaponAbility"].includes(type);

export const grant = union("type", {
  modifier: {
    label: "Change a number, such as Armor Class or an ability score",
    fields: [
      field("stat", "Number", stat),
      field("operation", "Change", select(named({ add: "Add or subtract", atLeast: "Raise to at least", set: "Set to" })), {
        initial: "add",
      }),
      field("amount", "Amount", formula),
      optional("maximum", "Up to", integer, {}),
      field("spellClasses", "Only for spells from", entries("class"), {
        when: (_, value) => ["spellAttack", "spellSaveDC"].includes(value.stat), hint: "Leave empty for all spells",
      }),
    ],
  },
  abilityIncrease: {
    label: "Ability score increase",
    fields: [
      id, field("amount", "Amount", integer, { initial: 1 }),
      optional("ability", "Usually goes to", select(abilities), { hint: "Leave empty if the player always picks" }),
    ],
  },
  spellList: {
    label: "Spells added to a class's list",
    fields: [
      field("tag", "List", { is: "pick", from: { source: "tags" } }, { hint: "Such as warlock-spell" }),
      field("spells", "Spells", entries("spell")),
    ],
  },
  proficiency: { label: "Proficiency", fields: [field("proficiency", "In", proficiency)] },
  expertise: { label: "Expertise", fields: [field("proficiency", "In", proficiency)] },
  resistance: { label: "Resistance", fields: [field("damageType", "To", select(damageTypes))] },
  immunity: { label: "Immunity to damage", fields: [field("damageType", "To", select(damageTypes))] },
  conditionImmunity: { label: "Immunity to a condition", fields: [field("condition", "To", select(statusConditions))] },
  rollMode: {
    label: "Advantage or disadvantage",
    fields: [
      field("mode", "Mode", select(options("advantage", "disadvantage")), { initial: "advantage" }),
      field("on", "On", roll),
      optional("ability", "Only attacks with", select(abilities)),
    ],
  },
  rollBonus: {
    label: "Extra dice on a d20 roll",
    fields: [
      field("on", "On", roll), field("amount", "Amount", dice, { hint: "Such as 1d4" }),
    ],
  },
  rollMinimum: {
    label: "Low d20 rolls count as more",
    fields: [
      field("on", "On", roll), field("minimum", "Lowest it can count as", integer, { initial: 10 }),
      field("needsProficiency", "Only with proficiency", flag),
    ],
  },
  spellBonus: {
    label: "Better spells, such as extra damage",
    fields: [
      field("spells", "Only these spells", entries("spell"), { hint: "Leave empty for any" }),
      optional("damage", "Extra damage", dice, { hint: "Such as mod(cha). Without this or a new range, the spells only link here" }),
      optional("range", "New range", text, { hint: "Such as 300 feet" }),
      field("isCantripOnly", "Only cantrips", flag),
      field("isClassOnly", "Only spells from the class that gives this", flag),
      field("schools", "Only from schools", checks(schools), { hint: "Leave empty for any" }),
      field("damageTypes", "Only for damage of type", checks(damageTypes), { hint: "Leave empty for any" }),
    ],
  },
  hitDamage: {
    label: "Extra damage on a hit",
    fields: [
      field("amount", "Amount", dice),
      optional("damageType", "Type", select(damageTypes), { hint: "Leave empty for the weapon's own" }),
      field("attacks", "Attacks", checks(named({ melee: "Melee weapons", ranged: "Ranged weapons", unarmed: "Unarmed Strikes" })), { initial: ["melee", "ranged"] }),
      optional("ability", "Only attacks with", select(abilities), { empty: "Any ability score" }),
    ],
  },
  unarmedStrike: {
    label: "Better Unarmed Strikes",
    fields: [
      field("damage", "Damage", dice, { hint: "Before the ability modifier" }),
      field("abilities", "Can also use", checks(abilities)),
    ],
  },
  weaponAbility: {
    label: "Better attacks with some weapons",
    fields: [
      field("weapons", "Weapons", list(() => object(
        optional("category", "Category", select(weaponCategories)),
        optional("range", "Range", select(ranges)),
        optional("property", "Property", select(weaponProperties)),
        field("excludedProperties", "Without any of", checks(weaponProperties)),
        optional("name", "Name", text, { hint: "Such as Shortsword, for that and magic ones" }),
      ), "kind of weapon"), { hint: "Leave empty for all weapons" }),
      field("abilities", "Can also use", checks(abilities)),
      optional("damage", "Can roll this for damage", dice, { hint: "Leave empty for the weapon's own" }),
    ],
  },
  resource: {
    label: "Limited uses, such as charges or points",
    fields: [
      id, name,
      field("maximum", "Maximum", formula, { initial: "1" }),
      field("recovery", "Regained", list(() => object(
        field("on", "On", select(named({
          shortRest: "A short rest", longRest: "A long rest", dawn: "Dawn", initiative: "Rolling initiative",
        })), { initial: "longRest" }),
        optional("amount", "Amount", dice, { hint: "Leave empty for all" }),
        optional("level", "From level", integer, { when: ({ kind }) => levelKinds.includes(kind) }),
      ), "way to regain them")),
      optional("pool", "Shared with other features", object(
        field("key", "Shared uses", { is: "pick", from: { source: "pools" } }, {
          hint: "Such as Superiority Dice. Anything that spends them can spend these",
        }),
        field("combining", "With several sources", select(named({ sum: "Add them up", highest: "Only the most counts" })), { initial: "sum" }),
      )),
    ],
  },
  action: { label: "Action, such as an attack or healing", fields: action },
  effect: {
    label: "Effect that can be on or off, such as Rage",
    fields: [id, name, field("grants", "While it's on", list(() => grant, "benefit")),
      field("isForOthers", "Only for other creatures", flag),
      field("outlastsRest", "Lasts through a long rest", flag),
    ],
  },
  spell: {
    label: "Cast a spell in its own way",
    fields: [
      id,
      field("spell", "Spell", entry("spell")),
      field("costs", "Costs", costs), spellSlot(),
      optional("ability", "Ability", select(abilities), {}),
      optional("castingLevel", "Cast at level", formula, { when: (_, value) => !value.spellSlot, hint: "Leave empty for the spell's own" }),
      optional("dc", "Save DC", formula, { hint: "Leave empty for the character's own" }),
      optional("attackBonus", "Attack bonus", formula, { hint: "Leave empty for the character's own" }),
    ],
  },
  infusion: {
    label: "Infusion: magic they can put in an item",
    fields: [field("items", "It becomes", entries(...itemKinds))],
  },
  entry: {
    label: "Feature, feat, or prepared spell",
    fields: [field("entry", "Entry", entry(...featureKinds, "feat", "spell"))],
  },
  prose: { label: "Anything else, in your own words", fields: [field("text", "What it does", text, { isWide: true })] },
  choice: {
    label: "Choice for the player",
    fields: [
      id, name,
      field("count", "How many", formula, { initial: "1" }),
      field("from", "Choose from", choiceSource, { initial: { type: "options" } }),
      field("isOptional", "They can pick fewer", flag),
    ],
  },
}, common);

// The grants to pick from, sorted by what they're for. `group` is one kind of
// proficiency.
const menu = [
  ["Numbers and rolls", "modifier", "rollMode", "rollBonus", "rollMinimum"],
  ["Proficiencies and languages",
    { type: "proficiency", group: "skill", label: "Skill proficiency" }, { type: "proficiency", group: "tool", label: "Tool proficiency" },
    { type: "proficiency", group: "language", label: "Language" },
    { type: "proficiency", group: "weapon", label: "Weapon proficiency" }, { type: "proficiency", group: "armor", label: "Armor proficiency" },
    { type: "proficiency", group: "savingThrow", label: "Saving throw proficiency" },
    { type: "choice", from: "proficiencies", label: "Player's choice of skills, tools, or languages" }, "expertise"],
  ["Things to do", "action", "resource", "effect", "infusion"],
  ["Spells", "spell", { type: "choice", from: "entries", kind: "spell", label: "Player's choice of spells" }, "spellList", "spellBonus"],
  ["Attacks", "hitDamage", "unarmedStrike", "weaponAbility"],
  ["Defenses", "resistance", "immunity", "conditionImmunity"],
  ["Features and choices",
    ...[...featureKinds, "feat"].map((x) => ({ type: "entry", kind: x, label: `${kinds.find((y) => y.value === x).name}…` })),
    { type: "entry", kind: "spell", label: "Prepared spell…" }, "choice", "abilityIncrease"],
  ["Anything else", "prose"],
];
const raceKinds = ["race", "subrace"];
grant.menu = ({ kind }) => menu.map(([label, ...items]) => ({
  label, items: items.map((x) => (typeof x === "string" ? { type: x, label: grant.cases[x].label } : x))
    .filter((x) => x.type !== "abilityIncrease" || raceKinds.includes(kind)),
}));

// What an item from the menu starts as.
export function blankGrant({ type, from, kind }) {
  const value = blankCase(grant, type);
  if (from) value.from = blankCase(choiceSource, from);
  if (from && kind) value.from.kind = kind;
  return value;
}

const option = object(id, name, field("grants", "What it gives", list(() => grant, "benefit")));

// MARK: Details

const itemFields = [
  optional("costInCopper", "Price in GP", money),
  optional("weight", "Weight in pounds", decimal),
  optional("rarity", "Rarity", select(options("common", "uncommon", "rare", "veryRare", "legendary", "artifact")), {
    hint: "Leave empty if it isn't magic",
  }),
  field("requiresAttunement", "Requires attunement", flag),
];
const item = field("item", "", { ...object(...itemFields), isPlain: true });
// `grants`, laid out by the level each is from.
const progression = { is: "progression", of: () => grant, noun: "benefit" };
const magicBonus = optional("magicBonus", "Magic bonus", integer);
const extraMagicBonus = optional("extraMagicBonus", "Extra magic bonus", formula);
const spellcasting = optional("spellcasting", "Spellcasting", object(
  field("ability", "Ability", select(abilities), { initial: "int" }),
  field("slots", "Spell slots", select(named({
    full: "Full, like a Wizard", half: "Half, like a Paladin", halfRoundedUp: "Half, from level 1, like an Artificer", third: "A third", pact: "Pact Magic, like a Warlock",
  })), { initial: "full" }),
  field("canCastRituals", "Can cast its spells as rituals", flag),
), { when: () => false });
const spellcastingSetup = field("setup", "", { is: "spellcastingSetup" }, { optional: true });
const equipmentOption = object(
  field("items", "Items", list(() => object(
    field("item", "Item", entry("weapon", "armor", "gear")),
    field("quantity", "Quantity", integer, { initial: 1 }),
  ), "item")),
  field("picks", "Items they pick", list(() => object(
    field("name", "Name", text, { hint: "Such as any simple weapon" }),
    field("quantity", "Quantity", integer, { initial: 1 }),
    field("from", "Any", { ...object(
      field("kind", "Kind", select(kinds.filter((x) => itemKinds.includes(x.value))), { initial: "weapon" }),
      field("tags", "Tagged with any of", tags, { hint: "Leave empty for all of them" }),
    ), isPlain: true }),
  ), "item")),
  optional("copper", "Money in GP", money),
  optional("note", "Anything else", text),
);
const startingEquipment = field("startingEquipment", "Starting equipment", list(() => object(
  field("options", "Options", list(() => equipmentOption, "option")),
), "line"));

const prerequisites = optional("prerequisites", "Prerequisites", object(
  field("abilities", "Ability score", checks(abilities), { hint: "Leave empty for any scores" }),
  optional("minimumScore", "At least", integer, { hint: "Leave empty for 13" }),
  field("proficiencies", "Proficiency in", proficiencies),
  field("entries", "Any of these", entries("race", "subrace", "class", "subclass", "feat", "spell", ...featureKinds)),
));

const details = {
  weapon: [
    field("category", "Category", select(weaponCategories), { initial: "simple" }),
    field("range", "Range", select(ranges), { initial: "melee" }),
    field("damage", "Damage", { ...object(
      field("amount", "Damage", dice, { hint: "Such as 1d8" }),
      field("type", "Damage type", select(damageTypes), { initial: "slashing" }),
    ), isPlain: true }),
    optional("versatileDamage", "Two-handed damage", dice, { hint: "If it's Versatile" }),
    field("properties", "Properties", checks(weaponProperties)),
    optional("distance", "Has a range in feet", object(
      field("normal", "Normal range", integer), field("long", "Long range", integer),
    )),
    optional("baseWeapon", "Kind of weapon", text, { hint: "Such as Longsword, for proficiency" }),
    magicBonus, item,
  ],
  armor: [
    field("category", "Category", select(armorCategories), { initial: "light" }),
    field("armorClass", "Armor Class", integer, { initial: 11 }),
    optional("strengthRequirement", "Strength requirement", integer),
    field("hasStealthDisadvantage", "Disadvantage on Stealth", flag),
    magicBonus, item,
  ],
  gear: itemFields,
  variant: [
    field("bases", "What it can be", { ...object(
      field("kind", "Made from", select(named({ weapon: "Any weapon", armor: "Any armor", gear: "Any other item" })), { initial: "weapon", rerenders: true }),
      optional("range", "Range", select(ranges), { when: (_, value) => value.kind === "weapon", hint: "Leave empty for both" }),
      optional("property", "Property", select(weaponProperties), { when: (_, value) => value.kind === "weapon", hint: "Leave empty for any" }),
      field("armorCategories", "Kinds of armor", checks(armorCategories), {
        when: (_, value) => value.kind === "armor", hint: "Leave empty for all",
      }),
      field("items", "Limit to specific items", entries("weapon", "armor", "gear"), {
        hint: "Leave empty for no limit",
      }),
    ), isPlain: true }),
    magicBonus, extraMagicBonus,
    optional("removedProperty", "Property it loses", select(weaponProperties), { when: (_, value) => value.bases?.kind === "weapon" }),
    item,
  ],
  spell: [
    field("level", "Level", integer, { initial: 1, hint: "0 for a cantrip" }),
    field("school", "School", select(schools), { initial: "evocation" }),
    field("castingTime", "Casting time", text, { initial: "Action" }),
    field("range", "Range", text, { initial: "60 feet" }),
    field("duration", "Duration", text, { initial: "Instantaneous", hint: "Such as Concentration, up to 1 minute" }),
    field("isVerbal", "Verbal", flag), field("isSomatic", "Somatic", flag),
    optional("material", "Material", text),
    field("isConcentration", "Concentration", flag), field("isRitual", "Ritual", flag),
  ],
  class: [
    field("hitDie", "Sides of its Hit Die", integer, { initial: 8 }),
    field("primaryAbilities", "Primary abilities", checks(abilities)),
    field("needsAllPrimaryAbilities", "Multiclassing needs all of them", flag),
    spellcastingSetup, spellcasting, startingEquipment,
  ],
  subclass: [field("class", "Subclass of", entry("class"), { rerendersForm: true }), spellcastingSetup, spellcasting],
  race: [
    field("sizes", "Sizes", checks(options("small", "medium")), { initial: ["medium"], hint: "With several, the player picks" }),
    field("speed", "Speed in feet", integer, { initial: 30 }),
  ],
  subrace: [field("race", "Race", entry("race"))],
  background: [startingEquipment],
  feat: [
    prerequisites,
    field("isRepeatable", "Can be taken more than once", flag),
  ],
  classFeature: [prerequisites], racialTrait: [], backgroundFeature: [],
  rule: [],
};

// The form for one kind of entry.
export function entryType(kind) {
  const isByLevel = kind === "class" || kind === "subclass";
  return object(
    name,
    field("text", "Description", markdown),
    field("details", "", { ...object(...details[kind]), isPlain: true }),
    field("tags", "Tags", tags, { initial: kind === "feat" ? ["general-feat"] : [] }),
    field("grants", isByLevel ? "Features by level" : "Benefits", isByLevel ? progression : list(() => grant, "benefit")),
    optional("minimumLevel", "Minimum level", integer, { when: () => [...featureKinds, "feat"].includes(kind) }),
    field("replaces", "Replaces", entries(...featureKinds), {
      when: () => [...featureKinds, "feat"].includes(kind), hint: "Characters with this don't get these",
    }),
    field("scaling", "Other numbers that grow with level", list(() => object(
      id, name, field("values", "By level", { is: "levels" }),
      field("usesCharacterLevel", "By the character's level", flag, { when: (context) => usesClassLevels(context) }),
    ), "number"), { isCollapsed: true, isUnused: (value) => value.scaling.every((x) => isUsed(value, x.id)) }),
  );
}

// The form for a character's own grants.
export const adjustmentsType = object(field("grants", "Adjustments", list(() => grant, "benefit")));

// MARK: Values

// `scale(rage-damage)`, or `scale(srd:feature/martial-arts#die)`.
export const anyScale = /scale\(\s*([^)\s]+)\s*\)/g;
const hasDice = (formula) => /\dd\d/.test(formula);

// What can go in a formula, for its help. Numbers that grow with level can only
// have what's the same for everyone at that level.
export function formulaParts({ allowsDice, allowsSaveDC, isGrowing }, { kind, entry }) {
  const scaling = (entry?.scaling ?? []).filter((x) => x.id && (allowsDice || !Object.values(x.values).some(hasDice)));
  return [
    { meaning: allowsDice ? "A number or dice" : "A number", parts: allowsDice ? ["2", "1d6"] : ["2"] },
    { meaning: "Proficiency Bonus", parts: ["prof"] },
    !isGrowing && { meaning: "An ability modifier", parts: abilities.map((x) => `mod(${x.value})`) },
    { meaning: "The character's level", parts: ["level"] },
    usesClassLevels({ kind }) && { meaning: "Their level in the class", parts: ["classLevel"] },
    !isGrowing && { meaning: "The ability modifier for this entry's spells", parts: ["spellMod"] },
    allowsSaveDC && { meaning: "Their spell save DC", parts: ["spellDC"] },
    !isGrowing && { meaning: "A speed", parts: ["speed", "speed(fly)", "speed(swim)", "speed(climb)", "speed(burrow)"] },
    !isGrowing && { meaning: "How many items they're attuned to", parts: ["attunedItems"] },
    ...(isGrowing ? [] : scaling.map((x) => ({ meaning: x.name, parts: [`scale(${x.id})`] }))),
    { meaning: "Half, rounded down", parts: ["half(level)"] },
    { meaning: "The highest of several", parts: [isGrowing ? "max(1, half(level))" : "max(1, mod(cha))"] },
  ].filter(Boolean);
}

// Adds a part to the end of a formula.
export function addPart(formula, part) {
  const text = formula.trim();
  return !text ? part : /[+\-*(,]$/.test(text) ? `${text} ${part}` : `${text} + ${part}`;
}

export const scaleIDs = (formula) => [...new Set([...formula.matchAll(anyScale)].map((x) => x[1]))];

// Whether an entry's own formulas use one of its numbers that grow, at least
// this many times.
export const isUsed = ({ scaling, ...entry }, id, times = 1) => JSON.stringify(entry).split(`scale(${id})`).length > times;

// Drops numbers that grow with level but never got a value, if what they were
// for is gone. The form doesn't show them, so nobody could fix them.
export function dropUnfinished(entry) {
  const { scaling = [] } = entry;
  const kept = scaling.filter((x) => Object.keys(x.values).length || isUsed(entry, x.id));
  scaling.splice(0, Infinity, ...kept);
}

// What a new field starts as.
export function blank(type) {
  switch (type.is) {
    case "object": return blankFields(type.fields);
    case "list": case "progression": case "picks": case "checks": return [];
    case "levels": return {};
    case "flag": return false;
    case "partID": return "";
    default: return undefined;
  }
}

function blankFields(fields) {
  const value = {};
  for (const { key, type, initial, optional: isOptional } of fields) {
    if (type.is === "when") continue;
    const start = initial?.type && type.is === "union" ? blankCase(type, initial.type)
      : structuredClone(initial) ?? (isOptional ? undefined : blank(type));
    if (start !== undefined) value[key] = start;
  }
  return value;
}

export function blankCase(type, name) {
  return { [type.key]: name, ...blankFields(type.cases[name].fields) };
}

export function blankEntry(kind, entryID, template) {
  const { details: detailFields, ...rest } = blank(entryType(kind));
  const merge = (value, changes) => Object.entries(changes ?? {}).reduce((result, [key, x]) => ({
    ...result, [key]: typeof x === "object" ? merge(result[key], x) : x,
  }), { ...value });
  return { id: entryID, name: "", text: "", ...rest, details: { kind, ...merge(detailFields, template?.details) } };
}

// Gives every part that has no ID yet one made from its name. IDs never change
// after that, since formulas and other entries can refer to them.
export function assignIDs(entry, { onlyNamed = false } = {}) {
  const parts = [];
  const visit = (value) => {
    if (!value || typeof value !== "object") return;
    if (!Array.isArray(value) && value !== entry && typeof value.id === "string") parts.push(value);
    Object.values(value).forEach((child) => visit(child));
  };
  visit(entry);
  const used = new Set(parts.map((x) => x.id));
  for (const x of parts) {
    if (x.id || (onlyNamed && !x.name)) continue;
    const base = (x.name ?? "").normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "part";
    let candidate = base;
    for (let n = 2; used.has(candidate); n++) candidate = `${base}-${n}`;
    used.add(candidate);
    x.id = candidate;
  }
}

// MARK: Issues

// The labels of the fields along a path, or undefined if the type doesn't have
// it. A path doesn't say what type a grant has, so this uses the first that fits.
function labelsAlong([key, ...rest], type, kind) {
  if (key === undefined) return [];
  if (/^\d+$/.test(key)) return type?.is === "levels" ? [] : type?.of && labelsAlong(rest, type.of(), kind);
  if (type?.is === "union") {
    if (key === type.key) return ["Type"];
    for (const fields of [type.common, ...Object.values(type.cases).map((x) => x.fields)]) {
      const labels = labelsAlong([key, ...rest], { fields }, kind);
      if (labels) return labels;
    }
    return undefined;
  }
  const found = type?.fields?.find((x) => x.key === key);
  const inner = found && labelsAlong(rest, found.type, kind);
  return inner && [typeof found.label === "function" ? found.label({ kind }, {}) : found.label, ...inner];
}

// The form's name for a field, with what it's part of: "Damage amount".
function fieldName(keys, kind) {
  const type = kinds.some((x) => x.value === kind) ? entryType(kind) : adjustmentsType;
  // Benefits say which one they are instead.
  const known = labelsAlong(keys, type, kind)?.slice(keys[0] === "grants" && keys.length > 2 ? 1 : 0).filter(Boolean);
  const [last, parent] = known?.length ? known.reverse() : [words(keys.findLast((x) => !/^\d+$/.test(x)) ?? "")];
  if (!parent || last.toLowerCase().startsWith(parent.toLowerCase())) return last;
  // Leaves "DC" alone.
  return `${parent} ${/^.[A-Z]/.test(last) ? last : last[0].toLowerCase() + last.slice(1)}`;
}

// What's wrong with a field, such as "Damage amount is missing". `kind` is the
// entry's, if the issue doesn't say.
export function fieldIssue({ path, message, entry }, kind = entry?.kind) {
  if (path === "schemaVersion" && message === "missing") return "It isn't a Fireball file";
  const keys = path.replace(/^entries\[\d+\]/, "").match(/[^.[\]]+/g) ?? [];
  if (message === "unknown field") return `Fireball doesn't have a field called “${keys.at(-1)}”`;
  // About all of an entry or benefit.
  if (!keys.length || (keys[0] === "grants" && keys.length === 2)) return capitalize(message);
  const name = fieldName(keys, kind);
  if (message === "missing") return `${name} is missing`;
  return /^(must|can't|only works|matches|comes from)\b/.test(message) ? `${name} ${message}` : `${name}: ${message}`;
}

// The same, with where it is: "Longsword, benefit 3: Amount is missing".
export function issueText(issue, kind) {
  const [, entry, rest] = issue.path.match(/^(?:entries\[(\d+)\]\.?)?(.*)$/);
  const grant = rest.match(/^grants\[(\d+)\]/)?.[1];
  const where = [
    entry !== undefined && (issue.entry?.name?.trim() || `Entry ${Number(entry) + 1}`), grant !== undefined && `benefit ${Number(grant) + 1}`,
  ].filter(Boolean).join(", ");
  return where ? `${capitalize(where)}: ${fieldIssue(issue, kind)}` : fieldIssue(issue, kind);
}

// The first several.
export function issueTexts(issues, most = 5) {
  const left = issues.length - most;
  return [...issues.slice(0, most).map((x) => issueText(x)), ...(left > 0 ? [`${left} more`] : [])];
}

// MARK: Titles

// A line that describes a grant or another list item. `names` looks up what
// IDs are called.
export function title(value, type, names, numbers = (x) => x) {
  const join = (...parts) => parts.filter((x) => x !== undefined && x !== "" && x !== false).join(" ");
  const summary = () => {
    switch (value.type) {
      case "modifier": {
        const sign = /^[-−]/.test(value.amount ?? "") ? "" : "+";
        const change = { atLeast: "at least", set: "set to" }[value.operation] ?? sign;
        const classes = value.spellClasses?.map((x) => names(x)).join(" and ");
        return value.stat && join(`${names(value.stat)} ${change}${change.length > 1 ? " " : ""}${numbers(value.amount) ?? ""}`, classes && `(${classes} spells)`);
      }
      case "abilityIncrease": return value.id && `+${value.amount} ${value.ability ? abilities.find((x) => x.value === value.ability).name : "to any ability"}`;
      case "spellList": return value.tag && `${value.spells?.length ?? 0} more ${value.tag}s`;
      case "proficiency": return value.proficiency && `Proficiency: ${names(value.proficiency)}`;
      case "expertise": return value.proficiency && `Expertise: ${names(value.proficiency)}`;
      case "resistance": return value.damageType && `Resistance to ${value.damageType}`;
      case "immunity": return value.damageType && `Immunity to ${value.damageType}`;
      case "prose": return value.text;
      case "conditionImmunity": return value.condition && `Immunity to ${value.condition}`;
      case "rollMode": return value.on && join(capitalize(value.mode), "on", names(value.on));
      case "rollBonus": return value.on && join(`+${numbers(value.amount) ?? ""}`, "on", names(value.on));
      case "rollMinimum": return value.on && join(names(value.on), "rolls count as at least", value.minimum);
      case "spellBonus": {
        const which = value.spells?.length ? value.spells.map((x) => names(x)).join(", ") : value.isCantripOnly ? "Cantrips" : "Spells";
        const what = [value.damage && `+${numbers(value.damage)} damage`, value.range].filter(Boolean).join(", ");
        return what ? `${which}: ${what}` : value.spells?.length > 0 && `Linked from ${which}`;
      }
      case "hitDamage": return value.amount && join("Hits deal", numbers(value.amount), "extra", value.damageType, "damage");
      case "unarmedStrike": return value.damage && `Unarmed Strikes deal ${numbers(value.damage)}`;
      case "infusion": return value.items?.length && `Infusion: ${value.items.map((x) => names(x)).join(", ")}`;
      case "spell": return value.spell && `Cast ${names(value.spell)}`;
      case "entry": return value.entry && names(value.entry);
      case "resource": case "action": case "effect": case "choice": return value.name && `${capitalize(value.type)}: ${value.name}`;
      default: return value.name;
    }
  };
  const label = type.is === "union" ? type.cases[value[type.key]].label : "New";
  const limits = [...conditions.filter((x) => value.conditions?.includes(x.value)).map((x) => x.name.toLowerCase()), value.isSituational && "see description"].filter(Boolean);
  return join(value.level && `Level ${value.level}:`, summary() || label, type.is === "union" && limits.length > 0 && `(${limits.join(", ")})`,
    value.classUse && (value.classUse === "first" ? "(first class)" : "(multiclassing)"));
}
