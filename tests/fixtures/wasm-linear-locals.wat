;; Assemble with wat2wasm --debug-names into ignored work/wasm-linear-locals/.
;; capture(input) returns input + 14 modulo 2^32.
(module
  (func $capture (export "capture") (param $input i32) (result i32)
    (local $scratch i32)

    ;; Keep the original input and the default zero on the stack.
    local.get $input
    local.get $scratch

    i32.const 7
    local.set $input
    local.get $input
    local.tee $scratch
    local.get $scratch

    ;; The two copies of 7 on the stack survive this overwrite.
    i32.const 11
    local.set $scratch

    i32.add
    i32.add
    i32.add))
