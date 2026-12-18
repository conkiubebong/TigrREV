public final class DalvikBoundsFixture {
    private static int stock = 19;
    private int instance = 4;

    public static int bounded(int value) {
        if (value == 0) {
            return stock;
        }
        return helper(value, 2, 3, 4, 5);
    }

    private static int helper(int a, int b, int c, int d, int e) {
        return a + b + c + d + e;
    }

    public int readInstance() {
        return instance;
    }

    public static int denseSwitch(int value) {
        switch (value) {
            case -2: return 40;
            case -1: return 42;
            case 0: return 44;
            case 1: return 46;
            default: return -1;
        }
    }

    public static int sparseSwitch(int value) {
        switch (value) {
            case -1000: return 60;
            case 5: return 62;
            case 1000: return 64;
            default: return -1;
        }
    }

    public static int guardedDivide(int value) {
        try {
            return 100 / value;
        } catch (ArithmeticException exception) {
            return exception.getMessage() == null ? 91 : 92;
        } finally {
            stock++;
        }
    }

    public static int caughtDivide(int dividend, int divisor) {
        try {
            dividend /= divisor;
        } catch (ArithmeticException ignored) {
            dividend += 13;
        }
        return dividend;
    }

    public static long caughtWide(long dividend, long first, long second) {
        try {
            dividend /= first;
            dividend %= second;
        } catch (ArithmeticException ignored) {
            dividend -= 13;
        }
        return dividend;
    }

    public static long caughtWideCall(long dividend, long divisor) {
        try {
            dividend = divLong(dividend, divisor);
        } catch (ArithmeticException ignored) {
            dividend ^= 31;
        }
        return dividend;
    }

    public static long conditionalRethrow(long dividend, long divisor) {
        try {
            return divLong(dividend, divisor);
        } catch (ArithmeticException failure) {
            if (dividend < 0) {
                throw failure;
            }
            return dividend ^ 31;
        }
    }

    public static long catchRethrown(long dividend, long divisor) {
        try {
            return conditionalRethrow(dividend, divisor);
        } catch (ArithmeticException ignored) {
            return dividend ^ 63;
        }
    }

    public static int nestedRethrow(int dividend, int divisor) {
        try {
            try {
                return dividend / divisor;
            } catch (ArithmeticException first) {
                if (dividend < 0) {
                    throw first;
                }
                return dividend ^ 31;
            }
        } catch (ArithmeticException second) {
            return dividend ^ 63;
        }
    }

    private static native int nativeStep(int value);

    private static int adjust(int value) {
        return value + 7;
    }

    private static long adjust(long value) {
        return value - 3;
    }

    public static int invokeShapes(DalvikBoundsFixture receiver, int value) {
        return adjust(value) + (int) adjust((long) value)
            + receiver.readInstance() + nativeStep(value);
    }

    public static int scalarJoin(int limit, int value) {
        int result;
        if (value < 0) {
            result = value ^ 31;
        } else {
            result = value * 3;
        }
        while (limit > 0) {
            result = result + limit;
            limit--;
        }
        return result;
    }

    public static int scalarBits(int value, int count) {
        int left = value << count;
        int signed = value >> count;
        int unsigned = value >>> count;
        return ((left | signed) & ~unsigned) + (31 - value) - count;
    }

    public static int scalarSwap(int limit, int left, int right) {
        while (limit > 0) {
            int previous = left;
            left = right;
            right = previous;
            limit--;
        }
        return left * 31 + right;
    }

    private static int helperSix(int a, int b, int c, int d, int e, int f) {
        return (31 * a + b) ^ (17 * c + d) ^ (7 * e + f);
    }

    public static int scalarCalls(int limit, int value) {
        int a = scalarBits(value, limit);
        int b = scalarJoin(limit, value);
        int c = scalarSwap(limit, value, a);
        return helperSix(a, b, c, value, limit, scalarBits(b, c));
    }

    public static int scalarRecursive(int value) {
        return value <= 0 ? 0 : 1 + scalarRecursive(value - 1);
    }

    public static int switchJoin(int key, int base, int limit) {
        switch (key) {
            case -1000:
            case 500:
                base ^= 0x2aaaaaaa;
                break;
            case 7:
                base += key;
                break;
            case 60:
                base = ~base;
                break;
            default:
                base *= 3;
        }
        for (int i = 0; i < limit; i++) {
            base += i ^ key;
        }
        return base;
    }

    public static long wideMix(long left, long right, int shift) {
        long sum = left + right;
        long product = left * right;
        long rotated = (sum << shift) ^ (product >>> shift);
        return ((rotated & ~right) | (left >> shift)) - (-right);
    }

    public static long wideLoop(long left, long right, int limit) {
        while (limit > 0) {
            long previous = left;
            left = right;
            right = previous;
            limit--;
        }
        return left + right * 31L;
    }

    public static long wideSelect(long left, long right) {
        return left < right ? Long.MIN_VALUE : 0x0123456789abcdefL;
    }

    public static int wideNarrow(long left, int right) {
        long sum = left + right;
        return (int) (sum ^ (sum >>> 32));
    }

    private static long wideRangeHelper(int count, long a, int bias, long b, long c) {
        return (a << count) + b * bias - c;
    }

    public static long wideCallChain(long left, long right, int count) {
        long a = wideMix(left, right, count);
        int b = wideNarrow(a, count);
        long c = wideLoop(right, a, b & 7);
        return wideRangeHelper(count, c, b, a, wideSelect(left, right));
    }

    public static int divInt(int left, int right) {
        return left / right;
    }

    public static int remInt(int left, int right) {
        return left % right;
    }

    public static long divLong(long left, long right) {
        return left / right;
    }

    public static long remLong(long left, long right) {
        return left % right;
    }

    public static int divByNegativeSeven(int value) {
        return (value / -7) ^ (value % -7);
    }

    public static long divisionChain(int left, int right, long full, long divisor) {
        return ((long) divInt(left, right) + remInt(left, right))
            ^ divLong(full, divisor) ^ remLong(full, divisor);
    }
}
