# Void Compatibility Layer

`compat/` is not the syntax frontend layer.

Its role is:
- map Void runtime calls to foreign standard libraries
- integrate third-party libraries and host ecosystems
- provide stdlib/package/SDK interop after source has already been lowered to Void IR

Language syntax shells belong under `compiler/frontends/`.
