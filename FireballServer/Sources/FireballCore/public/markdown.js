// A small part of Markdown, for rules text: paragraphs, headings, lists,
// tables, bold, italics, and links to other entries.
import { h } from "./dom.js";

// Splits text into blocks. Kept apart from rendering so tests don't need a DOM.
export function parseMarkdown(text) {
  const blocks = [];
  for (const chunk of text.replaceAll("\r\n", "\n").split(/\n{2,}/)) {
    let lines = chunk.split("\n").filter((line) => line.trim());
    while (lines.length) {
      const heading = lines[0].match(/^(#{1,6}) +(.*)$/);
      if (heading) {
        blocks.push({ type: "heading", level: heading[1].length, text: parseInline(heading[2]) });
        lines = lines.slice(1);
        continue;
      }
      const kind = lineKind(lines[0]);
      let end = 1;
      while (end < lines.length && lineKind(lines[end]) === kind && !/^#{1,6} /.test(lines[end])) end++;
      blocks.push(block(kind, lines.slice(0, end)));
      lines = lines.slice(end);
    }
  }
  return blocks;
}

function lineKind(line) {
  if (/^[-*] /.test(line)) return "list";
  if (/^\d+\. /.test(line)) return "numbers";
  if (/^\|.*\|\s*$/.test(line)) return "table";
  return "paragraph";
}

function block(kind, lines) {
  switch (kind) {
    case "list":
    case "numbers":
      return { type: kind, items: lines.map((line) => parseInline(line.replace(/^([-*]|\d+\.) /, ""))) };
    case "table": {
      const rows = lines.map((line) =>
        line.trim().slice(1, -1).split("|").map((cell) => cell.trim()));
      const hasHeader = rows.length > 1 && rows[1].every((cell) => /^:?-+:?$/.test(cell));
      return {
        type: "table",
        header: hasHeader ? rows[0].map(parseInline) : null,
        rows: (hasHeader ? rows.slice(2) : rows).map((row) => row.map(parseInline)),
      };
    }
    default:
      return { type: "paragraph", text: parseInline(lines.join(" ")) };
  }
}

// Text becomes strings, and { type: "bold" | "italic" | "link", children }.
export function parseInline(text) {
  const nodes = [];
  const pattern = /\*\*(.+?)\*\*(?!\*)|\*([^\s*](?=\*(?!\*))|\S(?:.*?\S)?)\*|\[([^\]]*)\]\(([^)]*)\)/g;
  let position = 0;
  for (const match of text.matchAll(pattern)) {
    if (match.index > position) nodes.push(text.slice(position, match.index));
    if (match[1] !== undefined) nodes.push({ type: "bold", children: parseInline(match[1]) });
    else if (match[2] !== undefined) nodes.push({ type: "italic", children: parseInline(match[2]) });
    else nodes.push({ type: "link", target: match[4], children: parseInline(match[3]) });
    position = match.index + match[0].length;
  }
  if (position < text.length) nodes.push(text.slice(position));
  return nodes;
}

// Renders text as elements. `openEntry` is called with an entry's ID when its
// link is pressed.
export function renderMarkdown(text, openEntry) {
  const inline = (nodes) => nodes.map((node) => {
    if (typeof node === "string") return node;
    switch (node.type) {
      case "bold": return h("strong", {}, inline(node.children));
      case "italic": return h("em", {}, inline(node.children));
      default:
        return h("button", {
          type: "button", class: "link", onclick: () => openEntry(node.target),
        }, inline(node.children));
    }
  });
  const row = (cells, tag) => h("tr", {}, cells.map((cell) => h(tag, {}, inline(cell))));
  return h("div", { class: "prose" }, parseMarkdown(text).map((block) => {
    switch (block.type) {
      case "heading": return h(`h${Math.min(6, block.level + 2)}`, {}, inline(block.text));
      case "list": return h("ul", {}, block.items.map((item) => h("li", {}, inline(item))));
      case "numbers": return h("ol", {}, block.items.map((item) => h("li", {}, inline(item))));
      case "table":
        return h("div", { class: "table" }, h("table", {},
          block.header && h("thead", {}, row(block.header, "th")),
          h("tbody", {}, block.rows.map((cells) => row(cells, "td")))));
      default: return h("p", {}, inline(block.text));
    }
  }));
}
