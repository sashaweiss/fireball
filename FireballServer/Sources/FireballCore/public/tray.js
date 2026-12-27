// The dice tray: recent rolls, and rolls typed in by hand.
import { h, signed, toast } from "./dom.js";
import { rollD20, rollDice } from "./dice.js";

const historyLimit = 50;
const popupDuration = 6000;
let log;
let tray;
let popup;
let popupTimer;

// Shows a roll in the tray, and in a popup if that's closed. `describe` returns
// its parts, and is called again with a function to update them if it changes.
function show(describe) {
  const item = h("li", {});
  const inPopup = h("div", {});
  const update = (focused) => {
    const { label, detail, total, note, controls } = describe(update);
    const className = note ? `roll ${note.kind}` : "roll";
    for (const element of [item, inPopup]) {
      const hadFocus = element.contains(document.activeElement);
      element.className = className;
      element.replaceChildren(...[
        h("span", { class: "roll-label" }, label),
        h("strong", { class: "roll-total" }, String(total)),
        h("span", { class: "roll-detail" }, detail),
        note && h("span", { class: "roll-note" }, note.text),
        controls?.(),
      ].filter(Boolean));
      if (hadFocus) element.querySelector(`[value="${focused}"]`)?.focus();
    }
    if (log.firstChild === item) document.querySelector(".tray-latest").textContent = ` · ${label}: ${total}`;
    if (popup.contains(inPopup)) hideLater();
  };
  log.prepend(item);
  while (log.children.length > historyLimit) log.lastChild.remove();
  if (!tray.classList.contains("open")) popup.replaceChildren(inPopup);
  update();
}

// Waits while the player is on it.
function hideLater() {
  clearTimeout(popupTimer);
  popupTimer = setTimeout(() => {
    if (popup.matches(":hover, :has(:focus-visible)")) hideLater();
    else popup.replaceChildren();
  }, popupDuration);
}

function setOpen(isOpen) {
  tray.classList.toggle("open", isOpen);
  const toggle = tray.querySelector(".tray-toggle");
  toggle.setAttribute("aria-expanded", String(isOpen));
  if (!isOpen) return;
  if (popup.contains(document.activeElement)) toggle.focus();
  popup.replaceChildren();
}

// Rolls a d20 test. `rollMode` is the sheet's own, which the player can change
// afterwards. Only attacks have `criticalFrom`.
export function rollTest(label, bonus, { rollMode, criticalFrom } = {}) {
  let mode = rollMode?.mode ?? "normal";
  const minimum = rollMode?.minimum ?? 1;
  let result = rollD20(bonus, { mode, minimum });
  const extra = rollMode?.bonus ? rollDice(rollMode.bonus) : null;
  show((update) => {
    const { rolls, die, kept, total } = result;
    const raised = kept > die && ` counts as ${kept}`;
    let note = null;
    if (criticalFrom && kept >= criticalFrom) note = { kind: "good", text: "Critical hit!" };
    if (criticalFrom && kept === 1) note = { kind: "bad", text: "Miss" };
    const keptIndex = rolls.indexOf(die);
    const dice = mode === "normal" ? [`(${die})`, raised] : [
      h("span", { class: "sr-only" }, `(${rolls.join(" and ")}, keeping ${die})`),
      h("span", { "aria-hidden": "true" }, rolls.map((x, index) => h("span", { class: index === keptIndex ? "die kept" : "die" }, String(x)))),
      raised,
    ];
    const setMode = (value) => {
      mode = mode === value ? "normal" : value;
      result = rollD20(bonus, { mode, rolls, minimum });
      update(value);
    };
    return {
      label: mode === "normal" ? label : `${label} with ${mode}`,
      detail: ["d20 ", dice, ` ${signed(bonus)}`, extra && ` + ${rollMode.bonus} (${extra.total})`].flat().filter(Boolean),
      total: total + (extra?.total ?? 0),
      note,
      controls: () => h("div", { class: "roll-modes", role: "group", "aria-label": "Roll a second d20" },
        ["advantage", "disadvantage"].map((value) => h("button", {
          type: "button", value, "aria-pressed": String(mode === value), onclick: () => setMode(value),
        }, value[0].toUpperCase() + value.slice(1)))),
    };
  });
}

export function rollAmount(label, amount, options = {}) {
  const result = rollDice(amount, options);
  if (!result) {
    toast(`Can't roll “${amount}”. Try something like 2d6 + 3.`);
    return null;
  }
  const dice = result.groups.map(({ rolls, sides, sign }) =>
    `${sign < 0 ? "−" : ""}${rolls.length}d${sides} (${rolls.join(", ")})`).join(" + ");
  const bonus = result.bonus ? signed(result.bonus) : "";
  const note = options.critical ? { kind: "good", text: "Critical" } : null;
  show(() => ({ label, detail: [dice, bonus].filter(Boolean).join(" "), total: result.total, note }));
  return result;
}

export function createTray() {
  log = h("ol", { class: "rolls", "aria-live": "polite", "aria-label": "Recent rolls" });
  const input = h("input", {
    type: "text", placeholder: "2d6 + 3", "aria-label": "Dice to roll", autocomplete: "off",
  });
  const roll = (text) => {
    if (rollAmount(text, text)) input.value = "";
  };
  popup = h("div", { class: "roll-popup", role: "status" });
  tray = h("aside", { class: "tray", "aria-label": "Dice" },
    popup,
    h("button", {
      type: "button", class: "tray-toggle", "aria-expanded": "false",
      onclick: () => setOpen(!tray.classList.contains("open")),
    }, "Dice", h("span", { class: "tray-latest" })),
    h("div", { class: "tray-body" },
      h("div", { class: "quick" }, [4, 6, 8, 10, 12, 20, 100].map((sides) => h("button", {
        type: "button",
        onclick: () => (sides === 20 ? rollTest("d20", 0) : roll(`1d${sides}`)),
      }, `d${sides}`))),
      h("form", { onsubmit: (event) => { event.preventDefault(); roll(input.value); } },
        input, h("button", { type: "submit" }, "Roll")),
      log));
  return tray;
}
