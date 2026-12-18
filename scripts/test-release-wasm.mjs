import { readFileSync } from "node:fs";
import { join } from "node:path";

const artifactDirectory = process.argv[2] ?? "out";

function runTest(file, expectedLine) {
    const stdout = [];
    const stderr = [];
    const exit = Symbol("Tigr Wasm exit");
    let exitCode = 0;
    let memory;
    const module = new WebAssembly.Module(readFileSync(join(artifactDirectory, file)));
    const instance = new WebAssembly.Instance(module, {
        tigr: {
            write(fd, ptr, len) {
                const start = ptr >>> 0;
                const length = len >>> 0;
                if ((fd !== 1 && fd !== 2) || start + length > memory.buffer.byteLength) {
                    throw new Error(`${file}: invalid write to fd ${fd}`);
                }
                const stream = fd === 1 ? stdout : stderr;
                stream.push(Buffer.from(new Uint8Array(memory.buffer, start, length)));
            },
            exit(code) {
                exitCode = code;
                throw exit;
            },
        },
    });
    memory = instance.exports.memory;
    try {
        instance.exports._start();
    } catch (error) {
        if (error !== exit) throw error;
    }
    const output = Buffer.concat(stdout).toString("utf8");
    const diagnostics = Buffer.concat(stderr).toString("utf8");
    if (exitCode !== 0 || diagnostics !== "" || !output.split(/\r?\n/).includes(expectedLine)) {
        throw new Error(`${file}: exit=${exitCode}\nstdout: ${output}\nstderr: ${diagnostics}`);
    }
    process.stdout.write(`${file}: ${expectedLine}\n`);
}

runTest("wasm_test", "wasm tests: ok");
runTest("wasm_decompile_test", "WASM decompile tests: ok");
