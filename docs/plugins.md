# TigrScript Plugin SDK

`sdk/plugin.tg` defines the read-only plugin contract. The SDK version is
`1.4`. Registry hosts accept implementations that declare SDK `1.0`
through `1.4`, including numeric patch versions. Newer minor versions and other
major versions are rejected. The descriptor's `version` is the plugin's own
version.

`tigrrev plugins` lists the registered built-ins and their capabilities.
`tigrrev plugin FILE NAME` runs `strings`, `string-offsets`, `sections`,
`symbols`, or `function-starts`.
The symbol plugin includes PE import and ELF PLT metadata when available.

The two string plugins advertise `bytes.window`. Choose a nonempty byte
range by decimal file offset and byte count, or use a unique file-backed
section name from `tigrrev inspect`.

```text
tigrrev plugin FILE strings --range OFFSET COUNT
tigrrev plugin FILE strings --section .rodata
tigrrev plugin FILE string-offsets --section .rodata
```

The result header gives the requested `file_offset` and `byte_count`. The
handler sees only that range, with its first byte at index zero. The CLI
loads the file before slicing it. Out-of-file ranges, ambiguous section
names, and sections without stored bytes such as ELF `.bss` are rejected.
`sections` and `symbols` continue to accept whole files.

`function-starts` advertises `functions.read` and requires a whole image.
It returns the same evidence lines as `tigrrev function-starts FILE`, with
the registry's 4,096-line limit including the count line. Use the standalone
command with `--page OFFSET COUNT` for larger tables, or `--slice INDEX`
to select a Mach-O universal slice. The report labels each
[start and unwind extent](functions.md#function-starts-report).

`string-offsets` reports an absolute `file_offset`, the printable run's
`byte_count` within the selected input, and up to 256 printable characters
in `text`. A byte window can begin or end inside a printable run. The plugin
reports only the part it received.

## Register a Tigr plugin in an embedding application

Import the plugin's Tigr module at build time and use a registry owned by the
application. `builtin_plugins()` starts with the CLI's built-ins.
`PluginRegistry()` starts empty.

```python
from sdk.plugin import PluginDescriptor, PluginOutput, PluginRegistry, builtin_plugins


def count_bytes(data: list[int]) -> PluginOutput:
    result: PluginOutput = PluginOutput()
    result.lines.append("bytes=" + str(len(data)))
    result.ok = True
    return result


registry: PluginRegistry = builtin_plugins()
descriptor: PluginDescriptor = PluginDescriptor(
    "byte-count", "0.1", "Report input byte count", ["bytes.scan", "read_only"])
error: str = registry.register(descriptor, count_bytes)
assert error == ""

sample: list[int] = [1, 2, 3]
result: PluginOutput = registry.run("byte-count", sample)
assert result.ok and result.lines[0] == "bytes=3"
```

`register` returns an empty string on success and an error for an invalid
descriptor or a duplicate name. `descriptors` lists plugins in registration
order, and `find` returns a descriptor with an empty name for a missing
plugin. Registration and discovery copy descriptors. Each invocation passes
a private copy of the input bytes and rejects results above 4,096 lines.

To support selected byte ranges, add `bytes.window` to the descriptor and
accept the slice as a standalone byte list. The embedding API is
`registry.run_region(name, data, offset, count)`. It checks the capability
and range before invoking the handler. Existing plugins keep using
`registry.run(name, data)`.

SDK 1.4 adds `registry.run_section(name, data, section_name)`. It resolves
the section by exact name using the same loader and checks as CLI
`--section`. Plugins that already advertise `bytes.window` can receive this
selection without changing their handler. On successful `run_region` and
`run_section` calls, the registry sets `PluginOutput.file_offset` and
`PluginOutput.byte_count` to the selected file range.

### Register a handler with file coordinates

SDK 1.3 adds `registry.register_context(descriptor, handler)` for handlers
with the signature `Callable[[PluginInput], PluginOutput]`. The descriptor
must declare SDK 1.3 or later and `input.context` alongside `read_only`. Declare
`bytes.window` as well to accept calls through `run_region`.

`PluginInput.bytes` is the handler's private copy of the selected bytes.
`file_offset` gives the position of byte zero in the original input,
and `file_size` gives the original input length. `is_region` is true for
`run_region`, including a selection that covers the whole file, and false
for `run`. The two registration methods use the same registry and result
limits.

The registry runs trusted code compiled into the host. Its isolation covers
the caller's input list and the registry's descriptor copies. Native plugins
have the host process's privileges and are responsible for the declared
read-only behavior. The CLI loads analysis input as data and exposes the
compiled built-in registry.
