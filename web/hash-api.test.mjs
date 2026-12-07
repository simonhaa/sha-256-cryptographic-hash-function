import assert from "node:assert/strict";
import { createHash, createHmac, webcrypto } from "node:crypto";
import { setImmediate as nextTurn, setTimeout as delay } from "node:timers/promises";
import test from "node:test";
import { BoardConnection, computeReference } from "./dist/hash-api.js";

if (!globalThis.crypto) Object.defineProperty(globalThis, "crypto", { value: webcrypto });

function bytes(length) {
  return Buffer.from(Array.from({ length }, (_, i) => (37*i + 11 + (i >> 8)) & 255));
}

const hash = data => createHash("sha256").update(data).digest();

// Split at the largest complete left subtree. This independently checks the
// browser implementation's level-by-level pairing and odd-node promotion.
function merkleRoot(message) {
  if (message.length <= 256) return hash(Buffer.concat([Buffer.from([0]), message]));
  const leaves = Math.ceil(message.length / 256);
  const split = 256 * 2 ** Math.floor(Math.log2(leaves - 1));
  return hash(Buffer.concat([Buffer.from([1]), merkleRoot(message.subarray(0, split)),
                             merkleRoot(message.subarray(split))]));
}

const modes = [
  { name: "sha256", opcode: 1, reference: message => hash(message) },
  { name: "hmac", opcode: 2,
    reference: (message, key) => createHmac("sha256", key).update(message).digest() },
  { name: "merkle", opcode: 3, reference: merkleRoot },
];

test("browser reference matches Node crypto on empty, full and partial blocks", async () => {
  for (const mode of modes) {
    for (const size of [0, 1, 255, 256, 257, 1025, 1792]) {
      for (const keySize of mode.opcode === 2 ? [0, 64, 131] : [0]) {
        const message = bytes(size), key = bytes(keySize);
        const actual = await computeReference(mode.name, message, key);
        assert.deepEqual(Buffer.from(actual), mode.reference(message, key));
      }
    }
  }
});

// A serial port with native Web Streams. close() enforces the browser's
// requirement that both stream locks have been released.
class MockPort extends EventTarget {
  opens = 0;
  closes = 0;
  async open(options) {
    assert.deepEqual(options, { baudRate: 115200, dataBits: 8, stopBits: 1,
                                parity: "none", flowControl: "none" });
    this.opens++;
    this.canceled = false;
    this.aborted = false;
    this.readable = new ReadableStream({
      start: source => { this.source = source; },
      cancel: () => { this.canceled = true; },
    });
    this.writable = new WritableStream({
      write: chunk => this.onWrite(Buffer.from(chunk)),
      abort: () => { this.aborted = true; },
    });
  }
  async close() {
    assert.equal(this.readable.locked, false);
    assert.equal(this.writable.locked, false);
    this.closes++;
  }
  send(data) { this.source.enqueue(Uint8Array.from(data)); }
}

// The fake board grants one write at a time, including a separate short
// chunk at each field boundary. It can split the final USB packet anywhere.
async function transaction(board, port, mode, message, key, fragmented) {
  const expected = mode.reference(message, key);
  const header = Buffer.from([mode.opcode, key.length >> 8, key.length & 255,
                              message.length >> 8, message.length & 255]);
  const writes = [header];
  const progress = [];
  let sent = 0;
  for (const field of [key, message]) {
    for (let i = 0; i < field.length; i += 16) {
      const part = field.subarray(i, i + 16);
      writes.push(part);
      sent += part.length;
      progress.push([sent, key.length + message.length]);
    }
  }
  let next = 0, granted = true;
  port.onWrite = async data => {
    assert.ok(granted, "write before credit");
    granted = false;
    assert.deepEqual(data, writes[next++]);
    if (next < writes.length) {
      // Return from write before delivering the next asynchronous byte credit.
      nextTurn().then(() => { granted = true; port.send([6]); });
    } else {
      const result = Buffer.concat([Buffer.from([0]), expected]);
      if (fragmented) {
        port.send(result.subarray(0, 3)); // status and digest prefix in one read
        port.send(result.subarray(3, 4));
        port.send(result.subarray(4));
      } else port.send(result);
    }
  };
  const reported = [];
  const actual = await board.compute(mode.name, message, key, (...args) => reported.push(args));
  assert.deepEqual(Buffer.from(actual), expected);
  assert.deepEqual(reported, progress);
  assert.equal(next, writes.length);
  assert.equal(port.readable.locked, false);
  assert.equal(port.writable.locked, false);
}

