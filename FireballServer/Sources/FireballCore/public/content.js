// The list of rules content, and the pages for making and changing it.
import { ApiError, get, post, remove } from "./api.js";
import { h, showDialog, toast } from "./dom.js";
import { copyPath, openEntry } from "./entry.js";
import { Form } from "./form.js";
import { newPack } from "./packs.js";
import { Catalog, describe, find, kindName, pick } from "./picker.js";
import { askForSpellcasting, improvement, improvementLevels, moveLevels, progressions, spellcastingFeature, subclassChoice, subclassLevel, usualSubclassLevels } from "./classes.js";
import { assignIDs, blankEntry, copyOf, dropUnfinished, entryType, isSimilar, issueText, issueTexts, kinds, madeFrom, templates } from "./schema.js";

const limit = 200;

export async function contentPage() {
  document.title = "Content · Fireball";
  const { entries, problems, broken, attributions } = await get("content");
  const all = entries.map((x) => ({ ...x, note: describe(x) })).sort((a, b) => a.name.localeCompare(b.name));
  // Kept in the address, so that going back shows the same list.
  const saved = new URLSearchParams(location.search);
  const search = h("input", { type: "search", "aria-label": "Search", placeholder: "Search", value: saved.get("search") ?? "" });
  const select = (label, options, value) => h("select", { "aria-label": label },
    options.map(([key, name]) => h("option", { value: key, selected: key === value }, name)));
  const kind = select("Kind", [["", "Everything"], ...kinds.map((x) => [x.value, x.name])], saved.get("kind"));
  const source = select("Source", [["", "Any source"], ["homebrew", "Homebrew"], ...[...new Map(all.map((x) => [x.packID, x.pack]))].sort((a, b) => a[1].localeCompare(b[1]))], saved.get("source"));
  const list = h("ul", { class: "entries" });
  const count = h("p", { class: "muted small", role: "status" });

  const render = () => {
    const matches = find(all, search.value.trim()).filter((x) => (!kind.value || x.kind === kind.value)
      && (!source.value || (source.value === "homebrew" ? x.isHomebrew : x.packID === source.value)));
    list.replaceChildren(...matches.slice(0, limit).map((x) => h("li", { class: "row" },
      h("button", { type: "button", class: "link", onclick: () => openEntry(x.id) }, x.name),
      h("span", { class: "grow muted small" }, x.note),
      x.isHomebrew ? h("a", { href: `/content/edit/${x.id}`, "aria-label": `Edit ${x.name}` }, "Edit")
        : h("a", { href: copyPath(x.id), "aria-label": `Make a copy of ${x.name}` }, "Make a copy"))));
    count.textContent = matches.length > limit ? `Showing ${limit} of ${matches.length}. Search to narrow them down.`
      : `${matches.length} ${matches.length === 1 ? "entry" : "entries"}`;
  };
  const update = () => {
    const query = new URLSearchParams(Object.entries({ search: search.value, kind: kind.value, source: source.value }).filter(([, x]) => x));
    history.replaceState(null, "", query.size ? `?${query}` : location.pathname);
    render();
  };
  for (const control of [search, kind, source]) control.addEventListener("input", update);
  render();

  const create = h("select", { "aria-label": "Make something new", onchange: () => {
    const template = findTemplate(create.value);
    create.value = "";
    if (template) start(template, all);
  } }, h("option", { value: "" }, "New…"), templates.map((x) => h("optgroup", { label: x.label }, x.items.map((y) => h("option", { value: y.id }, y.name)))));

  return h("main", { class: "medium" },
    h("div", { class: "row" }, h("h1", { class: "grow" }, "Content"), h("a", { class: "button", href: "/content/tags" }, "Tags"), h("a", { class: "button", href: "/content/packs" }, "Packs"), create),
    problems.length > 0 && h("div", { class: "warnings", role: "alert" },
      h("strong", {}, "Some content couldn't be used"),
      h("ul", {}, problems.map((x) => h("li", {}, `${x.source}: `, issueTexts(x.issues).join("; ")))),
      broken.length > 0 && h("p", {}, "To fix: ", broken.map((x, index) => [index > 0 && ", ", h("a", { href: `/content/edit/${x.id}` }, x.name)]))),
    h("div", { class: "row filters" }, search, kind, source),
    h("section", { class: "panel", "aria-label": "Entries" }, count, list),
    attributions.map((x) => h("p", { class: "muted small" }, `${x} Adapted for Fireball.`)));
}

