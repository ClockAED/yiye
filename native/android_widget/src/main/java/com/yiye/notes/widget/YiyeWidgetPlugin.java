package com.yiye.notes.widget;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

/**
 * Godot v2 Android plugin (singleton name: "YiyeWidget").
 *
 * <p>Exposes one method to GDScript:
 * <ul>
 *   <li>{@code syncWidget(snapshotJson)} stores a fallback snapshot (theme plus
 *       up to the top five notes) in app-private SharedPreferences and asks
 *       every placed widget to re-render. The widgets read {@code notes.json}
 *       directly, so this call is only a refresh trigger (and a fallback if the
 *       notes file is unreadable).</li>
 * </ul>
 *
 * <p>Widget taps are handled natively by {@link YiyeWidgetClickActivity}, so they
 * do not depend on this plugin being loaded.
 */
public class YiyeWidgetPlugin extends GodotPlugin {
    private static final String TAG = "YiyeWidget";

    public YiyeWidgetPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "YiyeWidget";
    }

    /** Called from GDScript after a successful save, on theme change and on startup. */
    @UsedByGodot
    public void syncWidget(String snapshotJson) {
        try {
            Context context = getContext();
            if (context == null) {
                Activity activity = getActivity();
                if (activity != null) {
                    context = activity.getApplicationContext();
                }
            }
            if (context == null) {
                return;
            }
            Context appContext = context.getApplicationContext();
            SharedPreferences prefs = appContext.getSharedPreferences(
                    YiyeWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE);
            // commit() so the snapshot is on disk before the widget re-renders or the app is killed.
            prefs.edit().putString(YiyeWidgetProvider.KEY_SNAPSHOT, snapshotJson == null ? "" : snapshotJson).commit();
            YiyeWidgetProvider.updateAllWidgets(appContext);
        } catch (Throwable t) {
            // A widget failure must never interrupt the note saving flow.
            Log.w(TAG, "syncWidget failed", t);
        }
    }
}
