// Finds things to pick: entries, their parts, and names from the rules.
import { get } from "./api.js";
import { h, showDialog } from "./dom.js";
import { openEntry, openText } from "./entry.js";
import { capitalize, kinds } from "./schema.js";

const usualLimit = 200;
const kindNames = new Map(kinds.map((x) => [x.value, x.name]));

// What there is to pick from, and what it's called.
export class Catalog {
  static async load() {
    const catalog = new Catalog();
    await catalog.refresh();
    return catalog;
  }

  // Finds entries made since, such as in another tab.
  async refresh() {
    const [content, vocabulary] = await Promise.all([get("content"), get("vocabulary")]);
    this.entries = content.entries;
    this.problems = content.problems;
    this.vocabulary = vocabulary;
    this.entryIDs = new Set(this.entries.map((x) => x.id));
    this.names = new Map(this.entries.map((x) => [x.id, x.name]));
    for (const list of Object.values(vocabulary)) {
      for (const { value, name } of list) this.names.set(value, name);
    }
    for (const entry of this.entries) {
      for (const part of [...entry.resources, ...entry.effects, ...entry.scaling]) {
        this.names.set(`${entry.id}#${part.id}`, `${part.name} (${entry.name})`);
      }
    }
  }

  // Entries that aren't saved yet, by ID.
  drafts = new Map();

  isEntry(id) {
    return this.entryIDs.has(id);
  }

  name(id) {
    return this.drafts.get(id)?.name ?? this.names.get(id) ?? id.replace(/^(tool|language)\./, "");
  }

  // The name of the part that one in a copy stands in for, if others can refer
  // to it.
  originalPart(id, copiedFrom = []) {
    const originals = copiedFrom.map((x) => this.entries.find((y) => y.id === x)).filter(Boolean);
    return originals.flatMap((x) => [...x.resources, ...x.effects, ...x.scaling]).find((x) => x.id === id)?.name;
  }

  // Every effect, with conditions first.
  effects() {
    const list = (entries) => entries.flatMap((entry) => entry.effects.map((x) => ({
      value: `${entry.id}#${x.id}`, name: x.name, about: entry.id, note: entry.kind === "rule" ? "Condition" : describe(entry) + (entry.name === x.name ? "" : `: ${entry.name}`),
    }))).sort((a, b) => a.name.localeCompare(b.name));
    return [...list(this.entries.filter((x) => x.kind === "rule")), ...list(this.entries.filter((x) => x.kind !== "rule"))];
  }

  // The choices for a type's `from`. `parts` are those of the entry in a form.
  choices(from, parts = { resources: [], effects: [], choices: [] }) {
    switch (from.source) {
      case "entries":
        return this.entries
          .filter((x) => from.kinds.includes(x.kind) && (!from.tags?.length || from.tags.some((tag) => x.tags.includes(tag))))
          .sort((a, b) => a.name.localeCompare(b.name))
          .map((x) => ({ value: x.id, name: x.name, note: describe(x), about: x.id, spellLevel: x.spellLevel }));
      case "parts":
        return [
          ...parts[from.kind].map((x) => ({ value: x.id, name: x.name || "Unnamed", note: "This entry" })),
          ...this.entries.flatMap((entry) => (entry[from.kind] ?? []).map((x) => ({
            value: `${entry.id}#${x.id}`, name: x.name, note: entry.name, about: entry.id,
          }))),
        ];
      case "tags":
        return [...new Set(this.entries.filter((x) => from.kinds?.includes(x.kind) ?? true).flatMap((x) => x.tags))].sort().map((x) => ({ value: x, name: x }));
      default:
        return this.vocabulary[from.source];
    }
  }
}

const slug = (text) => text.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
const newLanguage = { noun: "language", make: (name) => `language.${name}` };
const newTool = { noun: "tool", make: (name) => `tool.${name}` };

// What can be made up on the spot, by where the choices are from.
function creatable(from, group) {
  switch (from?.source) {
    case "tags": return [{ noun: "tag", make: (name) => slug(name) }];
    case "pools": return [{ noun: "shared uses", make: (name) => slug(name) }];
    case "languages": return [newLanguage];
    case "proficiencies": return { language: [newLanguage], tool: [newTool] }[group] ?? (group ? [] : [newTool, newLanguage]);
    default: return [];
  }
}

const proficiencyGroups = [
  ["", "All"], ["skill", "Skills"], ["tool", "Tools"], ["language", "Languages"], ["weapon", "Weapons"], ["armor", "Armor"], ["savingThrow", "Saving throws"],
];

// Spells by level, and otherwise in the same order. Missing ones go last.
export const byLevel = (choices) => [...choices].sort((a, b) => (a.spellLevel ?? 10) - (b.spellLevel ?? 10));

