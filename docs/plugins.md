# TigrScript plugin baseline

`sdk/plugin.tg` defines a deliberately small read-only plugin contract:
descriptors advertise a stable name/version, and execution returns bounded
text lines or an explicit error. The built-ins are `strings`, `sections`, and
`symbols`, implemented in `plugins/`. The symbol plugin preserves bounded
name/address/size/kind/defined metadata across supported formats, including
PE imports and ELF PLT slots.

Plugins receive bytes supplied by the caller and must not execute the input
binary. Future SDK versions can add structured analysis snapshots and plugin
capabilities without changing the explicit error/result boundary.
