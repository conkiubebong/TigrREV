// Replay from the repo root: node tests/fixtures/wasm-export-diff.mjs work/wasm-export-diff
import assert from "node:assert/strict";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

function uleb(value) {
  const bytes = [];
  do {
    const byte = value % 128;
    value = Math.floor(value / 128);
    bytes.push(byte | (value === 0 ? 0 : 0x80));
  } while (value !== 0);
  return bytes;
}

function lengthPrefixed(bytes) {
  return [...uleb(bytes.length), ...bytes];
}

function name(text) {
  return lengthPrefixed(Buffer.from(text, "utf8"));
}

function vector(entries) {
  return [...uleb(entries.length), ...entries.flat()];
}

function section(id, bytes) {
  return [id, ...lengthPrefixed(bytes)];
}

const definitions = [
  { name: "increment", opcode: 0x6a, delta: 1 },
  { name: "décrement", opcode: 0x6b, delta: -1 },
];

function build(order) {
  // Type 0 is (i32) -> i32. The imported function occupies index 0.
  const types = section(1, vector([[0x60, 1, 0x7f, 1, 0x7f]]));
  const imports = section(2, vector([[...name("host"), ...name("identity"), 0, 0]]));
  const functions = section(3, vector(order.map(() => [0])));
  // Keep the export order fixed so the target indices are the only export changes.
  const indices = definitions.map(definition => 1 + order.indexOf(definition));
  const exports = section(7, vector(definitions.map((definition, index) =>
    [...name(definition.name), 0, ...uleb(indices[index])],
  )));
  // No locals. Push the argument, call import 0, push 1, then add or subtract.
  const code = section(10, vector(order.map(({ opcode }) =>
    lengthPrefixed([0, 0x20, 0, 0x10, 0, 0x41, 1, opcode, 0x0b]),
  )));
  return {
    bytes: Buffer.from([0, 0x61, 0x73, 0x6d, 1, 0, 0, 0,
      ...types, ...imports, ...functions, ...exports, ...code]),
    indices,
  };
}

function verify(bytes) {
  assert.ok(WebAssembly.validate(bytes));
  const module = new WebAssembly.Module(bytes);
  assert.deepEqual(WebAssembly.Module.imports(module), [
    { module: "host", name: "identity", kind: "function" },
  ]);
  assert.deepEqual(WebAssembly.Module.exports(module), definitions.map(({ name }) =>
    ({ name, kind: "function" }),
  ));
  const calls = [];
  const { exports } = new WebAssembly.Instance(module, {
    host: { identity: value => { calls.push(value); return value; } },
  });
  const inputs = [-2147483648, -1, 0, 41, 2147483647];
  for (const { name, delta } of definitions) {
    for (const value of inputs) {
      assert.equal(exports[name](value), (value + delta) | 0);
    }
  }
  assert.deepEqual(calls, [...inputs, ...inputs]);
}

if (process.argv.length !== 3) {
  console.error("Usage: node tests/fixtures/wasm-export-diff.mjs <work-dir>");
  process.exit(2);
}

const directory = process.argv[2];
const left = build(definitions);
const right = build([...definitions].reverse());
verify(left.bytes);
verify(right.bytes);

mkdirSync(directory, { recursive: true });
for (const [side, { bytes, indices }] of Object.entries({ left, right })) {
  const path = join(directory, `${side}.wasm`);
  writeFileSync(path, bytes);
  const targets = definitions.map(({ name }, index) => `${name}=${indices[index]}`);
  console.log(`${path}: host.identity=0, ${targets.join(", ")}; behavior verified`);
}
