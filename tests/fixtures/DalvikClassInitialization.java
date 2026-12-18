package fixture;

public class DalvikClassInitialization {
    public static long entry(int left, long right) {
        return Bridge.mix(left, right);
    }

    public static int caught(int left, int right) {
        try {
            return Leaf.divide(left, right);
        } catch (ArithmeticException exception) {
            return 42;
        }
    }

    public static int guardedParent(int input) {
        return InheritedEffect.mix(input);
    }

    public static int guardedDirect(int input) {
        return Initialized.mix(input);
    }

    public static int guardedMonitor(int input) {
        return Monitored.mix(input);
    }

    public static void main(String[] args) {
        if (args[0].equals("caught")) {
            for (int i = 1; i < args.length; i += 2) {
                System.out.println(caught(Integer.parseInt(args[i]), Integer.parseInt(args[i + 1])));
            }
            return;
        }
        for (int i = 0; i < args.length; i += 2) {
            System.out.println(entry(Integer.parseInt(args[i]), Long.parseLong(args[i + 1])));
        }
    }
}

class PlainParent {}

class Bridge extends PlainParent {
    static long mix(int left, long right) {
        return Leaf.mix(left, right);
    }
}

class Leaf {
    static long mix(int left, long right) {
        return right + ((long) left * 7);
    }

    static int divide(int left, int right) {
        return left / right;
    }
}

class Initialized {
    static int initial = initialize();

    private static int initialize() {
        return 17;
    }

    static int mix(int input) {
        return input + 3;
    }
}

class InheritedEffect extends Initialized {
    static int mix(int input) {
        return input + 5;
    }
}

class Monitored {
    static synchronized int mix(int input) {
        return input + 7;
    }
}