test("all wire modes honor credits, preserve field boundaries and decode USB fragments", async () => {
  const port = new MockPort(), board = new BoardConnection(undefined, { requestPort: async () => port });
  await board.connect();
  await board.connect();
  assert.equal(port.opens, 1);
  for (const mode of modes) {
    for (const size of [0, 16, 17, 257]) {
      const keySize = mode.opcode === 2 && size ? 19 : 0;
      await transaction(board, port, mode, bytes(size), bytes(keySize), size % 2 === 1);
    }
  }
  await board.disconnect();
  assert.equal(board.connected, false);
  assert.equal(port.closes, 1);
});

test("a rejected header cancels and releases both streams; the same port can reconnect", async () => {
  const port = new MockPort(), board = new BoardConnection(undefined, { requestPort: async () => port });
  await board.connect();
  port.onWrite = () => port.send([0x15]);
  await assert.rejects(board.compute("hmac", bytes(17), bytes(3)), /FPGA rejected/);
  assert.equal(port.canceled, true);
  assert.equal(port.aborted, true);
  assert.equal(port.closes, 1);
  assert.equal(board.connected, false);
  await assert.rejects(board.compute("sha256", bytes(0)), /Connect the FPGA/);
  await board.connect();
  await transaction(board, port, modes[0], bytes(0), bytes(0), true);
  await board.disconnect();
});

test("unplug during an outstanding credit wait releases locks and allows a new port", async () => {
  const ports = [new MockPort(), new MockPort()];
  let selected = 0, losses = 0;
  const board = new BoardConnection(() => losses++, { requestPort: async () => ports[selected++] });
  await board.connect();
  const first = ports[0];
  let sawHeader;
  const headerWritten = new Promise(resolve => { sawHeader = resolve; });
  first.onWrite = sawHeader;
  const pending = board.compute("sha256", bytes(17));
  await headerWritten;
  await assert.rejects(board.compute("sha256", bytes(1)), /already running/);
  await assert.rejects(board.disconnect(), /transfer to finish/);
  first.dispatchEvent(new Event("disconnect"));
  first.source.close();
  await assert.rejects(pending, /connection closed/);
  assert.equal(losses, 1);
  assert.equal(board.connected, false);
  assert.equal(first.readable.locked, false);
  assert.equal(first.writable.locked, false);
  await board.connect();
  await transaction(board, ports[1], modes[2], bytes(33), bytes(0), true);
  await board.disconnect();
});

test("a stalled USB write times out even if its sink cannot finish aborting", async t => {
  const nativeTimer = globalThis.setTimeout;
  t.mock.method(globalThis, "setTimeout", (callback, ms, ...args) =>
    nativeTimer(callback, Math.min(10, ms), ...args));
  const port = new MockPort(), board = new BoardConnection(undefined, { requestPort: async () => port });
  await board.connect();
  let unblock;
  port.onWrite = () => new Promise(resolve => { unblock = resolve; });
  const outcome = board.compute("sha256", bytes(0)).then(() => "success", e => e.message);
  const controller = new AbortController();
  try {
    const reason = await Promise.race([outcome, delay(300, "stuck", { signal: controller.signal })]);
    assert.match(reason, /timed out/i);
    assert.equal(board.connected, false);
    assert.equal(port.readable.locked, false);
    assert.equal(port.writable.locked, false);
  } finally {
    controller.abort();
    unblock?.();
    await outcome;
  }
});