// Every tag, each with what it's on.
export async function tagsPage() {
  document.title = "Tags · Fireball";
  const catalog = await Catalog.load();
  const show = (tag) => pick(tag, {
    choices: catalog.entries.filter((x) => x.tags.includes(tag)).sort((a, b) => a.name.localeCompare(b.name))
      .map((x) => ({ value: x.id, name: x.name, note: describe(x), about: x.id, spellLevel: x.spellLevel })),
    isBrowsing: true,
  });
  const tags = catalog.choices({ source: "tags" });
  return h("main", { class: "medium" },
    h("div", { class: "row" }, h("h1", { class: "grow" }, "Tags"), h("a", { class: "button", href: "/content" }, "Content")),
    h("section", { class: "panel", "aria-label": "Tags" }, h("ul", { class: "entries" }, tags.map((x) => h("li", { class: "row" },
      h("button", { type: "button", class: "link", onclick: () => show(x.value) }, x.name))))));
}

const findTemplate = (id) => templates.flatMap((x) => x.items).find((x) => x.id === id);

// Asks for a kind of item, and what to make it from.
export function startItem(entries) {
  const { items } = templates.find((x) => x.label === "Items");
  showDialog("Create a new item", (close) => h("div", { class: "row" }, items.map((x) => h("button", {
    type: "button", onclick: () => { close(); start(x, entries); },
  }, x.name))));
}

// Asks what to make something new from.
function start(template, entries) {
  const name = template.name.toLowerCase();
  const similar = entries.filter((x) => isSimilar(x, template)).sort((a, b) => a.name.localeCompare(b.name));
  pick(`New ${name}`, {
    first: { name: "Start from scratch", run: () => { location.href = `/content/new?make=${template.id}`; } },
    hint: "Or start from:",
    choices: similar.map((x) => ({ value: x.id, name: x.name, note: describe(x), about: x.id, spellLevel: x.spellLevel })),
    onPick: (x) => { location.href = copyPath(x.value); },
  });
}

// MARK: Editing

export async function newPage(query) {
  const copied = query.get("copy");
  const template = findTemplate(query.get("make"));
  if (copied) {
    const { entry, bases } = await get(`entries/${copied}`);
    if (bases && !query.has("any")) {
      const base = query.get("base");
      if (!base) return basesPage(entry, bases);
      const { entry: ordinary } = await get(`entries/${base}`);
      return editor({ entry: madeFrom(entry, ordinary, uuid()), isNew: true });
    }
    const copy = { ...copyOf(entry, uuid()), name: `${entry.name} (copy)` };
    const newClass = entry.details.kind === "subclass" && query.get("class");
    if (entry.details.kind === "weapon") copy.details.baseWeapon ??= entry.name;
    const note = newClass ? await moveToClass(copy, newClass) : undefined;
    return editor({ entry: copy, isNew: true, note });
  }
  if (!template) throw new Error("There's no such kind of content.");
  const entry = blankEntry(template.kind, uuid(), template);
  if (template.kind === "class") entry.grants = [subclassChoice(3), ...improvementLevels.map((x) => improvement(x))];
  if (template.kind === "subclass" && query.get("class")) entry.details.class = query.get("class");
  return editor({ entry, isNew: true, template });
}

// Asks which kind of item to make a copy of something like Flame Tongue as.
// Infusions need one that can be any of them.
function basesPage(entry, bases) {
  document.title = `${entry.name} · Fireball`;
  const link = (name, rest) => {
    const path = `${copyPath(entry.id)}&${rest}`;
    // Going back from the editor skips this question.
    const open = (event) => {
      if (event.metaKey || event.ctrlKey || event.shiftKey) return;
      event.preventDefault();
      location.replace(path);
    };
    return h("li", {}, h("a", { href: path, onclick: open }, name));
  };
  return h("main", { class: "medium" }, h("h1", {}, `${entry.name}: which kind?`),
    h("section", { class: "panel", "aria-label": "Kinds" }, h("ul", { class: "entries" },
      bases.map((x) => link(x.name, `base=${encodeURIComponent(x.id)}`)), link("Any of these, for an infusion", "any"))));
}

// Makes a subclass one of another class's, and says what that changed.
async function moveToClass(subclass, id) {
  const { entries } = await get("content");
  const levels = async (classID) => {
    const { entry } = await get(`entries/${classID}`);
    // A copied class might have no subclasses yet.
    const known = [classID, ...(entry.copiedFrom ?? [])].map((x) => entries.find((y) => y.id === x)?.subclassLevels).find((x) => x?.length);
    const first = subclassLevel(entry.grants);
    const all = known ?? usualSubclassLevels;
    return { name: entry.name, all: first ? [first, ...all.slice(1).filter((x) => x > first)] : all };
  };
  const [from, to] = await Promise.all([levels(subclass.details.class), levels(id)]);
  subclass.details.class = id;
  const moved = moveLevels(subclass.grants, from.all, to.all);
  return `This is now a ${to.name} subclass. ${moved.length > 0
    ? `Its features moved to the levels where that class gets them: ${moved.map(([old, level]) => `${old} to ${level}`).join(", ")}. You can change them below.`
    : "Its features are at the same levels as before."}`;
}

