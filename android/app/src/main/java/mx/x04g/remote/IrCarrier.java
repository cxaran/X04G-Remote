package mx.x04g.remote;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.StringJoiner;

/** Decide at dispatch time. Frequencies are Hz, pulse lengths are microseconds. */
final class IrCarrier {
    static final int MIN = 20000, MAX = 60000;
    final boolean extended;
    private final List<int[]> ranges = new ArrayList<>();

    IrCarrier(int[][] reported, boolean extended) {
        this.extended = extended;
        if (reported == null) return;
        for (int[] pair : reported) {
            if (pair == null || pair.length != 2 || pair[0] <= 0 || pair[1] < pair[0]) continue;
            ranges.add(new int[]{pair[0], pair[1]});
        }
        ranges.sort(Comparator.comparingInt(pair -> pair[0]));
    }

    String description() {
        StringJoiner text = new StringJoiner(", ");
        for (int[] pair : ranges) {
            text.add((pair[0] == pair[1] ? String.valueOf(pair[0]) : pair[0]+"–"+pair[1])+" Hz");
        }
        return text.toString();
    }

    enum Kind { EXACT, ADJUST, TRIAL, EXTENDED, UNSUPPORTED, UNKNOWN }

    static final class Plan {
        final int requested, nearest;
        final Kind kind;
        Plan(int requested, int nearest, Kind kind) {
            this.requested = requested;
            this.nearest = nearest;
            this.kind = kind;
        }

        // Trial is a suggestion, never permission to emit. Only an explicitly
        // selected frequency from the IR picker can enable a one-off test.
        int output(int trialHz) {
            if (kind == Kind.UNSUPPORTED) return 0;
            if (trialHz != 0 && trialHz != nearest) return 0;
            if (kind == Kind.TRIAL && trialHz != nearest) return 0;
            return nearest;
        }

        String message() {
            if (kind == Kind.TRIAL)
                return "IR de "+requested+" Hz. Prueba "+nearest+" Hz desde la app o usa el L20.";
            return "El teléfono no cubre "+requested+" Hz. Elige otro perfil o el L20.";
        }

        Map<String,Object> asMap() {
            Map<String,Object> result = new LinkedHashMap<>();
            result.put("kind",kind.name());
            result.put("nearest",nearest);
            return result;
        }
    }

    Plan plan(int hz) {
        if (hz < MIN || hz > MAX) return new Plan(hz,0,Kind.UNSUPPORTED);
        // No reliable range information. Defer to Android, preserving the input.
        if (ranges.isEmpty()) return new Plan(hz,hz,Kind.UNKNOWN);
        int best = 0, distance = Integer.MAX_VALUE;
        for (int[] pair : ranges) {
            int f = Math.max(pair[0], Math.min(pair[1],hz));
            if (f < MIN || f > MAX) continue;
            int delta = Math.abs(f-hz);
            if (delta == 0) return new Plan(hz,hz,Kind.EXACT);
            if (delta < distance || delta == distance && f < best) {
                best = f;
                distance = delta;
            }
        }
        // Round only genuine near misses by default, e.g. Pronto 006D -> 38029.
        // Larger offsets are opt-in and never cross the 6% limit.
        if (best == 0 || distance*100L > 6L*hz) return new Plan(hz,best,Kind.UNSUPPORTED);
        if (distance*100L <= hz) return new Plan(hz,best,Kind.ADJUST);
        return new Plan(hz,best,extended ? Kind.EXTENDED : Kind.TRIAL);
    }
}
