// Creates an element. Properties starting with "on" are event listeners, and
// strings become text, never HTML.
export function h(tag, properties, ...children) {
  const element = document.createElement(tag);
  for (const [name, value] of Object.entries(properties ?? {})) {
    if (value === undefined || value === null || value === false) continue;
    if (name.startsWith("on")) element.addEventListener(name.slice(2), value);
    else if (name === "value") element.value = value;
    else element.setAttribute(name, value === true ? "" : value);
  }
  element.append(...children.flat(Infinity).filter((x) => x !== null && x !== undefined && x !== false));
  return element;
}

// Shows a dialog. `build` gets a function that closes it.
export function showDialog(title, build) {
  const dialog = h("dialog", { "aria-label": title });
  const close = () => dialog.close();
  dialog.append(
    h("header", {},
      h("h2", {}, title),
      h("button", { type: "button", class: "plain", "aria-label": "Close", onclick: close }, "✕")),
    h("div", { class: "dialog-body" }, build(close)),
  );
  dialog.addEventListener("close", () => dialog.remove());
  // A click on the dialog itself is on its backdrop.
  dialog.addEventListener("click", (event) => { if (event.target === dialog) close(); });
  document.body.append(dialog);
  dialog.showModal();
  dialog.querySelector(".dialog-body input, .dialog-body button.primary")?.focus();
  return dialog;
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

export function signed(number) {
  return number < 0 ? `−${-number}` : `+${number}`;
}
