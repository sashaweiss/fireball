// The list of characters.
import { get, post } from "./api.js";
import { h, toast } from "./dom.js";

export async function charactersPage() {
  const characters = await get("characters");
  const input = h("input", { type: "text", "aria-label": "Name", placeholder: "Name", required: true });
  const create = async (event) => {
    event.preventDefault();
    try {
      const sheet = await post("characters", { name: input.value });
      const common = { type: "proficiency", proficiency: "language.Common" };
      await post(`characters/${sheet.id}/grants`, { grants: [common] });
      location.href = `/characters/${sheet.id}/build`;
    } catch (error) {
      toast(error.message);
    }
  };
  return h("main", { class: "narrow" },
    h("h1", {}, "Characters"),
    characters.length
      ? h("ul", { class: "cards" }, characters.map((character) => h("li", {},
        h("a", { href: `/characters/${character.id}` },
          h("strong", {}, character.name),
          h("span", { class: "muted" }, character.description)))))
      : h("p", { class: "muted" }, "No characters yet."),
    h("form", { class: "row", onsubmit: create }, input, h("button", { type: "submit", class: "primary" }, "New character")));
}