export async function editPage(id) {
  const response = await get(`entries/${id}`);
  if (!response.isHomebrew) {
    location.replace(copyPath(id));
    return h("main");
  }
  const page = await editor(response);
  if (new URLSearchParams(location.search).has("saved")) {
    history.replaceState(null, "", location.pathname);
    toast("Saved");
  }
  return page;
}

// `crypto.randomUUID` isn't available everywhere over plain HTTP.
function uuid() {
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = [...bytes].map((x) => x.toString(16).padStart(2, "0")).join("");
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-");
}

async function editor({ entry, isNew = false, issues, packID, template, note }) {
  const catalog = await Catalog.load();
  const { kind } = entry.details;
  let saved = JSON.stringify(entry);
  const loaded = saved;
  const title = `New ${template ? template.name.toLowerCase() : kindName(kind).toLowerCase()}`;
  document.title = `${entry.name || title} · Fireball`;

  const problems = h("div", { class: "issues" });
  const save = h("button", { type: "submit", class: "primary" }, "Save");
  // Features to save along with it, which only setting up spellcasting makes.
  const { drafts } = catalog;

  const setUpSpellcasting = () => {
    const allTags = catalog.choices({ source: "tags" }).map((x) => x.value).filter((x) => x.endsWith("-spell"));
    const newTag = `${(entry.name || kind).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "")}-spell`;
    askForSpellcasting({ kind, tags: allTags.filter((x) => x !== newTag), newTag, current: entry.details.spellcasting }, (answers) => {
      // Setting it up again replaces what it made before.
      const isOld = (x) => x.type === "entry" && catalog.name(x.entry) === "Spellcasting";
      const old = entry.grants.find((x) => isOld(x))?.entry;
      const feature = spellcastingFeature({ id: uuid(), ...answers });
      if (old && !drafts.has(old)) feature.copiedFrom = [old];
      drafts.clear();
      drafts.set(feature.id, feature);
      entry.grants = entry.grants.filter((x) => !isOld(x));
      const { ability, slots, canCastRituals } = answers;
      entry.details.spellcasting = { ability, slots, canCastRituals };
      entry.grants.push({ type: "entry", entry: feature.id, ...(progressions[slots].start > 1 && { level: progressions[slots].start }) });
      form.rebuild();
    });
  };

  const form = new Form({
    type: entryType(kind), value: entry, catalog, context: { kind }, setUpSpellcasting,
    onChange: ({ isTyping }) => { if (!isTyping) assignIDs(entry, { onlyNamed: true }); },
  });
  const target = await packPicker(packID);
  const isChanged = () => drafts.size > 0 || JSON.stringify(entry) !== saved || (!isNew && target.value !== packID);
  const warn = (event) => { if (isChanged()) event.preventDefault(); };
  window.addEventListener("beforeunload", warn);
  // Filling in defaults isn't a change.
  saved = JSON.stringify(entry);

  // Goes to another page without asking about changes, in place of this one, so
  // that going back leads to what was before it.
  const leave = (path) => {
    window.removeEventListener("beforeunload", warn);
    location.replace(path);
  };

  const submit = async (event) => {
    event.preventDefault();
    if (!form.checkValidity()) return;
    if (!isNew) {
      // Another tab might have changed it.
      const current = await get(`entries/${entry.id}`).catch(() => undefined);
      if (current && JSON.stringify(current.entry) !== loaded) {
        confirm("Replace the other changes?", `${entry.name} changed after you opened it here. Saving replaces those changes.`, "Replace them", send, { isDanger: false });
        return;
      }
    }
    await send();
  };

  const send = async () => {
    document.querySelector("dialog[open]")?.close();
    problems.replaceChildren();
    form.showIssues([]);
    save.disabled = true;
    try {
      const isUsed = (x) => entry.grants.some((y) => y.entry === x.id);
      const entries = [entry, ...[...drafts.values()].filter((x) => isUsed(x))];
      for (const x of entries) {
        dropUnfinished(x);
        assignIDs(x);
      }
      await post("entries", { pack: target.value || undefined, entries });
      if (target.value) localStorage.setItem("pack", target.value);
      leave(`/content/edit/${entry.id}?saved`);
    } catch (error) {
      save.disabled = false;
      const unplaced = error instanceof ApiError && error.issues ? form.showIssues(error.issues) : [{ path: "", message: error.message }];
      problems.replaceChildren(...unplaced.map((x) => h("p", { class: "issue", role: "alert" }, issueText(x, entry.details.kind))));
      toast("Not saved: see what's marked");
    }
  };

  const confirm = (title, text, action, run, { isDanger = true } = {}) => showDialog(title, (close) => [
    h("p", {}, text),
    h("button", { type: "button", class: isDanger ? "primary danger" : "primary", onclick: async () => {
      try {
        await run();
      } catch (error) {
        close();
        toast(error.message);
      }
    } }, action),
  ]);
  const deleteEntry = () => confirm(`Delete ${entry.name}?`, "Characters that have it will lose it. This can't be undone.", "Delete", async () => {
    await remove(`entries/${entry.id}`);
    leave("/content");
  });

  // From any class, with those of the class this is a copy of first.
  const copySubclass = () => {
    const summary = (id) => catalog.entries.find((x) => x.id === id);
    const isSimilarClass = (x) => (entry.copiedFrom ?? []).includes(summary(x.value).subclassOf);
    const all = catalog.choices({ source: "entries", kinds: ["subclass"] }).map((x) => ({ ...x, note: summary(summary(x.value).subclassOf)?.name ?? x.note }));
    pick("Copy a subclass", {
      choices: [...all.filter((x) => isSimilarClass(x)), ...all.filter((x) => !isSimilarClass(x))],
      onPick: (x) => { location.href = `${copyPath(x.value)}&class=${encodeURIComponent(entry.id)}`; },
    });
  };

  const subclasses = () => {
    const all = catalog.choices({ source: "entries", kinds: ["subclass"] }).filter((x) => catalog.entries.find((y) => y.id === x.value).subclassOf === entry.id);
    return h("section", { class: "panel", "aria-label": "Subclasses" }, h("h2", {}, "Subclasses"),
      all.length > 0 && h("ul", {}, all.map((x) => h("li", {}, h("a", { href: `/content/edit/${x.value}` }, x.name)))),
      h("p", {}, h("a", { class: "button", href: `/content/new?make=subclass&class=${encodeURIComponent(entry.id)}` }, "New subclass"), " ",
        h("button", { type: "button", onclick: () => copySubclass() }, "Copy a subclass…")));
  };

  if (issues) {
    const unplaced = form.showIssues(issues);
    problems.replaceChildren(...unplaced.map((x) => h("p", { class: "issue" }, issueText(x, entry.details.kind))));
  }

  return h("main", { class: "medium" },
    h("h1", {}, isNew ? title : entry.name),
    note && h("p", { class: "warnings" }, note),
    h("p", { class: "muted" }, h("label", { class: "row" }, `${kindName(kind)}, homebrew in`, target)),
    issues && h("p", { class: "warnings", role: "alert" }, "This isn't in use. ",
      issues.length ? "Fix what's marked below." : "Something else in its pack has a problem."),
    isNew && kind === "class" && entry.name && h("p", { class: "warnings" },
      "This copy has no subclasses yet. Save it, then copy those you want at the bottom."),
    h("form", { onsubmit: submit, novalidate: true },
      form.element, !isNew && kind === "class" && subclasses(), problems,
      h("div", { class: "row save-bar" }, save,
        h("button", { type: "button", onclick: formulaHelp }, "Formula help"),
        h("span", { class: "grow" }),
        !isNew && h("button", { type: "button", class: "danger", onclick: deleteEntry }, "Delete"))));
}

