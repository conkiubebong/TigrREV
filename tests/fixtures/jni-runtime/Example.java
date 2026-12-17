package org.tigrrev.jnifixture;

import java.io.InputStream;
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

    private static void recordIntCallbackImplementation(String path) {
        trace.println("callback_int_implementation_path=" + path);
    }

    private static void recordLongCallbackImplementation(String path) {
        trace.println("callback_long_implementation_path=" + path);
    }

    private static void recordRegistration(String name, String signature, int status, String path, long rva) {
        trace.printf(Locale.ROOT, "registration owner=Lorg/tigrrev/jnifixture/Example; name=%s signature=%s status=%d%n",
                     name, signature, status);
        trace.printf(Locale.ROOT, "registration_target owner=Lorg/tigrrev/jnifixture/Example; name=%s signature=%s path=%s rva=%d%n",
                     name, signature, path, rva);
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

    private static void verifyIntPair(int left, int right) {
        int expected = left - right;
        int actual = subtract(left, right);
        if (actual != expected)
            throw new AssertionError("int pair " + left + ", " + right
                + " expected " + expected + " but got " + actual);
    }

    private static void verifyIntCorpus() {
        int[] edges = {Integer.MIN_VALUE, Integer.MIN_VALUE + 1, -1, 0, 1,
                       Integer.MAX_VALUE - 1, Integer.MAX_VALUE};
        for (int left : edges)
            for (int right : edges)
                verifyIntPair(left, right);
        long seed = 12345;
        int randomPairs = 1024;
        Random random = new Random(seed);
        for (int i = 0; i < randomPairs; i++)
            verifyIntPair(random.nextInt(), random.nextInt());
        trace.printf(Locale.ROOT, "corpus signature=(II)I seed=%d edge_pairs=%d random_pairs=%d%n",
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

    static String sha256(Path file) throws Exception {
        MessageDigest sha = MessageDigest.getInstance("SHA-256");
        byte[] buffer = new byte[65536];
        try (InputStream stream = Files.newInputStream(file)) {
            int length;
            while ((length = stream.read(buffer)) != -1)
                sha.update(buffer, 0, length);
        }
        StringBuilder digest = new StringBuilder();
        for (byte value : sha.digest())
            digest.append(String.format(Locale.ROOT, "%02x", value & 255));
        return digest.toString();
    }

    private static void verify(Path bridge) throws Exception {
        Path implementation = bridge.resolveSibling("libjni-logic.so");
        trace.println("fixture=TIGRSTUDIO_JNI_REPLAY/1 vm=" + System.getProperty("java.vm.name"));
        trace.println("implementation_sha256=" + sha256(implementation));
        for (String width : new String[]{"int", "long"}) {
            Path callback = bridge.resolveSibling("libjni-callback-" + width + ".so");
            if (Files.isRegularFile(callback))
                trace.println("callback_" + width + "_implementation_sha256=" + sha256(callback));
        }
        System.load(bridge.toString());
        Example instance = new Example();
        check("(II)I", 27, -2, subtract(27, -2), 29);
        check("(II)I", -7, 19, subtract(-7, 19), -26);
        check("(JJ)J", 4294967296L, 1L, instance.subtract(4294967296L, 1L), 4294967295L);
        check("(JJ)J", -4294967296L, 7L, instance.subtract(-4294967296L, 7L), -4294967303L);
        check("(JJ)J", Long.MIN_VALUE, 1L, instance.subtract(Long.MIN_VALUE, 1L), Long.MAX_VALUE);
        check("(JJ)J", Long.MAX_VALUE, -1L, instance.subtract(Long.MAX_VALUE, -1L), Long.MIN_VALUE);
        verifyIntCorpus();
        instance.verifyLongCorpus();
    }
}
