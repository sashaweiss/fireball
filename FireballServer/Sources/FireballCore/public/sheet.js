// The character sheet.
import { get, imageURL, post } from "./api.js";
import { applyAppearance, editAppearance, imageField } from "./appearance.js";
import { startItem } from "./content.js";
import { h, redraw, showDialog, signed, toast, uses } from "./dom.js";
import { openEntry } from "./entry.js";
import { blockNames, columnOrder, columns, completeLayout, moveBlock, pageColumns } from "./layout.js";
import { renderMarkdown } from "./markdown.js";
import { capitalize } from "./schema.js";
import { Catalog, pick } from "./picker.js";
import { rollAmount, rollTest } from "./tray.js";

const activationNames = {
  action: "Action", bonusAction: "Bonus action", reaction: "Reaction", free: "Other", minutes: "Takes minutes",
};

// A number that shows what it's made of on hover or focus.
function value({ total, parts }, { text = String(total), label, onclick, rollMode } = {}) {
  const breakdown = [
    parts.map((part, index) => `${part.label} ${index === 0 ? part.amount : signed(part.amount)}`).join(", "),
    ...(rollMode?.notes ?? []),
  ].filter(Boolean).join(". ");
  return h("button", {
    type: "button", class: onclick ? "value rollable" : "value", onclick,
    "aria-label": [label, text].filter(Boolean).join(" "), "aria-description": breakdown,
  }, text, modeMark(rollMode), breakdown && h("span", { class: "tip", "aria-hidden": "true" }, breakdown));
}

// Marks Advantage, Disadvantage, or something for the player to consider.
function modeMark(rollMode) {
  if (!rollMode?.notes.length) return null;
  const [text, label] = {
    advantage: ["▲", "Advantage"], disadvantage: ["▼", "Disadvantage"],
  }[rollMode.mode] ?? ["•", "See notes"];
  return h("span", { class: `mode ${rollMode.mode ?? ""}`, role: "img", "aria-label": label }, text);
}

// Puts each feature that another one's choice picked in its `children`.
export function nestFeatures(features) {
  const nested = features.map((x) => ({ ...x, children: [] }));
  const parentOf = (x) => nested.find((y) => y.id === x.parent && y.id !== x.id);
  for (const x of nested) parentOf(x)?.children.push(x);
  return nested.filter((x) => !parentOf(x));
}

// The infused items that lose theirs to one more infusion, given all of them
// from the oldest: the one that has the same infusion, the one that gets it
// (`target`), and any that go over the limit.
export function endedInfusions(infused, feature, maximum, target) {
  const others = infused.filter((x) => x.infusion.feature.id !== feature && x.id !== target);
  const extra = others.slice(0, Math.max(0, others.length + 1 - maximum));
  return infused.filter((x) => !others.includes(x) || extra.includes(x));
}

// Asks which kind of item one like Flame Tongue is, if it can be several, and
// calls `add` with the item and that.
export async function chooseBase(item, name, add) {
  try {
    const { bases } = await get(`entries/${item}`);
    if (!bases) return add(item);
    const choices = bases.map((x) => ({ value: x.id, name: x.name, about: x.id }));
    return pick(`${name}: which kind?`, { choices, onPick: (base) => add(item, base.value) });
  } catch (error) {
    return toast(error.message);
  }
}

function section(title, className, ...children) {
  return h("section", { class: `panel ${className}`, "aria-label": title }, h("h2", {}, title), children);
}