// Which homebrew pack an entry goes in: the one it's in, or the last one used.
async function packPicker(current) {
  const { packs } = await get("packs");
  const homebrew = packs.filter((x) => x.kind === "homebrew" && (x.isInUse || x.id === current));
  const wanted = current ?? localStorage.getItem("pack");
  let value = homebrew.find((x) => x.id === wanted)?.id ?? homebrew[0]?.id ?? "";
  const add = (id, name) => h("option", { value: id, selected: id === value }, name);
  const make = h("option", { value: "new" }, "New pack…");
  const select = h("select", { "aria-label": "Pack", onchange: () => {
    if (select.value !== "new") {
      value = select.value;
      return;
    }
    select.value = value;
    newPack((id, name) => {
      make.before(add(id, name));
      value = id;
      select.value = id;
    });
  } }, homebrew.length ? homebrew.map((x) => add(x.id, x.name)) : add("", "Homebrew"), make);
  return select;
}

function formulaHelp() {
  const rows = [
    ["2d6 + 3", "Dice and numbers"],
    ["prof", "Proficiency Bonus"],
    ["mod(str)", "An ability modifier"],
    ["level", "The character's level"],
    ["classLevel", "Their level in the class this comes from"],
    ["spellMod, spellDC", "Their modifier and save DC for this entry's spells"],
    ["speed", "Their walking speed"],
    ["speed(fly)", "Another speed: fly, swim, climb, or burrow"],
    ["attunedItems", "How many items they're attuned to"],
    ["scale(rage-damage)", "A number that grows with level"],
    ["max(1, mod(cha))", "The highest of several"],
    ["half(level)", "Half, rounded down"],
  ];
  showDialog("Formulas", () => h("table", {}, rows.map(([formula, meaning]) => h("tr", {}, h("td", {}, h("code", {}, formula)), h("td", {}, meaning)))));
}
