// Talks to the page in the app through WebView2's debugging port.
// Usage: node page.mjs <port> <step> [argument]
const [port, step, argument] = process.argv.slice(2);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const limit = setTimeout(() => { console.error("timed out"); process.exit(2); }, 45000);

async function page() {
  for (;;) {
    try {
      const targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
      const found = targets.find((x) => x.type === "page" && x.url.startsWith("http://127.0.0.1:4634"));
      if (found) return found;
    } catch {}
    await sleep(200);
  }
}

const socket = new WebSocket((await page()).webSocketDebuggerUrl);
await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
let id = 0;
const waiting = new Map(), events = [];
socket.onmessage = ({ data }) => {
  const message = JSON.parse(data);
  if (message.id) { waiting.get(message.id)?.(message); return; }
  events.push(message);
};
const send = (method, params = {}) => new Promise((resolve, reject) => {
  waiting.set(++id, (x) => (x.error ? reject(new Error(`${method}: ${x.error.message}`)) : resolve(x.result)));
  socket.send(JSON.stringify({ id, method, params }));
});
const evaluate = async (expression) => {
  const { result, exceptionDetails } = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true, userGesture: true });
  if (exceptionDetails) throw new Error(JSON.stringify(exceptionDetails));
  return result.value;
};
const until = async (expression) => { while (!await evaluate(expression).catch(() => false)) await sleep(100); };
const click = async (find) => {
  await until(`Boolean(${find})`);
  const { x, y } = await evaluate(`(() => { const e = ${find}; e.scrollIntoView({ block: "center" }); const r = e.getBoundingClientRect(); return { x: r.x + r.width / 2, y: r.y + r.height / 2 }; })()`);
  for (const type of ["mousePressed", "mouseReleased"]) await send("Input.dispatchMouseEvent", { type, x, y, button: "left", clickCount: 1 });
};
const link = (text) => `[...document.querySelectorAll("a, button")].find((e) => e.textContent.trim() === ${JSON.stringify(text)})`;

const steps = {
  async ready() {
    await until(`document.querySelector("main h1")`);
    console.log(await evaluate("`${document.title} | ${innerWidth}x${innerHeight} @${devicePixelRatio} | ${navigator.userAgent}`"));
  },
  async import() {
    await until(`document.querySelector("input[type=file]")`);
    const { root } = await send("DOM.getDocument");
    const { nodeId } = await send("DOM.querySelector", { nodeId: root.nodeId, selector: "input[type=file]" });
    await send("DOM.setFileInputFiles", { files: [argument], nodeId });
    await until(link("Export"));
    console.log(await evaluate(`document.querySelector(".cards").innerText`));
  },
  async export() {
    await click(link("Export"));
    await sleep(3000);
  },
  async sheet() {
    await click(`document.querySelector(".cards a")`);
    await until(`document.querySelector(".columns")`);
    console.log(await evaluate("document.title"));
  },
  async open() {
    await evaluate(`location.href = ${JSON.stringify(argument)}`).catch(() => {});
    await sleep(1500);
    const url = await evaluate("location.href");
    console.log(url);
    if (!url.startsWith("http://127.0.0.1:4634/")) throw new Error("It left the site");
  },
  // Leaves a change unsaved in a new homebrew entry.
  async edit() {
    await evaluate(`location.href = "/content/new?make=spell"`).catch(() => {});
    await click(`document.querySelector(".form input[type=text]")`);
    await send("Input.insertText", { text: "Unsaved" });
    await sleep(500);
    console.log(await evaluate(`document.querySelector(".form input[type=text]").value`));
  },
  // Waits for the question about leaving, and answers it.
  async leave() {
    await send("Page.enable");
    console.log("listening");
    while (!events.some((x) => x.method === "Page.javascriptDialogOpening")) await sleep(50);
    console.log(events.find((x) => x.method === "Page.javascriptDialogOpening").params.type);
    await send("Page.handleJavaScriptDialog", { accept: argument === "yes" }).catch((error) => console.log(error.message));
    await sleep(500);
  },
};
await steps[step]();
clearTimeout(limit);
socket.close();
process.exit(0);
