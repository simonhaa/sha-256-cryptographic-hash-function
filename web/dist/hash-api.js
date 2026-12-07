const OPCODES = new Map([["sha256", 1], ["hmac", 2], ["merkle", 3]]);
const MAX_BYTES = 65535;
const EMPTY = new Uint8Array();

function validate(mode, message, key) {
  if (!OPCODES.has(mode)) throw new Error("Unknown hash mode.");
  for (const field of [message, key]) {
    if (!(field instanceof Uint8Array) || field.length > MAX_BYTES)
      throw new Error("Each input must contain at most 65,535 bytes.");
  }
  if (mode !== "hmac" && key.length) throw new Error("Only HMAC accepts a key.");
}

async function sha256(bytes) {
  return new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
}

async function merkle(message) {
  let level = [];
  for (let offset = 0; offset < Math.max(1, message.length); offset += 256) {
    const leaf = message.subarray(offset, offset + 256);
    const data = new Uint8Array(1 + leaf.length);
    data.set(leaf, 1);
    level.push(await sha256(data));
  }
  while (level.length > 1) {
    const parents = [];
    for (let i = 0; i < level.length; i += 2) {
      if (i + 1 === level.length) {
        parents.push(level[i]);
      } else {
        const pair = new Uint8Array(65);
        pair[0] = 1;
        pair.set(level[i], 1);
        pair.set(level[i + 1], 33);
        parents.push(await sha256(pair));
      }
    }
    level = parents;
  }
  return level[0];
}

export async function computeReference(mode, message, key = EMPTY) {
  validate(mode, message, key);
  if (mode === "sha256") return sha256(message);
  if (mode === "merkle") return merkle(message);
  // Web Crypto rejects zero-length HMAC keys. Both forms normalize to K0=0.
  const material = key.length ? key : new Uint8Array(64);
  const hmacKey = await crypto.subtle.importKey("raw", material,
    {name: "HMAC", hash: "SHA-256"}, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", hmacKey, message));
}

async function timed(operation, milliseconds = 5000) {
  let timer;
  try {
    return await Promise.race([operation, new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error("Board transfer timed out.")), milliseconds);
    })]);
  } finally {
    clearTimeout(timer);
  }
}

// Keep extra bytes from a single USB read (status and digest can arrive together).
function bufferedReader(reader) {
  let pending = EMPTY;
  return async function read(count) {
    const result = new Uint8Array(count);
    let offset = 0;
    while (offset < count) {
      if (!pending.length) {
        const {value, done} = await timed(reader.read());
        if (done) throw new Error("The serial connection closed.");
        pending = value;
      }
      const n = Math.min(pending.length, count - offset);
      result.set(pending.subarray(0, n), offset);
      pending = pending.subarray(n);
      offset += n;
    }
    return result;
  };
}

export class BoardConnection {
  constructor(onDisconnect = () => {}, serial = globalThis.navigator?.serial) {
    this.serial = serial;
    this.port = null;
    this.active = false;
    this.onLost = event => {
      if (event.target !== this.port) return;
      this.port = null;
      onDisconnect();
    };
  }
  get connected() { return this.port !== null; }

  async connect() {
    if (this.port) return;
    if (!this.serial) throw new Error("Open this localhost page in a desktop browser with Web Serial, such as Chrome or Edge.");
    const port = await this.serial.requestPort();
    await port.open({baudRate: 115200, dataBits: 8, stopBits: 1, parity: "none", flowControl: "none"});
    this.port = port;
    port.addEventListener("disconnect", this.onLost, {once: true});
  }
  async disconnect() {
    if (this.active) throw new Error("Wait for the current transfer to finish.");
    const port = this.port;
    if (!port) return;
    await port.close();
    port.removeEventListener("disconnect", this.onLost);
    this.port = null;
  }
  async compute(mode, message, key = EMPTY, onProgress = () => {}) {
    validate(mode, message, key);
    const port = this.port;
    if (!port) throw new Error("Connect the FPGA first.");
    if (this.active) throw new Error("A board transfer is already running.");
    this.active = true;
    let reader, writer, failed = false;
    try {
      reader = port.readable.getReader();
      writer = port.writable.getWriter();
      const read = bufferedReader(reader);
      async function expect(expected) {
        const [status] = await read(1);
        if (status === 0x15) throw new Error("The FPGA rejected this command. Check the loaded bitstream.");
        if (status !== expected) throw new Error("Unexpected serial response.");
      }
      const header = new Uint8Array(5);
      const lengths = new DataView(header.buffer);
      header[0] = OPCODES.get(mode);
      lengths.setUint16(1, key.length);
      lengths.setUint16(3, message.length);
      await timed(writer.write(header));
      let sent = 0;
      for (const field of [key, message]) {
        for (let i = 0; i < field.length; i += 16) {
          await expect(0x06);
          const part = field.subarray(i, i + 16);
          await timed(writer.write(part));
          sent += part.length;
          onProgress(sent, key.length + message.length);
        }
      }
      await expect(0x00);
      return await read(32);
    } catch (error) {
      failed = true;
      // An unplugged driver can leave its active write pending indefinitely.
      // Request cancellation, then release the locks even if abort never settles.
      void Promise.allSettled([reader?.cancel(), writer?.abort()]);
      throw new Error(error.message + " Press Center on the board, then reconnect.");
    } finally {
      reader?.releaseLock();
      writer?.releaseLock();
      this.active = false;
      if (failed && port === this.port) {
        this.port = null;
        port.removeEventListener("disconnect", this.onLost);
        await timed(port.close(), 500).catch(() => {});
      }
    }
  }
}
