;; From the repo root, assemble with wat2wasm into ignored work/.
;; In Node, dispatch(19, 7, slot) returns 26 at slot 0 and 12 at slot 1.
;; Slots 2, 3 and 4 trap on a type mismatch, null entry and bounds check.
(module
  (type $binary (func (param i32 i32) (result i32)))

  (table $unused 0 funcref)
  (table $targets 4 funcref)
  (elem (table $targets) (i32.const 0) func $add $sub $incompatible)

  (func $add (type $binary) (param $left i32) (param $right i32) (result i32)
    local.get $left
    local.get $right
    i32.add)

  (func $sub (type $binary) (param $left i32) (param $right i32) (result i32)
    local.get $left
    local.get $right
    i32.sub)

  (func $incompatible (param $value i32) (result i32)
    local.get $value)

  (func $dispatch (export "dispatch")
    (param $left i32) (param $right i32) (param $slot i32) (result i32)
    local.get $left
    local.get $right
    local.get $slot
    call_indirect $targets (type $binary)))
