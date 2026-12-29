// Keeps text as it's typed. macOS also goes by these for smart quotes.
const asTyped = {
  autocomplete: "off", autocorrect: "off", autocapitalize: "off", spellcheck: "false", writingsuggestions: "false",
};

const isTextBox = (tag, type = "text") => tag === "textarea" || (tag === "input" && ["text", "search"].includes(type));

// Creates an element. Properties starting with "on" are event listeners, and
// strings become text, never HTML.
export function h(tag, properties, ...children) {
  const element = document.createElement(tag);
  const all = isTextBox(tag, properties?.type) ? { ...asTyped, ...properties } : properties ?? {};
  for (const [name, value] of Object.entries(all)) {
    if (value === undefined || value === null || value === false) continue;
    if (name.startsWith("on")) element.addEventListener(name.slice(2), value);
    else if (name === "value") {
      element.value = value;
      if ("defaultValue" in element) element.defaultValue = value;
    }
    else element.setAttribute(name, value === true ? "" : value);
  }
  element.append(...children.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
  return element;
}

// Shows a dialog. `build` gets a function that closes it.
// `mayClose` can keep it open when the player closes it without finishing.
export function showDialog(title, build, { mayClose = () => true } = {}) {
  const dialog = h("dialog", { "aria-label": title });
  const close = () => dialog.close();
  const dismiss = () => { if (mayClose()) close(); };
  dialog.append(
    h("header", {},
      h("h2", {}, title),
      h("button", { type: "button", class: "plain", "aria-label": "Close", onclick: dismiss }, "✕")),
    h("div", { class: "dialog-body" }, build(close)),
  );
  dialog.addEventListener("close", () => dialog.remove());
  // A click on the dialog itself is on its backdrop.
  dialog.addEventListener("click", (event) => { if (event.target === dialog) dismiss(); });
  dialog.addEventListener("cancel", (event) => { if (event.target === dialog && !mayClose()) event.preventDefault(); });
  document.body.append(dialog);
  dialog.showModal();
  dialog.querySelector(".dialog-body input, .dialog-body button.primary")?.focus();
  return dialog;
}

// Buttons replaced between a press and its release would miss the click.
let isPressed = false;
let waiting;
// The `data-key` of what was last pressed, which might not have the focus.
let pressed;
export function watchPresses() {
  document.addEventListener("pointerdown", (event) => {
    isPressed = true;
    pressed = event.target.closest("main [data-key]")?.dataset.key ?? pressed;
  }, true);
  // Safari ends a drag with only a `dragend`.
  for (const name of ["pointerup", "pointercancel", "dragend"]) {
    document.addEventListener(name, () => setTimeout(() => {
      isPressed = false;
      waiting?.();
    }), true);
  }
}

// Closes a `details.popover` with a press anywhere else, or Escape.
export function watchPopovers() {
  const close = (isOutside) => {
    for (const popover of document.querySelectorAll("details.popover[open]")) {
      if (!isOutside(popover)) continue;
      popover.open = false;
      if (popover.contains(document.activeElement)) popover.querySelector("summary").focus();
    }
  };
  document.addEventListener("pointerdown", ({ target }) => close((x) => !x.contains(target)));
  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && !document.querySelector("dialog[open]")) close(() => true);
  });
}

// Draws a page again, keeping the keyboard's place and what's open. Elements
// say which they are with `data-key`, and what's next if they go away with
// `data-next`. Lists that scroll have a `data-scroll`.
export function redraw(page, children) {
  waiting = isPressed ? () => redraw(page, children) : undefined;
  if (isPressed) return;
  const active = document.activeElement;
  const focused = active?.getAttribute?.("data-key");
  const find = (key) => key && page.querySelector(`[data-key="${CSS.escape(key)}"]`);
  // What the player is using stays where it is on the screen.
  const anchor = find(focused) ?? find(pressed);
  const anchorKeys = [anchor?.dataset.key, anchor?.dataset.next, anchor?.closest("details[data-key]")?.dataset.key];
  const anchorTop = anchor?.getBoundingClientRect().top;
  const typed = "defaultValue" in (active ?? {}) && active.value !== active.defaultValue ? active.value : undefined;
  // Number fields don't say what's selected.
  const selection = active?.type === "text" ? [active.selectionStart, active.selectionEnd] : undefined;
  const scrolled = [...page.querySelectorAll("[data-scroll]")].map((x) => [x.dataset.scroll, x.scrollTop]);
  const open = new Set([...page.querySelectorAll("details[open][data-key]")].map((x) => x.dataset.key));
  page.replaceChildren(...children.flat(Infinity).filter(Boolean));
  for (const details of page.querySelectorAll("details")) {
    if (open.has(details.dataset.key)) details.open = true;
  }
  for (const [name, top] of scrolled) {
    const list = page.querySelector(`[data-scroll="${name}"]`);
    if (list) list.scrollTop = top;
  }
  const moved = anchorKeys.map((key) => find(key)).find(Boolean);
  if (moved) {
    const room = document.documentElement.scrollHeight - innerHeight - scrollY;
    // WebKit puts dialogs and clicks in the wrong place if it's asked to scroll
    // past the end.
    window.scrollBy(0, Math.min(moved.getBoundingClientRect().top - anchorTop, room));
  }
  // Forms are moved instead of being replaced.
  if (page.contains(active)) {
    active.focus({ preventScroll: true });
    return;
  }
  const replacement = find(focused) ?? find(active?.dataset?.next);
  if (!replacement) return;
  replacement.focus({ preventScroll: true });
  if (typed !== undefined && typed !== replacement.value) keepTyping(replacement, typed);
  if (selection && replacement.type === "text") replacement.setSelectionRange(...selection);
  else if (typed === undefined && replacement.type === "number") replacement.select();
}

// Puts back what was being typed. The browser doesn't know that it changed, so
// this says so when the player leaves the field.
function keepTyping(input, value) {
  input.value = value;
  let isSent = false;
  input.addEventListener("change", () => { isSent = true; });
  input.addEventListener("blur", () => { if (!isSent) input.dispatchEvent(new Event("change", { bubbles: true })); }, { once: true });
}

let toastTimer;
export function toast(message) {
  document.querySelector(".toast")?.remove();
  clearTimeout(toastTimer);
  const element = h("div", { class: "toast", role: "alert" }, message);
  // Dialogs cover everything outside them.
  (document.querySelector("dialog[open]:last-of-type") ?? document.body).append(element);
  toastTimer = setTimeout(() => element.remove(), 5000);
}

// A number of uses, or the same as text. 99 means unlimited.
export const uses = (count) => (Number(count) === 99 ? "Unlimited" : String(count));

export function signed(number) {
  return number < 0 ? `−${-number}` : `+${number}`;
}
