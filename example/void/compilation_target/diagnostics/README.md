# Compile-Fail Diagnostics

Files in this directory are not part of the main build target.
They exist to define the minimum diagnostic quality Void must provide.

Expected behavior:
- each file fails compilation deterministically
- each error points at the correct file and symbol
- error text states the violated rule clearly
