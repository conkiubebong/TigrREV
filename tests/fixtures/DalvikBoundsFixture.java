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
}
