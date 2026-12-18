.text
.functype left_arm (i32) -> (i32)
.functype right_arm (i32) -> (i32)
.globl choose_arm
.type choose_arm,@function
choose_arm:
    .functype choose_arm (i32, i32) -> (i32)
    local.get 0
    if i32
        local.get 1
        call left_arm
    else
        local.get 1
        call right_arm
    end_if
    i32.const 3
    i32.add
    end_function
