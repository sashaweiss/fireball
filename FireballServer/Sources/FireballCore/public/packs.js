// The page for managing packs of content: books and homebrew.
import { get, post, remove } from "./api.js";
import { h, redraw, showDialog, toast } from "./dom.js";
import { issueTexts } from "./schema.js";

// Asks for a new pack's name, makes it, and calls `onMade` with its ID.
export function newPack(onMade) {
  showDialog("New pack", (close) => {
    const name = h("input", { type: "text", "aria-label": "Name", placeholder: "Such as My Campaign" });
    return h("form", {
      onsubmit: async (event) => {
        event.preventDefault();
        try {
          const { id } = await post("packs", { name: name.value });
          close();
          onMade(id, name.value.trim());
        } catch (error) {
          toast(error.message);
        }
      },
    },
    h("label", { class: "field" }, "Name", name),
    h("button", { type: "submit", class: "primary" }, "Make it"));
  });
}

// Shows a dialog, and waits for what's passed to `answer`, or undefined if the
// player closes it.
const ask = (title, build) => new Promise((resolve) => {
  let answer;
  showDialog(title, (close) => build((x) => { answer = x; close(); })).addEventListener("close", () => resolve(answer));
});

const askKind = (names) => ask(names.length === 1 ? `Add ${names[0]}?` : `Add ${names.length} packs?`, (answer) => {
  const isOne = names.length === 1;
  const option = (kind, label, hint, isDefault) => h("p", {},
    h("button", { type: "button", class: isDefault && "primary", onclick: () => answer(kind) }, label), " ", h("span", { class: "muted small" }, hint));
  return [
    !isOne && h("ul", {}, names.map((x) => h("li", {}, x))),
    option("book", isOne ? "Add as a book" : "Add as books", isOne ? "Read-only, but you can edit a copy." : "Read-only, but you can edit copies.", true),
    option("homebrew", "Add to my homebrew", "Editable."),
  ];
});

const versionOf = (version) => (version ? `version ${version}` : "no version");

const askReplace = ({ name, version, isHomebrew }, file, newVersion) => ask(`Replace ${name}?`, (answer) => [
  h("p", {}, `You already have this pack. Replacing it uses the one in ${file}${isHomebrew ? ", and loses any changes you made to the one you have" : ""}.`),
  versionOf(version) !== versionOf(newVersion) && h("p", {}, `Yours has ${versionOf(version)}. The one in ${file} has ${versionOf(newVersion)}.`),
  h("button", { type: "button", class: "primary", onclick: () => answer(true) }, "Replace it"),
]);

