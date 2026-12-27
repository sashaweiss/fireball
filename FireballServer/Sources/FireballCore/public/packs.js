// The page for managing packs of content: books and homebrew.
import { get, post, remove } from "./api.js";
import { h, redraw, showDialog, toast } from "./dom.js";

// Asks for a new pack's name, makes it, and calls `onMade` with its ID.
export function newPack(onMade) {
  showDialog("New pack", (close) => {
    const name = h("input", { type: "text", "aria-label": "Name", placeholder: "Such as My Campaign", autocomplete: "off" });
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

  const file = h("input", { type: "file", accept: ".json,application/json", multiple: true, hidden: true, onchange: () => importFiles([...file.files]) });

  async function importFiles(files) {
    // Picking the same file again counts as a change.
    file.value = "";
    for (const x of files) {
      try {
        await importPack(x);
      } catch (error) {
        showDialog(`Couldn't import ${x.name}`, () => h("p", {}, error instanceof SyntaxError ? "It isn't a Fireball pack." : error.message));
      }
    }
    await refresh();
  }

  async function importPack(x) {
    const pack = JSON.parse(await x.text());
    const { isAdded, existing, name } = await post("packs/import", pack);
    if (isAdded) return toast(`Added ${name}`);
    return showDialog(`Replace ${existing}?`, (close) => [
      h("p", {}, `You already have this pack. Replacing it uses the version in ${x.name}, and loses any changes made to homebrew in the one you have.`),
      h("button", { type: "button", class: "primary", onclick: () => { close(); change(() => post("packs/replace", pack)); } }, "Replace it"),
    ]);
  }

  function edit(pack) {
    showDialog(pack.name, (close) => {
      const name = h("input", { type: "text", value: pack.name });
      const author = h("input", { type: "text", value: pack.author ?? "" });
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          if (await change(() => post(`packs/${pack.id}`, { name: name.value, author: author.value }))) close();
        },
      },
      h("label", { class: "field" }, "Name", name), h("label", { class: "field" }, "Author", author),
      h("button", { type: "submit", class: "primary" }, "Save"));
    });
  }

  function confirmRemove(pack) {
    showDialog(`Remove ${pack.name}?`, (close) => [
      h("p", {}, "Characters that use it keep their choices, but those won't do anything until it's back."),
      h("p", {}, "The file isn't deleted. It moves to the “removed” folder, and you can import it again from there."),
      h("button", { type: "button", class: "primary danger", onclick: async () => {
        if (await change(() => remove(`packs/${pack.id}`))) close();
      } }, "Remove"),
    ]);
  }

  const setEnabled = (packs, isEnabled) => change(() => post("packs/enabled", { packs: packs.map((x) => x.id), isEnabled }));

  const plural = (count, one, many) => `${count.toLocaleString()} ${count === 1 ? one : many}`;

  const changes = (pack) => `you changed ${plural(pack.editCount, "entry", "entries")}`;

  function row(pack) {
    const facts = [
      plural(pack.entryCount, "entry", "entries"), pack.author && `by ${pack.author}`, pack.kind === "srd" && "built in, always on", !pack.isEnabled && "turned off",
    ].filter(Boolean).join(" · ");
    return h("li", { class: "stacked" },
      h("div", { class: "row" },
        pack.kind !== "srd" && h("input", {
          type: "checkbox", checked: pack.isEnabled, "data-key": `use ${pack.id}`, "aria-label": `Use ${pack.name}`, title: pack.isEnabled ? "Turn off" : "Turn on",
          onchange: async (event) => { if (!await setEnabled([pack], event.target.checked)) render(); },
        }),
        pack.isEnabled ? h("a", { class: "grow", href: `/content?source=${encodeURIComponent(pack.id)}` }, pack.name) : h("span", { class: "grow muted" }, pack.name),
        pack.kind === "homebrew" && h("button", { type: "button", "aria-label": `Rename ${pack.name}`, onclick: () => edit(pack) }, "Rename"),
        h("a", { class: "button", href: `/api/packs/${pack.id}/file`, download: "", "aria-label": `Export ${pack.name}` }, "Export"),
        pack.kind !== "srd" && h("button", { type: "button", "aria-label": `Remove ${pack.name}`, onclick: () => confirmRemove(pack) }, "Remove")),
      h("div", { class: "muted small" }, facts,
        pack.editCount > 0 && [" · ", pack.isEnabled ? h("a", { href: "/content?source=edited" }, changes(pack)) : changes(pack)]),
      pack.isEnabled && !pack.isInUse && h("p", { class: "issue" }, "Not in use, because of the problems above."));
  }

  function group(title, hint, packs, ...rest) {
    const optional = packs.filter((x) => x.kind !== "srd");
    return h("section", { class: "panel", "aria-label": title }, h("h2", {}, title), h("p", { class: "muted small" }, hint),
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
        h("button", { type: "button", class: "primary", "data-key": "import", onclick: () => file.click() }, "Import a pack…"), file),
      h("p", {}, "All content comes in packs. To share one, export it: that saves a file that someone else can import here."),
      h("p", {}, "Clear a pack's checkbox to turn it off for every character. They keep what they picked from it, for when it's back on."),
      list.problems.length > 0 && h("div", { class: "warnings", role: "alert" }, h("strong", {}, "Some content couldn't be used"),
        h("ul", {}, list.problems.map((x) => h("li", {}, `${x.source}: `, x.issues.slice(0, 5).map((y) => [y.path, y.message].filter(Boolean).join(": ")).join("; "))))),
      group("Homebrew", "What you make goes in one of these.", list.packs.filter((x) => x.kind === "homebrew"),
        h("button", { type: "button", "data-key": "new-pack", onclick: () => newPack(() => refresh()) }, "New pack…")),
      group("Books", "Changes you make to these are kept separately, so they aren't in what you export. They're kept while a book is off, too.", list.packs.filter((x) => x.kind !== "homebrew")),
      h("p", { class: "muted small" }, "Files are in ", h("code", {}, list.directory)),
    ]);
  }

  render();
  return page;
}
