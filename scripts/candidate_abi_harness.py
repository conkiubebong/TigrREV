"""WSL-only smoke harness for the narrow tigrrev-i64/1 ABI."""

import ctypes
import csv
import sys


def bind_abi(path, name, contract, arity):
    if not 0 <= arity <= 4:
        raise SystemExit("unsupported i64 arity")
    library = ctypes.CDLL(path)
    function = getattr(library, name)
    function.argtypes = [ctypes.c_int64] * arity
    function.restype = ctypes.c_int64

    library.tigr_i64_contract.argtypes = [ctypes.c_void_p, ctypes.c_int64]
    library.tigr_i64_contract.restype = ctypes.c_int64
    contract_bytes = contract.encode("ascii")
    contract_buffer = ctypes.create_string_buffer(len(contract_bytes))
    contract_size = library.tigr_i64_contract(
        ctypes.addressof(contract_buffer), len(contract_buffer))
    if contract_size != len(contract_bytes) or contract_buffer.raw != contract_bytes:
        raise SystemExit("contract mismatch")
    callback = library.tigr_i64_call_0
    callback.argtypes = [ctypes.c_int64] * arity + [ctypes.c_void_p, ctypes.c_int64]
    callback.restype = ctypes.c_int64
    return function, callback


def check_call(function, callback, arguments, expected):
    exceptional = expected == "ArithmeticException"
    if not exceptional and function(*arguments) != expected:
        raise SystemExit("exported function returned an unexpected value for " + str(arguments))
    result_buffer = ctypes.create_string_buffer(8)
    sentinel = b"\xA5" * 8
    result_buffer.raw = sentinel
    status = callback(*arguments, ctypes.addressof(result_buffer), 7)
    if status != 255 or result_buffer.raw != sentinel:
        raise SystemExit("callback did not reject an undersized result buffer")
    status = callback(*arguments, ctypes.addressof(result_buffer), 8)
    if exceptional:
        if status != 1 or result_buffer.raw != sentinel:
            raise SystemExit("exceptional call must return status 1 without writing its result")
        return
    result = ctypes.c_int64.from_buffer_copy(result_buffer.raw).value
    if status != 0 or result != expected:
        raise SystemExit("callback mismatch status=" + str(status)
                         + " result=" + str(result))


def main() -> None:
    if len(sys.argv) != 7:
        raise SystemExit("usage: candidate_abi_harness.py SO FUNCTION EXPECTED CONTRACT ARITY ARGS\n"
                         "       candidate_abi_harness.py --cases SO FUNCTION CONTRACT ARITY CSV")
    if sys.argv[1] == "--cases":
        _, path, name, contract, arity_text, cases_path = sys.argv[1:]
        arity = int(arity_text)
        function, callback = bind_abi(path, name, contract, arity)
        count = 0
        with open(cases_path, newline="", encoding="utf-8-sig") as data:
            for row in csv.reader(data):
                if len(row) != arity + 1:
                    raise SystemExit("CSV row must contain the arguments followed by the expected result")
                arguments = [int(value) for value in row[:-1]]
                expected = row[-1] if row[-1] == "ArithmeticException" else int(row[-1])
                check_call(function, callback, arguments, expected)
                count += 1
        if count == 0:
            raise SystemExit("empty ABI comparison corpus")
        print(f"candidate ABI corpus: ok contract={contract} cases={count}")
        return

    path, name, expected_text, contract, arity_text, args_text = sys.argv[1:]
    expected = int(expected_text)
    arity = int(arity_text)
    arguments = [] if args_text == "-" else [int(value) for value in args_text.split(",")]
    if len(arguments) != arity:
        raise SystemExit("argument count does not match arity")
    function, callback = bind_abi(path, name, contract, arity)
    check_call(function, callback, arguments, expected)
    print("candidate ABI call: ok contract=" + contract + " value=" + str(expected))


main()
