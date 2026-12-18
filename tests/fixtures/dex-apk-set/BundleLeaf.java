package fixture.set;

public class BundleLeaf {
    public static long mix(int left, long right) {
        return right + ((long) left * 7);
    }

    public static int divide(int left, int right) {
        return left / right;
    }

    public static class Base {}

    public static class WithInitializer {
        static int initial = initialize();

        private static int initialize() {
            return 17;
        }

        public static int mix(int input) {
            return input + initial;
        }
    }
}
