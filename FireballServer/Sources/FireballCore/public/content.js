// The list of rules content, and the pages for making and changing it.
import { ApiError, get, post, remove } from "./api.js";
import { h, showDialog, toast } from "./dom.js";
import { copyPath, openEntry } from "./entry.js";
import { Form } from "./form.js";
import { newPack } from "./packs.js";
import { Catalog, describe, find, kindName, pick } from "./picker.js";
import { askForSpellcasting, improvement, improvementLevels, moveLevels, progressions, spellcastingFeature, subclassChoice, subclassLevel, usualSubclassLevels } from "./classes.js";
import { assignIDs, blankEntry, copyOf, entryGrants, entryType, isSimilar, kinds, templates } from "./schema.js";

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
    h("div", { class: "row" }, h("h1", { class: "grow" }, "Content"), h("a", { class: "button", href: "/content/packs" }, "Packs"), create),
    problems.length > 0 && h("div", { class: "warnings", role: "alert" },
      h("strong", {}, "Some content couldn't be used"),
      h("ul", {}, problems.map((x) => h("li", {}, `${x.source}: `, x.issues.map((y) => [y.path, y.message].filter(Boolean).join(": ")).join("; ")))),
      broken.length > 0 && h("p", {}, "To fix: ", broken.map((x, index) => [index > 0 && ", ", h("a", { href: `/content/edit/${x.id}` }, x.name)]))),
    h("div", { class: "row filters" }, search, kind, source),
    h("section", { class: "panel", "aria-label": "Entries" }, count, list),
    attributions.map((x) => h("p", { class: "muted small" }, `${x} Adapted for Fireball.`)));
}

const findTemplate = (id) => templates.flatMap((x) => x.items).find((x) => x.id === id);

// Asks what to make something new from.
function start(template, entries) {
  const name = newName(template);
  const similar = entries.filter((x) => isSimilar(x, template));
  pick(`New ${name}`, {
    first: { name: "Start from scratch", run: () => { location.href = `/content/new?make=${template.id}`; } },
    hint: "Or start from a copy of one of these:",
    choices: similar.map((x) => ({ value: x.id, name: x.name, note: x.note, about: x.id, spellLevel: x.spellLevel })),
    onPick: (x) => { location.href = copyPath(x.value); },
  });
}

const newName = (template) => template.name.toLowerCase().replace(/^new /, "");

// MARK: Editing

