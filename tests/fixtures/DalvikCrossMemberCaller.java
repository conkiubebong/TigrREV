public final class DalvikCrossMemberCaller {
    public static long invokeOverloads(int value) {
        return DalvikCrossMemberTarget.adjust(value)
            + DalvikCrossMemberTarget.adjust((long) value);
    }
}
