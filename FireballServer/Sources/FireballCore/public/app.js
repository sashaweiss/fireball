import { get, post } from "./api.js";
import { backBar, trackCharacter } from "./back.js";
import { buildPage } from "./build.js";
import { charactersPage } from "./characters.js";
import { contentPage, editPage, newPage, tagsPage } from "./content.js";
import { h, showDialog, toast, watchPopovers, watchPresses } from "./dom.js";
import { packsPage } from "./packs.js";
import { issueTexts } from "./schema.js";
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

// What the page is about editing, if it's anything.
const editedEntry = () => location.pathname.match(/^\/content\/edit\/(.+)/)?.[1];

// Marks the part of the site this page is in.
function markSection() {
  const path = location.pathname.startsWith("/content") ? "/content" : "/";
  document.querySelector(`.topbar a[href="${path}"]:not(.wordmark)`).setAttribute("aria-current", "true");
}

// Shows the way back to the character on Content's pages.
async function showBackBar() {
  document.querySelector(".back")?.remove();
  const bar = location.pathname.startsWith("/content") && await backBar(editedEntry());
  if (bar) document.querySelector("main").before(bar);
}

async function start() {
  const placeholder = document.querySelector("main");
  trackCharacter();
  await showBackBar();
  try {
    placeholder.replaceWith(await page());
    if (history.state?.scrollY) {
      scrollTo(0, history.state.scrollY);
      history.replaceState(null, "");
    }
  } catch (error) {
    placeholder.replaceChildren(h("h1", {}, "Something went wrong"), h("p", {}, error.issues ? issueTexts(error.issues).join("; ") : error.message));
  }
}

// Says which packs were changed to work with this version, until the player
// closes it.
async function showNotice() {
  const { updatedPacks } = await get("notice");
  if (!updatedPacks.length) return;
  const dismiss = () => post("notice/dismiss", { updatedPacks }).catch((error) => toast(error.message));
  showDialog(updatedPacks.length === 1 ? "Pack updated" : "Packs updated", (close) => [
    updatedPacks.length === 1
      ? h("p", {}, `Your ${updatedPacks[0]} pack was updated to work with this version of Fireball.`)
      : [h("p", {}, "These packs were updated to work with this version of Fireball:"), h("ul", {}, updatedPacks.map((x) => h("li", {}, x)))],
    h("button", { type: "button", class: "primary", onclick: close }, "OK"),
  ]).addEventListener("close", dismiss);
}

// How far down the page was when the player left it.
let leftAt;
window.addEventListener("pagehide", () => { leftAt = scrollY; });

// A page the browser kept might be out of date, but it can have changes that
// aren't saved.
window.addEventListener("pageshow", (event) => {
  if (!event.persisted) return;
  trackCharacter();
  const hasChanges = !window.dispatchEvent(new Event("beforeunload", { cancelable: true }));
  if (hasChanges) {
    showBackBar();
    return;
  }
  // The browser doesn't wait for the page to be drawn before it scrolls.
  history.replaceState({ scrollY: leftAt }, "");
  location.reload();
});

watchPresses();
watchPopovers();
markSection();
start().then(() => showNotice()).catch(() => {});
