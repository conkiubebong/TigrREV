.text
.globl sum_down
.type sum_down,@function
sum_down:
    .functype sum_down (i32, i32) -> (i32)
    .local i32
    local.get 1
    local.set 2
    block i32
        loop
            local.get 2
            local.get 0
            i32.eqz
            br_if 1
            drop
            local.get 2
            local.get 0
            i32.add
            local.set 2
            local.get 0
            i32.const 1
            i32.sub
            local.set 0
            br 0
        end_loop
        unreachable
    end_block
    end_function

.globl table_pick
.type table_pick,@function
table_pick:
    .functype table_pick (i32) -> (i32)
    block i32
        block i32
            i32.const 5
            local.get 0
            br_table {0, 1}
        end_block
        i32.const 7
        i32.add
    end_block
    end_function
