// The way back to the character that the player came to Content from.
import { get, post } from "./api.js";
import { h, redraw, toast } from "./dom.js";
import { itemKinds } from "./schema.js";
import { chooseBase } from "./sheet.js";

// Each tab has its own.
const key = "characterPage";

// Keeps which character's page this is, if any. The rest of Content leaves that
// alone, and the list of characters forgets it.
export function trackCharacter() {
  if (/^\/characters\/./.test(location.pathname)) sessionStorage.setItem(key, location.pathname);
  else if (!location.pathname.startsWith("/content")) sessionStorage.removeItem(key);
}

// Null if they didn't come from a character. `entryID` is what they're editing,
// which they can add to the character if it's an item.
export async function backBar(entryID) {
  const path = sessionStorage.getItem(key);
  if (!path) return null;
  const id = path.split("/")[2];
  const bar = h("nav", { class: "row back", "aria-label": "Character" });
  const response = entryID && await get(`entries/${entryID}`).catch(() => undefined);
  // One with issues isn't in use.
  const canAdd = response?.isHomebrew && !response.issues && itemKinds.includes(response.entry.details.kind);
  let isAdding = false;

  const update = async () => {
    // It might be gone, or have another name now.
    const sheet = await get(`characters/${id}`).catch(() => undefined);
    if (!isAdding) render(sheet);
  };

  const render = (sheet) => {
    const isCarried = sheet?.inventory.some((x) => x.entry === entryID);
    redraw(bar, sheet ? [
      h("a", { class: "button", href: path, "data-key": "back" }, `Back to ${sheet.name}`),
      canAdd && (isCarried ? h("span", { class: "muted", role: "status" }, "✓ In their inventory")
        : h("button", { type: "button", "data-key": "add", "data-next": "back", disabled: isAdding, onclick: () => add(sheet) }, `Add to ${sheet.name}`)),
    ] : []);
  };

  // Disables the button until `run` is done.
  const whileAdding = async (sheet, run) => {
    isAdding = true;
    render(sheet);
    await run();
    isAdding = false;
    await update();
  };

  const send = async (item, base) => {
    try {
      const { name } = await post(`characters/${id}/add-item`, { item, base, quantity: 1 });
      toast(`Added to ${name}`);
    } catch (error) {
      toast(error.message);
    }
  };

  const add = (sheet) => {
    if (isAdding) return;
    // Asking which kind it is only waits until the question shows.
    whileAdding(sheet, () => chooseBase(entryID, response.entry.name, (item, base) => whileAdding(sheet, () => send(item, base))));
  };

  await update();
  // Another tab might have changed the character.
  window.addEventListener("focus", update);
  return bar;
}