// A long list, which scrolls so that the page stays short.
const scrolling = (name, ...children) => h("div", { class: "scrolling", "data-scroll": name, tabindex: 0, role: "group", "aria-label": `${name} list` }, children);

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
    document.title = `${sheet.name} · Fireball`;
    applyAppearance(sheet.appearance);
    redraw(page, content());
  }

  // In a single column, what's used most comes first.
  const singleColumn = matchMedia("(max-width: 760px)");
  singleColumn.addEventListener("change", render);

  const content = () => [
    header(),
    isRearranging ? rearranger() : [
      vitals(),
      h("div", { class: "columns" }, pageColumns(sheet.layout, singleColumn.matches).map((names) =>
        h("div", { class: "column" }, names.map((name) => blocks[name]())))),
    ],
  ];

  // The character's own adjustments aren't an entry.
  const entryLink = (id, name) => (id === "character" ? name : h("button", { type: "button", class: "link", onclick: () => openEntry(id) }, name));

  const blocks = {
    abilities, skills, proficiencies, effects, attacks, actions, resources, spells, modifiers, features, inventory, notes,
  };

  function header() {
    const parts = [
      ...[sheet.race, sheet.subrace, sheet.background].map((x) => x && entryLink(x.id, x.name)),
      ...sheet.classes.map((c) => [entryLink(c.id, c.name), ` ${c.level}`]),
    ].filter(Boolean);
    const open = sheet.choices.filter((x) => !x.isOptional && x.answer.length < x.count).length;
    return h("header", { class: "sheet-header" },
      h("div", { class: "row" },
        sheet.appearance?.portrait && h("img", { class: "portrait", src: imageURL(sheet.appearance.portrait), alt: "" }),
        h("div", { class: "grow title" }, h("h1", {}, sheet.name),
          h("button", { type: "button", class: "plain", "data-key": "rename", "aria-label": "Name and portrait", title: "Name and portrait", onclick: rename }, "✎")),
        !isRearranging && warnings(),
        !isRearranging && h("button", {
          type: "button", "data-key": "rearrange", "data-next": "rearrange-done", onclick: () => rearrange(true),
        }, "Rearrange"),
        !isRearranging && h("button", {
          type: "button", "data-key": "appearance",
          onclick: () => editAppearance(() => sheet.appearance ?? {}, (appearance) => change("appearance", appearance)),
        }, "Appearance"),
        h("a", { class: "button", href: `/characters/${id}/build` },
          "Edit character", open > 0 && ` (${open} ${open === 1 ? "choice" : "choices"} to make)`)),
      h("p", { class: "muted" }, parts.flatMap((part, index) => (index ? [" · ", part] : [part]))),
      sheet.notices.map((x) => h("p", { class: "muted small" }, x)));
  }

  function rename() {
    showDialog("Name and portrait", (close) => {
      const name = h("input", { type: "text", value: sheet.name, required: true });
      let portrait = sheet.appearance?.portrait;
      const portraitField = h("div");
      const drawPortrait = () => redraw(portraitField, [imageField("Portrait", "portrait", portrait, (image) => {
        portrait = image;
        drawPortrait();
      })]);
      drawPortrait();
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          if (!await change("profile", { name: name.value.trim() })) return;
          if (portrait !== sheet.appearance?.portrait && !await change("appearance", { ...sheet.appearance, portrait })) return;
          close();
        },
      },
      h("label", { class: "field" }, "Name", name),
      portraitField,
      h("button", { type: "submit", class: "primary" }, "Save"));
    }).querySelector("input").select();
  }

  function warnings() {
    const count = sheet.warnings.length;
    return count > 0 && h("details", { class: "popover", "data-key": "problems", "data-next": "rearrange" },
      h("summary", { "data-key": "problems-button", "data-next": "rearrange" }, `${count} ${count === 1 ? "problem" : "problems"}`),
      h("ul", { class: "warnings" }, sheet.warnings.map((warning) => h("li", {}, warning))));
  }

  // MARK: Rearranging

  let isRearranging = false;
  // The row being dragged, which moves along with the pointer.
  let dragged;
  // Outside the page, since it's only read aloud if it stays when that's redrawn.
  const announcement = h("p", { class: "sr-only", role: "status" });
  document.body.append(announcement);

  function rearrange(isOn) {
    isRearranging = isOn;
    announcement.textContent = "";
    render();
  }

  async function move(block, column, index) {
    const layout = moveBlock(completeLayout(sheet.layout), block, column, index);
    if (!await change("layout", { layout })) return render();
    announcement.textContent =
      `${blockNames[block]} is now ${layout[column].indexOf(block) + 1} of ${layout[column].length} in the ${column} column`;
  }

  async function resetLayout() {
    if (await change("layout", {})) announcement.textContent = "The usual layout is back";
  }

  function rearranger() {
    const layout = completeLayout(sheet.layout);
    return [
      h("div", { class: "row rearranging" },
        h("p", { class: "grow muted" }, "Move sections with their arrows, or drag them. "
          + "In a narrow window, the middle column comes first, then the left, then the right."),
        h("button", { type: "button", "data-key": "rearrange-reset", onclick: resetLayout }, "Reset to the usual layout"),
        h("button", {
          type: "button", class: "primary", "data-key": "rearrange-done", "data-next": "rearrange", onclick: () => rearrange(false),
        }, "Done")),
      h("div", { class: "columns" }, columnOrder(singleColumn.matches).map((column) => {
        const list = h("ul", {}, layout[column].map((block, index) => blockRow(block, column, index, layout)));
        return h("section", {
          class: "column panel arranged", "aria-label": `${capitalize(column)} column`,
          ondragover: (event) => {
            if (!dragged) return;
            event.preventDefault();
            const next = [...list.children].filter((row) => row !== dragged).find((row) => {
              const { top, height } = row.getBoundingClientRect();
              return event.clientY < top + height / 2;
            });
            if (dragged.parentElement !== list || dragged.nextElementSibling !== (next ?? null)) {
              list.insertBefore(dragged, next ?? null);
            }
          },
          ondrop: (event) => {
            if (!dragged) return;
            event.preventDefault();
            const { block } = dragged.dataset;
            const index = [...list.children].indexOf(dragged);
            dragged = undefined;
            move(block, column, index);
          },
        }, h("h2", {}, `${capitalize(column)} column`), list);
      })),
    ];
  }

  function blockRow(block, column, index, layout) {
    const name = blockNames[block];
    const position = columns.indexOf(column);
    // One that can't be used keeps the focus, so it isn't `disabled`.
    const button = (direction, arrow, label, isPossible, toColumn, toIndex) => h("button", {
      type: "button", "aria-label": label, title: label, "data-key": `move-${direction}-${block}`,
      "aria-disabled": !isPossible && "true", onclick: () => isPossible && move(block, toColumn, toIndex),
    }, arrow);
    return h("li", {
      class: "row", draggable: "true", "data-block": block,
      ondragstart: (event) => {
        dragged = event.currentTarget;
        event.dataTransfer.effectAllowed = "move";
        // Not text, which the browser would search for if dropped on its toolbar.
        event.dataTransfer.setData("application/x-fireball-block", block);
      },
      // Dropped somewhere else, or canceled.
      ondragend: () => {
        if (!dragged) return;
        dragged = undefined;
        render();
      },
    },
    h("span", { class: "grow" }, name, !blocks[block]() && h("span", { class: "muted small" }, " (empty for now)")),
    button("up", "↑", `Move ${name} up`, index > 0, column, index - 1),
    button("down", "↓", `Move ${name} down`, index < layout[column].length - 1, column, index + 1),
    button("left", "←", `Move ${name} to the column on the left`, position > 0, columns[position - 1], index),
    button("right", "→", `Move ${name} to the column on the right`, position < 2, columns[position + 1], index));
  }

  // MARK: Vitals

  const abilityTag = (ability) => h("span", { class: "ability-tag" }, ability.toUpperCase());
  const stat = (label, content) => h("div", { class: "stat" }, h("span", { class: "stat-label" }, label), content);

  function vitals() {
    const { hitPoints } = sheet;
    const amount = h("input", {
      type: "number", min: 0, "aria-label": "Hit point amount", "data-key": "hp-amount", inputmode: "numeric",
    });
    const apply = (kind) => {
      if (amount.value === "") return amount.focus();
      return change("hit-points", { kind, amount: Number(amount.value) });
    };
    return h("div", { class: "vitals" },
      h("section", { class: "panel hit-points", "aria-label": "Hit points" },
        h("div", { class: "hp-top" },
          h("div", { class: "hp-numbers" },
            h("span", { class: "stat-label" }, "Hit points"),
            h("strong", { class: hitPoints.current === 0 ? "hp-current down" : "hp-current" }, String(hitPoints.current)),
            h("span", { class: "muted" }, " / "),
            h("span", { class: hitPoints.usualMaximum === undefined ? "" : "changed" }, value(hitPoints.maximum, { label: "Maximum hit points" })),
            hitPoints.usualMaximum !== undefined && h("span", { class: "muted" }, ` (${hitPoints.usualMaximum})`),
            hitPoints.temporary > 0 && h("span", { class: "temporary" }, ` +${hitPoints.temporary} temporary`)),
          h("div", { class: "row" },
            h("button", { type: "button", onclick: shortRest }, "Short Rest"),
            h("button", { type: "button", onclick: longRest }, "Long Rest"),
            sheet.resources.some((r) => r.recovery.some((x) => x.on === "dawn"))
              && h("button", { type: "button", onclick: () => change("rest", { kind: "dawn" }) }, "Dawn"))),
        h("progress", { class: "hp-bar", max: hitPoints.maximum.total, value: hitPoints.current, "aria-hidden": "true" }),
        h("div", { class: "row" }, amount,
          h("button", { type: "button", class: "danger", "data-key": "hp-damage", onclick: () => apply("damage") }, "Damage"),
          h("button", { type: "button", class: "healing", "data-key": "hp-heal", onclick: () => apply("healing") }, "Heal"),
          h("button", { type: "button", "data-key": "hp-temporary", onclick: () => apply("temporary") }, "Temporary"),
          h("button", { type: "button", "data-key": "hp-maximum", onclick: changeMaximum }, "Max HP"))),
      h("div", { class: "panel stats" },
        h("div", { class: "stats-main" },
          stat("Armor Class", value(sheet.armorClass, { label: "Armor Class" })),
          stat("Initiative", value(sheet.initiative, {
            label: "Initiative", text: signed(sheet.initiative.total),
            rollMode: sheet.initiativeMode, onclick: rollInitiative,
          })),
          stat("Speed", value(sheet.speed, { label: "Speed", text: `${sheet.speed.total} ft.` }))),
        h("div", { class: "stats-more" },
          stat("Proficiency", h("span", { class: "value" }, signed(sheet.proficiencyBonus))),
          stat("Passive Perception", value(sheet.passivePerception, { label: "Passive Perception" })),
          [...sheet.otherSpeeds, ...sheet.senses].map(({ id, feet }) =>
            stat(capitalize(id), value(feet, { label: capitalize(id), text: `${feet.total} ft.` }))))));
  }

  function rollInitiative() {
    rollTest("Initiative", sheet.initiative.total, { rollMode: sheet.initiativeMode });
    if (sheet.resources.some((r) => r.recovery.some((x) => x.on === "initiative"))) {
      change("rest", { kind: "initiative" });
    }
  }

  function changeMaximum() {
    showDialog("Maximum hit points", (close) => {
      const { modifier, override, usualMaximum, maximum } = sheet.hitPoints;
      const input = (label, value, properties) => h("input", { type: "number", value: value ?? "", "aria-label": label, ...properties });
      const inputs = { modifier: input("Modifier", modifier), override: input("Override", override, { min: 1 }) };
      const number = ({ value }) => (value === "" ? undefined : Number(value));
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          if (await change("maximum-hit-points", { modifier: number(inputs.modifier), override: number(inputs.override) })) close();
        },
      },
      h("p", {}, `Usually ${usualMaximum ?? maximum.total}. These stay until you clear them.`),
      h("label", { class: "field" }, "Modifier ", h("span", { class: "muted small" }, "Added to the maximum, such as 5 or -10"), inputs.modifier),
      h("label", { class: "field" }, "Override ", h("span", { class: "muted small" }, "Used instead of everything else"), inputs.override),
      h("button", { type: "submit", class: "primary" }, "Save"));
    });
  }

  // Asks for the result of healing dice, already rolled but editable, so
  // physical dice work too.
  function askForHealing(title, amount, submit) {
    showDialog(title, (close) => {
      const input = h("input", {
        type: "number", min: 0, value: Math.max(0, rollAmount(title, amount)?.total ?? 0), "aria-label": "Hit points regained",
      });
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          if (await submit(Number(input.value))) close();
        },
      },
      h("label", { class: "field" }, `Rolled ${amount}. Hit points regained:`, input),
      h("button", { type: "submit", class: "primary" }, "Apply"));
    });
  }

  function shortRest() {
    const constitution = sheet.abilities.find((x) => x.id === "con").modifier;
    showDialog("Short Rest", (close) => {
      const counts = {};
      const healing = h("input", { type: "number", min: 0, value: 0, "aria-label": "Hit points regained" });
      const spend = (c, label) => {
        const left = c.level - c.hitDiceUsed - (counts[c.id] ?? 0);
        if (left < 1) return;
        const amount = `1d${c.hitDie} ${constitution < 0 ? "-" : "+"} ${Math.abs(constitution)}`;
        const { total } = rollAmount("Hit Die", amount);
        counts[c.id] = (counts[c.id] ?? 0) + 1;
        healing.value = Number(healing.value) + Math.max(0, total);
        label.textContent = `${left - 1} left`;
      };
      return h("form", {
        onsubmit: async (event) => {
          event.preventDefault();
          const body = { kind: "short", hitDice: counts, healing: Number(healing.value) };
          if (await change("rest", body)) close();
        },
      },
      h("p", {}, "Spend Hit Dice to regain hit points."),
      sheet.classes.map((c) => {
        const label = h("span", { class: "muted" }, `${c.level - c.hitDiceUsed} left`);
        return h("p", { class: "row" },
          h("button", { type: "button", onclick: () => spend(c, label) }, `Roll 1d${c.hitDie} (${c.name})`), label);
      }),
      h("label", { class: "field" }, "Hit points regained:", healing),
      h("button", { type: "submit", class: "primary" }, "Finish Short Rest"));
    });
  }

  function longRest() {
    showDialog("Long Rest", (close) => [
      h("p", {}, "Regain all hit points and spell slots, and half of your Hit Dice (at least one). Lose any temporary hit points. "
        + "Features that recharge on a rest do so, and effects end, except for those that last, such as curses and exhaustion."),
      sheet.effects.some((x) => x.isActive && x.source.id === "srd:rule/exhaustion")
        && h("p", {}, "With food and drink, your exhaustion drops by one level. Change it under Effects."),
      sheet.resources.some((x) => x.used > 0 && x.recovery.some((y) => y.on === "dawn"))
        && h("p", {}, "Some of your features or items recharge at dawn instead. Use the Dawn button for those."),
      sheet.infusions.length > 0 && h("p", {}, "When you finish, you can infuse items. Do that under Inventory."),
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
          type: "button", class: "modifier rollable", "aria-label": `${name} check ${signed(ability.check.total)}`,
          onclick: () => rollTest(`${name} check`, ability.check.total, { rollMode: ability.checkMode }),
        }, signed(ability.modifier), modeMark(ability.checkMode)),
        value(ability.score, { label: `${name} score` }),
        h("span", { class: "save" }, dot(ability.isSaveProficient), "Save ",
          value(ability.save, {
            label: `${name} save`, text: signed(ability.save.total),
            rollMode: ability.saveMode,
            onclick: () => rollTest(`${name} save`, ability.save.total, { rollMode: ability.saveMode }),
          })));
    })));
  }

  function skills() {
    return section("Skills", "skills", h("ul", {}, sheet.skills.map((skill) => h("li", {},
      dot(skill.isProficient, skill.isExpert),
      h("span", { class: "grow" }, skill.name, " ", abilityTag(skill.ability)),
      value(skill.bonus, {
        label: skill.name, text: signed(skill.bonus.total), rollMode: skill.mode,
        onclick: () => rollTest(skill.name, skill.bonus.total, { rollMode: skill.mode }),
      })))));
  }

  function proficiencies() {
    const rows = [
      ["Armor", sheet.proficiencies.armor], ["Weapons", sheet.proficiencies.weapons],
      ["Tools", sheet.proficiencies.tools], ["Languages", sheet.proficiencies.languages],
      ["Resistances", sheet.resistances.map(capitalize)],
      ["Immunities", [...sheet.immunities.map(capitalize), ...sheet.conditionImmunities]],
    ].filter(([, list]) => list.length);
    return rows.length > 0 && section("Proficiencies", "proficiencies",
      h("dl", {}, rows.map(([name, list]) => [h("dt", {}, name), h("dd", {}, list.join(", "))])));
  }

  // MARK: Attacks, actions, and resources

  const damageButtons = (name, damage, withCritical) => {
    const title = damage.type ? `${name} (${damage.type})` : name;
    const label = [damage.amount, damage.type].filter(Boolean).join(" ");
    return [
      h("button", {
        type: "button", class: "rollable", "aria-label": `${name} damage ${label}`,
        onclick: () => rollAmount(title, damage.amount),
      }, label),
      withCritical && h("button", {
        type: "button", class: "rollable", "aria-label": `${name} critical damage`,
        onclick: () => rollAmount(title, damage.amount, { critical: true }),
      }, "Crit"),
    ];
  };

  // For what might only apply sometimes.
  const maybeLink = ({ source, isSituational }) => [isSituational && "Maybe: ", entryLink(source.id, source.name)];

  const extraDamage = (extra) => h("div", { class: "row small" },
    h("span", { class: "grow muted" }, maybeLink(extra)),
    damageButtons(extra.source.name, extra.damage, true));

  function attacks() {
    const others = sheet.actions.filter((x) => x.toHit);
    return section("Attacks", "attacks",
      sheet.attacksPerAction > 1 && h("p", { class: "muted small" }, `${sheet.attacksPerAction} attacks per Attack action`),
      h("ul", { class: "aligned" }, sheet.attacks.map((attack) => {
      const name = attack.isTwoHanded && !attack.properties.includes("Two-Handed")
        ? `${attack.name} (two hands)` : attack.name;
      const details = [attack.range, ...attack.properties].filter(Boolean).join(", ");
      return h("li", { class: "stacked" },
        h("div", { class: "row" },
          h("span", { class: "grow" },
            attack.entry ? entryLink(attack.entry, name) : name),
          value(attack.toHit, {
            label: `${name} to hit`, text: signed(attack.toHit.total),
            rollMode: attack.mode,
            onclick: () => rollTest(name, attack.toHit.total, { rollMode: attack.mode, criticalFrom: attack.criticalFrom }),
          }),
          damageButtons(name, attack.damage, true)),
        attack.extraDamage.map((extra) => extraDamage(extra)),
        h("div", { class: "muted small" }, details));
    })), others.length > 0 && h("ul", {}, others.map((x) => actionRow(x, "attack"))));
  }

  // Each step asks for something, if there's a choice.
  async function use(action) {
    const variable = action.costs.find((cost) => cost.maximumAmount !== null && cost.maximumAmount !== undefined);
    if (action.slots.length) return askForSlot(action);
    if (variable && variable.maximumAmount > variable.amount) return askForAmount(action, variable);
    return finishUse(action, {});
  }

  // `extra` is how much more than the least it uses.
  async function finishUse(action, body, { extra = 0, critical = false } = {}) {
    if (action.regainsSlots && !body.regained) return askForRegained(action, (regained) => finishUse(action, { ...body, regained }, { extra, critical }));
    const healing = action.healing && scale(action.healing, extra);
    // The buttons only roll the least.
    const damage = action.damage.filter((x) => x.perExtra);
    const send = async (result) => {
      const isDone = await change("use", { action: action.id, ...body, healing: result });
      if (isDone) damage.forEach((x) => rollAmount([action.name, x.type && `(${x.type})`].filter(Boolean).join(" "), scale(x, extra), { critical }));
      return isDone;
    };
    if (healing && /d/.test(healing)) return askForHealing(action.name, healing, send);
    if (await send(healing && Number(healing)) && !damage.length) toast(`Used ${action.name}`);
    return undefined;
  }

  function askForSlot(action) {
    const damage = (slot) => action.damage.map((x) => [scale(x, slot.extra), x.type].filter(Boolean).join(" ")).join(" + ");
    showDialog(action.name, (close) => h("ul", {}, action.slots.map((slot) => {
      const send = (rest) => () => { close(); finishUse(action, { slot: slot.id }, { extra: slot.extra, ...rest }); };
      return h("li", { class: "row" }, h("span", { class: "grow" }, slot.name),
        h("button", { type: "button", disabled: !slot.isAvailable, "aria-label": `Use ${slot.name}`, onclick: send() }, damage(slot) || "Use"),
        action.damage.length > 0 && !action.save && h("button", { type: "button", disabled: !slot.isAvailable, "aria-label": `Use ${slot.name} on a critical hit`, onclick: send({ critical: true }) }, "Crit"));
    })));
  }

  function askForRegained(action, onDone) {
    const { maximumLevel, totalLevels, isPactOnly } = action.regainsSlots;
    const slots = sheet.spellSlots.filter((x) => x.used > 0 && x.level <= Math.min(maximumLevel, totalLevels ?? maximumLevel) && (x.isPact || !isPactOnly));
    if (!slots.length) return toast("No spell slots to regain");
    const regained = {};
    return showDialog(action.name, (close) => h("form", { onsubmit: (event) => { event.preventDefault(); close(); onDone(regained); } },
      h("p", {}, typeof totalLevels === "number" ? `Regain spell slots with up to ${totalLevels} levels in total:` : "Regain one spell slot:"),
      slots.map((x) => h("label", { class: "field" }, `${x.name} (${x.used} used)`, h("input", {
        type: "number", min: 0, max: x.used, value: 0, oninput: ({ target }) => { regained[x.id] = Number(target.value); },
      }))),
      h("button", { type: "submit", class: "primary" }, "Regain")));
  }

  function askForAmount(action, cost) {
    showDialog(action.name, (close) => {
      const input = h("input", {
        type: "number", min: cost.amount, max: cost.maximumAmount, value: cost.amount, "aria-label": `${cost.name} to spend`,
      });
      return h("form", {
        onsubmit: (event) => {
          event.preventDefault();
          const amount = Number(input.value);
          close();
          finishUse(action, { amount }, { extra: amount - cost.amount });
        },
      },
      h("label", { class: "field" }, `${cost.name} to spend (up to ${cost.maximumAmount}):`, input),
      h("button", { type: "submit", class: "primary" }, "Use"));
    });
  }

  // Rules that come with an entry, for the player to remember. Shown once: with
  // its first action, or its resource, or in Features.
  const prose = (id) => sheet.prose[id]?.map((x) => h("p", { class: "reminder" }, x));
  const actionWithProse = (id) => sheet.actions.find((x) => x.source.id === id);
  const hasResource = (id) => sheet.resources.some((x) => x.sources.some((y) => y.id === id));

  // Adds an amount's extra for each use spent beyond the first.
  function scale({ amount, perExtra }, extra) {
    if (!perExtra || extra < 1) return amount;
    if (/^\d+$/.test(amount) && /^\d+$/.test(perExtra)) return String(Number(amount) + extra * Number(perExtra));
    return [amount, ...Array(extra).fill(perExtra)].join(" + ");
  }

  function effects() {
    return section("Effects", "effects", sheet.effects.length > 0 && h("ul", {}, sheet.effects.map((effect) =>
      h("li", { class: "row" },
        h("span", { class: "grow" }, entryLink(effect.source.id, effect.name), effect.source.name !== effect.name && h("span", { class: "muted small" }, ` ${effect.source.name}`)),
        effect.isApplied ? h("button", {
          type: "button", "data-key": `effect-${effect.id}`, "data-next": "add-effect", "aria-label": `End ${effect.name}`,
          onclick: () => change("effect", { effect: effect.id, isActive: false }),
        }, "End") : h("label", {}, h("input", {
          type: "checkbox", checked: effect.isActive, "data-key": `effect-${effect.id}`, "aria-label": `${effect.name} active`,
          onchange: (event) => toggle(event, "effect", { effect: effect.id, isActive: event.target.checked }),
        }), "On"),
        // Others do these, so they have no feature here.
        effect.isApplied && h("div", {}, prose(effect.source.id))))),
    h("button", { type: "button", "data-key": "add-effect", onclick: addEffect }, "Add condition or effect"));
  }

  // For conditions, and what others do to the character.
  async function addEffect() {
    try {
      const catalog = await Catalog.load();
      const active = new Set(sheet.effects.filter((x) => x.isActive).map((x) => x.id));
      pick("Add a condition or effect", {
        choices: catalog.effects().filter((x) => !active.has(x.value)),
        onPick: (x) => change("effect", { effect: x.value, isActive: true }),
      });
    } catch (error) {
      toast(error.message);
    }
  }

  // MARK: Spells

  // Which way of casting is picked, by spell.
  const pickedCastings = new Map();

  const spellcasting = () => sheet.spellcasting.map((x) => {
    const attack = `${x.source.name} spell attack`;
    return h("div", { class: "spellcasting" },
      h("span", {}, x.source.name, " ", abilityTag(x.ability)),
      stat("Spell attack", value(x.attack, {
        label: attack, text: signed(x.attack.total), rollMode: x.attackMode,
        onclick: () => rollTest(attack, x.attack.total, { rollMode: x.attackMode, criticalFrom: 20 }),
      })),
      stat("Save DC", value(x.saveDC, { label: `${x.source.name} spell save DC` })));
  });

  function modifiers() {
    if (!sheet.spellcasting.length && !sheet.featureDCs.length) return false;
    return section("Modifiers and DCs", "modifiers", h("div", { class: "grid" }, spellcasting(),
      sheet.featureDCs.map((x) => h("div", { class: "spellcasting" },
        h("span", {}, x.name, x.sources.some((y) => y.name !== x.name) && h("span", { class: "muted small" }, ` ${x.sources.map((y) => y.name).join(", ")}`)),
        h("span"),
        stat("Save DC", h("span", { class: "value" }, String(x.dc)))))));
  }

  function spells() {
    if (!sheet.spells.length && !sheet.spellSlots.length) return false;
    const levels = [...new Set(sheet.spells.map((spell) => spell.details.level))];
    return section("Spells", "spells", spellcasting(),
      sheet.spellSlots.length > 0 && h("ul", { class: "slots" }, sheet.spellSlots.map((slots) => {
        const name = slots.isPact ? `Pact slots (level ${slots.level})` : `Level ${slots.level} slots`;
        const set = (used) => change("spell-slots", { level: slots.level, isPact: slots.isPact, used });
        return h("li", { class: "row" },
          h("span", { class: "grow" }, name),
          counter(name, `slots-${slots.isPact ? "pact" : slots.level}`, slots.used, slots.maximum, set));
      })),
      scrolling("Spells", levels.map((level) => [
        h("h3", {}, level === 0 ? "Cantrips" : `Level ${level}`),
        h("ul", {}, sheet.spells.filter((spell) => spell.details.level === level).map(spellRow)),
      ])));
  }

  function spellRow(spell) {
    const { details } = spell;
    const picked = spell.castings.find((x) => x.id === pickedCastings.get(spell.id))
      ?? spell.castings.find((x) => x.isAvailable) ?? spell.castings[0];
    const cast = async () => {
      const send = (healing) => change("cast", { spell: spell.id, casting: picked.id, healing });
      const healing = picked.actions.find((action) => action.healing)?.healing.amount;
      const isAlternatives = new Set(picked.actions.map((action) => action.effect).filter(Boolean)).size > 1;
      const isFree = picked.id === "free" && !picked.actions.some((action) => action.effect);
      if (healing) askForHealing(spell.name, healing, send);
      else if (isFree || await send()) toast(`Cast ${spell.name}${isAlternatives ? ". Turn on the effect you want under Effects." : ""}`);
    };
    const facts = [
      details.castingTime, details.range,
      [details.isVerbal && "V", details.isSomatic && "S", details.material && "M"].filter(Boolean).join(", "),
      details.duration,
    ].filter(Boolean).join(" · ");
    return h("li", { class: "stacked" },
      h("div", { class: "row" },
        h("span", { class: "grow" }, entryLink(spell.id, spell.name)),
        picked && spell.castings.length > 1 && h("select", {
          "aria-label": `How to cast ${spell.name}`, "data-key": `casting-${spell.id}`,
          onchange: (event) => { pickedCastings.set(spell.id, event.target.value); render(); },
        }, spell.castings.map((casting) => h("option", {
          value: casting.id, selected: casting === picked, disabled: !casting.isAvailable,
        }, casting.name))),
        picked && h("button", {
          type: "button", disabled: !picked.isAvailable, "aria-label": `Cast ${spell.name}`,
          "data-key": `cast-${spell.id}`, onclick: cast,
        }, spell.castings.length === 1 && picked.id === "ritual" ? "Cast as ritual" : "Cast")),
      picked?.actions.map((action) => (action.toHit || action.save || action.damage.length || action.healing) && h("div", { class: "row small" },
        picked.actions.length > 1 && h("span", { class: "muted" }, action.name),
        action.toHit && value(action.toHit, {
          label: `${spell.name} to hit`, text: signed(action.toHit.total),
          rollMode: action.mode,
          onclick: () => rollTest(spell.name, action.toHit.total, { rollMode: action.mode, criticalFrom: 20 }),
        }),
        action.attackCount > 1 && h("span", { class: "muted" }, `${action.attackCount} attacks`),
        action.save && h("span", {}, saveText(action.save)),
        action.damage.map((damage) => damageButtons(spell.name, damage, Boolean(action.toHit))),
        action.healing && h("button", {
          type: "button", class: "rollable", onclick: () => rollAmount(spell.name, action.healing.amount),
        }, healingText(action.healing)))),
      picked?.actions.flatMap((action) => action.extraDamage).map((extra) => extraDamage(extra)),
      spell.alsoAffectedBy.map((x) => h("div", { class: "small muted" }, maybeLink(x))),
      h("div", { class: "muted small" }, facts), prose(spell.id));
  }

  const saveText = (save) => `${save.ability.toUpperCase()} save DC ${save.dc}${save.isHalfOnSuccess ? ", half on success" : ""}`;
  const healingText = (healing) => (healing.isTemporary ? `${healing.amount} temporary` : `Heals ${healing.amount}`);

  // What only adds dice to damage is usually for a hit, such as Sneak Attack.
  const canBeCritical = (action, damage) => Boolean(action.toHit)
    || (action.activation === "free" && !action.save && !action.healing && damage.amount.includes("d"));

  function actions() {
    const activations = [...new Set(sheet.actions.map((action) => action.activation))];
    return activations.length > 0 && section("Actions", "actions", scrolling("Actions", activations.map((activation) => [
      h("h3", {}, activationNames[activation]),
      h("ul", {}, sheet.actions.filter((action) => action.activation === activation).map((x) => actionRow(x, "action"))),
    ])));
  }

  // Attacks are in two places, but their rules only show in Actions.
  function actionRow(action, place) {
    const facts = [
      action.attackRange && capitalize(action.attackRange),
      action.save && saveText(action.save),
      action.healing && healingText(action.healing),
      ...action.costs.map((cost) => `Costs ${cost.amount}${cost.maximumAmount ? " or more" : ""} ${cost.name}${cost.isMissing ? ", which you don't have" : ""}`),
      action.slots.length > 0 && "Costs a spell slot",
      ...action.regains.map((x) => `Regain ${x.amount}${x.perExtra ? " or more" : ""} ${x.name}`),
      action.regainsSlots && (typeof action.regainsSlots.totalLevels === "number" ? "Regain spell slots" : "Regain a spell slot"),
      action.consumesItem && "Uses it up",
    ].filter(Boolean);
    return h("li", { class: "stacked" },
      h("div", { class: "row" },
        h("span", { class: "grow" }, entryLink(action.source.id, action.name)),
        action.toHit && value(action.toHit, {
          label: `${action.name} to hit`, text: signed(action.toHit.total),
          rollMode: action.mode,
          onclick: () => rollTest(action.name, action.toHit.total, { rollMode: action.mode, criticalFrom: 20 }),
        }),
        action.damage.map((damage) => damageButtons(action.name, damage, canBeCritical(action, damage))),
        action.roll && h("button", {
          type: "button", class: "rollable", onclick: () => rollAmount(action.name, action.roll),
        }, action.roll),
        (action.costs.length > 0 || action.slots.length > 0 || action.regainsSlots || action.regains.length > 0 || action.healing || action.effect || action.consumesItem) && h("button", {
          type: "button", disabled: !action.isAvailable, "data-key": `use-${place}-${action.id}`,
          "aria-label": `Use ${action.name}`, onclick: () => use(action),
        }, "Use")),
      facts.length > 0 && h("div", { class: "muted small" }, facts.join(" · ")),
      place === "action" && actionWithProse(action.source.id) === action && prose(action.source.id));
  }

  // What's left of something, with buttons to spend and regain it.
  function counter(name, key, used, maximum, set) {
    if (uses(maximum) !== String(maximum)) return h("span", { class: "count" }, uses(maximum));
    return [
      h("button", {
        type: "button", disabled: used === maximum, "aria-label": `Spend ${name}`,
        "data-key": `spend-${key}`, onclick: () => set(used + 1),
      }, "−"),
      h("span", { class: "count" }, `${maximum - used} / ${maximum}`),
      h("button", {
        type: "button", disabled: used === 0, "aria-label": `Regain ${name}`,
        "data-key": `regain-${key}`, onclick: () => set(used - 1),
      }, "+"),
    ];
  }

  // Says which class or race it's from, for two with the same name.
  const sourceName = ({ id, name }, others) => {
    const from = others.filter((x) => x.name === name).length > 1 && sheet.features.find((x) => x.id === id)?.source;
    return from ? `${name} (${from})` : name;
  };

  function resources() {
    const dice = sheet.classes.map((c) => h("li", { class: "row" },
      h("span", { class: "grow" }, `Hit Dice (d${c.hitDie})`), h("span", {}, `${c.level - c.hitDiceUsed} / ${c.level}`)));
    return (sheet.resources.length > 0 || dice.length > 0) && section("Resources", "resources", h("ul", {},
      sheet.resources.map((resource) => {
        const set = (used) => change("resource", { resource: resource.id, used });
        return h("li", { class: "stacked" },
          h("div", { class: "row" },
            h("span", { class: "grow" }, resource.sources.length > 1 ? resource.name : entryLink(resource.sources[0].id, resource.name)),
            counter(resource.name, resource.id, resource.used, resource.maximum, set)),
          resource.sources.length > 1 && h("div", { class: "muted small" }, "From ",
            resource.sources.map((x, index) => [index > 0 && ", ", entryLink(x.id, sourceName(x, resource.sources))])),
          resource.sources.filter((x) => !actionWithProse(x.id)).map((x) => prose(x.id)));
      }), dice));
  }

  // MARK: Inventory, features, and notes

  // The one that's open. Undefined for what the character carries.
  let openTab;

  function inventory() {
    const tab = sheet.inventoryTabs.find((x) => x.id === openTab);
    const attuned = sheet.inventory.filter((x) => x.isAttuned).length;
    const others = sheet.inventory.filter((x) => !x.infusion && x.tab === tab?.id);
    const isInUse = (x) => x.isEquipped || x.isAttuned;
    const items = [...others.filter((x) => isInUse(x)), ...others.filter((x) => !isInUse(x))];
    return section("Inventory", "inventory",
      sheet.inventory.some((x) => x.requiresAttunement) && h("p", { class: attuned > sheet.maximumAttunements ? "small over" : "muted small" },
        `Attuned to ${attuned} of ${sheet.maximumAttunements} items`),
      sheet.inventoryTabs.length > 0 && h("div", { class: "row groups", role: "group", "aria-label": "Tabs" },
        [{ name: "Carried" }, ...sheet.inventoryTabs].map(({ id: value, name }) => h("button", {
          type: "button", "data-key": `tab-${value ?? "carried"}`, "aria-pressed": String(value === tab?.id),
          onclick: () => { openTab = value; render(); },
        }, name))),
      !tab && infusedItems(),
      items.length ? scrolling(`Inventory ${tab?.id ?? ""}`.trim(), h("ul", {}, items.map((x) => itemRow(x))))
        : h("p", { class: "muted" }, !tab && infused().length ? "Nothing else." : "Nothing here."),
      h("div", { class: "row" },
        h("p", { class: "muted small grow" }, `${coinsText(sheet.coins)} · ${tab ? `${tab.weight} lb. here` : `${sheet.carriedWeight} lb. carried`}`),
        h("button", { type: "button", onclick: editTabs }, "Tabs"),
        h("button", { type: "button", onclick: changeMoney }, "Money"),
        h("button", { type: "button", onclick: addItem }, "Add item")));
  }

  function itemRow(item) {
    const manage = item.infusion ? { "aria-label": `Manage ${item.name}`, onclick: () => manageInfused(item) }
      : { "aria-label": `Edit ${item.name}`, onclick: () => editItem(item) };
    const isHere = !item.infusion?.isCarriedByOther;
    return h("li", { class: "row" },
      h("span", { class: "grow" },
        item.entry ? entryLink(item.entry, item.name) : item.name,
        item.quantity > 1 && ` × ${item.quantity}`,
        item.note && h("p", { class: "item-note muted small" }, item.note), item.entry && prose(item.entry)),
      h("button", { type: "button", class: "plain", "data-key": `manage-${item.id}`, "data-next": "infuse", ...manage }, "⋯"),
      isHere && item.requiresAttunement && h("label", { class: "attuned" }, h("input", {
        type: "checkbox", checked: item.isAttuned, "data-key": `attune-${item.id}`, "aria-label": `Attune ${item.name}`,
        onchange: (event) => toggle(event, "attune", { item: item.id, isAttuned: event.target.checked }),
      }), "Attuned"),
      isHere && item.canEquip && h("label", { class: "equipped" }, h("input", {
        type: "checkbox", checked: item.isEquipped, "data-key": `equip-${item.id}`, "aria-label": `Equip ${item.name}`,
        onchange: async (event) => {
          const previous = openTab;
          // Equipping it takes it out of its tab.
          if (event.target.checked) openTab = undefined;
          if (!await toggle(event, "equip", { item: item.id, isEquipped: event.target.checked })) openTab = previous;
        },
      }), "Equipped"),
      !isHere && h("span", { class: "elsewhere muted small" }, "Someone else has it"));
  }

  // MARK: Infusions

  const infused = () => sheet.inventory.filter((x) => x.infusion);
  // Without those whose items aren't installed.
  const usableInfusions = () => (sheet.maximumInfusedItems.total > 0 ? sheet.infusions.filter((x) => x.items.length) : []);

  function infusedItems() {
    const items = infused();
    const { total: maximum, parts } = sheet.maximumInfusedItems;
    if (!items.length && !usableInfusions().length) return null;
    return h("div", { class: "infused" },
      h("div", { class: "row" },
        h("h3", { class: "grow" }, "Infused items ",
          maximum > 0 && h("span", { class: items.length > maximum ? "small over" : "muted small" }, `${items.length} of ${maximum}`)),
        usableInfusions().length > 0 && h("button", { type: "button", "data-key": "infuse", onclick: chooseInfusion }, "Infuse an item")),
      // Some of them might only be for certain items.
      parts.length > 1 && h("p", { class: "muted small" }, parts.map((x) => `${x.amount} from ${x.label}`).join(", ")),
      items.length > 0 && h("ul", {}, items.map((x) => itemRow(x))));
  }

  function chooseInfusion() {
    const choices = usableInfusions().map((x) => {
      const item = infused().find((y) => y.infusion.feature.id === x.id);
      return { value: x.id, name: x.name, note: item && `In use: ${item.name}`, about: x.id };
    }).sort((a, b) => a.name.localeCompare(b.name));
    pick("Which infusion?", { choices, onPick: (x) => infuse(sheet.infusions.find((y) => y.id === x.value)) });
  }

  function infuse(infusion) {
    if (infusion.items.length === 1) return chooseTarget(infusion, infusion.items[0].id);
    const choices = infusion.items.map((x) => ({ value: x.id, name: x.name, about: x.id }));
    return pick(`${infusion.name}: which kind?`, { choices, onPick: (x) => chooseTarget(infusion, x.value) });
  }

  // Asks for the item to infuse, unless the infusion makes its own.
  async function chooseTarget(infusion, item) {
    try {
      const { bases } = await get(`entries/${item}`);
      if (!bases) return confirmInfusion(infusion, { item });
      const fits = new Set(bases.map((x) => x.id));
      const carried = sheet.inventory.filter((x) => (x.infusion ? !x.infusion.isCarriedByOther && fits.has(x.infusion.returns?.id) : fits.has(x.entry)));
      const about = (x) => ["Yours", x.isEquipped && "equipped", x.infusion && `has ${x.infusion.feature.name}`].filter(Boolean).join(", ");
      return pick(`${infusion.name}: which item?`, {
        choices: [
          ...carried.map((x) => ({ value: x.id, target: x.id, name: x.infusion?.returns.name ?? x.name, note: about(x), about: x.entry })),
          ...bases.map((x) => ({ value: x.id, base: x.id, name: x.name, note: "Someone else's", about: x.id })),
        ],
        onPick: ({ target, base }) => confirmInfusion(infusion, { item, target, base }),
      });
    } catch (error) {
      return toast(error.message);
    }
  }

  async function confirmInfusion(infusion, { item, target, base }) {
    const send = async () => {
      if (!await change("infuse", { infusion: infusion.id, item, target, base })) return;
      const made = infused().at(-1);
      const isUnattuned = made.requiresAttunement && !made.isAttuned && !made.infusion.isCarriedByOther;
      toast(`Infused: ${made.name}${isUnattuned ? `. It isn't attuned, since you already have ${sheet.maximumAttunements} items attuned.` : ""}`);
    };
    const ended = endedInfusions(infused(), infusion.id, sheet.maximumInfusedItems.total, target);
    if (!ended.length) return send();
    return showDialog("End an infusion?", (close) => [
      ended.map((x) => h("p", {}, x.infusion.feature.id === infusion.id
        ? `${infusion.name} can only be in one item at a time. It leaves ${x.name}.`
        : x.id === target ? `An item can only have one infusion. ${x.infusion.feature.name} leaves this one.`
        : `You can only have ${sheet.maximumInfusedItems.total} infused items at once. This ends the oldest one, ${x.name}. To end a different one, do that first.`)),
      h("button", { type: "button", class: "primary", onclick: () => { close(); send(); } }, "End it and infuse"),
    ]);
  }

  function manageInfused(item) {
    const { feature, returns, isCarriedByOther } = item.infusion;
    showDialog(item.name, (close) => {
      const note = noteInput(item);
      const saveNote = () => note.value === note.defaultValue || change("item", { item: item.id, note: note.value });
      const send = (name, body) => async () => { if (await saveNote() && await change(name, { item: item.id, ...body })) close(); };
      return [
        h("p", {}, "This has your infusion ", entryLink(feature.id, feature.name), "."),
        h("p", {}, isCarriedByOther ? "Someone else has it, so it does nothing for you. It still counts toward your limit."
          : "If someone else carries it, it does nothing for you, but still counts toward your limit."),
        h("p", {}, returns ? `If you end the infusion, you get your ordinary ${returns.name} back.` : "If you end the infusion, this leaves your inventory."),
        h("div", { class: "row" },
          h("button", { type: "button", onclick: send("lend-infused", { isCarriedByOther: !isCarriedByOther }) },
            isCarriedByOther ? "Take it" : "Give it to someone else"),
          h("button", { type: "button", onclick: send("end-infusion") }, "End infusion")),
        h("label", { class: "field" }, "Note", note),
        h("button", { type: "button", class: "primary", onclick: async () => { if (await saveNote()) close(); } }, "Save"),
      ];
    });
  }

  // MARK: Items and money

  async function addItem() {
    try {
      const catalog = await Catalog.load();
      const add = (item, base) => change("add-item", { item, base, quantity: 1, tab: sheet.inventoryTabs.find((x) => x.id === openTab)?.id });
      pick("Add an item", {
        choices: catalog.choices({ source: "entries", kinds: ["weapon", "armor", "gear", "variant"] }),
        onPick: ({ value: item, name }) => chooseBase(item, name, add),
        last: [
          { name: "Write in an item…", run: (name) => writeInItem(name) },
          { name: "Create a new item…", run: () => startItem(catalog.entries) },
        ],
      });
    } catch (error) {
      toast(error.message);
    }
  }

  // An item that's only text, for jotting something down.
  function writeInItem(text) {
    showDialog("Write in an item", (close) => {
      const name = h("input", { type: "text", value: text, placeholder: "Such as a strange brass key", "aria-label": "Name" });
      const tab = sheet.inventoryTabs.find((x) => x.id === openTab)?.id;
      return h("form", { onsubmit: async (event) => {
        event.preventDefault();
        if (await change("add-text-item", { name: name.value, tab })) close();
      } },
      h("label", { class: "field" }, "Name", name),
      h("button", { type: "submit", class: "primary" }, "Add it"));
    });
  }

  const noteInput = (item) => h("textarea", { rows: 3, value: item.note ?? "" });

  function editItem(item) {
    showDialog(item.name, (close) => {
      const name = !item.entry && h("input", { type: "text", value: item.name, "aria-label": "Name" });
      const quantity = h("input", { type: "number", min: 0, value: String(item.quantity), "aria-label": "Quantity" });
      const note = noteInput(item);
      const tabs = sheet.inventoryTabs.length > 0 && h("select", {}, h("option", { value: "" }, "Carried"),
        sheet.inventoryTabs.map((x) => h("option", { value: x.id, selected: x.id === item.tab }, x.name)));
      const move = () => (tabs && tabs.value !== (item.tab ?? "") ? { move: { tab: tabs.value || undefined } } : {});
      const save = async (body) => { if (await change("item", { item: item.id, ...body })) close(); };
      return h("form", { onsubmit: (event) => { event.preventDefault(); save({ quantity: Number(quantity.value), note: note.value, ...(name ? { name: name.value } : {}), ...move() }); } },
        name && h("label", { class: "field" }, "Name", name),
        h("label", { class: "field" }, "Quantity", quantity),
        tabs && h("label", { class: "field" }, "Tab", tabs),
        h("label", { class: "field" }, "Note", note),
        h("div", { class: "row" },
          h("button", { type: "submit", class: "primary" }, "Save"),
          h("button", { type: "button", onclick: () => save({ quantity: 0 }) }, "Remove it")));
    });
  }

  function editTabs() {
    showDialog("Tabs", (close) => {
      const list = h("ul", { class: "tab-names" });
      const add = ({ id: value, name } = {}) => {
        const row = h("li", { class: "row", "data-id": value },
          h("input", { type: "text", class: "grow", required: true, value: name ?? "", placeholder: "Such as Bag of Holding", "aria-label": "Name" }),
          h("button", { type: "button", "aria-label": `Remove ${name ?? "this tab"}`, onclick: () => row.remove() }, "✕"));
        list.append(row);
        return row;
      };
      sheet.inventoryTabs.forEach((x) => add(x));
      if (!sheet.inventoryTabs.length) add();
      const save = async (event) => {
        event.preventDefault();
        const tabs = [...list.children].map((x) => ({ id: x.dataset.id, name: x.querySelector("input").value }));
        if (await change("inventory-tabs", { tabs })) close();
      };
      return h("form", { onsubmit: save },
        h("p", { class: "muted small" }, "Move an item from its ⋯ menu. If you remove a tab, you carry its items again."),
        list,
        h("p", { class: "no-tabs" }, "No tabs. You'll carry everything."),
        h("button", { type: "button", onclick: () => add().querySelector("input").focus() }, "Add a tab"),
        h("div", { class: "row" }, h("button", { type: "submit", class: "primary" }, "Save")));
    });
  }

  function changeMoney() {
    showDialog("Money", (close) => {
      const inputs = coinNames.map(([name]) => h("input", { type: "number", min: 0, step: 1, inputmode: "numeric", "aria-label": `Amount of ${name}` }));
      const add = async (sign) => {
        const coins = Object.fromEntries(coinNames.map(([name], index) => [name, sheet.coins[name] + sign * Number(inputs[index].value)]));
        const short = coinNames.find(([name]) => coins[name] < 0);
        if (short) toast(`You don't have that much ${short[0]}`);
        else if (await change("profile", { coins })) close();
      };
      return h("form", { onsubmit: (event) => { event.preventDefault(); add(event.submitter?.value === "spend" ? -1 : 1); } },
        h("div", { class: "coins" }, coinNames.map(([name, unit], index) => h("label", { class: "field" },
          capitalize(name), inputs[index], h("span", { class: "muted small" }, `Have ${sheet.coins[name]} ${unit}`)))),
        h("div", { class: "row" },
          h("button", { type: "submit", class: "primary", value: "gain" }, "Gain"),
          h("button", { type: "submit", value: "spend" }, "Spend")));
    });
  }

  async function toggle(event, name, body) {
    const input = event.target;
    const isChanged = await change(name, body);
    if (!isChanged) input.checked = !input.checked;
    return isChanged;
  }

  function features() {
    const keyed = sheet.features.map((x, index) => ({ ...x, key: `feature-${index}-${x.id}` }));
    return keyed.length > 0 && section("Features", "features", scrolling("Features", nestFeatures(keyed).map((x) => featureRow(x))));
  }

  function featureRow(feature, isNested = false) {
    const infusion = usableInfusions().find((x) => x.id === feature.id);
    const item = infused().find((x) => x.infusion.feature.id === feature.id);
    const picks = feature.children.length > 3 ? `${feature.children.length} picked` : feature.children.map((x) => x.name).join(", ");
    const note = [isNested ? item && "In use" : feature.source, picks].filter(Boolean).join(" · ");
    return h("details", { "data-key": feature.key },
      h("summary", {}, feature.name, note && h("span", { class: "muted small" }, ` ${note}`),
        !actionWithProse(feature.id) && !hasResource(feature.id) && prose(feature.id)),
      feature.children.length > 0 && h("div", { class: "nested" }, feature.children.map((x) => featureRow(x, true))),
      renderMarkdown(feature.text, openEntry),
      infusion && h("div", { class: "row" },
        h("p", { class: "muted small grow" }, item && `In use: ${item.name}`),
        h("button", { type: "button", "data-key": `infuse-${feature.id}`, "aria-label": `Infuse an item with ${feature.name}`, onclick: () => infuse(infusion) }, "Infuse an item")));
  }

  function notes() {
    const tabs = [["backstory", "Backstory"], ["description", "Description"], ["notes", "General"]];
    const open = sheet.notesTab ?? "notes";
    const name = tabs.find(([key]) => key === open)[1];
    const input = h("textarea", {
      rows: 6, "aria-label": name, "data-key": `notes-${open}`, value: sheet[open] ?? "",
      onchange: () => change("profile", { [open]: input.value }),
    });
    return section("Notes", "notes",
      h("div", { class: "row groups", role: "group", "aria-label": "Tabs" }, tabs.map(([key, label]) => h("button", {
        type: "button", "data-key": `notes-tab-${key}`, "aria-pressed": String(key === open),
        onclick: () => change("profile", { notesTab: key }),
      }, label))),
      input);
  }

  render();
  return page;
}

const coinNames = [["platinum", "PP"], ["gold", "GP"], ["electrum", "EP"], ["silver", "SP"], ["copper", "CP"]];

export function coinsText(coins) {
  return coinNames.filter(([name]) => coins[name] > 0).map(([name, unit]) => `${coins[name]} ${unit}`).join(", ") || "0 GP";
}

// For prices, which are in copper.
export function money(copper) {
  const parts = [[Math.floor(copper / 100), "GP"], [Math.floor((copper % 100) / 10), "SP"], [copper % 10, "CP"]];
  return parts.filter(([count]) => count > 0).map(([count, unit]) => `${count} ${unit}`).join(", ") || "0 GP";
}
