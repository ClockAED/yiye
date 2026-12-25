package com.yiye.notes.widget;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.util.Log;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/**
 * Invisible trampoline launched by a home screen widget tap.
 *
 * <p>It stores the requested note id in {@code filesDir/yiye_widget_pending.txt}
 * (polled by the Godot app through {@code user://}) and then brings the normal
 * launcher activity to the front. This keeps widget taps working even if the
 * Godot Android plugin is unavailable.
 */
public class YiyeWidgetClickActivity extends Activity {
    private static final String TAG = "YiyeWidget";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try {
            Intent source = getIntent();
            String noteId = source == null ? null : source.getStringExtra(YiyeWidgetProvider.EXTRA_NOTE_ID);
            if (noteId != null && !noteId.isEmpty()) {
                writePendingNoteId(noteId);
            }

            Intent launch = getPackageManager().getLaunchIntentForPackage(getPackageName());
            if (launch == null) {
                launch = new Intent(Intent.ACTION_MAIN);
                launch.addCategory(Intent.CATEGORY_LAUNCHER);
                launch.setPackage(getPackageName());
            }
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                    | Intent.FLAG_ACTIVITY_CLEAR_TOP
                    | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            startActivity(launch);
        } catch (Throwable t) {
            Log.w(TAG, "Widget click failed", t);
        }
        finish();
        try {
            overridePendingTransition(0, 0);
        } catch (Throwable ignored) {
            // Not available on every OEM build; purely cosmetic.
        }
    }

    private void writePendingNoteId(String noteId) {
        File dir = getFilesDir();
        if (dir == null) {
            return;
        }
        File target = new File(dir, YiyeWidgetProvider.PENDING_FILE);
        File temp = new File(dir, YiyeWidgetProvider.PENDING_FILE + ".tmp");
        try (FileOutputStream out = new FileOutputStream(temp)) {
            out.write(noteId.getBytes(StandardCharsets.UTF_8));
            out.flush();
            out.getFD().sync();
        } catch (Throwable t) {
            Log.w(TAG, "Failed to write pending note id", t);
            return;
        }
        if (!temp.renameTo(target)) {
            // Some file systems refuse to rename over an existing file.
            //noinspection ResultOfMethodCallIgnored
            target.delete();
            if (!temp.renameTo(target)) {
                Log.w(TAG, "Failed to move pending note id into place");
            }
        }
    }
}
