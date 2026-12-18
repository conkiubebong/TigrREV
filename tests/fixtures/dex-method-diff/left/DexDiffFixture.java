public final class DexDiffFixture {
    private DexDiffFixture() {}

    public static int pick(int value) {
        return value + 3;
    }

    public static long pick(long value) {
        return value ^ 0x100000001L;
    }

    public static int guarded(int divisor) {
        try {
            return 84 / divisor;
        } catch (ArithmeticException exception) {
            return -7;
        }
    }

    public static int removed(int value) {
        return value * 2;
    }
}
