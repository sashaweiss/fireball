// The list of characters.
import { get, imageURL, post } from "./api.js";
import { h, redraw, showDialog, toast } from "./dom.js";
import { issueTexts } from "./schema.js";

export async function charactersPage() {
  const page = h("main", { class: "narrow" });
  let { characters, problems } = await get("characters");

  const input = h("input", { type: "text", "aria-label": "Name", placeholder: "Name", required: true });
  const create = async (event) => {
    event.preventDefault();
    try {
      const sheet = await post("characters", { name: input.value });
      location.href = `/characters/${sheet.id}/build`;
    } catch (error) {
      toast(error.message);
    }
  };
  const form = h("form", { class: "row", onsubmit: create }, input, h("button", { type: "submit", class: "primary" }, "New character"));

  const file = h("input", { type: "file", accept: ".json,application/json", multiple: true, hidden: true, onchange: () => importFiles([...file.files]) });

  async function importFiles(files) {
    // Picking the same file again counts as a change.
    file.value = "";
    for (const x of files) await importFile(x);
  }

  async function importFile(x) {
    try {
      const character = JSON.parse(await x.text());
      if (Array.isArray(character?.entries)) {
        showDialog(`Couldn't import ${x.name}`, () => h("p", {}, "It's a pack, not a character. You can import it on the ", h("a", { href: "/content/packs" }, "Packs page"), "."));
        return;
      }
      const { isAdded, existing, name } = await post("characters/import", character);
      if (isAdded) await added(`Added ${name}`);
      else askAboutExisting(x, character, existing);
    } catch (error) {
      showDialog(`Couldn't import ${x.name}`, () => {
        if (error instanceof SyntaxError) return h("p", {}, "It isn't a Fireball character.");
        if (!error.issues) return h("p", {}, error.message);
        return [
          h("p", {}, "It isn't a Fireball character, or it's damaged."),
          h("p", { class: "muted small" }, issueTexts(error.issues).join("; ")),
        ];
      });
    }
  }

  async function added(message) {
    ({ characters, problems } = await get("characters"));
    render();
    toast(message);
  }

  function askAboutExisting(x, character, existing) {
    showDialog(`You already have ${existing}`, (close) => {
      const finish = async (method, message) => {
        try {
          const { name } = await post(`characters/${method}`, character);
          close();
          await added(`${message} ${name}`);
        } catch (error) {
          toast(error.message);
        }
      };
      return [
        h("p", {}, `Replacing it uses the version in ${x.name}, and loses any changes made to the one you have. To have both, add this one as a copy.`),
        h("div", { class: "row" },
          h("button", { type: "button", class: "primary", onclick: () => finish("copy", "Added") }, "Add as a copy"),
          h("button", { type: "button", onclick: () => finish("replace", "Replaced") }, "Replace it")),
      ];
    });
  }

  function render() {
    redraw(page, [
      h("div", { class: "row" }, h("h1", { class: "grow" }, "Characters"),
        h("button", { type: "button", "data-key": "import", onclick: () => file.click() }, "Import a character…"), file),
      problems.length > 0 && h("div", { class: "warnings", role: "alert" }, h("strong", {}, "Some characters couldn't be used"),
        h("ul", {}, problems.map((x) => h("li", {}, `${x.source}: `, issueTexts(x.issues).join("; "))))),
      characters.length
        ? h("ul", { class: "cards" }, characters.map((character) => h("li", {},
          h("a", { class: "grow", href: `/characters/${character.id}`, "data-key": `open ${character.id}` },
            character.portrait && h("img", { class: "portrait", src: imageURL(character.portrait), alt: "" }),
            h("span", {}, h("strong", {}, character.name), h("span", { class: "muted" }, character.description))),
          h("a", { class: "button", href: `/api/characters/${character.id}/file`, download: "", "data-key": `export ${character.id}`, "aria-label": `Export ${character.name}` }, "Export"))))
        : h("p", { class: "muted empty" }, "No characters yet."),
      form,
    ]);
  }

  render();
  return page;
}
