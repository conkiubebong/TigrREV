# TigrScript plugin baseline

`sdk/plugin.tg` defines a deliberately small read-only plugin contract:
descriptors advertise a stable name/version, and execution returns bounded
text lines or an explicit error. The initial built-ins are `strings` and
`sections`, implemented in `plugins/`.

Plugins receive bytes supplied by the caller and must not execute the input
binary. Future SDK versions can add structured analysis snapshots and plugin
capabilities without changing the explicit error/result boundary.
