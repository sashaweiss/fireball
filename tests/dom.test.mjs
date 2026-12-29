import assert from "node:assert/strict";
import { test } from "node:test";
import { h } from "../FireballServer/Sources/FireballCore/public/dom.js";

test("text boxes don't change what's typed", () => {
  globalThis.document = {
    createElement: () => ({
      attributes: {},
      setAttribute(name, value) { this.attributes[name] = value; },
      append() {},
    }),
  };
  const attributes = (tag, properties) => h(tag, properties).attributes;
  const off = {
    autocomplete: "off", autocorrect: "off", autocapitalize: "off", spellcheck: "false", writingsuggestions: "false",
  };
  assert.deepEqual(attributes("input", { type: "text" }), { ...off, type: "text" });
  assert.deepEqual(attributes("input", { type: "search" }), { ...off, type: "search" });
  assert.deepEqual(attributes("input"), off);
  assert.deepEqual(attributes("textarea", { rows: 3 }), { ...off, rows: 3 });
  assert.equal(attributes("textarea", { spellcheck: "true" }).spellcheck, "true");

  assert.deepEqual(attributes("input", { type: "number" }), { type: "number" });
  assert.deepEqual(attributes("div", null), {});
  delete globalThis.document;
});
