// The character sheet.
import { get, post } from "./api.js";
import { h, showDialog, signed, toast } from "./dom.js";
import { renderMarkdown } from "./markdown.js";
import { rollAmount, rollTest } from "./tray.js";

const activationNames = {
  action: "Action", bonusAction: "Bonus Action", reaction: "Reaction", free: "No action", minutes: "Takes minutes",
};
const triggerNames = { shortRest: "Short Rest", longRest: "Long Rest", dawn: "dawn" };
const capitalize = (text) => text[0].toUpperCase() + text.slice(1);

export async function openEntry(id) {
  try {
    const { entry, pack } = await get(`entries/${id}`);
    showDialog(entry.name, () => [
      entry.text ? renderMarkdown(entry.text, openEntry) : h("p", { class: "muted" }, "No description."),
      h("p", { class: "muted small" }, pack),
    ]);
  } catch (error) {
    toast(error.message);
  }
}

// A number that shows what it's made of on hover or focus.
function value({ total, parts }, { text = String(total), label, onclick } = {}) {
  const breakdown = parts.map((part, index) =>
    `${part.label} ${index === 0 ? part.amount : signed(part.amount)}`).join(", ");
  return h("button", {
    type: "button", class: onclick ? "value rollable" : "value", onclick,
    "aria-label": [label, text].filter(Boolean).join(" "), "aria-description": breakdown,
  }, text, breakdown && h("span", { class: "tip", "aria-hidden": "true" }, breakdown));
}

function section(title, className, ...children) {
  return h("section", { class: `panel ${className}`, "aria-label": title }, h("h2", {}, title), children);
}