// Under a heading for those that share the start of their name, such as
// "Replicate: ", after the others.
export function bySection(choices) {
  const names = choices.map((x) => x.name.match(/^(.+?): /)?.[1]);
  const sections = choices.map((x, index) => ({ ...x, section: names.filter((y) => y === names[index]).length > 1 ? names[index] : undefined }));
  if (sections.every((x) => x.section === sections[0]?.section)) return choices;
  return [...sections].sort((a, b) => (a.section ?? "").localeCompare(b.section ?? ""));
}

// How the player last sorted spells.
let isSortedByLevel = true;

// Asks for one of `choices()`, and calls `onPick` with it. With `onPickMany`,
// asks for any number up to `most` instead, starting with those in `picked`.
// `group` only shows one kind of proficiency. Choices can have a `note`, what
// the character has it `from` already, an entry they're `about` or `text`, and a
// `spellLevel` or `section`. They should be in order by name. `first` is
// something to do instead of picking, `last` is one or more after the choices,
// given the search text, and
// `hint` is about the choices. `tags` are what the choices have, and
// `isBrowsing` only shows them.
export function pick(title, { from, choices, group: only, onPick, onPickMany, picked = [], most = Infinity, first, last, hint, tags = from?.tags, isBrowsing = false }) {
  let group = only ?? "";
  // What was picked before goes first, to be easy to find.
  const known = new Map(choices.map((x) => [x.value, x]));
  const selected = new Map(picked.map((x) => [x, known.get(x) ?? { value: x, name: x }]));
  const old = new Set(picked);
  const oldFirst = (list) => [...list.filter((x) => old.has(x.value)), ...list.filter((x) => !old.has(x.value))];
  let all = oldFirst(choices);
  const canSort = new Set(choices.map((x) => x.spellLevel).filter((x) => x !== undefined)).size > 1
    && choices.every((x) => x.spellLevel !== undefined || !x.about);
  const hasSections = !canSort && choices.some((x) => x.section);
  // The highest levels would be cut off, and they're often what's wanted.
  const limit = canSort ? Infinity : usualLimit;
  const sorted = () => (canSort && isSortedByLevel ? oldFirst(byLevel(all)) : all);
  const heading = (x) => (old.has(x.value) ? "Already picked" : hasSections ? x.section ?? "Main" : x.spellLevel === undefined ? "Other" : x.spellLevel ? `Level ${x.spellLevel}` : "Cantrips");
  showDialog(title, (close) => {
    const search = h("input", { type: "search", "aria-label": "Search", placeholder: "Search" });
    const results = h("ul", { class: "results" });
    const count = h("p", { class: "muted small grow", role: "status" });
    const selectAll = h("button", { type: "button", onclick: () => {
      for (const x of matches) selected.set(x.value, x);
      render();
    } });
    const done = onPickMany && h("button", { type: "button", class: "primary", onclick: () => { close(); onPickMany([...selected.values()]); } }, "Done");
    const adding = h("div", { class: "row new-choices" });
    let shown = [];
    let matches = [];
    const choose = (choice) => {
      if (isBrowsing) return openEntry(choice.about);
      if (!onPickMany) {
        close();
        onPick(choice);
        return undefined;
      }
      if (!all.some((x) => x.value === choice.value)) all = [choice, ...all];
      if (!selected.delete(choice.value) && selected.size < most) selected.set(choice.value, choice);
      const { scrollTop } = results;
      const focused = results.contains(document.activeElement) && choice.value;
      render();
      results.scrollTop = scrollTop;
      if (focused) results.querySelector(`[value="${CSS.escape(focused)}"]`)?.focus({ preventScroll: true });
      return undefined;
    };
    const row = (choice) => {
      const isPicked = selected.has(choice.value);
      return h("li", {},
        h("button", {
          type: "button", class: "result", value: choice.value, onclick: () => choose(choice), disabled: onPickMany && !isPicked && selected.size >= most,
          ...(onPickMany && { role: "checkbox", "aria-checked": String(isPicked) }),
        },
        onPickMany && h("span", { class: "tick", "aria-hidden": "true" }, isPicked ? "✓" : ""),
        h("span", { class: "grow" }, choice.name, choice.from && h("span", { class: "have small" }, `You have it from ${choice.from}`)),
        choice.note && h("span", { class: "muted small" }, choice.note)),
        !isBrowsing && (choice.about || choice.text) && h("button", {
          type: "button", class: "plain info", "aria-label": `About ${choice.name}`,
          onclick: () => (choice.about ? openEntry(choice.about) : openText(choice.name, choice.text)),
        }, "ⓘ"));
    };
    const render = () => {
      const text = search.value.trim();
      matches = find(sorted().filter((x) => !group || x.value.startsWith(`${group}.`)), text);
      const isListed = matches.some((x) => x.name.toLowerCase() === text.toLowerCase());
      const created = text && !isListed ? creatable(from, group) : [];
      shown = [...matches.slice(0, limit), ...created.map(({ noun, make }) => ({ value: make(text), name: text, note: `New ${noun}` })).filter((x) => x.value)];
      // The best matches go first in a search, whatever their level.
      const hasHeadings = (hasSections || (canSort && isSortedByLevel)) && !text;
      results.replaceChildren(...shown.flatMap((x, index) => [
        hasHeadings && (index === 0 || heading(x) !== heading(shown[index - 1])) && h("li", {}, h("h3", {}, heading(x))), row(x),
      ]).filter(Boolean));
      count.textContent = [
        onPickMany && (most === Infinity ? `${selected.size} picked` : `${selected.size} of ${most} picked`),
        matches.length > limit ? `${matches.length - limit} more. Search to narrow them down.` : !shown.length && "Nothing found.",
      ].filter(Boolean).join(" · ");
      selectAll.hidden = !onPickMany || most !== Infinity || !(group || text) || matches.length < 2;
      selectAll.textContent = `Select all ${matches.length}`;
    };
    const renderAdding = () => adding.replaceChildren(...creatable(from, group).map(({ noun, make }) => h("button", {
      type: "button", onclick: () => {
        const input = h("input", { type: "text", "aria-label": `Name of the new ${noun}`, placeholder: `Name of the new ${noun}` });
        const add = () => {
          const name = input.value.trim();
          if (name && make(name)) choose({ value: make(name), name });
          else input.focus();
        };
        input.addEventListener("keydown", (event) => { if (event.key === "Enter") add(); });
        adding.replaceChildren(input, h("button", { type: "button", class: "primary", onclick: add }, "Add"));
        input.focus();
      },
    }, `New ${noun}…`)));
    const groups = from?.source === "proficiencies" && only === undefined && h("div", { class: "row groups", role: "group", "aria-label": "Kind" },
      proficiencyGroups.map(([value, name]) => h("button", {
        type: "button", value, "aria-pressed": String(value === group), onclick: () => {
          group = value;
          for (const button of groups.children) button.setAttribute("aria-pressed", String(button.value === group));
          render();
          renderAdding();
        },
      }, name)));
    const sorting = canSort && h("div", { class: "row groups", role: "group", "aria-label": "Sort spells" },
      h("span", { class: "muted small", "aria-hidden": "true" }, "Sort"),
      [[true, "By level"], [false, "A to Z"]].map(([value, name]) => h("button", {
        type: "button", "aria-pressed": String(value === isSortedByLevel), onclick: (event) => {
          isSortedByLevel = value;
          for (const button of sorting.querySelectorAll("button")) button.setAttribute("aria-pressed", String(button === event.currentTarget));
          render();
          results.scrollTop = 0;
        },
      }, name)));
    search.addEventListener("input", render);
    search.addEventListener("keydown", (event) => {
      if (event.key !== "Enter" || !search.value.trim() || !shown.length) return;
      event.preventDefault();
      choose(shown[0]);
      search.select();
    });
    render();
    renderAdding();
    return [
      first && h("p", {}, h("button", { type: "button", class: "primary", onclick: () => { close(); first.run(); } }, first.name)),
      hint && h("p", {}, hint), tags?.length > 0 && h("p", { class: "muted small" }, `Tags: ${tags.join(", ")}`), search, groups, sorting, results, adding,
      last && h("div", { class: "row new-choices" }, [last].flat().map((x) => h("button", { type: "button", onclick: () => { close(); x.run(search.value.trim()); } }, x.name))),
      h("div", { class: "row" }, count, selectAll, done),
    ];
  });
}

