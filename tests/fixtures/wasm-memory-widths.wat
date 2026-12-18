(module
  (memory (export "memory") 1)

  (func (export "observe") (param $address i32) (param $value i64) (result i64 i64 i32)
    local.get $address
    local.get $value
    i64.store32 offset=1 align=1
    local.get $address
    i64.load32_s offset=1 align=1
    local.get $address
    i64.load32_u offset=1 align=1
    local.get $address
    i32.const 511
    i32.store8 offset=1
    local.get $address
    i32.load8_u offset=1)

  (func (export "probe") (param $address i32) (result i64)
    local.get $address
    i64.load32_u offset=2 align=1))
