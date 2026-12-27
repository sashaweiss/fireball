// What classes usually have, for the class and subclass forms to start from.
import { h, showDialog } from "./dom.js";
import { abilities } from "./schema.js";

const allAbilities = abilities.map((x) => x.value);

export const improvementLevels = [4, 8, 12, 16, 19];
// For classes that have no subclasses to go by.
export const usualSubclassLevels = [3, 6, 10, 14];

export const improvement = (level) => ({
  type: "choice", id: `improvement-${level}`, name: `Ability Score Improvement (level ${level})`, count: "1", isOptional: false, level,
  from: { type: "options", options: [
    { id: `improvement-${level}-scores`, name: "Increase ability scores", grants: [{
      type: "choice", id: `improvement-${level}-increases`, name: "Ability Scores", count: "2", isOptional: false,
      from: { type: "abilityScores", abilities: allAbilities, maximumEach: 2, maximumScore: 20 },
    }] },
    { id: `improvement-${level}-feat`, name: "Take a feat", grants: [{
      type: "choice", id: `improvement-${level}-which`, name: "Feat", count: "1", isOptional: false, from: { type: "entries", kind: "feat", tags: ["general-feat"] },
    }] },
  ] },
});

export const subclassChoice = (level) => ({
  type: "choice", id: "subclass", name: "Subclass", count: "1", isOptional: false, level, from: { type: "entries", kind: "subclass", tags: [] },
});

// The level at which a class's grants have the player pick a subclass.
export const subclassLevel = (grants) => {
  const choice = grants.find((x) => x.type === "choice" && x.from?.kind === "subclass");
  return choice && (choice.level ?? 1);
};

// MARK: Spellcasting

const spellLevels = (...starts) => Object.fromEntries(starts.map((start, index) => [start, String(index + 1)]));

// Each way that spell slots grow, and what usually goes with it.
export const progressions = {
  full: {
    name: "Every level, like a Wizard", start: 1, spellLevels: spellLevels(1, 3, 5, 7, 9, 11, 13, 15, 17), cantrips: { 1: "3", 4: "4", 10: "5" },
    known: { 1: "2", 2: "3", 3: "4", 4: "5", 5: "6", 6: "7", 7: "8", 8: "9", 9: "10", 10: "11", 11: "12", 13: "13", 15: "14", 17: "15" }, prepared: "classLevel",
  },
  half: {
    name: "At half speed from level 2, like a Paladin", start: 2, spellLevels: spellLevels(2, 5, 9, 13, 17), cantrips: { 2: "2", 10: "3", 14: "4" },
    known: { 2: "2", 3: "3", 5: "4", 7: "5", 9: "6", 11: "7", 13: "8", 15: "9", 17: "10", 19: "11" }, prepared: "half(classLevel)",
  },
  halfRoundedUp: {
    name: "At half speed from level 1, like an Artificer", start: 1, spellLevels: spellLevels(1, 5, 9, 13, 17), cantrips: { 1: "2", 10: "3", 14: "4" },
    known: { 1: "2", 3: "3", 5: "4", 7: "5", 9: "6", 11: "7", 13: "8", 15: "9", 17: "10", 19: "11" }, prepared: "half(classLevel)",
  },
  third: {
    name: "At a third of the speed, like an Eldritch Knight", start: 3, spellLevels: spellLevels(3, 7, 13, 19), cantrips: { 3: "2", 10: "3" },
    known: { 3: "3", 4: "4", 7: "5", 8: "6", 10: "7", 11: "8", 13: "9", 14: "10", 16: "11", 19: "12", 20: "13" }, prepared: "half(classLevel)",
  },
  pact: {
    name: "A few that come back on a short rest, like a Warlock", start: 1, spellLevels: spellLevels(1, 3, 5, 7, 9), cantrips: { 1: "2", 4: "3", 10: "4" },
    known: { 1: "2", 2: "3", 3: "4", 4: "5", 5: "6", 6: "7", 7: "8", 8: "9", 9: "10", 11: "11", 13: "12", 15: "13", 17: "14", 19: "15" }, prepared: "classLevel",
  },
};

export const learningStyles = {
  prepared: "Prepares any from the list each day, like a Cleric",
  known: "Knows a few, and always has them ready, like a Sorcerer",
  spellbook: "Prepares from a spellbook, like a Wizard",
};

