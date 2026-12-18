import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;

public final class DalvikNarrowScalars {
    private DalvikNarrowScalars() {}

    public static int castByte(int value) {
        return (byte) value;
    }

    public static int castShort(int value) {
        return (short) value;
    }

    public static int castChar(int value) {
        return (char) value;
    }

    public static int callByte(int value) {
        return stepByte((byte) value);
    }

    public static byte stepByte(byte value) {
        return nextByte(value);
    }

    private static byte nextByte(byte value) {
        return (byte) (value + 1);
    }

    public static int callShort(int value) {
        return stepShort((short) value);
    }

    public static short stepShort(short value) {
        return nextShort(value);
    }

    private static short nextShort(short value) {
        return (short) (value + 1);
    }

    public static int callChar(int value) {
        return stepChar((char) value);
    }

    public static char stepChar(char value) {
        return nextChar(value);
    }

    private static char nextChar(char value) {
        return (char) (value + 1);
    }

    public static int callWide(long value, int tail) {
        return mixWords(value, tail);
    }

    private static int mixWords(long value, int tail) {
        return (int) (value >>> 32) - (int) value + tail;
    }

    private static int evaluate(String[] args) {
        if (args.length > 0 && args[0].equals("callWide")) {
            if (args.length != 3) {
                throw new IllegalArgumentException("callWide expects a long and an int");
            }
            return callWide(Long.parseLong(args[1]), Integer.parseInt(args[2]));
        }
        if (args.length != 2) {
            throw new IllegalArgumentException("Expected a selector and one int");
        }

        int value = Integer.parseInt(args[1]);
        switch (args[0]) {
            case "castByte":
                return castByte(value);
            case "castShort":
                return castShort(value);
            case "castChar":
                return castChar(value);
            case "callByte":
                return callByte(value);
            case "callShort":
                return callShort(value);
            case "callChar":
                return callChar(value);
            case "stepByte":
                return stepByte((byte) value);
            case "stepShort":
                return stepShort((short) value);
            case "stepChar":
                return stepChar((char) value);
            default:
                throw new IllegalArgumentException("Unknown selector: " + args[0]);
        }
    }

    // Use <selector> <signed decimal value> [<signed decimal tail>], or --stdin for a batch.
    public static void main(String[] args) throws IOException {
        if (args.length == 1 && args[0].equals("--stdin")) {
            BufferedReader input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
            String line;
            while ((line = input.readLine()) != null) {
                String fields = line.trim();
                if (!fields.isEmpty()) {
                    System.out.println(evaluate(fields.split("\\s+")));
                }
            }
        } else {
            System.out.println(evaluate(args));
        }
    }
}
