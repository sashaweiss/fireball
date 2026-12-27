// The list of rules content, and the pages for making and changing it.
import { ApiError, get, post, remove } from "./api.js";
import { h, showDialog, toast } from "./dom.js";
import { openEntry } from "./entry.js";
import { Form } from "./form.js";
import { newPack } from "./packs.js";
import { Catalog, describe, find, kindName } from "./picker.js";
import { askForSpellcasting, improvement, improvementLevels, progressions, spellcastingFeature, subclassChoice } from "./classes.js";
import { assignIDs, blankEntry, entryType, kinds, templates } from "./schema.js";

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
  const source = select("Source", [["", "Any source"], ["homebrew", "Homebrew"], ["edited", "Edited"], ...[...new Map(all.map((x) => [x.packID, x.pack]))].sort((a, b) => a[1].localeCompare(b[1]))], saved.get("source"));
  const list = h("ul", { class: "entries" });
  const count = h("p", { class: "muted small", role: "status" });

  const render = () => {
    const matches = find(all, search.value.trim()).filter((x) => (!kind.value || x.kind === kind.value)
      && (!source.value || (source.value === "homebrew" ? x.isHomebrew : source.value === "edited" ? x.isEdited : x.packID === source.value)));
    list.replaceChildren(...matches.slice(0, limit).map((x) => h("li", { class: "row" },
      h("button", { type: "button", class: "link", onclick: () => openEntry(x.id) }, x.name),
      h("span", { class: "grow muted small" }, x.note),
      h("a", { href: `/content/edit/${x.id}`, "aria-label": `Edit ${x.name}` }, "Edit"))));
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
    if (create.value) location.href = `/content/new?make=${create.value}`;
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

// MARK: Editing

export async function newPage(query) {
  const copied = query.get("copy");
  const template = templates.flatMap((x) => x.items).find((x) => x.id === query.get("make"));
  if (copied) {
    const { entry } = await get(`entries/${copied}`);
    return editor({ entry: { ...entry, id: uuid(), name: `${entry.name} (copy)` }, isNew: true });
  }
  if (!template) throw new Error("There's no such kind of content.");
  const entry = blankEntry(template.kind, uuid(), template);
  if (template.kind === "class") entry.grants = [subclassChoice(3), ...improvementLevels.map((x) => improvement(x))];
  if (template.kind === "subclass" && query.get("class")) entry.details.class = query.get("class");
  return editor({ entry, isNew: true, template });
}

export async function editPage(id) {
  const page = await editor(await get(`entries/${id}`));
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

async function editor({ entry, isNew = false, isHomebrew = true, original, isEditOutdated = false, issues, pack, packID, template }) {
  const catalog = await Catalog.load();
  const { kind } = entry.details;
  let saved = JSON.stringify(entry);
  const loaded = saved;
  const newName = template?.name.toLowerCase().replace(/^new /, "") ?? kindName(kind).toLowerCase();
  document.title = `${entry.name || `New ${newName}`} · Fireball`;

  const problems = h("div", { class: "issues" });
  const save = h("button", { type: "submit", class: "primary" }, "Save");
  // Features to save along with a class.
  const { drafts } = catalog;

  function featureEditor() {
    const isHere = (x) => x.kind === "feature" && x.isHomebrew && (x.packID === packID || !isHomebrew);
    const open = (feature, onDone) => {
      const value = structuredClone(feature);
      assignIDs(value, { onlyNamed: true });
      const before = JSON.stringify(value);
      const mayClose = () => JSON.stringify(value) === before || confirm("Close without keeping your changes to this feature?");
      showDialog(feature.name || "New feature", (close) => featureForm(value, close, onDone), { mayClose });
    };
    const featureForm = (value, close, onDone) => {
      const inner = new Form({
        type: entryType("feature"), value, catalog, context: { kind: "feature" }, features: undefined,
        onChange: ({ isTyping }) => { if (!isTyping) assignIDs(value, { onlyNamed: true }); },
      });
      return h("form", { novalidate: true, onsubmit: (event) => {
        event.preventDefault();
        event.stopPropagation();
        if (!inner.checkValidity()) return;
        if (!value.name?.trim()) {
          toast("Give it a name first");
          return;
        }
        assignIDs(value);
        drafts.set(value.id, value);
        close();
        onDone(value.id);
      } }, inner.element, h("div", { class: "row" }, h("button", { type: "submit", class: "primary" }, "Done"),
        h("span", { class: "muted small" }, `Saved when you save the ${kind}`)));
    };
    const canEdit = (id) => drafts.has(id) || catalog.entries.some((x) => x.id === id && isHere(x));
    return {
      canEdit,
      create: (onDone) => open(blankEntry("feature", uuid()), onDone),
      edit: async (id, onDone) => {
        try {
          open(drafts.get(id) ?? (await get(`entries/${id}`)).entry, onDone);
        } catch (error) {
          toast(error.message);
        }
      },
      setUpSpellcasting: () => {
        const tags = catalog.choices({ source: "tags" }).map((x) => x.value).filter((x) => x.endsWith("-spell"));
        const newTag = `${(entry.name || kind).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "")}-spell`;
        askForSpellcasting({ kind, tags: tags.filter((x) => x !== newTag), newTag, current: entry.details.spellcasting }, (answers) => {
          // Setting it up again replaces what it made before.
          const isOld = (x) => x.type === "entry" && catalog.name(x.entry) === "Spellcasting" && canEdit(x.entry);
          const feature = spellcastingFeature({ id: entry.grants.find((x) => isOld(x))?.entry ?? uuid(), ...answers });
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

  // A class's features go with it to another pack.
  const bringFeatures = async () => {
    if (isNew || !target || target.value === packID || !["class", "subclass"].includes(kind)) return;
    for (const { entry: id } of entry.grants) {
      if (id && features.canEdit(id) && !drafts.has(id)) drafts.set(id, (await get(`entries/${id}`)).entry);
    }
  };

  const form = new Form({
    type: entryType(kind), value: entry, catalog, context: { kind }, features,
    onChange: ({ isTyping }) => { if (!isTyping) assignIDs(entry, { onlyNamed: true }); },
  });
  const target = isHomebrew ? await packPicker(packID) : undefined;
  const isChanged = () => drafts.size > 0 || JSON.stringify(entry) !== saved || (!isNew && target && target.value !== packID);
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
  const usedDrafts = () => [...drafts.values()].filter((x) => entry.grants.some((y) => y.entry === x.id));

  const send = async () => {
    document.querySelector("dialog[open]")?.close();
    assignIDs(entry);
    problems.replaceChildren();
    form.showIssues([]);
    save.disabled = true;
    try {
      await bringFeatures();
      await post("entries", { pack: target?.value || undefined, entries: [entry, ...usedDrafts()] });
      if (target?.value) localStorage.setItem("pack", target.value);
      leave(`/content/edit/${entry.id}?saved`);
    } catch (error) {
      save.disabled = false;
      const unplaced = error instanceof ApiError && error.issues ? form.showIssues(error.issues) : [{ path: "", message: error.message }];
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
  const revert = () => confirm("Undo your edits?", `This brings back the original ${original.name}, and can't be undone.`, "Bring back the original", async () => {
    await remove(`edits/${entry.id}`);
    leave(`/content/edit/${entry.id}`);
  });
  const deleteEntry = () => confirm(`Delete ${entry.name}?`, "Characters that have it will lose it. This can't be undone.", "Delete", async () => {
    await remove(`entries/${entry.id}`);
    leave("/content");
  });

  const subclasses = () => {
    const all = catalog.choices({ source: "entries", kinds: ["subclass"] }).filter((x) => catalog.entries.find((y) => y.id === x.value).subclassOf === entry.id);
    return h("section", { class: "panel", "aria-label": "Subclasses" }, h("h2", {}, "Subclasses"),
      all.length > 0 && h("ul", {}, all.map((x) => h("li", {}, h("a", { href: `/content/edit/${x.value}` }, x.name)))),
      h("p", {}, h("a", { class: "button", href: `/content/new?make=subclass&class=${encodeURIComponent(entry.id)}` }, "New subclass")));
  };

  if (issues) {
    const unplaced = form.showIssues(issues);
    problems.replaceChildren(...unplaced.map((x) => h("p", { class: "issue" }, [x.path, x.message].filter(Boolean).join(": "))));
  }

  return h("main", { class: "medium" },
    h("h1", {}, isNew ? `New ${newName}` : entry.name),
    template?.hint && h("p", {}, template.hint),
    h("p", { class: "muted" }, isNew || isHomebrew ? h("label", { class: "row" }, `${kindName(kind)}, homebrew in`, target)
      : `${kindName(kind)} from ${pack}. Your edits are kept separately, so you can always bring back the original.`),
    issues && h("p", { class: "warnings", role: "alert" }, original ? "This edit isn't in use, so the original is used instead. " : "This isn't in use. ",
      issues.length ? "Fix what's marked below." : "Something else in its pack has a problem."),
    isNew && kind === "class" && entry.name && h("p", { class: "warnings" },
      "Subclasses belong to one class, so this copy has none yet. Copy those you want too, and change their class to this one."),
    isEditOutdated && h("p", { class: "warnings" }, "An update changed the original after you edited it. Yours is still in use."),
    h("form", { onsubmit: submit, novalidate: true },
      form.element, !isNew && kind === "class" && subclasses(), problems,
      h("div", { class: "row save-bar" }, save,
        h("button", { type: "button", onclick: formulaHelp }, "Formula help"),
        h("span", { class: "grow" }),
        !isNew && isHomebrew && h("button", { type: "button", class: "danger", onclick: deleteEntry }, "Delete"),
        original && h("button", { type: "button", class: "danger", onclick: revert }, "Undo your edits"))));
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
    ["scale(id)", "A value that changes with level. Its ID is its name when you made it, like rage-damage"],
    ["max(1, mod(cha))", "The highest of several"],
    ["half(level)", "Half, rounded down"],
  ];
  showDialog("Formulas", () => h("table", {}, rows.map(([formula, meaning]) => h("tr", {}, h("td", {}, h("code", {}, formula)), h("td", {}, meaning)))));
}
