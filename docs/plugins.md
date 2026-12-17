# TigrScript plugin baseline

`sdk/plugin.tg` defines a versioned, deliberately read-only plugin contract.
SDK version `1.0` is advertised separately from each plugin's own version.
Descriptors expose capabilities and the `read_only` invariant; hosts can
reject a plugin whose SDK major version is incompatible before execution.
Execution returns bounded text lines or an explicit error. The built-ins are
`strings`, `sections`, and `symbols`, implemented in `plugins/`. The symbol plugin preserves bounded
name/address/size/kind/defined metadata across supported formats, including
PE imports and ELF PLT slots.

Plugins receive bytes supplied by the caller and must not execute the input
binary. Future SDK versions can add structured analysis snapshots and plugin
capabilities without changing the explicit error/result boundary. `tigrrev
plugins` prints the SDK version and discovered capabilities for every plugin.
