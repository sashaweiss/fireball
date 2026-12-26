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

  isEntry(id) {
    return this.entryIDs.has(id);
  }

  name(id) {
    return this.names.get(id) ?? id.replace(/^(tool|language)\./, "");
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

// Things that aren't listed but can be picked anyway, by typing them.
function custom(from, search) {
  if (!search || !from) return [];
  switch (from.source) {
    case "tags": return [{ value: search.toLowerCase().replace(/\s+/g, "-"), name: search, note: "New tag" }];
    case "proficiencies":
      return ["tool", "language"].map((kind) => ({ value: `${kind}.${search}`, name: search, note: `New ${kind}` }));
    case "pools": return [{ value: search.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, ""), name: search, note: "New shared uses" }];
    case "languages": return [{ value: `language.${search}`, name: search, note: "New language" }];
    default: return [];
  }
}

// Asks for one of `choices()`, and calls `onPick` with it.
export function pick(title, { from, choices, onPick }) {
  showDialog(title, (close) => {
    const search = h("input", { type: "search", "aria-label": "Search", placeholder: "Search", autocomplete: "off" });
    const results = h("ul", { class: "results" });
    const count = h("p", { class: "muted small", role: "status" });
    let shown = [];
    const choose = (choice) => { close(); onPick(choice); };
    const render = () => {
      const text = search.value.trim();
      const matches = find(choices, text);
      const isListed = matches.some((x) => x.name.toLowerCase() === text.toLowerCase());
      shown = [...matches.slice(0, limit), ...(isListed ? [] : custom(from, text))];
      results.replaceChildren(...shown.map((choice) => h("li", {},
        h("button", { type: "button", onclick: () => choose(choice) },
          h("span", { class: "grow" }, choice.name), choice.note && h("span", { class: "muted small" }, choice.note)))));
      count.textContent = matches.length > limit ? `${matches.length - limit} more. Search to narrow them down.`
        : shown.length ? "" : "Nothing found.";
    };
    search.addEventListener("input", render);
    search.addEventListener("keydown", (event) => {
      if (event.key === "Enter" && search.value.trim() && shown.length) choose(shown[0]);
    });
    render();
    return [search, results, count];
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
