// Describes the content format, for `form.js` to build forms from. Each field
// has a `key` in the JSON, a `label`, and a type. A field is hidden if `when`
// says so, unless it already has a value. False and empty lists don't count.
// `isUnused` hides it even then. `isLive` checks `when` after every change.
// `isCollapsed` puts it away while it's empty. A label or hint can depend on
// the same things as `when`.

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
  class: "Class", subclass: "Subclass", feature: "Feature", feat: "Feat", race: "Race", subrace: "Subrace", background: "Background",
  rule: "Rule",
});
// What the "New" menu offers. Some start with fields filled in.
export const templates = [
  { label: "Items", items: [
    { id: "wondrous", kind: "gear", name: "Wondrous item", details: { rarity: "uncommon" }, hint: "A magic item that isn't a weapon or armor, such as a cloak, ring, or potion." },
    { id: "magic-weapon", kind: "variant", name: "Magic weapon", details: { bases: { kind: "weapon" }, item: { rarity: "uncommon" } },
      hint: "It can be any weapon that fits below. The player picks which when they add it to their inventory." },
    { id: "magic-armor", kind: "variant", name: "Magic armor or shield", details: { bases: { kind: "armor" }, item: { rarity: "uncommon" } },
      hint: "It can be any armor that fits below. The player picks which when they add it to their inventory." },
    { id: "weapon", kind: "weapon", name: "New kind of weapon", hint: "With its own damage and properties. For a magic version of a weapon that already exists, make a magic weapon instead." },
    { id: "armor", kind: "armor", name: "New kind of armor", hint: "With its own Armor Class. For a magic version of armor that already exists, make magic armor instead." },
    { id: "gear", kind: "gear", name: "Gear", hint: "Ordinary equipment, such as rope or a tool." },
  ] },
  { label: "Character options", items: [
    { id: "class", kind: "class", name: "Class", hint: "It starts with the usual levels for a subclass and ability score improvements. Change whatever you like." }, "subclass", "race", "subrace", "background", "feat", "feature"] },
  { label: "Other", items: ["spell", "rule"] },
].map(({ label, items }) => ({
  label, items: items.map((x) => (typeof x === "string" ? { id: x, kind: x, name: kinds.find((y) => y.value === x).name } : x)),
}));

// Whether an entry, as the content list has it, is like what a template makes.
export function isSimilar(entry, { id, kind }) {
  switch (id) {
    case "wondrous": return entry.itemKind === "gear" && entry.isMagic;
    case "magic-weapon": return entry.itemKind === "weapon" && entry.isMagic;
    case "magic-armor": return entry.itemKind === "armor" && entry.isMagic;
    case "weapon": case "armor": case "gear": return entry.kind === id && !entry.isMagic;
    default: return entry.kind === kind;
  }
}

// Every grant of an entry in an entry, including those in effects and options.
export function entryGrants(entry) {
  const found = [];
  const visit = (value) => {
    if (!value || typeof value !== "object") return;
    if (value.type === "entry" && value.entry) found.push(value);
    Object.values(value).forEach((child) => visit(child));
  };
  visit(entry.grants);
  return found;
}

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

// The effect with all of an entry's benefits, if they only count some of the
// time.
export function wholeEffect({ grants }) {
  const [effect] = grants;
  return grants.length === 1 && effect.type === "effect" && effect.outlastsRest && !effect.isForOthers && !effect.level ? effect : undefined;
}

// `copiedFrom` lets it stand in for the original, such as a copy of Ki for
// features that spend Ki.
export const copyOf = (entry, id) => structuredClone({ ...entry, id, copiedFrom: [entry.id, ...(entry.copiedFrom ?? [])] });

const itemKinds = ["weapon", "armor", "gear", "variant"];

// MARK: Types

const text = { is: "text" };
const markdown = { is: "markdown" };
const formula = { is: "formula" };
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
const formulaHint = "Such as 2, 1d6, or prof + mod(str)";

// A limit in the player's own words.
const onlyWhen = (example, result) => optional("note", "Reminder: only when", text, {
  hint: `The situation in a few words, such as “${example}”. The sheet can't check it: ${result}. Leave empty if it always applies`,
});
const reminder = "it shows this as a reminder, and the player decides when it fits";
const separate = "it rolls this separately, and the player decides when it fits";

// MARK: Actions and choices

