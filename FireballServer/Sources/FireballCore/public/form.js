// Builds a form from a type in `schema.js`. It changes the value it's given as
// the player types, so there's nothing to collect afterwards.
import { h, showDialog } from "./dom.js";
import { openEntry } from "./entry.js";
import { renderMarkdown } from "./markdown.js";
import { pick } from "./picker.js";
import { improvement, usualSubclassLevels } from "./classes.js";
import { addPart, anyScale, blank, blankCase, blankGrant, canBeLimited, conditions, fieldIssue, formulaParts, hasLevels, isUsed, partsOf, scaleIDs, title, usesClassLevels } from "./schema.js";

let lastID = 0;
const menuOptions = (menu) => {
  const all = menu.flatMap((x) => x.items);
  return menu.map((x) => h("optgroup", { label: x.label }, x.items.map((y) => h("option", { value: all.indexOf(y) }, y.label))));
};
const scaleOf = (id) => new RegExp(`scale\\(\\s*${id}\\s*\\)`, "g");

export class Form {
  // `context.kind` is the kind of entry. `onChange` is called after each change.
  constructor({ type, value, catalog, context, onChange, setUpSpellcasting }) {
    Object.assign(this, { type, value, catalog, onChange, setUpSpellcasting });
    this.context = { ...context, entry: value };
    // List items stay open when the list is drawn again.
    this.opened = new WeakSet();
    this.element = h("div", { class: "form" }, this.object(type, value, ""));
    this.element.addEventListener("input", () => this.changed({ isTyping: true }));
    this.element.addEventListener("change", () => this.changed());
  }

  // Draws everything again, after changes from outside.
  rebuild() {
    this.element.replaceChildren(this.object(this.type, this.value, ""));
    this.changed();
  }

  changed({ isTyping = false } = {}) {
    this.onChange({ isTyping });
    for (const card of this.element.querySelectorAll("details.card")) card.updateTitle();
    for (const field of this.element.querySelectorAll("[data-live]")) field.updateHidden();
  }

