# TigrScript Plugin SDK

`sdk/plugin.tg` defines the read-only plugin contract. The SDK version is
`1.2`. Registry hosts accept implementations that declare SDK `1.0`,
`1.1`, or `1.2`, including numeric patch versions. Newer minor versions and other
major versions are rejected. The descriptor's `version` is the plugin's own
version.

`tigrrev plugins` lists the registered built-ins and their capabilities.
`tigrrev plugin FILE NAME` runs one of `strings`, `sections`, or `symbols`.
The symbol plugin includes PE import and ELF PLT metadata when available.

The `strings` plugin advertises `bytes.window`. Choose a nonempty byte
range by decimal file offset and byte count, or use a unique file-backed
section name from `tigrrev inspect`.

```text
tigrrev plugin FILE strings --range OFFSET COUNT
tigrrev plugin FILE strings --section .rodata
```

The result header gives the requested `file_offset` and `byte_count`. The
handler sees only that range, with its first byte at index zero. The CLI
loads the file before slicing it. Out-of-file ranges, ambiguous section
names, and sections without stored bytes such as ELF `.bss` are rejected.
`sections` and `symbols` continue to accept whole files.

## Register a Tigr plugin in an embedding application

Import the plugin's Tigr module at build time and use a registry owned by the
application. `builtin_plugins()` starts with the CLI's three built-ins.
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

The registry runs trusted code compiled into the host. Its isolation covers
the caller's input list and the registry's descriptor copies. Native plugins
have the host process's privileges and are responsible for the declared
read-only behavior. The CLI loads analysis input as data and exposes the
compiled built-in registry.