// Whether an action's costs let the player spend more. `value` is some of its
// damage or healing.
const canSpendMore = (entry, value) => {
  const visit = (x) => x && typeof x === "object" && (
    (x.type === "action" && (x.damage?.includes(value) || x.healing === value) && x.costs?.some((cost) => cost.maximumAmount))
    || Object.values(x).some((child) => visit(child)));
  return Boolean(visit(entry.grants));
};

const costs = list(() => object(
  field("resource", "Uses", part("resources")),
  field("amount", "Amount", formula, { initial: "1" }),
  optional("maximumAmount", "Up to", formula, { hint: "If the player decides how much to spend. Damage and healing can then grow with it" }),
), "cost");

const perExtra = optional("perExtra", ({ kind }) => (kind === "spell" ? "For each higher slot level" : "For each extra use spent"), formula, {
  isLive: true,
  when: ({ kind, entry: root }, value) => kind === "spell" || canSpendMore(root, value),
  hint: ({ kind }) => (kind === "spell"
    ? "Added for each level above the spell's own, such as 1d6 for Fireball. Cantrips don't use slots: use “Grows with level” instead"
    : "Added for each use after the first, such as 1d6 if every charge adds a die"),
});

const attackHints = {
  weapon: "Strength for melee or Dexterity for ranged, with proficiency",
  spell: "The spellcasting ability, with proficiency",
  unarmed: "The character's own bonus for Unarmed Strikes. Write all the damage below, such as 1 + mod(str). To use a Monk's Martial Arts die, choose “Grows with level”, then “Use another number”",
};

const action = [
  id, name,
  field("activation", "Takes", select(named({
    action: "An action", bonusAction: "A bonus action", reaction: "A reaction", free: "No action", minutes: "Minutes or more",
  })), { initial: "action" }),
  field("costs", "Costs", costs),
  optional("attack", "Attack roll", object(
    field("kind", "Kind", select(named({ weapon: "Weapon", spell: "Spell", unarmed: "Unarmed Strike" })), {
      initial: "weapon", rerenders: true, hint: (_, value) => attackHints[value.kind],
    }),
    field("range", "Range", select(ranges), { initial: "melee", isUnused: (value) => value.kind === "unarmed" }),
    optional("ability", "Can also use", select(abilities), { when: (_, value) => value.kind === "weapon", hint: "Instead of Strength or Dexterity, if it's higher" }),
    optional("bonus", "Fixed bonus", formula, { hint: "Instead of the character's own" }),
    optional("count", "How many attacks", formula, { hint: "Leave empty for one" }),
  )),
  optional("save", "Saving throw", object(
    field("ability", "Ability", select(abilities), { initial: "dex" }),
    field("dc", "DC", formula, { hint: "Such as 15, spellDC, or 8 + prof + mod(str)" }),
    field("isHalfOnSuccess", "Half damage on a success", flag),
  )),
  field("damage", "Damage", list(() => object(
    field("amount", "Amount", formula),
    optional("type", "Type", select(damageTypes)),
    perExtra,
  ), "damage")),
  optional("healing", "Healing", object(
    field("amount", "Amount", formula),
    perExtra,
    field("isTemporary", "Temporary hit points instead", flag),
  )),
  optional("roll", "Other dice", formula, { hint: "Such as a Bardic Inspiration die" }),
  optional("effect", "Turns on", part("effects"), { hint: "An effect from this entry or another. Its benefits only count while it's on" }),
  field("consumesItem", "Uses up the item", flag, { when: ({ kind }) => itemKinds.includes(kind) }),
];

