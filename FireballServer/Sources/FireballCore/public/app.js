import { buildPage } from "./build.js";
import { charactersPage } from "./characters.js";
import { contentPage, editPage, newPage, tagsPage } from "./content.js";
import { h, watchPresses } from "./dom.js";
import { packsPage } from "./packs.js";
import { sheetPage } from "./sheet.js";
import { createTray } from "./tray.js";

async function page() {
  const [section, id, ...rest] = location.pathname.split("/").filter(Boolean);
  if (section === "characters" && rest[0] === "build") return buildPage(id);
  if (section === "characters" && id) {
    document.body.append(createTray());
    return sheetPage(id);
  }
  if (section === "content") {
    if (id === "new") return newPage(new URLSearchParams(location.search));
    if (id === "packs") return packsPage();
    if (id === "tags") return tagsPage();
    // IDs can contain slashes.
    if (id === "edit") return editPage(rest.join("/"));
    return contentPage();
  }
  return charactersPage();
}

// Marks the part of the site this page is in.
function markSection() {
  const path = location.pathname.startsWith("/content") ? "/content" : "/";
  document.querySelector(`.topbar a[href="${path}"]:not(.wordmark)`).setAttribute("aria-current", "true");
}

async function start() {
  const placeholder = document.querySelector("main");
  try {
    placeholder.replaceWith(await page());
  } catch (error) {
    placeholder.replaceChildren(h("h1", {}, "Something went wrong"), h("p", {}, error.message));
  }
}

// A page the browser kept might be out of date.
window.addEventListener("pageshow", (event) => {
  if (event.persisted && location.pathname.startsWith("/characters/")) location.reload();
});

watchPresses();
markSection();
start();