export async function newPage(query) {
  const copied = query.get("copy");
  const template = findTemplate(query.get("make"));
  if (copied) {
    const { entry } = await get(`entries/${copied}`);
    const copy = { ...copyOf(entry, uuid()), name: `${entry.name} (copy)` };
    const newClass = entry.details.kind === "subclass" && query.get("class");
    const note = newClass ? await moveToClass(copy, newClass) : undefined;
    return editor({ entry: copy, isNew: true, note });
  }
  if (!template) throw new Error("There's no such kind of content.");
  const entry = blankEntry(template.kind, uuid(), template);
  if (template.kind === "class") entry.grants = [subclassChoice(3), ...improvementLevels.map((x) => improvement(x))];
  if (template.kind === "subclass" && query.get("class")) entry.details.class = query.get("class");
  return editor({ entry, isNew: true, template });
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
  const title = `New ${template ? newName(template) : kindName(kind).toLowerCase()}`;
  document.title = `${entry.name || title} · Fireball`;

  const problems = h("div", { class: "issues" });
  const save = h("button", { type: "submit", class: "primary" }, "Save");
  // Features to save along with it.
  const { drafts } = catalog;

  function featureEditor() {
    const summary = (id) => catalog.entries.find((x) => x.id === id);
    return {
      forms: new Map(),
      newID: () => uuid(),
      unsaved: () => [entry, ...drafts.values()],
      // Others, such as those in books or that something else gives too, are
      // copied before they change.
      isOwn: (id, parentID) => {
        const feature = summary(id);
        return drafts.has(id) || (feature?.isHomebrew && feature.packID === packID && feature.sources.every((x) => x.id === parentID));
      },
      load: async (id) => drafts.get(id) ?? (await get(`entries/${id}`)).entry,
      create: () => {
        const feature = blankEntry("feature", uuid());
        drafts.set(feature.id, feature);
        return feature.id;
      },
      setUpSpellcasting: () => {
        const tags = catalog.choices({ source: "tags" }).map((x) => x.value).filter((x) => x.endsWith("-spell"));
        const newTag = `${(entry.name || kind).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "")}-spell`;
        askForSpellcasting({ kind, tags: tags.filter((x) => x !== newTag), newTag, current: entry.details.spellcasting }, (answers) => {
          // Setting it up again replaces what it made before.
          const isOld = (x) => x.type === "entry" && catalog.name(x.entry) === "Spellcasting";
          const old = entry.grants.find((x) => isOld(x))?.entry;
          const feature = spellcastingFeature({ id: old && features.isOwn(old, entry.id) ? old : uuid(), ...answers });
          if (old && old !== feature.id) feature.copiedFrom = [old];
          entry.grants = entry.grants.filter((x) => !isOld(x));
          drafts.set(feature.id, feature);
          const { ability, slots, canCastRituals } = answers;
          entry.details.spellcasting = { ability, slots, canCastRituals };
          entry.grants.push({ type: "entry", entry: feature.id, ...(progressions[slots].start > 1 && { level: progressions[slots].start }) });
          form.rebuild();
        });
      },
    };
  }

  const features = featureEditor();

  // Those that nothing else gives, including those inside others.
  const ownFeatures = async () => {
    const own = new Map();
    const visit = async (parent) => {
      for (const { entry: id } of entryGrants(parent)) {
        if (own.has(id) || !catalog.isFeature(id) || !features.isOwn(id, parent.id)) continue;
        own.set(id, await features.load(id));
        await visit(own.get(id));
      }
    };
    await visit(entry);
    return [...own.values()];
  };

  // An entry's own features go with it to another pack.
  const bringFeatures = async () => {
    if (isNew || target.value === packID) return;
    for (const feature of await ownFeatures()) drafts.set(feature.id, feature);
  };

  const form = new Form({
    type: entryType(kind), value: entry, catalog, context: { kind }, features,
    onChange: ({ isTyping }) => { if (!isTyping) assignIDs(entry, { onlyNamed: true }); },
  });
  const target = await packPicker(packID);
  const isChanged = () => drafts.size > 0 || JSON.stringify(entry) !== saved || (!isNew && target.value !== packID);
  const warn = (event) => { if (isChanged()) event.preventDefault(); };
  window.addEventListener("beforeunload", warn);
  // Filling in defaults isn't a change.
  saved = JSON.stringify(entry);

  // Goes to another page without asking about changes.
  const leave = (path) => {
    window.removeEventListener("beforeunload", warn);
    location.href = path;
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

  // Those that were removed again aren't worth saving.
  const usedDrafts = () => {
    const used = new Set();
    const visit = (parent) => {
      for (const { entry: id } of entryGrants(parent)) {
        const draft = drafts.get(id);
        if (!draft || used.has(draft)) continue;
        used.add(draft);
        visit(draft);
      }
    };
    visit(entry);
    return [...used];
  };

  // Each goes next to its field, in the entry's form or a feature's.
  const showIssues = (issues, saved) => {
    const place = (x) => x.path.match(/^entries\[(\d+)\]\.?(.*)$/);
    const others = saved.slice(1).flatMap((feature, index) => {
      const own = issues.filter((x) => Number(place(x)?.[1]) === index + 1).map((x) => ({ ...x, path: place(x)[2] }));
      const unplaced = features.forms.get(feature.id)?.showIssues(own) ?? own;
      return unplaced.map((x) => ({ ...x, path: [feature.name || "New feature", x.path].filter(Boolean).join(" ") }));
    });
    return [...form.showIssues(issues.filter((x) => !place(x))), ...others];
  };

  const send = async () => {
    document.querySelector("dialog[open]")?.close();
    problems.replaceChildren();
    for (const x of [form, ...features.forms.values()]) x.showIssues([]);
    save.disabled = true;
    let saved = [entry];
    try {
      await bringFeatures();
      saved = [entry, ...usedDrafts()];
      for (const x of saved) assignIDs(x);
      await post("entries", { pack: target.value || undefined, entries: saved });
      if (target.value) localStorage.setItem("pack", target.value);
      leave(`/content/edit/${entry.id}?saved`);
    } catch (error) {
      save.disabled = false;
      const unplaced = error instanceof ApiError && error.issues ? showIssues(error.issues, saved) : [{ path: "", message: error.message }];
      problems.replaceChildren(...unplaced.map((x) => h("p", { class: "issue", role: "alert" }, [x.path, x.message].filter(Boolean).join(": "))));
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
  const deleteEntry = async () => {
    const names = (await ownFeatures().catch(() => [])).filter((x) => catalog.isEntry(x.id)).map((x) => x.name);
    const others = names.length > 0 ? ` This also deletes what only it gives: ${names.join(", ")}.` : "";
    confirm(`Delete ${entry.name}?`, `Characters that have it will lose it.${others} This can't be undone.`, "Delete", async () => {
      await remove(`entries/${entry.id}`);
      leave("/content");
    });
  };

  // From any class, with those of the class this is a copy of first.
  const copySubclass = () => {
    const summary = (id) => catalog.entries.find((x) => x.id === id);
    const isSimilarClass = (x) => (entry.copiedFrom ?? []).includes(summary(x.value).subclassOf);
    const all = catalog.choices({ source: "entries", kinds: ["subclass"] }).map((x) => ({ ...x, note: summary(summary(x.value).subclassOf)?.name ?? x.note }));
    pick("Copy a subclass", {
      choices: [...all.filter((x) => isSimilarClass(x)), ...all.filter((x) => !isSimilarClass(x))],
      hint: "The copy belongs to this class, with its features at this class's levels.",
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
    problems.replaceChildren(...unplaced.map((x) => h("p", { class: "issue" }, [x.path, x.message].filter(Boolean).join(": "))));
  }

  return h("main", { class: "medium" },
    h("h1", {}, isNew ? title : entry.name),
    template?.hint && h("p", {}, template.hint),
    note && h("p", { class: "warnings" }, note),
    h("p", { class: "muted" }, h("label", { class: "row" }, `${kindName(kind)}, homebrew in`, target)),
    issues && h("p", { class: "warnings", role: "alert" }, "This isn't in use. ",
      issues.length ? "Fix what's marked below." : "Something else in its pack has a problem."),
    isNew && kind === "class" && entry.name && h("p", { class: "warnings" },
      "Subclasses belong to one class, so this copy has none yet. Save it, then use “Copy a subclass…” at the bottom for those you want."),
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
    ["scale(rage-damage)", "A number that grows with level. Choose “Grows with level” to make one"],
    ["max(1, mod(cha))", "The highest of several"],
    ["half(level)", "Half, rounded down"],
  ];
  showDialog("Formulas", () => h("table", {}, rows.map(([formula, meaning]) => h("tr", {}, h("td", {}, h("code", {}, formula)), h("td", {}, meaning)))));
}