// Matches every word, with names that start with the search first.
export function find(choices, search) {
  const terms = search.toLowerCase().split(/\s+/).filter(Boolean);
  if (!terms.length) return choices;
  const matches = choices.filter((x) => {
    const text = `${x.name} ${x.note ?? ""}`.toLowerCase();
    return terms.every((term) => text.includes(term));
  });
  const startsWith = (x) => x.name.toLowerCase().startsWith(search.toLowerCase());
  return [...matches.filter(startsWith), ...matches.filter((x) => !startsWith(x))];
}

const spellLevel = (level) => (level ? `Level ${level} spell` : "Cantrip");

// What tells an entry from others with the same name.
export const describe = (entry) => [
  entry.spellLevel === undefined ? kindName(entry.kind) : spellLevel(entry.spellLevel), entry.minimumLevel && `level ${entry.minimumLevel}+`, ...new Set(entry.sources.map((x) => x.name)), !entry.id.startsWith("srd:") && entry.pack, replaces(entry),
].filter(Boolean).join(", ");

// Several can have the same name, such as each domain's Divine Strike.
export const replaces = (entry) => entry.replaces.length > 0 && `replaces ${[...new Set(entry.replaces.map((x) => x.name))].join(" and ")}`;

export const kindName = (kind) => kindNames.get(kind) ?? capitalize(kind);
