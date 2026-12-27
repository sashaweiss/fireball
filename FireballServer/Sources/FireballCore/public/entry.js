// Shows a rules entry in a dialog.
import { get } from "./api.js";
import { h, showDialog, toast } from "./dom.js";
import { renderMarkdown } from "./markdown.js";

export const copyPath = (id) => `/content/new?copy=${encodeURIComponent(id)}`;

export async function openEntry(id) {
  try {
    const { entry, pack, isHomebrew } = await get(`entries/${id}`);
    showDialog(entry.name, () => [
      entry.text ? renderMarkdown(entry.text, openEntry) : h("p", { class: "muted" }, "No description."),
      h("p", { class: "row muted small" },
        h("span", { class: "grow" }, pack),
        isHomebrew && h("a", { href: `/content/edit/${id}` }, "Edit"),
        h("a", { href: copyPath(id) }, "Make a copy")),
    ]);
  } catch (error) {
    toast(error.message);
  }
}

// Shows part of an entry's text, such as what's about one option.
export const openText = (title, text) => showDialog(title, () => renderMarkdown(text, openEntry));
