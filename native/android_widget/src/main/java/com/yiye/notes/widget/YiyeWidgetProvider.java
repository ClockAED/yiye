package com.yiye.notes.widget;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Bundle;
import android.util.Log;
import android.util.TypedValue;
import android.view.View;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Shared implementation for the two "Yiye" home screen widgets (4x2 compact and
 * 4x4 roomy). Both show up to five notes from the top of the app's manual order
 * and open the corresponding note in the app when tapped.
 *
 * <p>The widget reads {@code files/notes.json} directly (same process, same
 * private storage as the Godot app). The snapshot pushed by
 * {@link YiyeWidgetPlugin#syncWidget(String)} into private SharedPreferences is
 * only a fallback when the notes file cannot be read.
 */
public abstract class YiyeWidgetProvider extends AppWidgetProvider {
    private static final String TAG = "YiyeWidget";

    public static final String PREFS_NAME = "yiye_widget";
    public static final String KEY_SNAPSHOT = "snapshot";
    public static final String EXTRA_NOTE_ID = "com.yiye.notes.extra.WIDGET_NOTE_ID";
    /** Written by {@link YiyeWidgetClickActivity} and polled by the Godot app. */
    public static final String PENDING_FILE = "yiye_widget_pending.txt";

    private static final int MAX_NOTES = 5;
    private static final int WIDGET_PREVIEW_CHARS = 120;
    private static final long MAX_JSON_BYTES = 4L * 1024L * 1024L;

    private static final int[] COMPACT_ROWS = {
            R.id.yiye_widget_c_row_0,
            R.id.yiye_widget_c_row_1,
            R.id.yiye_widget_c_row_2,
            R.id.yiye_widget_c_row_3,
            R.id.yiye_widget_c_row_4,
    };
    private static final int[] COMPACT_TITLES = {
            R.id.yiye_widget_c_title_0,
            R.id.yiye_widget_c_title_1,
            R.id.yiye_widget_c_title_2,
            R.id.yiye_widget_c_title_3,
            R.id.yiye_widget_c_title_4,
    };
    private static final int[] COMPACT_PREVIEWS = {
            R.id.yiye_widget_c_preview_0,
            R.id.yiye_widget_c_preview_1,
            R.id.yiye_widget_c_preview_2,
            R.id.yiye_widget_c_preview_3,
            R.id.yiye_widget_c_preview_4,
    };

    private static final int[] ROOMY_ROWS = {
            R.id.yiye_widget_r_row_0,
            R.id.yiye_widget_r_row_1,
            R.id.yiye_widget_r_row_2,
            R.id.yiye_widget_r_row_3,
            R.id.yiye_widget_r_row_4,
    };
    private static final int[] ROOMY_TITLES = {
            R.id.yiye_widget_r_title_0,
            R.id.yiye_widget_r_title_1,
            R.id.yiye_widget_r_title_2,
            R.id.yiye_widget_r_title_3,
            R.id.yiye_widget_r_title_4,
    };
    private static final int[] ROOMY_PREVIEWS = {
            R.id.yiye_widget_r_preview_0,
            R.id.yiye_widget_r_preview_1,
            R.id.yiye_widget_r_preview_2,
            R.id.yiye_widget_r_preview_3,
            R.id.yiye_widget_r_preview_4,
    };
    private static final int[] ROOMY_TIMES = {
            R.id.yiye_widget_r_time_0,
            R.id.yiye_widget_r_time_1,
            R.id.yiye_widget_r_time_2,
            R.id.yiye_widget_r_time_3,
            R.id.yiye_widget_r_time_4,
    };
    private static final int[] ROOMY_DIVIDERS = {
            R.id.yiye_widget_r_divider_0,
            R.id.yiye_widget_r_divider_1,
            R.id.yiye_widget_r_divider_2,
            R.id.yiye_widget_r_divider_3,
    };

    /** Palette mirrors scripts/app_theme.gd (warm paper / night ink). */
    private static final class Palette {
        final int text;
        final int secondary;
        final int muted;
        final int accent;
        final int divider;

        Palette(int text, int secondary, int muted, int accent, int divider) {
            this.text = text;
            this.secondary = secondary;
            this.muted = muted;
            this.accent = accent;
            this.divider = divider;
        }
    }

    private static final Palette LIGHT = new Palette(
            0xFF2A251F, 0xFF6B6258, 0xFF978D80, 0xFFB4583B, 0xFFE7DFD3);
    private static final Palette DARK = new Palette(
            0xFFEFE8DD, 0xFFB4AA9C, 0xFF81786C, 0xFFE18C69, 0xFF322E29);

    private static final class Note {
        final String id;
        final String title;
        final String preview;
        final double updatedAt;

        Note(String id, String title, String preview, double updatedAt) {
            this.id = id;
            this.title = clean(title);
            this.preview = clean(preview);
            this.updatedAt = updatedAt;
        }

        String displayTitle() {
            return title.isEmpty() ? "无标题笔记" : title;
        }

        String displayPreview() {
            return preview.isEmpty() ? "暂无内容" : preview;
        }

        private static String clean(String value) {
            if (value == null) {
                return "";
            }
            return value.replaceAll("\\s+", " ").trim();
        }
    }

    private static final class Snapshot {
        boolean dark = false;
        final List<Note> notes = new ArrayList<>();
    }

    /** True for the 4x4 layout, false for the 4x2 layout. */
    protected abstract boolean isRoomy();

    @Override
    public void onUpdate(Context context, AppWidgetManager appWidgetManager, int[] appWidgetIds) {
        if (context == null || appWidgetManager == null || appWidgetIds == null) {
            return;
        }
        boolean roomy = isRoomy();
        for (int appWidgetId : appWidgetIds) {
            renderWidget(context, appWidgetManager, appWidgetId, roomy);
        }
    }

    @Override
    public void onAppWidgetOptionsChanged(Context context, AppWidgetManager appWidgetManager,
                                          int appWidgetId, Bundle newOptions) {
        if (context == null || appWidgetManager == null) {
            return;
        }
        renderWidget(context, appWidgetManager, appWidgetId, isRoomy());
    }

    /** Re-renders every placed widget of both sizes. Called by the Godot plugin. */
    public static void updateAllWidgets(Context context) {
        if (context == null) {
            return;
        }
        try {
            AppWidgetManager manager = AppWidgetManager.getInstance(context);
            if (manager == null) {
                return;
            }
            updateProvider(context, manager, YiyeWidgetCompactProvider.class, false);
            updateProvider(context, manager, YiyeWidgetRoomyProvider.class, true);
        } catch (Throwable t) {
            Log.w(TAG, "updateAllWidgets failed", t);
        }
    }

    private static void updateProvider(Context context, AppWidgetManager manager,
                                       Class<? extends YiyeWidgetProvider> providerClass, boolean roomy) {
        ComponentName component = new ComponentName(context, providerClass);
        int[] widgetIds = manager.getAppWidgetIds(component);
        if (widgetIds == null) {
            return;
        }
        for (int widgetId : widgetIds) {
            renderWidget(context, manager, widgetId, roomy);
        }
    }

    private static void renderWidget(Context context, AppWidgetManager manager, int widgetId, boolean roomy) {
        if (context == null || manager == null) {
            return;
        }
        try {
            Snapshot snapshot = loadSnapshot(context);
            Palette palette = snapshot.dark ? DARK : LIGHT;
            int layout = roomy ? R.layout.yiye_widget_roomy : R.layout.yiye_widget_compact;
            RemoteViews views = new RemoteViews(context.getPackageName(), layout);

            views.setInt(R.id.yiye_widget_root, "setBackgroundResource",
                    snapshot.dark ? R.drawable.yiye_widget_bg_dark : R.drawable.yiye_widget_bg_light);
            views.setTextColor(R.id.yiye_widget_brand, palette.accent);
            views.setTextColor(R.id.yiye_widget_header, palette.muted);

            // Tapping the card background or header opens the app on the last opened note.
            views.setOnClickPendingIntent(R.id.yiye_widget_root, buildOpenIntent(context, widgetId, 0, ""));

            if (snapshot.notes.isEmpty()) {
                views.setViewVisibility(R.id.yiye_widget_list, View.GONE);
                views.setViewVisibility(R.id.yiye_widget_empty, View.VISIBLE);
                views.setTextColor(R.id.yiye_widget_empty_title, palette.text);
                views.setTextColor(R.id.yiye_widget_empty_caption, palette.secondary);
                views.setTextViewTextSize(R.id.yiye_widget_empty_title, TypedValue.COMPLEX_UNIT_SP, roomy ? 15f : 13f);
                views.setTextViewTextSize(R.id.yiye_widget_empty_caption, TypedValue.COMPLEX_UNIT_SP, roomy ? 12f : 11f);
                manager.updateAppWidget(widgetId, views);
                return;
            }

            views.setViewVisibility(R.id.yiye_widget_list, View.VISIBLE);
            views.setViewVisibility(R.id.yiye_widget_empty, View.GONE);

            int[] rows = roomy ? ROOMY_ROWS : COMPACT_ROWS;
            int[] titles = roomy ? ROOMY_TITLES : COMPACT_TITLES;
            int[] previews = roomy ? ROOMY_PREVIEWS : COMPACT_PREVIEWS;

            for (int i = 0; i < MAX_NOTES; i++) {
                boolean visible = i < snapshot.notes.size();
                views.setViewVisibility(rows[i], visible ? View.VISIBLE : View.GONE);
                if (roomy && i > 0) {
                    views.setViewVisibility(ROOMY_DIVIDERS[i - 1], visible ? View.VISIBLE : View.GONE);
                }
                if (!visible) {
                    continue;
                }

                Note note = snapshot.notes.get(i);
                views.setTextViewText(titles[i], note.displayTitle());
                views.setTextColor(titles[i], palette.text);
                views.setTextViewText(previews[i], note.displayPreview());
                views.setTextColor(previews[i], palette.secondary);

                if (roomy) {
                    views.setTextViewText(ROOMY_TIMES[i], formatRelativeTime(note.updatedAt));
                    views.setTextColor(ROOMY_TIMES[i], palette.muted);
                    if (i > 0) {
                        views.setInt(ROOMY_DIVIDERS[i - 1], "setBackgroundColor", palette.divider);
                    }
                }

                // Slot 0 is reserved for "open the app"; note rows use slots 1..5.
                views.setOnClickPendingIntent(rows[i], buildOpenIntent(context, widgetId, i + 1, note.id));
            }

            manager.updateAppWidget(widgetId, views);
        } catch (Throwable t) {
            Log.w(TAG, "Failed to render widget " + widgetId, t);
        }
    }

    /**
     * The widget lives in the same process and has the same private storage as
     * the Godot app, so it reads {@code user://notes.json} (and settings.cfg for
     * the theme) directly. This keeps the widget correct even if the Godot
     * Android plugin failed to load or the app never pushed a snapshot.
     * The SharedPreferences snapshot written by the plugin is only a fallback.
     */
    private static Snapshot loadSnapshot(Context context) {
        Snapshot direct = loadSnapshotFromNotesFile(context);
        if (direct != null) {
            return direct;
        }
        return loadSnapshotFromPrefs(context);
    }

    private static JSONObject readJsonFile(File file) {
        if (file == null || !file.isFile() || file.length() <= 0 || file.length() > MAX_JSON_BYTES) {
            return null;
        }
        try (FileInputStream in = new FileInputStream(file)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buffer = new byte[8192];
            int read;
            while ((read = in.read(buffer)) > 0) {
                out.write(buffer, 0, read);
            }
            return new JSONObject(new String(out.toByteArray(), StandardCharsets.UTF_8));
        } catch (Throwable t) {
            Log.w(TAG, "Failed to read " + file.getName() + " for widget", t);
            return null;
        }
    }

    private static Snapshot loadSnapshotFromNotesFile(Context context) {
        File filesDir = context.getFilesDir();
        if (filesDir == null) {
            return null;
        }
        JSONObject root = readJsonFile(new File(filesDir, "notes.json"));
        if (root == null) {
            // Mirror the app's own recovery path: fall back to the rotated backup.
            root = readJsonFile(new File(filesDir, "notes.json.bak"));
        }
        if (root == null) {
            return null;
        }
        try {
            Snapshot snapshot = new Snapshot();
            snapshot.dark = readDarkTheme(filesDir);
            JSONArray array = root.optJSONArray("notes");
            if (array == null) {
                return snapshot;
            }

            Map<String, JSONObject> byId = new LinkedHashMap<>();
            for (int i = 0; i < array.length(); i++) {
                JSONObject item = array.optJSONObject(i);
                if (item == null) {
                    continue;
                }
                String id = item.optString("id", "");
                if (id.isEmpty() || byId.containsKey(id)) {
                    continue;
                }
                byId.put(id, item);
            }

            // Manual order first (same reconciliation rules as NoteStore), then
            // any missing notes appended by updated_at descending.
            List<String> orderedIds = new ArrayList<>();
            JSONArray orderArray = root.optJSONArray("order");
            if (orderArray != null) {
                for (int i = 0; i < orderArray.length(); i++) {
                    String id = orderArray.optString(i, "");
                    if (id.isEmpty() || orderedIds.contains(id) || !byId.containsKey(id)) {
                        continue;
                    }
                    orderedIds.add(id);
                }
            }
            if (orderedIds.size() < byId.size()) {
                List<String> rest = new ArrayList<>();
                for (String id : byId.keySet()) {
                    if (!orderedIds.contains(id)) {
                        rest.add(id);
                    }
                }
                Collections.sort(rest, (a, b) -> Double.compare(
                        byId.get(b).optDouble("updated_at", 0.0),
                        byId.get(a).optDouble("updated_at", 0.0)));
                orderedIds.addAll(rest);
            }

            for (String id : orderedIds) {
                if (snapshot.notes.size() >= MAX_NOTES) {
                    break;
                }
                JSONObject item = byId.get(id);
                if (item == null) {
                    continue;
                }
                snapshot.notes.add(new Note(
                        id,
                        item.optString("title", ""),
                        makeWidgetPreview(item.optString("content", "")),
                        item.optDouble("updated_at", 0.0)));
            }
            return snapshot;
        } catch (Throwable t) {
            Log.w(TAG, "Invalid notes.json for widget; trying snapshot", t);
            return null;
        }
    }

    private static boolean readDarkTheme(File filesDir) {
        File file = new File(filesDir, "settings.cfg");
        if (!file.isFile() || file.length() <= 0 || file.length() > 256L * 1024L) {
            return false;
        }
        try (BufferedReader reader = new BufferedReader(
                new InputStreamReader(new FileInputStream(file), StandardCharsets.UTF_8))) {
            String line;
            while ((line = reader.readLine()) != null) {
                String trimmed = line.trim();
                if (!trimmed.startsWith("theme")) {
                    continue;
                }
                int eq = trimmed.indexOf('=');
                if (eq < 0) {
                    continue;
                }
                String value = trimmed.substring(eq + 1).trim();
                if (value.length() >= 2 && value.startsWith("\"") && value.endsWith("\"")) {
                    value = value.substring(1, value.length() - 1);
                }
                return "dark".equalsIgnoreCase(value);
            }
        } catch (Throwable t) {
            Log.w(TAG, "Failed to read settings.cfg for widget", t);
        }
        return false;
    }

    /** Same result as main.gd:_make_widget_preview(content, 120). */
    private static String makeWidgetPreview(String content) {
        String flattened = content == null ? "" : content.replaceAll("\\s+", " ").trim();
        if (flattened.codePointCount(0, flattened.length()) <= WIDGET_PREVIEW_CHARS) {
            return flattened;
        }
        int end = flattened.offsetByCodePoints(0, WIDGET_PREVIEW_CHARS);
        return flattened.substring(0, end) + "…";
    }

    private static Snapshot loadSnapshotFromPrefs(Context context) {
        Snapshot snapshot = new Snapshot();
        try {
            SharedPreferences prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
            String raw = prefs.getString(KEY_SNAPSHOT, "");
            if (raw == null || raw.isEmpty()) {
                return snapshot;
            }
            JSONObject root = new JSONObject(raw);
            snapshot.dark = "dark".equals(root.optString("theme", "light"));
            JSONArray array = root.optJSONArray("notes");
            if (array != null) {
                for (int i = 0; i < array.length() && snapshot.notes.size() < MAX_NOTES; i++) {
                    JSONObject item = array.optJSONObject(i);
                    if (item == null) {
                        continue;
                    }
                    String id = item.optString("id", "");
                    if (id.isEmpty()) {
                        continue;
                    }
                    snapshot.notes.add(new Note(
                            id,
                            item.optString("title", ""),
                            item.optString("preview", ""),
                            item.optDouble("updatedAt", 0.0)));
                }
            }
        } catch (JSONException e) {
            Log.w(TAG, "Invalid widget snapshot; showing empty state", e);
            return new Snapshot();
        }
        return snapshot;
    }

    /**
     * Builds a PendingIntent that opens {@link YiyeWidgetClickActivity}. That tiny
     * translucent activity records the requested note id in app-private storage
     * (which the Godot app polls) and then brings the launcher activity forward.
     * Keeping the click path native means it does not depend on the Godot plugin
     * being loaded, and it is allowed to start the activity from the background.
     */
    private static PendingIntent buildOpenIntent(Context context, int widgetId, int slot, String noteId) {
        Intent click = new Intent(context, YiyeWidgetClickActivity.class);
        click.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                | Intent.FLAG_ACTIVITY_CLEAR_TOP
                | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        if (noteId != null && !noteId.isEmpty()) {
            click.putExtra(EXTRA_NOTE_ID, noteId);
        }
        int requestCode = (widgetId * 8 + slot) & 0x7FFFFFFF;
        int flags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags |= PendingIntent.FLAG_IMMUTABLE;
        }
        return PendingIntent.getActivity(context, requestCode, click, flags);
    }

    /** Same wording as the in-app list: 刚刚 / N 分钟前 / 今天 HH:mm / 昨天 HH:mm / M月d日 / YYYY年M月d日. */
    static String formatRelativeTime(double updatedAtSeconds) {
        if (updatedAtSeconds <= 0.0) {
            return "";
        }
        long stampMillis = (long) (updatedAtSeconds * 1000.0);
        long nowMillis = System.currentTimeMillis();
        long diff = Math.max(0L, nowMillis - stampMillis);
        if (diff < 60_000L) {
            return "刚刚";
        }
        if (diff < 3_600_000L) {
            return (diff / 60_000L) + " 分钟前";
        }

        Calendar now = Calendar.getInstance();
        Calendar stamp = Calendar.getInstance();
        stamp.setTimeInMillis(stampMillis);
        String hourMinute = String.format(Locale.CHINA, "%02d:%02d",
                stamp.get(Calendar.HOUR_OF_DAY), stamp.get(Calendar.MINUTE));
        boolean sameYear = now.get(Calendar.YEAR) == stamp.get(Calendar.YEAR);
        if (sameYear && now.get(Calendar.DAY_OF_YEAR) == stamp.get(Calendar.DAY_OF_YEAR)) {
            return "今天 " + hourMinute;
        }
        now.add(Calendar.DAY_OF_YEAR, -1);
        if (now.get(Calendar.YEAR) == stamp.get(Calendar.YEAR)
                && now.get(Calendar.DAY_OF_YEAR) == stamp.get(Calendar.DAY_OF_YEAR)) {
            return "昨天 " + hourMinute;
        }
        int month = stamp.get(Calendar.MONTH) + 1;
        int day = stamp.get(Calendar.DAY_OF_MONTH);
        if (sameYear) {
            return month + "月" + day + "日";
        }
        return stamp.get(Calendar.YEAR) + "年" + month + "月" + day + "日";
    }
}
