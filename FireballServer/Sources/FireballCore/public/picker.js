// Finds things to pick: entries, their parts, and names from the rules.
import { get } from "./api.js";
import { h, showDialog } from "./dom.js";
import { capitalize, kinds } from "./schema.js";

const limit = 100;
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
      for (const part of [...entry.resources, ...entry.effects]) {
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

  // Every effect, with conditions first.
  effects() {
    const list = (entries) => entries.flatMap((entry) => entry.effects.map((x) => ({
      value: `${entry.id}#${x.id}`, name: x.name, note: entry.kind === "rule" ? "Condition" : describe(entry) + (entry.name === x.name ? "" : `: ${entry.name}`),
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
          .map((x) => ({ value: x.id, name: x.name, note: describe(x) }));
      case "parts":
        return [
          ...parts[from.kind].map((x) => ({ value: x.id, name: x.name || "Unnamed", note: "This entry" })),
          ...this.entries.flatMap((entry) => (entry[from.kind] ?? []).map((x) => ({
            value: `${entry.id}#${x.id}`, name: x.name, note: entry.name,
          }))),
        ];
      case "tags":
        return [...new Set(this.entries.flatMap((x) => x.tags))].sort().map((x) => ({ value: x, name: x }));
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

// Asks for one of `choices()`, and calls `onPick` with it. With `onPickAll`, the
// player can also take everything that's shown. `group` only shows one kind of
// proficiency.
export function pick(title, { from, choices, group: only, onPick, onPickAll }) {
  let group = only ?? "";
  showDialog(title, (close) => {
    const search = h("input", { type: "search", "aria-label": "Search", placeholder: "Search", autocomplete: "off" });
    const results = h("ul", { class: "results" });
    const count = h("p", { class: "muted small grow", role: "status" });
    const all = h("button", { type: "button", onclick: () => { close(); onPickAll(matches); } });
    const adding = h("div", { class: "row new-choices" });
    let shown = [];
    let matches = [];
    const choose = (choice) => { close(); onPick(choice); };
    const render = () => {
      const text = search.value.trim();
      matches = find(choices.filter((x) => !group || x.value.startsWith(`${group}.`)), text);
      const isListed = matches.some((x) => x.name.toLowerCase() === text.toLowerCase());
      const created = text && !isListed ? creatable(from, group) : [];
      shown = [...matches.slice(0, limit), ...created.map(({ noun, make }) => ({ value: make(text), name: text, note: `New ${noun}` })).filter((x) => x.value)];
      results.replaceChildren(...shown.map((choice) => h("li", {},
        h("button", { type: "button", onclick: () => choose(choice) },
          h("span", { class: "grow" }, choice.name), choice.note && h("span", { class: "muted small" }, choice.note)))));
      count.textContent = matches.length > limit ? `${matches.length - limit} more. Search to narrow them down.`
        : shown.length ? "" : "Nothing found.";
      all.hidden = !onPickAll || !(group || text) || matches.length < 2;
      all.textContent = `Add all ${matches.length}`;
    };
    const renderAdding = () => adding.replaceChildren(...creatable(from, group).map(({ noun, make }) => h("button", {
      type: "button", onclick: () => {
        const input = h("input", { type: "text", "aria-label": `Name of the new ${noun}`, placeholder: `Name of the new ${noun}`, autocomplete: "off" });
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
    search.addEventListener("input", render);
    search.addEventListener("keydown", (event) => {
      if (event.key === "Enter" && search.value.trim() && shown.length) choose(shown[0]);
    });
    render();
    renderAdding();
    return [search, groups, results, h("div", { class: "row" }, count, all), adding];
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
  entry.spellLevel === undefined ? kindName(entry.kind) : spellLevel(entry.spellLevel), ...entry.sources, !entry.id.startsWith("srd:") && entry.pack, entry.isEdited && "edited",
].filter(Boolean).join(", ");

export const kindName = (kind) => kindNames.get(kind) ?? capitalize(kind);
