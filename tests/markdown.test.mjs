import assert from "node:assert/strict";
import { test } from "node:test";
import { parseInline, parseMarkdown } from "../FireballServer/Sources/FireballCore/public/markdown.js";

test("inline styles and links", () => {
  assert.deepEqual(parseInline("a **b** *c* [d](srd:x)."), [
    "a ", { type: "bold", children: ["b"] }, " ", { type: "italic", children: ["c"] }, " ",
    { type: "link", target: "srd:x", children: ["d"] }, ".",
  ]);
  assert.deepEqual(parseInline("**[a](b)**"), [
    { type: "bold", children: [{ type: "link", target: "b", children: ["a"] }] },
  ]);
  assert.deepEqual(parseInline("***a.*** b"), [
    { type: "bold", children: [{ type: "italic", children: ["a."] }] }, " b",
  ]);
  const italic = (x) => ({ type: "italic", children: [x] });
  assert.deepEqual(parseInline("*C* and *D*, or *ef*"), [italic("C"), " and ", italic("D"), ", or ", italic("ef")]);
  assert.deepEqual(parseInline("**C** *D*"), [{ type: "bold", children: ["C"] }, " ", italic("D")]);
  assert.deepEqual(parseInline("***C*** *D*"), [{ type: "bold", children: [italic("C")] }, " ", italic("D")]);
  assert.deepEqual(parseInline("2 * 3 * 4"), ["2 * 3 * 4"]);
  assert.deepEqual(parseInline("<b>x</b>"), ["<b>x</b>"]);
});

test("blocks", () => {
  const types = parseMarkdown("# T\nOne\ntwo\n\n- a\n- b\n\n1. c\n\n| A | B |\n| --- | --- |\n| 1 | 2 |");
  assert.deepEqual(types.map((x) => x.type), ["heading", "paragraph", "list", "numbers", "table"]);
  assert.deepEqual(types[1].text, ["One two"]);
  assert.deepEqual(types[4], { type: "table", header: [["A"], ["B"]], rows: [[["1"], ["2"]]] });
});

test("a list right after its introduction", () => {
  assert.deepEqual(parseMarkdown("Pick:\n- a\n- b").map((x) => x.type), ["paragraph", "list"]);
});

test("empty text", () => assert.deepEqual(parseMarkdown(""), []));
