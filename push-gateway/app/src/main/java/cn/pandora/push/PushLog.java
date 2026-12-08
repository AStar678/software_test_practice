package cn.pandora.push;

import android.content.Context;

import java.io.ByteArrayOutputStream;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** Ring buffer of the most recent lines, kept on disk so the log survives a restart. */
public final class PushLog {
    private static final String FILE = "push.log";
    private static final int MAX_LINES = 80;

    private PushLog() {
    }

    public static synchronized void append(Context context, String message) {
        String line = new SimpleDateFormat("MM-dd HH:mm:ss", Locale.US).format(new Date())
                + "  " + message;
        try {
            List<String> lines = readLines(context);
            lines.add(line);
            while (lines.size() > MAX_LINES) lines.remove(0);
            StringBuilder text = new StringBuilder();
            for (int index = 0; index < lines.size(); index++) {
                if (index > 0) text.append('\n');
                text.append(lines.get(index));
            }
            try (FileOutputStream out = context.openFileOutput(FILE, Context.MODE_PRIVATE)) {
                out.write(text.toString().getBytes(StandardCharsets.UTF_8));
            }
        } catch (IOException ignored) {
            // Logging must never break delivery.
        }
    }

    public static synchronized String read(Context context) {
        try {
            return new String(readBytes(context), StandardCharsets.UTF_8);
        } catch (IOException empty) {
            return "";
        }
    }

    public static synchronized void clear(Context context) {
        try (FileOutputStream out = context.openFileOutput(FILE, Context.MODE_PRIVATE)) {
            out.write(new byte[0]);
        } catch (IOException ignored) {
        }
    }

    private static List<String> readLines(Context context) throws IOException {
        String text = new String(readBytes(context), StandardCharsets.UTF_8);
        List<String> lines = new ArrayList<>();
        if (text.isEmpty()) return lines;
        for (String line : text.split("\n")) {
            if (!line.trim().isEmpty()) lines.add(line);
        }
        return lines;
    }

    private static byte[] readBytes(Context context) throws IOException {
        java.io.File file = context.getFileStreamPath(FILE);
        if (!file.exists()) return new byte[0];
        try (InputStream input = new FileInputStream(file);
             ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[4096];
            int count;
            while ((count = input.read(buffer)) != -1) out.write(buffer, 0, count);
            return out.toByteArray();
        }
    }
}