export async function sheetPage(id) {
  const page = h("main", { class: "sheet" });
  let sheet = await get(`characters/${id}`);

  // Sends a change, and shows the sheet it results in.
  async function change(name, body) {
    try {
      sheet = await post(`characters/${id}/${name}`, body);
      render();
      return true;
    } catch (error) {
      toast(error.message);
      return false;
    }
  }

  function render() {
    // Keeps the keyboard's place, and which features are open.
    const focused = document.activeElement?.getAttribute?.("data-key");
    const open = new Set([...page.querySelectorAll("details[open]")].map((x) => x.dataset.key));
    document.title = `${sheet.name} · Fireball`;
    page.replaceChildren(...content().filter(Boolean));
    for (const details of page.querySelectorAll("details")) {
      if (open.has(details.dataset.key)) details.open = true;
    }
    if (focused) page.querySelector(`[data-key="${CSS.escape(focused)}"]`)?.focus();
  }

  const content = () => [
    header(), warnings(), vitals(),
    h("div", { class: "columns" },
      h("div", { class: "column" }, abilities(), skills(), proficiencies()),
      h("div", { class: "column" }, attacks(), actions(), resources(), inventory()),
      h("div", { class: "column" }, features(), notes())),
  ];

  function header() {
    const link = (reference) => reference && h("button", {
      type: "button", class: "link", onclick: () => openEntry(reference.id),
    }, reference.name);
    const parts = [
      link(sheet.species), link(sheet.background),
      ...sheet.classes.map((c) => [link(c), ` ${c.level}`]),
    ].filter(Boolean);
    return h("header", { class: "sheet-header" },
      h("h1", {}, sheet.name),
      h("p", { class: "muted" }, parts.flatMap((part, index) => (index ? [" · ", part] : [part]))));
  }

  function warnings() {
    return sheet.warnings.length > 0 && h("ul", { class: "warnings", "aria-label": "Warnings" },
      sheet.warnings.map((warning) => h("li", {}, warning)));
  }

  // MARK: Vitals

  function vitals() {
    const stat = (label, content) => h("div", { class: "stat" }, h("span", { class: "stat-label" }, label), content);
    const { hitPoints } = sheet;
    const amount = h("input", {
      type: "number", min: 0, "aria-label": "Hit point amount", "data-key": "hp-amount", inputmode: "numeric",
    });
    const apply = (kind) => {
      if (amount.value === "") return amount.focus();
      return change("hit-points", { kind, amount: Number(amount.value) });
    };
    return h("div", { class: "vitals" },
      h("section", { class: "panel hit-points", "aria-label": "Hit Points" },
        h("div", { class: "hp-numbers" },
          h("strong", { class: hitPoints.current === 0 ? "hp-current down" : "hp-current" }, String(hitPoints.current)),
          h("span", { class: "muted" }, " / "), value(hitPoints.maximum, { label: "Maximum Hit Points" }),
          hitPoints.temporary > 0 && h("span", { class: "temporary" }, ` +${hitPoints.temporary} temporary`)),
        h("div", { class: "row" }, amount,
          h("button", { type: "button", "data-key": "hp-damage", onclick: () => apply("damage") }, "Damage"),
          h("button", { type: "button", "data-key": "hp-heal", onclick: () => apply("healing") }, "Heal"),
          h("button", { type: "button", "data-key": "hp-temporary", onclick: () => apply("temporary") }, "Temporary")),
        h("div", { class: "row" },
          h("button", { type: "button", onclick: shortRest }, "Short Rest"),
          h("button", { type: "button", onclick: longRest }, "Long Rest"),
          sheet.resources.some((r) => r.recovery.some((x) => x.on === "dawn"))
            && h("button", { type: "button", onclick: () => change("rest", { kind: "dawn" }) }, "Dawn"))),
      h("div", { class: "stats" },
        stat("Armor Class", value(sheet.armorClass, { label: "Armor Class" })),
        stat("Initiative", value(sheet.initiative, {
          label: "Initiative", text: signed(sheet.initiative.total),
          onclick: () => rollTest("Initiative", sheet.initiative.total),
        })),
        stat("Speed", value(sheet.speed, { label: "Speed", text: `${sheet.speed.total} ft.` })),
        stat("Proficiency", h("span", { class: "value" }, signed(sheet.proficiencyBonus))),
        stat("Passive Perception", h("span", { class: "value" }, String(sheet.passivePerception))),
        sheet.darkvision > 0 && stat("Darkvision", h("span", { class: "value" }, `${sheet.darkvision} ft.`))));
  }

  // Asks for the result of healing dice, already rolled but editable, so
  // physical dice work too.
  function askForHealing(title, amount, submit) {
    showDialog(title, (close) => {
      const input = h("input", {
        type: "number", min: 0, value: Math.max(0, rollAmount(title, amount)?.total ?? 0), "aria-label": "Hit Points regained",
      });
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          if (await submit(Number(input.value))) close();
        },
      },
      h("label", { class: "field" }, `Rolled ${amount}. Hit Points regained:`, input),
      h("button", { type: "submit", class: "primary" }, "Apply"));
    });
  }

  function shortRest() {
    const constitution = sheet.abilities.find((x) => x.id === "con").modifier;
    showDialog("Short Rest", (close) => {
      const counts = {};
      const healing = h("input", { type: "number", min: 0, value: 0, "aria-label": "Hit Points regained" });
      const spend = (c, label) => {
        const left = c.level - c.hitDiceUsed - (counts[c.id] ?? 0);
        if (left < 1) return;
        const amount = `1d${c.hitDie} ${constitution < 0 ? "-" : "+"} ${Math.abs(constitution)}`;
        const { total } = rollAmount("Hit Point Die", amount);
        counts[c.id] = (counts[c.id] ?? 0) + 1;
        healing.value = Number(healing.value) + Math.max(1, total);
        label.textContent = `${left - 1} left`;
      };
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          const body = { kind: "short", hitDice: counts, healing: Number(healing.value) };
          if (await change("rest", body)) close();
        },
      },
      h("p", {}, "Spend Hit Point Dice to regain Hit Points."),
      sheet.classes.map((c) => {
        const label = h("span", { class: "muted" }, `${c.level - c.hitDiceUsed} left`);
        return h("p", { class: "row" },
          h("button", { type: "button", onclick: () => spend(c, label) }, `Roll 1d${c.hitDie} (${c.name})`), label);
      }),
      h("label", { class: "field" }, "Hit Points regained:", healing),
      h("button", { type: "submit", class: "primary" }, "Finish Short Rest"));
    });
  }

  function longRest() {
    showDialog("Long Rest", (close) => [
      h("p", {}, "Regain all Hit Points and Hit Point Dice, and lose any temporary Hit Points. "
        + "Features that recharge on a rest do so."),
      h("button", {
        type: "button", class: "primary",
        onclick: async () => { if (await change("rest", { kind: "long" })) close(); },
      }, "Finish Long Rest"),
    ]);
  }

  // MARK: Abilities and skills

  const dot = (isProficient, isExpert) => h("span", {
    class: "dot", role: "img", "aria-label": isExpert ? "Expertise" : isProficient ? "Proficient" : "Not proficient",
  }, isExpert ? "◆" : isProficient ? "●" : "○");

  function abilities() {
    return section("Abilities", "abilities", h("ul", {}, sheet.abilities.map((ability) => {
      const name = ability.id.toUpperCase();
      return h("li", {},
        h("span", { class: "ability-name" }, name),
        h("button", {
          type: "button", class: "modifier rollable", "aria-label": `${name} check ${signed(ability.modifier)}`,
          onclick: () => rollTest(`${name} check`, ability.modifier),
        }, signed(ability.modifier)),
        value(ability.score, { label: `${name} score` }),
        h("span", { class: "save" }, dot(ability.isSaveProficient), "Save ",
          value(ability.save, {
            label: `${name} save`, text: signed(ability.save.total),
            onclick: () => rollTest(`${name} save`, ability.save.total),
          })));
    })));
  }

  function skills() {
    return section("Skills", "skills", h("ul", {}, sheet.skills.map((skill) => h("li", {},
      dot(skill.isProficient, skill.isExpert),
      h("span", { class: "grow" }, skill.name, h("span", { class: "muted small" }, ` ${skill.ability}`)),
      value(skill.bonus, {
        label: skill.name, text: signed(skill.bonus.total), onclick: () => rollTest(skill.name, skill.bonus.total),
      })))));
  }

  function proficiencies() {
    const rows = [
      ["Armor", sheet.proficiencies.armor], ["Weapons", sheet.proficiencies.weapons],
      ["Tools", sheet.proficiencies.tools], ["Languages", sheet.proficiencies.languages],
      ["Resistances", sheet.resistances.map(capitalize)],
    ].filter(([, list]) => list.length);
    return rows.length > 0 && section("Proficiencies", "proficiencies",
      h("dl", {}, rows.map(([name, list]) => [h("dt", {}, name), h("dd", {}, list.join(", "))])));
  }

  // MARK: Attacks, actions, and resources

  const damageButtons = (name, damage, withCritical) => [
    h("button", {
      type: "button", class: "rollable", "aria-label": `${name} damage ${damage.amount} ${damage.type}`,
      onclick: () => rollAmount(`${name} (${damage.type})`, damage.amount),
    }, `${damage.amount} ${damage.type}`),
    withCritical && h("button", {
      type: "button", class: "rollable", "aria-label": `${name} critical damage`,
      onclick: () => rollAmount(`${name} (${damage.type})`, damage.amount, { critical: true }),
    }, "Crit"),
  ];

  function attacks() {
    return section("Attacks", "attacks", h("ul", {}, sheet.attacks.map((attack) => {
      const name = attack.isTwoHanded && !attack.properties.includes("Two-Handed")
        ? `${attack.name} (two hands)` : attack.name;
      const details = [attack.range, ...attack.properties].filter(Boolean).join(", ");
      return h("li", { class: "stacked" },
        h("div", { class: "row" },
          h("span", { class: "grow" },
            attack.entry ? h("button", { type: "button", class: "link", onclick: () => openEntry(attack.entry) }, name) : name),
          value(attack.toHit, {
            label: `${name} to hit`, text: signed(attack.toHit.total),
            onclick: () => rollTest(name, attack.toHit.total, { isAttack: true }),
          }),
          damageButtons(name, attack.damage, true)),
        h("div", { class: "muted small" }, details,
          attack.mastery && [" · Mastery: ", h("button", {
            type: "button", class: "link", onclick: () => openEntry(attack.mastery.id),
          }, attack.mastery.name)]));
    })));
  }

  async function use(action) {
    if (action.healing) {
      askForHealing(action.name, action.healing.amount, (healing) => change("use", { action: action.id, healing }));
    } else if (await change("use", { action: action.id })) {
      toast(`Used ${action.name}`);
    }
  }

  function actions() {
    return sheet.actions.length > 0 && section("Actions", "actions", h("ul", {}, sheet.actions.map((action) =>
      h("li", { class: "stacked" },
        h("div", { class: "row" },
          h("span", { class: "grow" }, h("button", {
            type: "button", class: "link", onclick: () => openEntry(action.source.id),
          }, action.name)),
          action.toHit && value(action.toHit, {
            label: `${action.name} to hit`, text: signed(action.toHit.total),
            onclick: () => rollTest(action.name, action.toHit.total, { isAttack: true }),
          }),
          action.damage.map((damage) => damageButtons(action.name, damage, Boolean(action.toHit))),
          (action.costs.length > 0 || action.healing) && h("button", {
            type: "button", disabled: !action.isAvailable, "data-key": `use-${action.id}`,
            "aria-label": `Use ${action.name}`, onclick: () => use(action),
          }, "Use")),
        h("div", { class: "muted small" }, [
          activationNames[action.activation],
          action.save && `${action.save.ability.toUpperCase()} save DC ${action.save.dc}${action.save.isHalfOnSuccess ? ", half on success" : ""}`,
          action.healing && `Heals ${action.healing.amount}`,
          ...action.costs.map((cost) => `Costs ${cost.amount} ${cost.name}`),
        ].filter(Boolean).join(" · "))))));
  }

  function resources() {
    const dice = sheet.classes.map((c) => h("li", { class: "row" },
      h("span", { class: "grow" }, `Hit Point Dice (d${c.hitDie})`), h("span", {}, `${c.level - c.hitDiceUsed} / ${c.level}`)));
    const recovery = (resource) => resource.recovery.map((x) =>
      `${x.amount ?? "all"} on a ${triggerNames[x.on]}`.replace("on a dawn", "at dawn")).join(", ");
    return (sheet.resources.length > 0 || dice.length > 0) && section("Resources", "resources", h("ul", {},
      sheet.resources.map((resource) => {
        const left = resource.maximum - resource.used;
        const set = (used) => change("resource", { resource: resource.id, used });
        return h("li", { class: "stacked" },
          h("div", { class: "row" },
            h("span", { class: "grow" }, resource.name),
            h("button", {
              type: "button", disabled: left === 0, "aria-label": `Spend ${resource.name}`,
              "data-key": `spend-${resource.id}`, onclick: () => set(resource.used + 1),
            }, "−"),
            h("span", { class: "count" }, `${left} / ${resource.maximum}`),
            h("button", {
              type: "button", disabled: resource.used === 0, "aria-label": `Regain ${resource.name}`,
              "data-key": `regain-${resource.id}`, onclick: () => set(resource.used - 1),
            }, "+")),
          h("div", { class: "muted small" }, recovery(resource) && `Regain ${recovery(resource)}`));
      }), dice));
  }

  // MARK: Inventory, features, and notes

  function inventory() {
    const canEquip = (item) => item.kind === "weapon" || item.kind === "armor" || item.requiresAttunement || item.isEquipped;
    return section("Inventory", "inventory",
      sheet.inventory.length
        ? h("ul", {}, sheet.inventory.map((item) => h("li", { class: "row" },
          h("span", { class: "grow" },
            h("button", { type: "button", class: "link", onclick: () => openEntry(item.entry) }, item.name),
            item.quantity > 1 && ` × ${item.quantity}`),
          item.requiresAttunement && h("label", {}, h("input", {
            type: "checkbox", checked: item.isAttuned, "data-key": `attune-${item.id}`, "aria-label": `Attune ${item.name}`,
            onchange: (event) => toggle(event, "attune", { item: item.id, isAttuned: event.target.checked }),
          }), "Attuned"),
          (canEquip(item)) && h("label", {}, h("input", {
            type: "checkbox", checked: item.isEquipped, "data-key": `equip-${item.id}`, "aria-label": `Equip ${item.name}`,
            onchange: (event) => toggle(event, "equip", { item: item.id, isEquipped: event.target.checked }),
          }), "Equipped"))))
        : h("p", { class: "muted" }, "Nothing here."),
      h("p", { class: "muted small" }, `${money(sheet.copper)} · ${sheet.carriedWeight} lb. carried`));
  }

  async function toggle(event, name, body) {
    const input = event.target;
    if (!await change(name, body)) input.checked = !input.checked;
  }

  function features() {
    return sheet.features.length > 0 && section("Features", "features", sheet.features.map((feature, index) =>
      h("details", { "data-key": `feature-${index}-${feature.id}` },
        h("summary", {}, feature.name, h("span", { class: "muted small" }, ` ${feature.source}`)),
        renderMarkdown(feature.text, openEntry),
        !feature.isFullyAutomated && h("p", { class: "manual small" }, "Some of this isn't automated. Apply it yourself."))));
  }

  function notes() {
    const input = h("textarea", {
      rows: 6, "aria-label": "Notes", "data-key": "notes", value: sheet.notes,
      onchange: () => change("profile", { notes: input.value }),
    });
    return section("Notes", "notes", input);
  }

  render();
  return page;
}

export function money(copper) {
  const parts = [[Math.floor(copper / 100), "GP"], [Math.floor((copper % 100) / 10), "SP"], [copper % 10, "CP"]];
  return parts.filter(([count]) => count > 0).map(([count, unit]) => `${count} ${unit}`).join(", ") || "0 GP";
}
