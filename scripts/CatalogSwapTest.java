package com.eatinformed.app;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.atomic.AtomicBoolean;

public class CatalogSwapTest {
    private static final String[] PARTS = {"db", "version", "attribution"};

    static void stage(Path dir, String value) throws IOException {
        for (String part : PARTS) Files.writeString(dir.resolve("staged." + part), value);
    }

    static void verify(Path dir, String value) throws IOException {
        for (String part : PARTS) {
            if (!value.equals(Files.readString(dir.resolve("active." + part)))) throw new AssertionError(part);
        }
        if (Files.exists(dir.resolve("swap.pending"))) throw new AssertionError("pending");
    }

    public static void main(String[] args) throws IOException {
        Path dir = Path.of(args[0]);
        var cancelled = new AtomicBoolean();
        stage(dir, "broken");
        CatalogSwap.activate(dir.toFile(), cancelled, () -> true);
        Files.writeString(dir.resolve("active.db"), "");
        if (CatalogSwap.unchanged("a", "a", () -> dir.resolve("active.db").toFile().length() > 0))
            throw new AssertionError("skipped broken same-version release");
        stage(dir, "repaired");
        CatalogSwap.activate(dir.toFile(), cancelled, () -> true);
        verify(dir, "repaired");
        if (!CatalogSwap.unchanged("a", "a", () -> true)) throw new AssertionError("unneeded download");
        for (int i = 0; i < 3; i++) {
            stage(dir, "rejected");
            cancelled.set(i == 0);
            final int scenario = i;
            try {
                CatalogSwap.activate(dir.toFile(), cancelled, () -> {
                    if (scenario == 1) cancelled.set(true);
                    return scenario != 2;
                });
                throw new AssertionError("committed failed install");
            } catch (IOException expected) {
                verify(dir, "repaired");
            }
        }
        for (int stop = 0; stop <= 6; stop++) {
            stage(dir, "interrupted");
            Files.write(dir.resolve("swap.pending"), new byte[]{7});
            for (int j = 0; j < stop; j++) {
                String part = PARTS[j / 2];
                Path active = dir.resolve("active." + part);
                if (j % 2 == 0) Files.move(active, dir.resolve("rollback." + part));
                else Files.move(dir.resolve("staged." + part), active);
            }
            CatalogSwap.recover(dir.toFile());
            CatalogSwap.recover(dir.toFile());
            verify(dir, "repaired");
        }
        System.out.println("Passed same-release repair, unchanged, cancellation, failed readiness and 7 interruption points");
    }
}