// A feature with the choices that a way of casting needs.
export function spellcastingFeature({ id, slots, ability, style, tag, hasCantrips }) {
  const progression = progressions[slots];
  const spells = (choiceID, name, count, rest) => ({
    type: "choice", id: choiceID, name, count, isOptional: false, from: {
      type: "entries", kind: "spell", tags: [tag], minimumSpellLevel: "1", maximumSpellLevel: "scale(slot-level)", ...rest,
    },
  });
  const prepared = `max(1, ${progression.prepared} + mod(${ability}))`;
  const choices = {
    prepared: () => [spells("prepared", "Prepared Spells", prepared)],
    known: () => [spells("known", "Spells Known", "scale(spells-known)")],
    spellbook: () => [
      spells("spellbook", "Spellbook", "2 * classLevel + 4", { isRitualOnly: true }),
      { ...spells("copied", "Spells copied into the spellbook", "50", { isRitualOnly: true }), isOptional: true },
      spells("prepared", "Prepared Spells", prepared, { pickedFor: ["spellbook", "copied"] }),
    ],
  }[style]();
  const cantrips = {
    type: "choice", id: "cantrips", name: "Cantrips", count: "scale(cantrips-known)", isOptional: false,
    from: { type: "entries", kind: "spell", tags: [tag], maximumSpellLevel: "0" },
  };
  return {
    id, name: "Spellcasting", text: "", details: { kind: "feature" }, tags: [], isFullyAutomated: true,
    grants: hasCantrips ? [cantrips, ...choices] : choices,
    scaling: [
      { id: "slot-level", name: "Highest spell level", values: progression.spellLevels },
      ...(hasCantrips ? [{ id: "cantrips-known", name: "Cantrips Known", values: progression.cantrips }] : []),
      ...(style === "known" ? [{ id: "spells-known", name: "Spells Known", values: progression.known }] : []),
    ],
  };
}

// Asks how a class casts spells, and calls `onDone` with the answers.
export function askForSpellcasting({ kind, tags, newTag, current }, onDone) {
  const select = (label, options, value) => {
    const element = h("select", {}, options.map(([key, name]) => h("option", { value: key, selected: key === value }, name)));
    return { element, field: h("label", { class: "field" }, label, element) };
  };
  showDialog("Set up spellcasting", (close) => {
    const ability = select("Ability", abilities.map((x) => [x.value, x.name]), current?.ability ?? "int");
    const slots = select("Spell slots grow", Object.entries(progressions).map(([key, x]) => [key, x.name]), current?.slots ?? (kind === "subclass" ? "third" : "full"));
    const style = select("Learning spells", Object.entries(learningStyles), "prepared");
    const list = select("Spells come from", [
      ...tags.map((x) => [x, `The ${x.replace(/-spell$/, "").replace(/-/g, " ")} list`]), [newTag, "A new list of its own"],
    ], tags.includes("wizard-spell") ? "wizard-spell" : newTag);
    const listHint = h("p", { class: "muted small", hidden: true }, "To put spells in it, edit each one, and under Who can learn it, use Other to add ", h("code", {}, newTag), ".");
    list.element.addEventListener("change", () => { listHint.hidden = list.element.value !== newTag; });
    listHint.hidden = list.element.value !== newTag;
    const cantrips = h("input", { type: "checkbox", checked: true });
    const rituals = h("input", { type: "checkbox", checked: current?.canCastRituals });
    return h("form", {
      onsubmit: (event) => {
        event.preventDefault();
        close();
        onDone({
          ability: ability.element.value, slots: slots.element.value, style: style.element.value, tag: list.element.value,
          hasCantrips: cantrips.checked, canCastRituals: rituals.checked,
        });
      },
    },
    [ability, slots, style, list].map((x) => x.field), listHint,
    h("p", {}, h("label", {}, cantrips, "Learns cantrips")), h("p", {}, h("label", {}, rituals, "Can cast its spells as rituals")),
    h("p", { class: "muted small" }, "This adds a Spellcasting feature with the usual numbers, which you can change."),
    h("button", { type: "submit", class: "primary" }, "Add spellcasting"));
  });
}

// Moves a subclass's grants from the levels where one class's subclasses give
// features to another's, in order. Returns the changes, such as `[7, 6]`.
export function moveLevels(grants, from, to) {
  const moved = new Map();
  for (const grant of grants) {
    if (grant.level === undefined) continue;
    const index = from.indexOf(grant.level);
    // Those that don't go by the class, such as when spells come, stay.
    const level = (index < 0 ? undefined : to[index]) ?? Math.max(grant.level, index < 0 ? to[0] : to.at(-1));
    if (level !== grant.level) moved.set(grant.level, level);
    grant.level = level;
  }
  return [...moved].sort((a, b) => a[0] - b[0]);
}
