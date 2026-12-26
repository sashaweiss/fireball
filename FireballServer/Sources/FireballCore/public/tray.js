// The dice tray: recent rolls, and rolls typed in by hand.
import { h, signed, toast } from "./dom.js";
import { combineModes, rollD20, rollDice } from "./dice.js";

const historyLimit = 50;
let mode = "normal";
let log;

function show(label, detail, total, note) {
  const entry = h("li", { class: note ? `roll ${note.kind}` : "roll" },
    h("span", { class: "roll-label" }, label),
    h("strong", { class: "roll-total" }, String(total)),
    h("span", { class: "roll-detail" }, detail),
    note && h("span", { class: "roll-note" }, note.text));
  log.prepend(entry);
  while (log.children.length > historyLimit) log.lastChild.remove();
  document.querySelector(".tray-latest").textContent = ` · ${label}: ${total}`;
  // On a small screen it would cover the sheet.
  if (matchMedia("(min-width: 900px)").matches) document.querySelector(".tray").classList.add("open");
}

// Rolls a d20 test with the tray's advantage setting, then resets it. `rollMode`
// is the sheet's own. Only attacks have `criticalFrom`.
export function rollTest(label, bonus, { rollMode, criticalFrom } = {}) {
  const combined = combineModes(rollMode?.mode ?? "normal", mode);
  const result = rollD20(bonus, { mode: combined });
  const rolls = result.rolls.length === 1 ? `${result.kept}` : `${result.rolls.join(", ")} → ${result.kept}`;
  const suffix = combined === "normal" ? "" : ` with ${combined}`;
  let note = null;
  if (criticalFrom && result.kept >= criticalFrom) note = { kind: "good", text: "Critical hit!" };
  if (criticalFrom && result.kept === 1) note = { kind: "bad", text: "Miss" };
  const extra = rollMode?.bonus ? rollDice(rollMode.bonus) : null;
  const detail = [`d20 (${rolls})`, signed(bonus), extra && `+ ${rollMode.bonus} (${extra.total})`];
  show(`${label}${suffix}`, detail.filter(Boolean).join(" "), result.total + (extra?.total ?? 0), note);
  setMode("normal");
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
  show(label, [dice, bonus].filter(Boolean).join(" "), result.total, note);
  return result;
}

function setMode(value) {
  mode = value;
  for (const input of document.querySelectorAll(".tray input[name=mode]")) {
    input.checked = input.value === value;
  }
}

export function createTray() {
  log = h("ol", { class: "rolls", "aria-live": "polite", "aria-label": "Recent rolls" });
  const input = h("input", {
    type: "text", placeholder: "2d6 + 3", "aria-label": "Dice to roll", autocomplete: "off",
  });
  const roll = (text) => {
    if (rollAmount(text, text)) input.value = "";
  };
  const modes = ["normal", "advantage", "disadvantage"].map((value) => h("label", {},
    h("input", {
      type: "radio", name: "mode", value, checked: value === "normal", onchange: () => setMode(value),
    }), value[0].toUpperCase() + value.slice(1)));
  const tray = h("aside", { class: "tray", "aria-label": "Dice" },
    h("button", {
      type: "button", class: "tray-toggle", onclick: () => tray.classList.toggle("open"),
    }, "Dice", h("span", { class: "tray-latest" })),
    h("div", { class: "tray-body" },
      h("fieldset", { class: "modes" }, h("legend", {}, "Next d20"), modes),
      h("div", { class: "quick" }, [4, 6, 8, 10, 12, 20, 100].map((sides) => h("button", {
        type: "button",
        onclick: () => (sides === 20 ? rollTest("d20", 0) : roll(`1d${sides}`)),
      }, `d${sides}`))),
      h("form", { onsubmit: (event) => { event.preventDefault(); roll(input.value); } },
        input, h("button", { type: "submit" }, "Roll")),
      log));
  return tray;
}
