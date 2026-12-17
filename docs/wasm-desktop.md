# WASM desktop analysis

The desktop model indexes the WebAssembly code section with
`engine/wasm_functions.tg`. Each bounded body records its instruction offset
and byte size; Function Explorer exposes those offsets without inventing
function names or trusting malformed section lengths.

Selecting a body decodes the bounded byte range and uses the existing
stack-aware `render_wasm_method` renderer for pseudocode. A malformed header,
section length, body length, or local declaration causes the index to return no
functions. The original module remains read-only and is never copied into
repository fixtures.
