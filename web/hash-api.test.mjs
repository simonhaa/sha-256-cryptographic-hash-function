import assert from "node:assert/strict";
import { createHash, webcrypto } from "node:crypto";
import { setImmediate as nextTurn, setTimeout as delay } from "node:timers/promises";
import test from "node:test";
import { readFileSync } from "node:fs";
import { runInThisContext } from "node:vm";
const html = readFileSync(new URL("./dist/index.html", import.meta.url), "utf8");
const code = html.match(/<script id="transport">([\s\S]*?)<\/script>/)[1];
const {BoardConnection, sha256} = runInThisContext("(() => {" + code + "; return {BoardConnection, sha256}; })()");

if (!globalThis.crypto) Object.defineProperty(globalThis, "crypto", { value: webcrypto });

function bytes(length) {
  return Buffer.from(Array.from({ length }, (_, i) => (37*i + 11 + (i >> 8)) & 255));
}

const hash = data => createHash("sha256").update(data).digest();

test("browser SHA-256 matches independent digests", async () => {
  for (const size of [0, 1, 55, 56, 64, 65, 65536]) {
    assert.deepEqual(Buffer.from(await sha256(bytes(size))), hash(bytes(size)));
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
async function transaction(board, port, message, fragmented) {
  const expected = hash(message);
  const header = Buffer.from([1, 0, 0,
                              message.length >> 8, message.length & 255]);
  const writes = [header];
  const progress = [];
  let sent = 0;
    for (let i = 0; i < message.length; i += 16) {
      const part = message.subarray(i, i + 16);
      writes.push(part);
      sent += part.length;
      progress.push([sent, message.length]);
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
  const actual = await board.compute(message, (...args) => reported.push(args));
  assert.deepEqual(Buffer.from(actual), expected);
  assert.deepEqual(reported, progress);
  assert.equal(next, writes.length);
  assert.equal(port.readable.locked, false);
  assert.equal(port.writable.locked, false);
}

test("SHA-256 transfers honor credits and decode USB fragments", async () => {
  const port = new MockPort(), board = new BoardConnection(undefined, { requestPort: async () => port });
  await board.connect();
  await board.connect();
  assert.equal(port.opens, 1);
  for (const size of [0, 16, 17, 257]) {
    await transaction(board, port, bytes(size), size % 2 === 1);
  }
  await board.disconnect();
  assert.equal(board.connected, false);
  assert.equal(port.closes, 1);
});

test("a rejected header cancels and releases both streams; the same port can reconnect", async () => {
  const port = new MockPort(), board = new BoardConnection(undefined, { requestPort: async () => port });
  await board.connect();
  port.onWrite = () => port.send([0x15]);
  await assert.rejects(board.compute(bytes(17)), /FPGA rejected/);
  assert.equal(port.canceled, true);
  assert.equal(port.aborted, true);
  assert.equal(port.closes, 1);
  assert.equal(board.connected, false);
  await assert.rejects(board.compute(bytes(0)), /Connect the FPGA/);
  await board.connect();
  await transaction(board, port, bytes(0), true);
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
  const pending = board.compute(bytes(17));
  await headerWritten;
  await assert.rejects(board.compute(bytes(1)), /already running/);
  await assert.rejects(board.disconnect(), /transfer to finish/);
  first.dispatchEvent(new Event("disconnect"));
  first.source.close();
  await assert.rejects(pending, /connection closed/);
  assert.equal(losses, 1);
  assert.equal(board.connected, false);
  assert.equal(first.readable.locked, false);
  assert.equal(first.writable.locked, false);
  await board.connect();
  await transaction(board, ports[1], bytes(33), true);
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
  const outcome = board.compute(bytes(0)).then(() => "success", e => e.message);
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
