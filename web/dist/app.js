import { BoardConnection, computeReference } from "./hash-api.js";

const byId = (id) => document.getElementById(id);
const form = byId("workbench");
const encoder = new TextEncoder();
const modeNames = { sha256: "SHA-256", hmac: "HMAC-SHA-256", merkle: "Merkle-256" };
const sources = { message: "text", key: "text" };
const limit = 65535;
let busy = false;
let currentHex = "";
let copyTimer;

const board = new BoardConnection(() => {
  byId("execution").value = "browser";
  updateConnection();
  markStale();
  showNotice("Board disconnected. Reconnect it to run another hardware check.", true);
});

function mode() {
  return form.elements.mode.value;
}

function stateLine(message, state = "") {
  const line = byId("result-state");
  line.textContent = message;
  line.className = "result-state" + (state ? " " + state : "");
}

function showNotice(message = "", error = false) {
  const notice = byId("notice");
  notice.hidden = !message;
  notice.textContent = message;
  notice.classList.toggle("error", error);
}

function updateConnection() {
  byId("board-state").classList.toggle("connected", board.connected);
  byId("board-state").lastElementChild.textContent = board.connected ? "Board online" : "Board offline";
  byId("connect").textContent = board.connected ? "Disconnect board" : "Connect board";
  byId("execution").querySelector('[value="board"]').disabled = !board.connected;
}

function setBusy(value) {
  busy = value;
  for (const control of form.querySelectorAll("button, input, select, textarea")) control.disabled = value;
  byId("connect").disabled = value;
  byId("compute").textContent = value ? "Working…" : "Compute digest";
  form.setAttribute("aria-busy", String(value));
  updateConnection();
}

function markStale() {
  if (currentHex) stateLine("Inputs changed · compute again", "stale");
}

function sizeOf(field) {
  if (sources[field] === "file") return byId(field + "-file").files[0]?.size ?? 0;
  return encoder.encode(byId(field + "-text").value).length;
}

function updateFields() {
  byId("key-field").hidden = mode() !== "hmac";
  for (const field of ["message", "key"]) {
    const asFile = sources[field] === "file";
    const size = sizeOf(field);
    byId(field + "-file-wrap").hidden = !asFile;
    byId(field + "-text").hidden = asFile;
    let format = asFile ? "Binary" : "UTF-8";
    if (field === "message" && mode() === "merkle") {
      const leaves = Math.max(1, Math.ceil(size / 256));
      format += " · " + leaves + (leaves === 1 ? " leaf" : " leaves") + " · 256 B per leaf";
    }
    byId(field + "-format").textContent = format;
    const sizeLabel = byId(field + "-size");
    sizeLabel.textContent = size.toLocaleString() + (size === 1 ? " byte" : " bytes");
    sizeLabel.classList.toggle("invalid", size > limit);
  }
}

function fieldChanged() {
  updateFields();
  markStale();
  showNotice();
}

async function readField(field) {
  if (sizeOf(field) > limit) throw new Error("The " + field + " exceeds the 65,535-byte limit.");
  if (sources[field] === "text") return encoder.encode(byId(field + "-text").value);
  const file = byId(field + "-file").files[0];
  if (!file) throw new Error("Choose a " + field + " file first.");
  return new Uint8Array(await file.arrayBuffer());
}

function showDigest(bytes, selectedMode, source) {
  currentHex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
  const words = currentHex.match(/.{8}/g);
  byId("digest").replaceChildren(...words.map((word) => {
    const node = document.createElement("span");
    node.textContent = word;
    return node;
  }));
  const bits = byId("bit-grid").children;
  for (let bit = 0; bit < bits.length; bit++) {
    bits[bit].classList.toggle("one", Boolean(bytes[bit >> 3] & (0x80 >> (bit % 8))));
  }
  byId("result-mode").textContent = modeNames[selectedMode];
  byId("result-source").textContent = source;
  byId("copy").disabled = false;
  byId("copy-label").textContent = "Copy hex";
}

async function compute(event) {
  event?.preventDefault();
  if (busy) return;
  const selectedMode = mode();
  const hardware = byId("execution").value === "board";
  showNotice();
  setBusy(true);
  stateLine(hardware ? "Transferring to FPGA…" : "Computing reference…");
  try {
    const message = await readField("message");
    const key = selectedMode === "hmac" ? await readField("key") : new Uint8Array();
    const reference = await computeReference(selectedMode, message, key);
    if (hardware) {
      const digest = await board.compute(selectedMode, message, key, (sent, total) => {
        stateLine("Transferring · " + sent.toLocaleString() + " / " + total.toLocaleString() + " bytes");
      });
      showDigest(digest, selectedMode, "FPGA board");
      const matches = digest.length === reference.length && digest.every((byte, i) => byte === reference[i]);
      stateLine(matches ? "Verified against browser reference" : "Digest mismatch", matches ? "" : "failure");
      if (!matches) {
        const hex = Array.from(reference, (byte) => byte.toString(16).padStart(2, "0")).join("");
        showNotice("Browser reference: " + hex, true);
      }
    } else {
      showDigest(reference, selectedMode, "Browser reference");
      stateLine("Reference digest ready");
    }
  } catch (error) {
    stateLine(currentHex ? "Last completed digest · new run failed" : "Computation failed", "failure");
    showNotice(error.message || "Unable to compute digest.", true);
    if (!board.connected) byId("execution").value = "browser";
  } finally {
    setBusy(false);
  }
}

form.addEventListener("submit", compute);
form.addEventListener("input", fieldChanged);
for (const button of document.querySelectorAll("[data-source]")) {
  button.addEventListener("click", () => {
    const { field, source } = button.dataset;
    if (sources[field] === source) return;
    sources[field] = source;
    for (const item of document.querySelectorAll('[data-field="' + field + '"]')) {
      item.setAttribute("aria-pressed", String(item.dataset.source === source));
    }
    fieldChanged();
  });
}

byId("connect").addEventListener("click", async () => {
  if (busy) return;
  showNotice();
  setBusy(true);
  try {
    if (board.connected) {
      await board.disconnect();
      byId("execution").value = "browser";
    } else {
      if (!navigator.serial) throw new Error("Web Serial requires a supported browser such as Chrome or Edge, on localhost or HTTPS.");
      await board.connect();
      updateConnection();
      byId("execution").value = "board";
    }
    markStale();
  } catch (error) {
    showNotice(error.name === "NotFoundError" ? "No board selected." : (error.message || "Board connection failed."), error.name !== "NotFoundError");
  } finally {
    setBusy(false);
  }
});

byId("copy").addEventListener("click", async () => {
  try {
    await navigator.clipboard.writeText(currentHex);
    byId("copy-label").textContent = "Copied";
    clearTimeout(copyTimer);
    copyTimer = setTimeout(() => { byId("copy-label").textContent = "Copy hex"; }, 1600);
  } catch {
    showNotice("Clipboard access is unavailable. Select the hexadecimal digest to copy it.", true);
  }
});

byId("bit-grid").replaceChildren(...Array.from({ length: 256 }, () => document.createElement("i")));
updateFields();
compute();
