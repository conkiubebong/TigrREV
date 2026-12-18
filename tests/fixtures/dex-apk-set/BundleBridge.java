package fixture.set;

public class BundleBridge extends BundleLeaf.Base {
    public static long mix(int left, long right) {
        return BundleLeaf.mix(left, right);
    }

    public static int cycle(int input) {
        return BundleEntry.cycle(input);
    }
}
