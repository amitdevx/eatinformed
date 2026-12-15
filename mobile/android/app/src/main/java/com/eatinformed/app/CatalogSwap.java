package com.eatinformed.app;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.concurrent.atomic.AtomicBoolean;

/** Same-directory renames under the installer lock. A pending transaction always rolls back. */
public final class CatalogSwap {
    private static final String[] PARTS = {"db", "version", "attribution"};

    private CatalogSwap() {}

    public interface Probe {
        boolean readable();
    }

    public static boolean unchanged(String installed, String offered, Probe probe) {
        return offered.equals(installed) && probe.readable();
    }

    private static void remove(File file) throws IOException {
        if (file.exists() && !file.delete()) throw new IOException("Cannot clear catalog staging file");
    }

    private static void move(File source, File destination) throws IOException {
        if (!source.renameTo(destination)) throw new IOException("Catalog rename failed");
    }

    public static void recover(File dir) throws IOException {
        File pending = new File(dir, "swap.pending");
        if (!pending.exists()) return;
        int mask;
        try (FileInputStream input = new FileInputStream(pending)) {
            mask = input.read();
        }
        if (mask < 0 || mask > 7) throw new IOException("Invalid catalog journal");
        for (int i = 0; i < PARTS.length; i++) {
            File active = new File(dir, "active." + PARTS[i]);
            File old = new File(dir, "rollback." + PARTS[i]);
            if ((mask & (1 << i)) == 0) remove(active);
            else if (old.isFile()) move(old, active);
            else if (!active.isFile()) throw new IOException("Missing rollback file");
        }
        remove(pending);
    }

    public static void activate(File dir, AtomicBoolean cancelled, Probe probe) throws IOException {
        recover(dir);
        int mask = 0;
        for (int i = 0; i < PARTS.length; i++) {
            String part = PARTS[i];
            if (!new File(dir, "staged." + part).isFile()) throw new IOException("Incomplete staged catalog");
            if (new File(dir, "active." + part).isFile()) mask |= 1 << i;
            remove(new File(dir, "rollback." + part));
        }
        File temp = new File(dir, "swap.tmp");
        try (FileOutputStream output = new FileOutputStream(temp)) {
            output.write(mask);
            output.getFD().sync();
        }
        File pending = new File(dir, "swap.pending");
        move(temp, pending);
        try {
            for (String part : PARTS) {
                if (cancelled.get()) throw new IOException("Catalog installation cancelled");
                File active = new File(dir, "active." + part);
                if (active.isFile()) move(active, new File(dir, "rollback." + part));
                move(new File(dir, "staged." + part), active);
            }
            if (!probe.readable() || cancelled.get()) throw new IOException("Catalog activation failed");
            remove(pending);
        } finally {
            recover(dir);
        }
        // Cleanup is best effort after commit. Leftovers are retried on the next update.
        for (String part : PARTS) {
            new File(dir, "rollback." + part).delete();
            new File(dir, "previous." + part).delete();
        }
    }
}