const schools = options(
  "abjuration", "conjuration", "divination", "enchantment", "evocation", "illusion", "necromancy", "transmutation",
);
const isSpellFilter = (value) => value.kind === "spell";
const choiceSource = union("type", {
  entries: {
    label: "Features, feats, spells, or other entries",
    fields: [
      field("kind", "Kind", select(kinds), { initial: "feat", rerenders: true }),
      field("tags", "Tagged with any of", tags, { hint: "Such as wizard-spell for the Wizard's spells. Leave empty for all of them" }),
      optional("minimumSpellLevel", "Lowest spell level", formula, { when: (_, value) => isSpellFilter(value) }),
      optional("maximumSpellLevel", "Highest spell level", formula, { when: (_, value) => isSpellFilter(value) }),
      optional("castingCosts", "Can be cast without a spell slot", costs, {
        when: (_, value) => isSpellFilter(value), hint: "For these costs, or freely if there are none",
      }),
      field("schools", "Schools", checks(schools), { when: (_, value) => isSpellFilter(value), hint: "Leave empty for all" }),
      field("isRitualOnly", "Only as Rituals, like a spellbook", flag, { when: (_, value) => isSpellFilter(value) }),
      field("pickedFor", "Only what's picked for", { is: "picks", from: { source: "parts", kind: "choices" } }, {
        hint: "Other choices in this entry, such as a spellbook. Leave empty for no limit",
      }),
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

// Levels only mean something here for these.
export const levelKinds = ["class", "subclass", "race", "subrace", "feature", "feat"];
// Whether those are usually levels in a class. A feature in a feat's or race's
// form goes by the character's level, like what it's in.
export const usesClassLevels = ({ kind, isInCharacterLevels }) => ["class", "subclass", "feature"].includes(kind) && !isInCharacterLevels;
const common = [
  optional("level", "From level", integer, {
    when: ({ kind }) => levelKinds.includes(kind),
    hint: (context) => (usesClassLevels(context) ? "It does nothing before this level in the class it comes from, or the character's level if no class gives it"
      : "It does nothing before the character has this level"),
  }),
  field("usesCharacterLevel", "That's always the character's level", flag, {
    isLive: true, when: (context, value) => usesClassLevels(context) && value.level !== undefined,
  }),
  optional("classUse", "Applies to", select(named({ first: "A character's first class", additional: "Multiclassing into it" })), {
    when: ({ kind }) => kind === "class", hint: "Leave empty for both",
  }),
];

const conditions = field("conditions", "Only while", checks(
  options("wearingArmor", "notWearingArmor", "notWearingHeavyArmor", "notUsingShield", "slowedByArmor"),
), { hint: "The sheet checks these itself. Leave empty if it always applies" });

export const grant = union("type", {
  modifier: {
    label: "Change a number, such as Armor Class or an ability score",
    fields: [
      field("stat", "Number", stat),
      field("operation", "Change", select(named({ add: "Add or subtract", atLeast: "Raise to at least", set: "Set to" })), {
        initial: "add", hint: "Setting it ignores any other changes. If several set it, the highest counts",
      }),
      field("amount", "Amount", formula, { hint: `${formulaHint}. Subtract with a minus, such as -2` }),
      optional("maximum", "Up to", integer, { hint: "Adding stops at this total" }),
      conditions,
    ],
  },
  abilityIncrease: {
    label: "Ability score increase",
    fields: [
      id, field("amount", "Amount", integer, { initial: 1 }),
      optional("ability", "Usually goes to", select(abilities), { hint: "The player can move it. Leave empty if they always pick" }),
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
      onlyWhen("against being frightened", reminder),
    ],
  },
  rollBonus: {
    label: "Extra dice on a d20 roll",
    fields: [
      field("on", "On", roll), field("amount", "Amount", formula, { hint: "Such as 1d4" }),
      onlyWhen("against spells", reminder),
    ],
  },
  rollMinimum: {
    label: "Low d20 rolls count as more",
    fields: [
      field("on", "On", roll), field("minimum", "Lowest it can count as", integer, { initial: 10 }),
      field("needsProficiency", "Only with proficiency", flag), onlyWhen("to tell if someone is lying", reminder),
    ],
  },
  spellBonus: {
    label: "Better spells, such as extra damage",
    fields: [
      field("spells", "Only these spells", entries("spell"), { hint: "Leave empty for any" }),
      optional("damage", "Extra damage", formula, { hint: "Such as mod(cha). It goes on each damage roll" }),
      optional("range", "New range", text, { hint: "Such as 300 feet" }),
      optional("note", "Note", text, {
        hint: "With extra damage, when it applies, such as “to one damage roll”, and it's rolled separately. Without, anything else the spell does",
      }),
      field("isCantripOnly", "Only cantrips", flag),
      field("isClassOnly", "Only spells from the class that gives this", flag),
      field("schools", "Only from schools", checks(schools), { hint: "Leave empty for any" }),
      field("damageTypes", "Only for damage of type", checks(damageTypes), { hint: "Leave empty for any" }),
    ],
  },
  hitDamage: {
    label: "Extra damage on a hit",
    fields: [
      field("amount", "Amount", formula, { hint: formulaHint }),
      optional("damageType", "Type", select(damageTypes), { hint: "Leave empty for the weapon's own" }),
      optional("range", "Only for", select(ranges)),
      optional("ability", "Only attacks with", select(abilities)),
      field("includesUnarmed", "Unarmed Strikes too", flag),
      onlyWhen("once per turn", separate),
    ],
  },
  unarmedStrike: {
    label: "Better Unarmed Strikes",
    fields: [
      field("damage", "Damage", formula, { hint: "Before the ability modifier" }),
      field("abilities", "Can also use", checks(abilities)),
      conditions,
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
      optional("damage", "Can roll this for damage", formula),
      conditions,
    ],
  },
  resource: {
    label: "Limited uses, such as charges or points",
    fields: [
      id, name,
      field("maximum", "Maximum", formula, { hint: formulaHint, initial: "1" }),
      field("recovery", "Regained", list(() => object(
        field("on", "On", select(named({
          shortRest: "A short rest", longRest: "A long rest", dawn: "Dawn", initiative: "Rolling initiative",
        })), { initial: "longRest" }),
        optional("amount", "Amount", formula, { hint: "Leave empty for all" }),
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
    label: "Effect: benefits that can be on or off, such as Rage",
    fields: [id, name, field("grants", "While it's on", list(() => grant, "benefit"), {
      hint: "These only count while the player has it on, such as +2 damage while raging. To add to an effect that already exists, edit the entry it's from",
    }),
      field("isForOthers", "Only for other creatures", flag, {
        hint: "Such as Bane. Using it doesn't affect the character, but they can add it if someone else uses it on them",
      }),
      field("outlastsRest", "Lasts through a long rest", flag),
    ],
  },
  spell: {
    label: "Cast a spell without a spell slot",
    fields: [
      id,
      field("spell", "Spell", entry("spell")),
      field("costs", "Costs", costs, { hint: "Free if there are none" }),
      optional("ability", "Ability", select(abilities), { hint: "Leave empty for this entry's usual one" }),
      optional("castingLevel", "Cast at level", formula, { hint: "Leave empty for the spell's own" }),
      optional("dc", "Save DC", formula, { hint: "For items with their own" }),
      optional("attackBonus", "Attack bonus", formula, { hint: "For items with their own" }),
    ],
  },
  infusion: {
    label: "Infusion: magic they can put in an item",
    fields: [field("items", "It becomes", entries(...itemKinds), {
      hint: "Make the magic item first, then choose it here. With several, the player picks one each time. "
        + "To let a class infuse items at all, also add to the number “Items you can have infused at once”",
    })],
  },
  entry: {
    label: "Something that already exists: a feature, feat, or prepared spell",
    fields: [field("entry", "Entry", entry("feature", "feat", "spell"))],
  },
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
  ["Features and choices", "choice", "entry", "abilityIncrease"],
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
  if (kind) value.from.kind = kind;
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
const benefits = { is: "benefits", of: () => grant, noun: "benefit" };
const magicBonus = optional("magicBonus", "Magic bonus", integer);
const extraMagicBonus = optional("extraMagicBonus", "Extra magic bonus", formula, {
  hint: "Added to the magic bonus, for one that grows. Choose “Grows with level” to set it",
});
const spellcasting = optional("spellcasting", "Spellcasting", object(
  field("ability", "Ability", select(abilities), { initial: "int" }),
  field("slots", "Spell slots", select(named({
    full: "Full, like a Wizard", half: "Half, like a Paladin", halfRoundedUp: "Half, from level 1, like an Artificer", third: "A third", pact: "Pact Magic, like a Warlock",
  })), { initial: "full" }),
  field("canCastRituals", "Can cast its spells as rituals", flag),
));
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
  field("options", "Options", list(() => equipmentOption, "option"), { hint: "The player picks one, if there are several" }),
), "line"), { hint: "They get every line" });

const details = {
  weapon: [
    field("category", "Category", select(weaponCategories), { initial: "simple" }),
    field("range", "Range", select(ranges), { initial: "melee" }),
    field("damage", "Damage", { ...object(
      field("amount", "Damage", formula, { hint: "Such as 1d8, without the ability modifier" }),
      field("type", "Damage type", select(damageTypes), { initial: "slashing" }),
    ), isPlain: true }),
    optional("versatileDamage", "Two-handed damage", formula, { hint: "For Versatile weapons" }),
    field("properties", "Properties", checks(weaponProperties)),
    optional("distance", "Has a range in feet", object(
      field("normal", "Normal range", integer), field("long", "Long range", integer),
    )),
    optional("baseWeapon", "Kind of weapon", text, { hint: "Such as Longsword, for proficiency. Leave empty if that's its name" }),
    magicBonus, item,
  ],
  armor: [
    field("category", "Category", select(armorCategories), { initial: "light" }),
    field("armorClass", "Armor Class", integer, { initial: 11, hint: "Before Dexterity, or a shield's bonus" }),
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
        hint: "Such as Longsword and Greatsword, for a magic sword. If empty, it can be anything that fits the choices above",
      }),
    ), isPlain: true }),
    magicBonus, extraMagicBonus,
    optional("removedProperty", "Property it loses", select(weaponProperties), { when: (_, value) => value.bases?.kind === "weapon", hint: "Such as Loading" }),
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
    optional("prerequisites", "Prerequisites", object(
      field("abilities", "Ability score", checks(abilities), { hint: "One of these has to be high enough. Leave empty for any scores" }),
      field("minimumScore", "At least", integer, { initial: 13 }),
      field("proficiencies", "Proficiency in", proficiencies),
      field("entries", "Any of these", entries("race", "subrace", "class", "subclass", "feat", "feature"), { hint: "Such as a race, or an earlier feat" }),
      field("needsSpellcasting", "Can cast at least one spell", flag),
    ), { hint: "Anyone can still take it, but the sheet shows a warning if something's missing" }),
    field("isRepeatable", "Can be taken more than once", flag),
  ],
  feature: [],
  rule: [],
};

// What `grants` is called, by kind of entry.
const usual = ["What it changes on the sheet", "Each thing the sheet should work out or offer, such as a proficiency, limited uses, or an action. The description alone doesn't change any numbers"];
const equipped = ["What it does for whoever has it", "This applies while it's equipped, and attuned if it needs that"];
const grantLabels = {
  class: ["Features by level", "Add what the class gives at each level. Features you write here are saved along with it"],
  subclass: ["Features by level", "These are the levels at which its class's other subclasses give something. You can use others too"],
  spell: ["What casting it does", "Such as an attack roll, a saving throw, damage, or an effect that can be turned on"],
  weapon: equipped, armor: equipped, gear: equipped, variant: equipped,
};
// `usual` picks tags to show as checkboxes, from all those that entries have.
const tagPicks = (kind, usualTags = () => []) => ({ is: "picks", from: { source: "tags", kinds: [kind] }, usual: usualTags });
const spellLists = (all) => all.filter((x) => x.endsWith("-spell")).sort()
  .map((x) => ({ value: x, name: capitalize(x.replace(/-spell$/, "").replace(/-/g, " ")) }));
const otherTagHints = {
  feature: "Only for one that players pick from a list, such as a fighting style (fighter-fighting-style) or an Eldritch Invocation (eldritch-invocation)",
  weapon: "Such as martial-weapon, if starting equipment that offers any martial weapon should include it",
  gear: "Such as musical-instrument, if starting equipment that offers any instrument should include it",
};

// Tags put an entry in lists that choices offer, so what to ask depends on
// what there are lists of.
function tagsField(kind) {
  switch (kind) {
    case "spell":
      return field("tags", "Who can learn it", tagPicks(kind, spellLists), {
        hint: "Players can only pick it from these lists. Use Other for one that isn't here, such as a new class's own",
      });
    case "feat":
      return field("tags", "Who can take it", tagPicks(kind, () => [{ value: "general-feat", name: "Anyone who gets to pick a feat" }]), {
        initial: ["general-feat"], hint: "Without this, players can't pick it when they level up",
      });
    default:
      return field("tags", "Lists that offer it", tagPicks(kind), {
        isCollapsed: true, when: ({ isInside }) => !isInside, hint: otherTagHints[kind] ?? "Most don't need this. It's for choices that only offer entries with a certain tag",
      });
  }
}
const isTaggedFirst = (kind) => kind === "spell" || kind === "feat";
// Spells only turn things on.
const limitsHint = (kind) => (kind === "spell" || canBeSometimes(kind) ? "" : ". For one that only counts some of the time, such as while raging, "
  + "add an effect and put the benefit inside it");
const canBeSometimes = (kind) => kind === "feature" || kind === "feat";
const hasLevels = (kind) => kind === "class" || kind === "subclass";

// The form for one kind of entry.
export function entryType(kind) {
  const [grantsLabel, grantsHint] = grantLabels[kind] ?? usual;
  return object(
    name,
    field("text", "Description", markdown),
    field("details", "", { ...object(...details[kind]), isPlain: true }),
    ...(isTaggedFirst(kind) ? [tagsField(kind)] : []),
    field("grants", grantsLabel, hasLevels(kind) ? progression : canBeSometimes(kind) ? benefits : list(() => grant, "benefit"), { hint: grantsHint + limitsHint(kind) }),
    field("isFullyAutomated", "The sheet handles everything in the description", flag, {
      initial: true, hint: "If not, it reminds the player to apply the rest",
    }),
    optional("minimumLevel", "Minimum level", integer, { hint: "Choices don't offer it before this", when: ({ isInside }) => ["feature", "feat"].includes(kind) && !isInside }),
    field("scaling", "Other numbers that grow with level", list(() => object(
      id, name, field("values", "By level", { is: "levels" }, {
        hint: (context) => usesClassLevels(context)
          ? "The level in the class that gives this, or the character's level if no class does" : "The character's level",
      }),
      field("usesCharacterLevel", "That's always the character's level", flag, { when: (context) => usesClassLevels(context) }),
    ), "number"), {
      isCollapsed: true, isUnused: (value) => value.scaling.every((x) => isUsed(value, x.id)),
      hint: "Nothing above uses these, but other features might",
    }),
    ...(isTaggedFirst(kind) ? [] : [tagsField(kind)]),
  );
}

// The form for a character's own grants.
export const adjustmentsType = object(field("grants", "Adjustments", list(() => grant, "benefit")));

// MARK: Values

// `scale(rage-damage)`, or `scale(srd:feature/martial-arts#die)`.
export const anyScale = /scale\(\s*([^)\s]+)\s*\)/g;
export const scaleIDs = (formula) => [...new Set([...formula.matchAll(anyScale)].map((x) => x[1]))];

// Whether an entry's own formulas use one of its numbers that grow, at least
// this many times.
export const isUsed = ({ scaling, ...entry }, id, times = 1) => JSON.stringify(entry).split(`scale(${id})`).length > times;

// What a new field starts as.
export function blank(type) {
  switch (type.is) {
    case "object": return blankFields(type.fields);
    case "list": case "benefits": case "progression": case "picks": case "checks": return [];
    case "levels": return {};
    case "flag": return false;
    case "partID": return "";
    default: return undefined;
  }
}

function blankFields(fields) {
  const value = {};
  for (const { key, type, initial, optional: isOptional } of fields) {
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

// MARK: Titles

// A line that describes a grant or another list item. `names` looks up what
// IDs are called.
export function title(value, type, names, numbers = (x) => x) {
  const join = (...parts) => parts.filter((x) => x !== undefined && x !== "").join(" ");
  const summary = () => {
    switch (value.type) {
      case "modifier": {
        const sign = /^[-−]/.test(value.amount ?? "") ? "" : "+";
        const change = { atLeast: "at least", set: "set to" }[value.operation] ?? sign;
        return value.stat && `${names(value.stat)} ${change}${change.length > 1 ? " " : ""}${numbers(value.amount) ?? ""}`;
      }
      case "abilityIncrease": return value.id && `+${value.amount} ${value.ability ? abilities.find((x) => x.value === value.ability).name : "to any ability"}`;
      case "spellList": return value.tag && `${value.spells?.length ?? 0} more ${value.tag}s`;
      case "proficiency": return value.proficiency && `Proficiency: ${names(value.proficiency)}`;
      case "expertise": return value.proficiency && `Expertise: ${names(value.proficiency)}`;
      case "resistance": return value.damageType && `Resistance to ${value.damageType}`;
      case "immunity": return value.damageType && `Immunity to ${value.damageType}`;
      case "conditionImmunity": return value.condition && `Immunity to ${value.condition}`;
      case "rollMode": return value.on && join(capitalize(value.mode), "on", names(value.on), value.note && `(${value.note})`);
      case "rollBonus": return value.on && join(`+${numbers(value.amount) ?? ""}`, "on", names(value.on), value.note && `(${value.note})`);
      case "rollMinimum": return value.on && join(names(value.on), "rolls count as at least", value.minimum, value.note && `(${value.note})`);
      case "spellBonus": {
        const which = value.spells?.length ? value.spells.map((x) => names(x)).join(", ") : value.isCantripOnly ? "Cantrips" : "Spells";
        const what = [value.damage && `+${numbers(value.damage)} damage`, value.range, value.note].filter(Boolean).join(", ");
        return what && `${which}: ${what}`;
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
  return join(value.level && `Level ${value.level}:`, summary() || label,
    value.classUse && (value.classUse === "first" ? "(first class)" : "(multiclassing)"));
}
