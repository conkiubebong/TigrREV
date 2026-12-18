package fixture.set;

public class BundleEntry {
    public static long entry(int left, long right) {
        return BundleBridge.mix(left, right);
    }

    public static int caught(int left, int right) {
        try {
            return BundleLeaf.divide(left, right);
        } catch (ArithmeticException exception) {
            return 42;
        }
    }

    public static int guarded(int input) {
        return BundleLeaf.WithInitializer.mix(input);
    }

    public static int cycle(int input) {
        return BundleBridge.cycle(input);
    }

    public static void main(String[] args) {
        for (int i = 1; i < args.length; i += 2) {
            int left = Integer.parseInt(args[i]);
            if (args[0].equals("caught")) {
                System.out.println(caught(left, Integer.parseInt(args[i + 1])));
            } else {
                System.out.println(entry(left, Long.parseLong(args[i + 1])));
            }
        }
    }
}