export async function packsPage() {
  document.title = "Packs · Fireball";
  const page = h("main", { class: "medium" });
  let list = await get("packs");

  const refresh = async () => {
    list = await get("packs");
    render();
  };

  // Runs a change, and shows the packs as they are after it.
  const change = async (run) => {
    try {
      await run();
      await refresh();
      return true;
    } catch (error) {
      toast(error.message);
      return false;
    }
  };

  const file = h("input", { type: "file", accept: ".json,application/json", multiple: true, hidden: true, onchange: () => { if (file.files.length) importFiles([...file.files]); } });

  async function importFiles(files) {
    // Picking the same files again counts as a change.
    file.value = "";
    const added = [];
    let left = files.map((x) => ({ file: x }));
    let before;
    // One can need what's in another, so those that fail get another try after
    // the rest.
    do {
      before = added.length;
      left = await importOnce(left, added);
    } while (left.length && added.length > before);

    if (added.length) await change(() => {});
    const summary = added.length === 1 ? `Added ${added[0]}` : `Added ${added.length} packs`;
    if (!left.length) {
      if (added.length) toast(summary);
      return;
    }
    const reason = ({ error }) => (error instanceof SyntaxError ? "It isn't a Fireball pack." : error.issues ? `${issueTexts(error.issues).join("; ")}.` : error.message);
    showDialog(left.length === 1 ? `Couldn't import ${left[0].file.name}` : `Couldn't import ${left.length} packs`, () => [
      left.length === 1 ? h("p", {}, reason(left[0]))
        : h("ul", {}, left.map((x) => h("li", {}, h("strong", {}, x.file.name), ": ", reason(x)))),
      added.length > 0 && h("p", {}, `${summary}.`),
    ]);
  }

  // Adds the names of the ones it imports to `added`, and returns those that
  // failed. Leaves out what the player decides not to import.
  async function importOnce(items, added) {
    const failed = [];
    const attempt = async (item, run) => {
      try {
        await run();
        return true;
      } catch (error) {
        item.error = error;
        failed.push(item);
        return false;
      }
    };

    const ready = [];
    for (const item of items) {
      if (await attempt(item, async () => {
        item.pack ??= JSON.parse(await item.file.text());
        item.check = await post("packs/check", item.pack);
      })) ready.push(item);
    }
    const asking = ready.filter((x) => !x.check.existing && !x.kind);
    const kind = asking.length ? await askKind(asking.map((x) => x.check.name)) : undefined;
    for (const item of asking) item.kind = kind;
    for (const item of ready) {
      const { name, version, existing } = item.check;
      if (existing) item.isReplacing ??= await askReplace(existing, item.file.name, version);
      if (existing ? !item.isReplacing : !item.kind) continue;
      if (await attempt(item, () => post(existing ? "packs/replace" : `packs/import/${item.kind}`, item.pack))) added.push(name);
    }
    return failed;
  }

  async function copy(pack) {
    let made;
    if (!await change(async () => { made = await post(`packs/${encodeURIComponent(pack.id)}/copy`); })) return;
    if (!pack.isEnabled) {
      toast(`Made ${made.name}`);
      return;
    }
    if (await ask(`Made ${made.name}`, (answer) => [
      h("p", {}, `Turn off ${pack.name}, so that choices don't list everything twice?`),
      h("p", {}, "Characters that use it won't switch to the copy. What they picked from it does nothing while it's off."),
      h("div", { class: "row" },
        h("button", { type: "button", class: "primary", onclick: () => answer(false) }, "Keep both on"),
        h("button", { type: "button", onclick: () => answer(true) }, "Turn it off")),
    ])) await setEnabled([pack], false);
  }

  function edit(pack) {
    showDialog(pack.name, (close) => {
      const name = h("input", { type: "text", value: pack.name });
      const author = h("input", { type: "text", value: pack.author ?? "" });
      const version = h("input", { type: "text", value: pack.version ?? "", placeholder: "Such as 1.2" });
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          if (await change(() => post(`packs/${encodeURIComponent(pack.id)}`, { name: name.value, author: author.value, version: version.value }))) close();
        },
      },
      h("label", { class: "field" }, "Name", name), h("label", { class: "field" }, "Author", author),
      h("label", { class: "field" }, "Version", version),
      h("button", { type: "submit", class: "primary" }, "Save"));
    });
  }

  // Asks twice, since its file is deleted for good.
  async function confirmDelete(pack) {
    const file = `/api/packs/${encodeURIComponent(pack.id)}/file`;
    if (!await ask(`Delete ${pack.name}?`, (answer) => [
      h("p", {}, "Characters that reference this pack will keep their choices, but may not work correctly without it."),
      h("p", {}, "This is permanent. Consider exporting a version first."),
      h("div", { class: "row" },
        h("button", { type: "button", class: "primary danger", onclick: () => answer(true) }, "Delete"),
        h("a", { class: "button", href: file, download: "" }, "Export")),
    ])) return;
    if (!await ask(`Delete ${pack.name} for good?`, (answer) => [
      h("p", {}, "This can't be undone."),
      h("button", { type: "button", class: "primary danger", onclick: () => answer(true) }, "Delete for good"),
    ])) return;
    await change(() => remove(`packs/${encodeURIComponent(pack.id)}`));
  }

  const setEnabled = (packs, isEnabled) => change(() => post("packs/enabled", { packs: packs.map((x) => x.id), isEnabled }));

  const plural = (count, one, many) => `${count.toLocaleString()} ${count === 1 ? one : many}`;

  function row(pack) {
    const facts = [
      plural(pack.entryCount, "entry", "entries"), pack.author && `by ${pack.author}`, pack.version && `version ${pack.version}`, pack.kind === "srd" && "built in, always on", !pack.isEnabled && "turned off",
    ].filter(Boolean).join(" · ");
    return h("li", { class: "stacked" },
      h("div", { class: "row" },
        pack.kind !== "srd" && h("input", {
          type: "checkbox", checked: pack.isEnabled, "data-key": `use ${pack.id}`, "aria-label": `Use ${pack.name}`, title: pack.isEnabled ? "Turn off" : "Turn on",
          onchange: async (event) => { if (!await setEnabled([pack], event.target.checked)) render(); },
        }),
        pack.isEnabled ? h("a", { class: "grow", href: `/content?source=${encodeURIComponent(pack.id)}` }, pack.name) : h("span", { class: "grow muted" }, pack.name),
        h("div", { class: "row" },
          pack.kind === "homebrew" && h("button", { type: "button", "aria-label": `Rename ${pack.name}`, onclick: () => edit(pack) }, "Rename"),
          pack.kind !== "srd" && h("button", { type: "button", "aria-label": `Make a copy of ${pack.name}`, onclick: () => copy(pack) }, "Make a copy"),
          h("a", { class: "button", href: `/api/packs/${encodeURIComponent(pack.id)}/file`, download: "", "aria-label": `Export ${pack.name}` }, "Export"),
          pack.kind !== "srd" && h("button", { type: "button", class: "danger", "aria-label": `Delete ${pack.name}`, onclick: () => confirmDelete(pack) }, "Delete"))),
      h("div", { class: "muted small" }, facts),
      pack.isEnabled && !pack.isInUse && h("p", { class: "issue" }, "Not in use, because of the problems above."));
  }

  function group(title, hint, packs, ...rest) {
    const optional = packs.filter((x) => x.kind !== "srd");
    return h("section", { class: "panel", "aria-label": title }, h("h2", {}, title), hint && h("p", { class: "muted small" }, hint),
      packs.length > 0 && h("ul", { class: "packs" }, packs.map((x) => row(x))),
      h("div", { class: "row" }, rest,
        optional.length > 1 && [[true, "Turn all on"], [false, "Turn all off"]].map(([isEnabled, label]) => h("button", {
          type: "button", "data-key": `${label} ${title}`, "aria-label": `${label}: ${title}`, disabled: optional.every((x) => x.isEnabled === isEnabled),
          onclick: () => setEnabled(optional, isEnabled),
        }, label))));
  }

  function render() {
    redraw(page, [
      h("div", { class: "row" }, h("h1", { class: "grow" }, "Packs"),
        h("button", { type: "button", class: "primary", "data-key": "import", onclick: () => file.click() }, "Import packs…"), file),
      h("p", {}, "All content comes in packs. To share one, export it: that saves a file that someone else can import here."),
      h("p", {}, "Clear a pack's checkbox to turn it off for every character. They keep what they picked from it, for when it's back on."),
      list.problems.length > 0 && h("div", { class: "warnings", role: "alert" }, h("strong", {}, "Some content couldn't be used"),
        h("ul", {}, list.problems.map((x) => h("li", {}, `${x.source}: `, issueTexts(x.issues).join("; "))))),
      group("Homebrew", "What you make goes in one of these. Only these can be edited.", list.packs.filter((x) => x.kind === "homebrew"),
        h("button", { type: "button", "data-key": "new-pack", onclick: () => newPack(() => refresh()) }, "New pack…")),
      group("Books", "Read-only. To change something, make a copy.", list.packs.filter((x) => x.kind !== "homebrew")),
      h("p", { class: "muted small" }, "Files are in ", h("code", {}, list.directory)),
    ]);
  }

  render();
  return page;
}
