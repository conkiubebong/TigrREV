package org.tigrrev.jnifixture;

import java.io.PrintStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.security.MessageDigest;
import java.util.Locale;
import java.util.Random;

public final class Example {
    private static PrintStream trace = System.out;
    private static native int subtract(int left, int right);
    private native long subtract(long left, long right);

    private static void recordImplementation(String path) {
        trace.println("implementation_path=" + path);
    }

    private static void recordRegistration(String name, String signature, int status) {
        trace.printf(Locale.ROOT, "registration owner=Lorg/tigrrev/jnifixture/Example; name=%s signature=%s status=%d%n",
                     name, signature, status);
    }

    private static void check(String signature, long left, long right,
                              long actual, long expected) {
        if (actual != expected) {
            throw new AssertionError(signature + " expected " + expected + " but got " + actual);
        }
        trace.printf(Locale.ROOT, "call signature=%s left=%d right=%d result=%d%n",
                          signature, left, right, actual);
    }

    private void verifyLongPair(long left, long right) {
        long expected = left - right;
        long actual = subtract(left, right);
        if (actual != expected) {
            throw new AssertionError("long pair " + left + ", " + right
                + " expected " + expected + " but got " + actual);
        }
    }

    private void verifyLongCorpus() {
        long[] edges = {Long.MIN_VALUE, Long.MIN_VALUE + 1, -1, 0, 1,
                        Long.MAX_VALUE - 1, Long.MAX_VALUE};
        for (long left : edges)
            for (long right : edges)
                verifyLongPair(left, right);

        long seed = 12345;
        int randomPairs = 1024;
        Random random = new Random(seed);
        for (int i = 0; i < randomPairs; i++)
            verifyLongPair(random.nextLong(), random.nextLong());
        trace.printf(Locale.ROOT, "corpus signature=(JJ)J seed=%d edge_pairs=%d random_pairs=%d%n",
                          seed, edges.length * edges.length, randomPairs);
    }

    public static void main(String[] args) throws Exception {
        run(Paths.get(args[0]), System.out);
    }

    static void run(Path bridgeFile, PrintStream output) throws Exception {
        trace = output;
        try {
            verify(bridgeFile.toRealPath());
        } finally {
            trace = System.out;
        }
    }

    private static void verify(Path bridge) throws Exception {
        Path implementation = bridge.resolveSibling("libjni-logic.so");
        byte[] hash = MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(implementation));
        StringBuilder digest = new StringBuilder();
        for (byte value : hash)
            digest.append(String.format(Locale.ROOT, "%02x", value & 255));
        trace.println("fixture=TIGRSTUDIO_JNI_REPLAY/1 vm=" + System.getProperty("java.vm.name"));
        trace.println("implementation_sha256=" + digest);
        System.load(bridge.toString());
        Example instance = new Example();
        check("(II)I", 27, -2, subtract(27, -2), 29);
        check("(II)I", -7, 19, subtract(-7, 19), -26);
        check("(JJ)J", 4294967296L, 1L, instance.subtract(4294967296L, 1L), 4294967295L);
        check("(JJ)J", -4294967296L, 7L, instance.subtract(-4294967296L, 7L), -4294967303L);
        check("(JJ)J", Long.MIN_VALUE, 1L, instance.subtract(Long.MIN_VALUE, 1L), Long.MAX_VALUE);
        check("(JJ)J", Long.MAX_VALUE, -1L, instance.subtract(Long.MAX_VALUE, -1L), Long.MIN_VALUE);
        instance.verifyLongCorpus();
    }
}
