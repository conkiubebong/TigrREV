"""WSL-only smoke harness for the narrow tigrrev-i64/1 ABI."""

import ctypes
import sys


def main() -> None:
    if len(sys.argv) != 7:
        raise SystemExit("usage: candidate_abi_harness.py SO FUNCTION EXPECTED CONTRACT ARITY ARGS")
    path, name, expected_text, contract, arity_text, args_text = sys.argv[1:]
    expected = int(expected_text)
    arity = int(arity_text)
    arguments = [] if args_text == "-" else [int(value) for value in args_text.split(",")]
    if len(arguments) != arity:
        raise SystemExit("argument count does not match arity")
    library = ctypes.CDLL(path)
    function = getattr(library, name)
    function.argtypes = [ctypes.c_longlong] * arity
    function.restype = ctypes.c_longlong
    if function(*arguments) != expected:
        raise SystemExit("exported function returned an unexpected value")

    library.tigr_i64_contract.argtypes = [ctypes.c_void_p, ctypes.c_int]
    library.tigr_i64_contract.restype = ctypes.c_int
    contract_buffer = ctypes.create_string_buffer(128)
    contract_size = library.tigr_i64_contract(
        ctypes.addressof(contract_buffer), 128)
    actual_contract = contract_buffer.raw[:contract_size].decode("ascii")
    if actual_contract != contract:
        raise SystemExit("contract mismatch: " + actual_contract)

    library.tigr_i64_call_0.argtypes = ([ctypes.c_longlong] * arity
                                         + [ctypes.c_void_p, ctypes.c_int])
    library.tigr_i64_call_0.restype = ctypes.c_int
    result_buffer = ctypes.create_string_buffer(8)
    sentinel = b"\xA5" * 8
    result_buffer.raw = sentinel
    status = library.tigr_i64_call_0(*arguments, ctypes.addressof(result_buffer), 7)
    if status != 255 or result_buffer.raw != sentinel:
        raise SystemExit("callback did not reject an undersized result buffer")
    status = library.tigr_i64_call_0(*arguments, ctypes.addressof(result_buffer), 8)
    result = ctypes.c_longlong.from_buffer_copy(result_buffer.raw).value
    if status != 0 or result != expected:
        raise SystemExit("callback mismatch status=" + str(status)
                         + " result=" + str(result))
    print("candidate ABI call: ok contract=" + actual_contract
          + " value=" + str(result))


main()
