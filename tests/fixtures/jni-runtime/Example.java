import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.HexFormat;

public final class Example {
    private static native int subtract(int left, int right);
    private native long subtract(long left, long right);

    private static void check(String signature, long left, long right,
                              long actual, long expected) {
        if (actual != expected) {
            throw new AssertionError(signature + " expected " + expected + " but got " + actual);
        }
        System.out.printf("call signature=%s left=%d right=%d result=%d%n",
                          signature, left, right, actual);
    }

    public static void main(String[] args) throws Exception {
        Path bridge = Path.of(args[0]).toRealPath();
        Path implementation = bridge.resolveSibling("libjni-logic.so");
        String digest = HexFormat.of().formatHex(
            MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(implementation)));
        System.out.println("fixture=TIGRSTUDIO_JNI_REPLAY/1 runtime=openjdk-linux-x64");
        System.out.println("implementation_sha256=" + digest);
        System.load(bridge.toString());
        Example instance = new Example();
        check("(II)I", 27, -2, subtract(27, -2), 29);
        check("(II)I", -7, 19, subtract(-7, 19), -26);
        check("(JJ)J", 4294967296L, 1L, instance.subtract(4294967296L, 1L), 4294967295L);
        check("(JJ)J", -4294967296L, 7L, instance.subtract(-4294967296L, 7L), -4294967303L);
    }
}
