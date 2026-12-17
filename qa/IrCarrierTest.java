package mx.x04g.remote;

import java.util.Locale;
import java.util.Map;
import static mx.x04g.remote.IrCarrier.Kind.*;

/** JVM-only. Optional arguments are public catalog histograms, one Hz:count per frequency. */
public final class IrCarrierTest {
    private static int checks;

    private static void check(boolean ok, String reason) {
        if (!ok) throw new AssertionError(reason);
        checks++;
    }

    private static int[][] discrete(int... hz) {
        int[][] out = new int[hz.length][2];
        for (int i = 0; i < hz.length; i++) out[i] = new int[]{hz[i], hz[i]};
        return out;
    }

    private static void verify(IrCarrier device, int hz, IrCarrier.Kind kind, int nearest) {
        IrCarrier.Plan p = device.plan(hz);
        String context = hz + " -> " + p.kind + " " + p.nearest;
        check(p.requested == hz && p.nearest == nearest && p.kind == kind, context);
        Map<String,Object> map = p.asMap();
        check(kind.name().equals(map.get("kind")) && Integer.valueOf(nearest).equals(map.get("nearest")),
            "UI preview differs from plan " + context);
        int normal = kind == TRIAL || kind == UNSUPPORTED ? 0 : nearest;
        check(p.output(0) == normal, "automatic choice " + context);
        check(p.output(nearest) == (kind == UNSUPPORTED ? 0 : nearest), "explicit choice " + context);
        check(p.output(nearest + 1) == 0 && p.output(-1) == 0, "foreign override " + context);
        check(p.output(0) == normal, "one-time trial persisted " + context);
    }

    private static void devices() {
        IrCarrier mono = new IrCarrier(discrete(38000), false);
        verify(mono, 38000, EXACT, 38000);
        verify(mono, 38029, ADJUST, 38000);
        verify(mono, 38381, ADJUST, 38000);
        verify(mono, 36045, TRIAL, 38000);
        verify(mono, 39857, TRIAL, 38000);
        verify(mono, 56015, UNSUPPORTED, 38000);
        verify(new IrCarrier(discrete(38000), true), 56015, UNSUPPORTED, 38000);
        verify(new IrCarrier(discrete(38000), true), 36045, EXTENDED, 38000);
        IrCarrier multi = new IrCarrier(discrete(56000, 40000, 38000, 36000), false);
        verify(multi, 36045, ADJUST, 36000);
        verify(multi, 39857, ADJUST, 40000);
        verify(multi, 56015, ADJUST, 56000);
        verify(multi, 39000, TRIAL, 38000); // Exactly between two bands.
        check(multi.plan(39000).output(40000) == 0, "unconfirmed alternate band");
        IrCarrier intervals = new IrCarrier(new int[][]{{39000,40000},{36000,38200},{37000,38100}}, false);
        verify(intervals, 38029, EXACT, 38029);
        verify(intervals, 36000, EXACT, 36000);
        verify(intervals, 40000, EXACT, 40000);
        verify(intervals, 38201, ADJUST, 38200);
        verify(intervals, 38999, ADJUST, 39000);
        verify(intervals, 38600, TRIAL, 38200);
        verify(new IrCarrier(discrete(38100,37900), false), 38000, ADJUST, 37900);
    }

    private static void thresholds() {
        // Percent of the requested frequency, not of the available frequency.
        for (int sign : new int[]{-1, 1}) {
            for (boolean extended : new boolean[]{false, true}) {
                for (int delta : new int[]{399,400,401,2399,2400,2401}) {
                    int supported = 40000 + sign * delta;
                    IrCarrier.Kind expected = delta <= 400 ? ADJUST : delta > 2400 ? UNSUPPORTED
                        : extended ? EXTENDED : TRIAL;
                    verify(new IrCarrier(discrete(supported), extended), 40000, expected, supported);
                }
            }
        }
    }

    private static void malformedRanges() {
        verify(new IrCarrier(null, false), 38029, UNKNOWN, 38029);
        verify(new IrCarrier(new int[0][], true), 38029, UNKNOWN, 38029);
        int[][] bad = {null, {}, {38000}, {1,2,3}, {0,38000}, {-1,38000}, {39000,37000}};
        verify(new IrCarrier(bad, false), 38029, UNKNOWN, 38029);
        int[][] partlyBad = {null, {39000,37000}, {38000,38000}};
        IrCarrier copied = new IrCarrier(partlyBad, false);
        partlyBad[2][0] = 123;
        check("38000 Hz".equals(copied.description()), "mutated vendor range");
        verify(copied, 38029, ADJUST, 38000);
        IrCarrier full = new IrCarrier(new int[][]{{1,Integer.MAX_VALUE}}, true);
        verify(full, 20000, EXACT, 20000);
        verify(full, 60000, EXACT, 60000);
        for (int x : new int[]{Integer.MIN_VALUE,0,19999,60001,Integer.MAX_VALUE}) {
            verify(full, x, UNSUPPORTED, 0);
            verify(new IrCarrier(null, false), x, UNSUPPORTED, 0);
        }
        verify(new IrCarrier(discrete(19999,60001), true), 38029, UNSUPPORTED, 0);
    }

    private static void histogram(String[] samples, int... bands) {
        IrCarrier standard = new IrCarrier(discrete(bands), false);
        IrCarrier extended = new IrCarrier(discrete(bands), true);
        long exact = 0, auto = 0, optIn = 0, total = 0;
        for (String sample : samples) {
            String[] fields = sample.split(":", -1);
            if (fields.length != 2) throw new IllegalArgumentException("Expected Hz:count");
            int requested = Integer.parseInt(fields[0]), count = Integer.parseInt(fields[1]);
            check(count > 0 && requested >= 20000 && requested <= 60000, "invalid histogram");
            IrCarrier.Plan normal = standard.plan(requested);
            IrCarrier.Plan extra = extended.plan(requested);
            check(normal.output(normal.nearest) == extra.output(0), "preview and opt-in differ");
            if (normal.kind == EXACT) exact += count;
            if (normal.output(0) != 0) auto += count;
            if (extra.output(0) != 0) optIn += count;
            total += count;
        }
        System.out.printf(Locale.ROOT, "%s: keys=%d exact=%d auto=%d (%.2f%%) opt-in=%d (%.2f%%)%n",
            standard.description(), total, exact, auto, auto * 100.0 / total, optIn, optIn * 100.0 / total);
    }

    public static void main(String[] args) {
        devices();
        thresholds();
        malformedRanges();
        if (args.length != 0) {
            histogram(args, 38000);
            histogram(args, 36000, 38000, 40000, 56000);
        }
        System.out.println(checks + " IR carrier checks passed (offline, no emitter)");
    }
}
