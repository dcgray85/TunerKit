// Calls AndroidTuner through the generated Java wrapper and JNI, as the
// Android app will, on the Mac's JVM. Run by scripts/java-check.sh.

import com.dcgray.tunerkit.AndroidTuner;
import org.swift.swiftkit.core.SwiftArena;

import java.util.Arrays;

public class TunerBridgeCheck {

    static final int SAMPLE_RATE = 48_000;
    static int failures = 0;

    static void check(boolean ok, String what) {
        System.out.println((ok ? "  ok    " : "  FAIL  ") + what);
        if (!ok) failures++;
    }

    /** 0.1 s chunks of a plucked string. */
    static float[][] pluck(double hz, double seconds) {
        int count = (int) (seconds * SAMPLE_RATE), chunk = SAMPLE_RATE / 10;
        float[][] chunks = new float[(count + chunk - 1) / chunk][];
        double[] amplitudes = {0.50, 0.25, 0.12, 0.06};
        for (int c = 0; c < chunks.length; c++) {
            int length = Math.min(chunk, count - c * chunk);
            chunks[c] = new float[length];
            for (int i = 0; i < length; i++) {
                double t = (double) (c * chunk + i) / SAMPLE_RATE, sample = 0;
                for (int h = 0; h < amplitudes.length; h++)
                    sample += amplitudes[h] * Math.sin(2 * Math.PI * hz * (h + 1) * t);
                chunks[c][i] = (float) sample;
            }
        }
        return chunks;
    }

    public static void main(String[] args) {
        String[] tunings = AndroidTuner.tuningNames();
        System.out.println("Tunings: " + Arrays.toString(tunings));
        check(tunings.length == 8 && tunings[0].equals("Standard"), "tuningNames() lists 8, Standard first");
        check(Arrays.equals(AndroidTuner.stringNames("Half Step Down", false),
                            new String[] {"Eb", "Ab", "Db", "Gb", "Bb", "Eb"}), "stringNames() uses flats");

        try (var arena = SwiftArena.ofConfined()) {
            AndroidTuner tuner = AndroidTuner.init(SAMPLE_RATE, "Standard", false, arena);
            check(tuner.getStateKind() == 0, "starts listening");

            double sharpG = 195.9977 * Math.pow(2, 8.0 / 1200);   // G3, 8 cents sharp
            for (float[] chunk : pluck(sharpG, 2)) tuner.process(chunk);
            System.out.printf("Heard %s%d, %+.2f cents, heard mask %d%n",
                    tuner.getNoteName(), tuner.getOctave(), tuner.getCents(), tuner.getHeardMask());
            check(tuner.getStateKind() == 1, "hearing");
            check(tuner.getNoteName().equals("G") && tuner.getOctave() == 3, "G3");
            check(tuner.getHeardMask() == 1 << 3, "string 3");
            check(Math.abs(tuner.getCents() - 8) < 1, "8 cents sharp");
            check(!tuner.isInTune() && tuner.getTunedMask() == 0, "not in tune, no checks");

            for (float[] chunk : pluck(195.9977, 2)) tuner.process(chunk);
            check(tuner.isInTune() && tuner.getTunedMask() == 1 << 3, "in tune: string 3 checked");

            tuner.setTuning("DADGAD", false);
            check(tuner.getTunedMask() == 0 && tuner.getTuningName().equals("DADGAD"), "setTuning clears");
            check(String.join("", tuner.getStringNames()).equals("DADGAD"), "getStringNames()");
        }

        System.out.println(failures == 0 ? "PASSED" : failures + " FAILED");
        System.exit(failures == 0 ? 0 : 1);
    }
}