  // Shows issues from the server next to their fields. Returns those that
  // don't belong to any.
  showIssues(issues) {
    for (const element of this.element.querySelectorAll(".issue")) element.remove();
    const fields = [...this.element.querySelectorAll("[data-path]")].filter((x) => x.dataset.path);
    const unplaced = [];
    let first;
    for (const issue of issues) {
      const isInside = (path) => issue.path.startsWith(path) && /^$|^[.[]/.test(issue.path.slice(path.length));
      const matches = fields.filter((x) => isInside(x.dataset.path));
      const field = matches.reduce((best, x) => (x.dataset.path.length > (best?.dataset.path.length ?? 0) ? x : best), undefined);
      if (!field) {
        unplaced.push(issue);
        continue;
      }
      const message = h("p", { class: "issue", role: "alert" }, fieldIssue(issue, this.context.kind));
      // Inside a card, so that it's under the title.
      if (field.matches("details")) field.querySelector("summary").after(message);
      else field.append(message);
      for (let parent = field; parent; parent = parent.parentElement?.closest("details")) {
        if (parent.matches("details")) parent.open = true;
      }
      first ??= field;
    }
    first?.scrollIntoView({ block: "center" });
    first?.querySelector("input, select, textarea, button")?.focus({ preventScroll: true });
    return unplaced;
  }

  // Shows the first field the browser considers wrong, if there is one.
  checkValidity() {
    const input = this.element.querySelector(":is(input, select, textarea):invalid");
    if (!input) return true;
    for (let parent = input.closest("details"); parent; parent = parent.parentElement.closest("details")) parent.open = true;
    input.reportValidity();
    return false;
  }

  // MARK: Objects

  object(type, value, path) {
    return this.fields(() => type.fields, value, path);
  }

  fields(getFields, value, path) {
    const element = h("div", { class: "fields" });
    const isSet = (x) => x !== undefined && x !== false && !(Array.isArray(x) && !x.length);
    const isShown = (x) => isSet(value[x.key]) || !x.when || x.when(this.context, value);
    const live = (x, field) => {
      if (!x.isLive) return field;
      // Not while the player is still typing in it.
      field.updateHidden = () => { field.hidden = !isShown(x) && !field.contains(document.activeElement); };
      field.dataset.live = "";
      field.updateHidden();
      return field;
    };
    const render = () => element.replaceChildren(...getFields()
      .filter((x) => x.isLive || isShown(x))
      .filter((x) => x.type.is !== "partID" && !x.isUnused?.(value))
      .map((x) => live(x, this.field(x, value, path ? `${path}.${x.key}` : x.key, () => {
        render();
        element.querySelector(`[data-path="${CSS.escape(path ? `${path}.${x.key}` : x.key)}"] select`)?.focus();
      }))));
    render();
    return element;
  }

  field(field, parent, path, rerender) {
    const { key, type, optional } = field;
    const [label, hint] = [field.label, field.hint].map((x) => (typeof x === "function" ? x(this.context, parent) : x));
    if (type.isPlain) {
      parent[key] ??= blank(type);
      return h("div", { "data-path": path, class: "plain-field" }, this.object(type, parent[key], path));
    }
    if (type.is === "spellcastingSetup") {
      return h("div", { class: "field wide" }, h("div", { class: "row label" }, h("strong", {}, "Spellcasting")),
        h("button", { type: "button", onclick: () => this.setUpSpellcasting() }, parent.spellcasting ? "Set up again…" : "Set up spellcasting…"));
    }
    if (type.is === "when") return this.when(parent, path.slice(0, -".when".length));
    const id = `field-${++lastID}`;
    const set = (value) => {
      if (value === undefined) delete parent[key];
      else parent[key] = value;
      if (field.rerenders) rerender();
      if (field.rerendersForm) setTimeout(() => this.rebuild());
    };
    const hintElement = hint && h("p", { class: "muted small", id: `${id}-hint` }, hint);
    const attributes = { id, "aria-describedby": hint && `${id}-hint` };

    if (type.is === "flag") {
      return h("div", { class: hint ? "field wide" : "field wide flag", "data-path": path },
        h("label", {}, h("input", {
          ...attributes, type: "checkbox", checked: parent[key], onchange: (event) => set(event.target.checked),
        }), label), hintElement);
    }
    const isGroup = ["object", "list", "progression", "union", "levels", "checks", "picks"].includes(type.is);
    if (optional && (type.is === "object" || type.is === "list")) {
      return this.toggle({ key, label, type }, parent, path, attributes, hintElement);
    }
    if (isGroup) {
      if (parent[key] === undefined) parent[key] = blank(type);
      if (field.isCollapsed) {
        return h("details", { class: "field wide", "data-path": path, open: parent[key].length > 0 },
          h("summary", {}, h("strong", {}, label)), hintElement, this.group(type, parent, key, path, label));
      }
      return h("fieldset", { class: "field wide", "data-path": path, "aria-describedby": attributes["aria-describedby"] },
        h("legend", {}, label), hintElement, this.group(type, parent, key, path, label));
    }
    return h("div", { class: `field${type.is === "markdown" || field.isWide ? " wide" : ""}`, "data-path": path },
      h("label", { for: id }, label), this.control(type, parent[key], set, attributes, label, optional, parent, field.empty), hintElement);
  }

  // An object or list that might not be there.
  toggle({ key, label, type }, parent, path, attributes, hint) {
    const body = h("div", {});
    const render = () => body.replaceChildren(...(parent[key] === undefined ? [] : [this.group(type, parent, key, path, label)]));
    const input = h("input", {
      ...attributes, type: "checkbox", checked: parent[key] !== undefined,
      onchange: () => {
        if (input.checked) parent[key] = blank(type);
        else delete parent[key];
        render();
      },
    });
    render();
    return h("div", { class: "field wide", "data-path": path }, h("label", {}, input, label), hint, body);
  }

  group(type, parent, key, path, label) {
    switch (type.is) {
      case "object": return h("div", { class: "nested" }, this.object(type, parent[key], path));
      case "list": return this.list(type, parent[key], path);
      case "progression": return this.progression(type, parent[key], path);
      case "union": return this.union(type, parent, key, path, label);
      case "levels": return this.levels(parent, key, { allowsDice: true });
      case "checks": return this.checks(type, parent, key);
      case "picks": return this.picks(type, parent[key], label);
      default: throw new Error(`not a group: ${type.is}`);
    }
  }

  // MARK: Controls

  control(type, value, set, attributes, label, optional, parent, empty = "") {
    const number = (scale, step) => h("input", {
      ...attributes, type: "number", step, inputmode: step === 1 ? "numeric" : "decimal",
      value: value === undefined ? "" : String(value / scale),
      oninput: ({ target }) => set(target.value === "" ? undefined : scale === 1 ? Number(target.value) : Math.round(target.value * scale)),
    });
    switch (type.is) {
      case "integer": return number(1, 1);
      case "decimal": return number(1, "any");
      case "money": return number(100, 0.01);
      case "select":
        return h("select", { ...attributes, onchange: ({ target }) => set(target.value || undefined) },
          (optional || value === undefined) && h("option", { value: "" }, optional ? empty : "Pick one"),
          type.options.map((x) => h("option", { value: x.value, selected: x.value === value }, x.name)));
      case "pick": return this.pick(type, value, set, attributes, label, optional);
      case "markdown": return this.markdown(value, set, attributes);
      case "formula": return this.formula(type, value, set, attributes, label, optional, parent);
      case "text":
        return h("input", {
          ...attributes, type: "text", value: value ?? "",
          oninput: ({ target }) => set(target.value.trim() === "" && optional ? undefined : target.value),
        });
      default: throw new Error(`unknown type: ${type.is}`);
    }
  }

  // A number or dice. It can have a different value from some levels on, which
  // is kept in the entry's `scaling`.
  formula(type, value, set, attributes, label, optional, parent) {
    const { scaling } = this.value;
    const input = h("input", {
      ...attributes, type: "text", value: value ?? "", class: "formula",
      oninput: () => {
        set(input.value.trim() || undefined);
        if (key() !== shown) render();
      },
    });
    const more = h("div", { class: "growth" });
    const box = this.formulaBox(input, type, label);
    const element = h("div", {}, box, more);
    const replace = (text) => {
      input.value = text;
      input.dispatchEvent(new Event("input", { bubbles: true }));
    };
    const used = () => scaleIDs(input.value);
    const own = () => (scaling ?? []).filter((x) => used().includes(x.id));
    const canGrow = () => !used().length && (!optional || input.value.trim() !== "");
    const key = () => `${canGrow()} ${own().length > 0} ${used().join()}`;
    let shown;

    const swap = (id, text) => {
      replace(input.value.replace(scaleOf(id), text));
      // Others might still use it.
      if (!isUsed(this.value, id)) scaling.splice(scaling.findIndex((x) => x.id === id), 1);
      input.focus();
    };
    const search = (onPick) => this.search("Pick a number that grows with level", { source: "parts", kind: "scaling" }, onPick);
    const grow = () => {
      const text = input.value.trim();
      if (!scaling) {
        search((x) => replace(text ? `${text} + scale(${x.value})` : `scale(${x.value})`));
        return;
      }
      const isPlain = /^[\dd+\-\s]*$/.test(text);
      const ids = new Set(scaling.map((x) => x.id));
      let id = "growing";
      for (let n = 2; ids.has(id); n++) id = `growing-${n}`;
      scaling.push({ id, name: [parent.name, label].filter(Boolean).join(": "), values: isPlain && text ? { [parent.level ?? 1]: text } : {} });
      replace(isPlain ? `scale(${id})` : `${text} + scale(${id})`);
      more.querySelector("button.add-level")?.click();
    };

    const panel = (number, isAlone) => h("div", { class: "nested" },
      !isAlone && h("strong", { class: "small" }, number.name),
      this.levels(number, "values", type),
      usesClassLevels(this.context) && h("select", {
        "aria-label": "Which levels count", onchange: ({ target }) => {
          if (target.value) number.usesCharacterLevel = true;
          else delete number.usesCharacterLevel;
        },
      }, h("option", { value: "" }, "Levels in the class"), h("option", { value: "character", selected: number.usesCharacterLevel }, "The character's levels")),
      h("div", { class: "row small" },
        h("button", { type: "button", onclick: () => swap(number.id, Object.values(number.values)[0] ?? "") }, "Same at every level"),
        h("button", { type: "button", onclick: () => search((x) => { if (x.value !== number.id) swap(number.id, `scale(${x.value})`); }) }, "Use another number…")));

    const render = () => {
      shown = key();
      const numbers = own();
      const isAlone = numbers.length === 1 && input.value.trim() === `scale(${numbers[0].id})`;
      box.hidden = isAlone;
      const others = used().filter((x) => !numbers.some((y) => y.id === x));
      more.replaceChildren(...[
        ...others.map((x) => h("p", { class: "muted small" }, `Grows with level: ${this.name({ source: "parts", kind: "scaling" }, x)}`)),
        ...numbers.map((x) => panel(x, isAlone)),
        canGrow() && h("button", { type: "button", class: "link small", "aria-label": `${label} grows with level`, onclick: grow }, "Grows with level…"),
      ].filter(Boolean));
    };
    render();
    return element;
  }

  // Marks an input that takes formulas, with help for what this one can have.
  formulaBox(input, type, label) {
    const add = (part) => {
      input.value = addPart(input.value, part);
      input.dispatchEvent(new Event("input", { bubbles: true }));
    };
    const help = () => showDialog(`${label}: formula`, (close) => [
      h("p", { class: "muted small" }, "Combine these with +, −, and *. Pick one to add it."),
      h("dl", { class: "formula-parts" }, formulaParts(type, this.context).map(({ meaning, parts }) => [
        h("dt", {}, meaning),
        h("dd", {}, parts.map((x) => h("button", {
          type: "button", class: "formula", onclick: () => {
            close();
            add(x);
            input.focus();
          },
        }, x))),
      ])),
    ]);
    return h("div", { class: "formula-box" }, input,
      h("button", { type: "button", class: "plain", title: "Formula help", "aria-label": `Formula help for ${label}`, onclick: help }, "ƒx"));
  }

  markdown(value, set, attributes) {
    const input = h("textarea", { ...attributes, rows: 8, value: value ?? "", oninput: () => set(input.value) });
    const preview = h("div", { class: "preview", hidden: true });
    const link = h("button", { type: "button", onclick: () => this.search("Link to", { source: "entries", kinds: this.allKinds() }, (choice) => {
      const name = input.value.slice(input.selectionStart, input.selectionEnd) || choice.name;
      input.setRangeText(`[${name}](${choice.value})`, input.selectionStart, input.selectionEnd, "end");
      input.dispatchEvent(new Event("input", { bubbles: true }));
      input.focus();
    }) }, "Insert link");
    const toggle = h("button", { type: "button", "aria-pressed": "false", onclick: () => {
      const isShown = input.hidden;
      preview.replaceChildren(renderMarkdown(input.value, openEntry));
      preview.hidden = isShown;
      input.hidden = !isShown;
      link.disabled = !isShown;
      toggle.setAttribute("aria-pressed", String(!isShown));
    } }, "Preview");
    return h("div", {}, input, preview, h("div", { class: "row" }, link, toggle,
      h("span", { class: "muted small" }, "**bold**, *italics*, - lists, ### headings, | tables |")));
  }

  checks(type, parent, key) {
    return h("div", { class: "checks" }, type.options.map(({ value, name }) => h("label", {}, h("input", {
      type: "checkbox", checked: parent[key].includes(value),
      onchange: ({ target }) => {
        // In the usual order, whatever order they were picked in.
        const known = type.options.map((x) => x.value);
        parent[key].splice(0, Infinity, ...known.filter((x) => (x === value ? target.checked : parent[key].includes(x))),
          ...parent[key].filter((x) => !known.includes(x)));
      },
    }), name)));
  }

  // What limits a benefit: levels, what the sheet can check, and whether it's
  // up to the player. `common` in the schema puts it on every one.
  when(value, path) {
    const element = h("div", { class: "when" });
    const isByClass = usesClassLevels(this.context);
    const change = (isRemoved) => {
      render();
      this.changed();
      if (isRemoved) add().focus();
      else element.querySelector(".limit:last-of-type input")?.focus();
    };
    const add = () => element.querySelector("select");
    const limit = (key, label, input, remove) => h("div", { class: "row limit", "data-path": `${path}.${key}` }, h("span", {}, label), input,
      h("button", { type: "button", "aria-label": `Remove: ${label}`, onclick: () => { remove(); change(true); } }, "✕"));
    const level = (usesCharacterLevel) => () => {
      value.level = 1;
      if (usesCharacterLevel) value.usesCharacterLevel = true;
    };
    const render = () => {
      const current = value.conditions ?? [];
      const limits = [
        value.level !== undefined && limit("level", isByClass && !value.usesCharacterLevel ? "From class level" : "From level", h("input", {
          type: "number", min: 1, max: 20, value: String(value.level), "aria-label": "Level", oninput: ({ target }) => { value.level = target.value ? Number(target.value) : undefined; },
        }), () => { delete value.level; delete value.usesCharacterLevel; }),
        ...current.map((x) => limit("conditions", conditions.find((y) => y.value === x).name, undefined, () => {
          value.conditions = current.filter((y) => y !== x);
          if (!value.conditions.length) delete value.conditions;
        })),
        value.isSituational && limit("isSituational", "Other: see description", undefined, () => { delete value.isSituational; }),
      ].filter(Boolean);
      const options = [
        ...(hasLevels(this.context) && value.level === undefined ? [
          { label: isByClass ? "From a class level…" : "From a level…", run: level(false) }, isByClass && { label: "From a character level…", run: level(true) },
        ] : []),
        ...(canBeLimited(value) ? [
          ...conditions.filter((x) => !current.includes(x.value)).map((x) => ({ label: x.name, run: () => { value.conditions = [...current, x.value]; } })),
          !value.isSituational && { label: "Other: see description", run: () => { value.isSituational = true; } },
        ] : []),
      ].filter(Boolean);
      element.replaceChildren(...limits, options.length > 0 && h("select", { "aria-label": limits.length ? "Add another limit" : "When", onchange: ({ target }) => {
        options[Number(target.value)].run();
        change();
      } }, h("option", { value: "" }, limits.length ? "And…" : "Always"), options.map((x, index) => h("option", { value: index }, x.label))) || "");
    };
    render();
    return h("div", { class: "field wide" }, h("strong", {}, "When"), element);
  }

  // MARK: Picking

  allKinds() {
    return [...new Set(this.catalog.entries.map((x) => x.kind))];
  }

  // Parts of the entry in this form.
  parts() {
    return partsOf(this.value);
  }

  name(from, value) {
    const own = from.source === "parts" && this.parts()[from.kind].find((x) => x.id === value);
    return own ? own.name : this.catalog.name(value);
  }

  async search(title, from, onPick, rest = {}) {
    // There might be new entries, but the old ones will do.
    await this.catalog.refresh().catch(() => {});
    pick(title, { from, choices: this.catalog.choices(from, this.parts()), onPick, ...rest });
  }

  pick(type, value, set, attributes, label, optional) {
    const button = h("button", { ...attributes, type: "button", class: "picker", onclick: () => this.search(label, type.from, (choice) => {
      set(choice.value);
      update(choice.value);
      this.changed();
      button.focus();
    }) });
    const clear = optional && h("button", { type: "button", "aria-label": `Clear ${label}`, onclick: () => {
      set(undefined);
      update(undefined);
      this.changed();
      button.focus();
    } }, "✕");
    const update = (value) => {
      button.textContent = value === undefined ? "Choose…" : this.name(type.from, value);
      button.setAttribute("aria-label", `${label}: ${button.textContent}`);
      if (clear) clear.hidden = value === undefined;
    };
    update(value);
    return h("div", { class: "row" }, button, clear);
  }

  picks(type, values, label) {
    const element = h("div", { class: "row" });
    const replace = (choices) => {
      values.splice(0, values.length, ...choices.map((x) => x.value));
      render();
      this.changed();
      add.focus();
    };
    const add = h("button", {
      type: "button", "aria-label": `Add to ${label}`, onclick: () => this.search(label, type.from, undefined, { picked: [...values], onPickMany: replace }),
    }, "Add…");
    const render = () => element.replaceChildren(...values.map((value) => h("span", { class: "chip" }, this.name(type.from, value),
      h("button", { type: "button", class: "plain", "aria-label": `Remove ${this.name(type.from, value)}`, onclick: () => {
        values.splice(values.indexOf(value), 1);
        render();
        this.changed();
        add.focus();
      } }, "✕"))), add);
    render();
    return element;
  }

  // MARK: Lists

  // Fields that depend on a choice.
  union(type, parent, key, path, label) {
    const element = h("div", { class: "nested" });
    const render = () => {
      const value = parent[key];
      const select = h("select", { "aria-label": label, onchange: () => {
        parent[key] = blankCase(type, select.value);
        render();
        element.querySelector("select").focus();
      } }, Object.entries(type.cases).map(([name, x]) => h("option", { value: name, selected: name === value[type.key] }, x.label)));
      element.replaceChildren(select, this.fields(() => type.cases[value[type.key]].fields, value, path));
    };
    render();
    return element;
  }

  list(type, values, path) {
    const item = type.of();
    const items = h("div", { class: "items" });
    const render = () => {
      items.replaceChildren(...values.map((value, index) => this.item(item, value, `${path}[${index}]`, {
        noun: type.noun, index, count: values.length,
        move: (offset) => {
          values.splice(index + offset, 0, ...values.splice(index, 1));
          render();
          this.changed();
          items.children[index + offset].querySelector("summary, button")?.focus();
        },
        remove: () => {
          values.splice(index, 1);
          render();
          this.changed();
          add.focus();
        },
      })));
    };
    const append = (value, { isOpen = true } = {}) => {
      values.push(value);
      if (isOpen) this.opened.add(value);
      render();
      this.changed();
      items.lastElementChild.querySelector(".fields input, .fields select, .fields button, .fields textarea")?.focus();
    };
    const menu = item.is === "union" ? item.menu(this.context) : [];
    const add = item.is === "union"
      ? h("select", { "aria-label": `Add a ${type.noun}`, onchange: () => {
        const choice = menu.flatMap((x) => x.items)[Number(add.value)];
        add.value = "";
        this.addGrant(choice, append);
      } }, h("option", { value: "" }, `Add a ${type.noun}…`), menuOptions(menu))
      : h("button", { type: "button", onclick: () => append(blank(item)) }, `Add ${/^[aeiou]/.test(type.noun) ? "an" : "a"} ${type.noun}`);
    render();
    return h("div", { class: "list" }, items, add);
  }

  // Makes what was picked from the menu. Some go straight to picking which.
  addGrant(choice, append) {
    const value = blankGrant(choice);
    const [from, make] = choice.group ? [{ source: "proficiencies" }, (x) => ({ ...value, proficiency: x.value })]
      : choice.type === "entry" ? [{ source: "entries", kinds: [choice.kind] }, (x) => ({ ...value, entry: x.value })] : [];
    if (!from) return append(value);
    return this.search(choice.label.replace("…", ""), from, undefined, {
      group: choice.group, onPickMany: (list) => list.forEach((x) => append(make(x), { isOpen: false })),
    });
  }

  // Grants by level. A class can also have some that depend on whether it's the
  // character's first.
  progression(type, values, path) {
    const item = type.of();
    const isClass = this.context.kind === "class";
    const element = h("div", { class: "progression" });
    const suggested = isClass ? Array.from({ length: 20 }, (_, index) => index + 1) : this.subclassLevels();
    const extra = new Set();
    // Those without a level come with the class or subclass itself.
    const levelOf = (x) => x.level ?? suggested[0];

    const insert = (value, { isOpen = true } = {}) => {
      values.push(value);
      if (isOpen) this.opened.add(value);
      render();
      this.changed();
    };

    const adder = (label, start, { groups, extras = [] }) => {
      const items = [...extras, ...groups.flatMap((x) => x.items)];
      const select = h("select", { class: "adder", "aria-label": label, onchange: () => {
        const choice = items[Number(select.value)];
        select.value = "";
        if (choice.run) return choice.run();
        return this.addGrant(choice, (x, rest) => insert({ ...x, ...start }, rest));
      } }, h("option", { value: "" }, "Add…"), menuOptions([...(extras.length ? [{ label: "Usual", items: extras }] : []), ...groups]));
      return select;
    };

    // Mostly features.
    const menu = item.menu(this.context).sort((a, b) => b.label.startsWith("Features") - a.label.startsWith("Features"));
    const row = (label, hint, items, add) => h("div", { class: items.length ? "level" : "level bare" },
      h("div", { class: "level-name" }, label, hint && h("span", { class: "muted small" }, hint)),
      h("div", { class: "level-items" }, items.map((x) => this.item(item, x, `${path}[${values.indexOf(x)}]`, {
        noun: "benefit", index: 0, count: 1, canMove: !x.classUse,
        redraw: () => { render(); this.changed(); },
        remove: () => { values.splice(values.indexOf(x), 1); render(); this.changed(); },
      })), add));

    const levelRow = (level) => {
      const start = level === suggested[0] && !isClass ? {} : level === 1 ? {} : { level };
      const extras = isClass ? [{ label: "Ability score improvement", run: () => insert(improvement(level), { isOpen: false }) }] : [];
      return row(`Level ${level}`, "", values.filter((x) => !x.classUse && levelOf(x) === level), adder(`Add at level ${level}`, start, { groups: menu, extras }));
    };

    const render = () => {
      const levels = [...new Set([...suggested, ...extra, ...values.filter((x) => !x.classUse).map((x) => levelOf(x))])]
        .filter((x) => x >= 1 && x <= 20).sort((a, b) => a - b);
      const others = Array.from({ length: 20 }, (_, index) => index + 1).filter((x) => !levels.includes(x));
      const proficiencies = menu.filter((x) => x.label.startsWith("Proficiencies"));
      const training = (use, label, hint) => row(label, hint, values.filter((x) => x.classUse === use), adder(`Add: ${label.toLowerCase()}`, { classUse: use }, { groups: proficiencies }));
      const more = others.length > 0 && h("select", { "aria-label": "Use another level", onchange: () => {
        extra.add(Number(more.value));
        render();
      } }, h("option", { value: "" }, "Use another level…"), others.map((x) => h("option", { value: x }, `Level ${x}`)));
      element.replaceChildren(...[
        isClass && training("first", "As a first class", ""),
        isClass && training("additional", "When multiclassing", ""),
        ...levels.map((x) => levelRow(x)), more,
      ].filter(Boolean));
    };
    // A card's own level field moves it.
    element.addEventListener("change", (event) => {
      if (/^grants\[\d+\]\.level$/.test(event.target.closest("[data-path]")?.dataset.path ?? "")) render();
    });
    render();
    return element;
  }

  // The levels at which other subclasses of the same class give features.
  subclassLevels() {
    const parent = this.catalog.entries.find((x) => x.id === this.value.details.class);
    return parent?.subclassLevels?.length ? parent.subclassLevels : usualSubclassLevels;
  }

  // A feature or spell can only be opened, moved to another level, or removed.
  entryItem(value, path, { canMove, redraw, remove }) {
    const name = this.catalog.name(value.entry);
    return h("div", { class: "card row", "data-path": path },
      h("span", { class: "grow" }, this.catalog.isEntry(value.entry) ? h("button", { type: "button", class: "link", onclick: () => openEntry(value.entry) }, name) : name),
      canMove && hasLevels(this.context) && this.levelPicker(value, name, redraw),
      h("button", { type: "button", "aria-label": `Remove ${name}`, onclick: remove }, "Remove"));
  }

  levelPicker(value, name, onPick) {
    const isAlways = !["class", "subclass"].includes(this.context.kind);
    const level = value.level ?? (isAlways ? "" : 1);
    return h("select", { "aria-label": `Level for ${name}`, onchange: ({ target }) => {
      if (target.value) value.level = Number(target.value);
      else delete value.level;
      onPick();
    } }, isAlways && h("option", { value: "" }, "At any level"),
    Array.from({ length: 20 }, (_, index) => h("option", { value: index + 1, selected: index + 1 === level }, `${isAlways ? "From level" : "Level"} ${index + 1}`)));
  }

  item(type, value, path, { noun, index, count, move, remove, canMove = true, redraw = () => this.changed() }) {
    if (type.is === "union" && value.type === "entry") return this.entryItem(value, path, { canMove, redraw, remove });
    const fields = this.fields(
      () => (type.is === "union" ? [...type.cases[value[type.key]].fields, ...type.common] : type.fields), value, path,
    );
    const buttons = h("div", { class: "row item-buttons" },
      count > 1 && [
        h("button", { type: "button", disabled: index === 0, onclick: () => move(-1) }, "Move up"),
        h("button", { type: "button", disabled: index === count - 1, onclick: () => move(1) }, "Move down"),
      ],
      h("button", { type: "button", onclick: remove }, `Remove this ${noun}`));
    const isNamed = type.is === "union" || type.fields.some((x) => x.key === "name");
    if (!isNamed) return h("div", { class: "card", "data-path": path }, fields, buttons);

    const heading = h("span", {});
    const card = h("details", { class: "card", "data-path": path, open: this.opened.has(value) },
      h("summary", {}, heading), fields, buttons);
    card.addEventListener("toggle", () => {
      if (card.open) this.opened.add(value);
      else this.opened.delete(value);
    });
    // Formulas refer to these, so their ID matters.
    const isScaling = type.fields?.some((x) => x.type.is === "levels");
    const usage = isScaling && h("p", { class: "muted small" });
    if (usage) fields.after(usage);
    const original = value.id && this.catalog.originalPart(value.id, this.value.copiedFrom);
    if (original) {
      fields.before(h("p", { class: "muted small" },
        `Features that use the original ${original} use this instead.`));
    }
    card.updateTitle = () => {
      heading.textContent = title(value, type, (x) => this.catalog.name(x), (x) => this.grown(x));
      if (usage) usage.textContent = value.id
        ? `Formulas can use it as scale(${value.id})` : "Once it has a name, formulas can use it";
    };
    card.updateTitle();
    return card;
  }

  // A formula with what its numbers grow through, such as "1d6/1d8".
  grown(formula) {
    return formula?.replace(anyScale, (text, id) => {
      const values = Object.values(this.value.scaling?.find((x) => x.id === id)?.values ?? {});
      return values.length ? values.join("/") : text;
    });
  }

  // Formulas by the level they start at.
  levels(parent, key, { allowsDice }) {
    const rows = Object.entries(parent[key]).map(([level, formula]) => ({ level, formula }));
    if (!rows.length) rows.push({ level: "1", formula: "" });
    const valueLabel = allowsDice ? "Number or dice" : "Number";
    const element = h("div", { class: "items" });
    const save = () => {
      parent[key] = Object.fromEntries(rows.filter((x) => x.level && x.formula).map((x) => [x.level, x.formula]));
      check();
    };
    // Rows with problems would be lost.
    const check = () => [...element.children].forEach((element, index) => {
      const [level, formula] = element.querySelectorAll("input");
      const isRepeated = rows.findIndex((x) => Number(x.level) === Number(rows[index].level)) !== index;
      level.setCustomValidity(!rows[index].level ? "Enter a level" : isRepeated ? "There's already a value for this level" : "");
      formula.setCustomValidity(rows[index].formula ? "" : "Enter a value, or remove this level");
    });
    const input = (row, name, properties) => h("input", {
      "aria-label": name, value: row[properties.field], class: properties.class, type: properties.type, placeholder: properties.placeholder, min: properties.min, max: properties.max,
      oninput: ({ target }) => { row[properties.field] = target.value.trim(); save(); },
    });
    const render = () => {
      element.replaceChildren(...rows.map((row) => h("div", { class: "row" },
      "From level", input(row, "From level", { field: "level", type: "number", min: 1, max: 20 }),
      "it's", this.formulaBox(input(row, valueLabel, { field: "formula", type: "text", class: "formula", placeholder: allowsDice ? "2 or 1d6" : "2" }), { allowsDice, isGrowing: true }, valueLabel),
      h("button", { type: "button", "aria-label": "Remove this level", onclick: () => {
        rows.splice(rows.indexOf(row), 1);
        render();
        save();
        this.changed();
        add.focus();
      } }, "✕"))));
      check();
    };
    const add = h("button", { type: "button", class: "add-level", onclick: () => {
      const highest = Math.max(0, ...rows.map((x) => Number(x.level)));
      rows.push({ level: String(Math.min(highest + 1, 20)), formula: "" });
      render();
      element.lastElementChild.querySelector("input").focus();
    } }, "Add a level");
    render();
    return h("div", { class: "list" }, element, add);
  }
}
