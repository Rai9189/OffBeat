package com.rai9189.offbeat

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.view.KeyEvent
import android.view.View
import android.widget.RemoteViews
import com.ryanheise.audioservice.MediaButtonReceiver

/// The home screen player: cover, song, and previous / play / next. The
/// buttons send media keys to audio_service, like the notification's.
/// Dart sends the song through the "offbeat/widget" channel; it is kept in
/// preferences so the widget can draw itself while the app is closed.
class PlayerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val views = views(context)
        for (id in ids) manager.updateAppWidget(id, views)
    }

    companion object {
        private const val PREFS = "offbeat_widget"

        // The app's Phosphor green and ink, until Dart sends the accent.
        private const val DEFAULT_ACCENT = 0xFF43D3A7.toInt()
        private const val DEFAULT_ON_ACCENT = 0xFF141817.toInt()

        fun update(
            context: Context,
            title: String?,
            artist: String?,
            cover: String?,
            playing: Boolean,
            accent: Int?,
            onAccent: Int?,
        ) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("title", title)
                .putString("artist", artist)
                .putString("cover", cover)
                .putBoolean("playing", playing)
                .putInt("accent", accent ?: DEFAULT_ACCENT)
                .putInt("onAccent", onAccent ?: DEFAULT_ON_ACCENT)
                .apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, PlayerWidget::class.java))
            if (ids.isEmpty()) return
            val views = views(context)
            for (id in ids) manager.updateAppWidget(id, views)
        }

        private fun views(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val title = prefs.getString("title", null)
            val views = RemoteViews(context.packageName, R.layout.widget_player)
            views.setTextViewText(R.id.widget_title, title ?: "OffBeat")
            views.setTextViewText(
                R.id.widget_artist,
                if (title == null) "Nothing playing" else prefs.getString("artist", "") ?: "",
            )
            val cover = prefs.getString("cover", null)?.let(::smallCover)
            if (cover != null) {
                views.setImageViewBitmap(R.id.widget_cover, cover)
                views.setImageViewBitmap(R.id.widget_backdrop, blurred(cover))
            } else {
                views.setImageViewResource(R.id.widget_cover, R.mipmap.ic_launcher)
            }
            val backdrop = if (cover == null) View.GONE else View.VISIBLE
            views.setViewVisibility(R.id.widget_backdrop, backdrop)
            views.setViewVisibility(R.id.widget_veil, backdrop)
            val playing = prefs.getBoolean("playing", false)
            views.setImageViewResource(
                R.id.widget_play_icon,
                if (playing) R.drawable.ic_widget_pause else R.drawable.ic_widget_play,
            )
            views.setInt(
                R.id.widget_play_circle,
                "setColorFilter",
                prefs.getInt("accent", DEFAULT_ACCENT),
            )
            views.setInt(
                R.id.widget_play_icon,
                "setColorFilter",
                prefs.getInt("onAccent", DEFAULT_ON_ACCENT),
            )
            views.setContentDescription(R.id.widget_play, if (playing) "Pause" else "Play")
            val controls = if (title == null) View.GONE else View.VISIBLE
            views.setViewVisibility(R.id.widget_previous, controls)
            views.setViewVisibility(R.id.widget_next, controls)

            views.setOnClickPendingIntent(
                R.id.widget_previous,
                mediaKey(context, KeyEvent.KEYCODE_MEDIA_PREVIOUS),
            )
            views.setOnClickPendingIntent(
                R.id.widget_play,
                mediaKey(context, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE),
            )
            views.setOnClickPendingIntent(
                R.id.widget_next,
                mediaKey(context, KeyEvent.KEYCODE_MEDIA_NEXT),
            )
            val open = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            views.setOnClickPendingIntent(
                R.id.widget_root,
                PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE),
            )
            return views
        }

        private fun mediaKey(context: Context, keyCode: Int): PendingIntent {
            val intent = Intent(Intent.ACTION_MEDIA_BUTTON)
                .setComponent(ComponentName(context, MediaButtonReceiver::class.java))
                .putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(KeyEvent.ACTION_DOWN, keyCode))
            return PendingIntent.getBroadcast(
                context,
                keyCode,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
        }

        /// The cover as a soft blur of its colors, for behind the widget.
        /// Widgets can't blur, so it is shrunk to a few pixels and grown back
        /// in steps with smoothing, as the app's Now Playing backdrop does.
        private fun blurred(cover: Bitmap): Bitmap {
            var image = Bitmap.createScaledBitmap(cover, 8, 8, true)
            for (size in intArrayOf(32, 128)) {
                image = Bitmap.createScaledBitmap(image, size, size, true)
            }
            return image
        }

        /// The cover, decoded small: a widget's picture must stay well under
        /// the size Android lets one app send to the home screen.
        private fun smallCover(path: String): Bitmap? {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            if (bounds.outWidth <= 0) return null
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= 192) sample *= 2
            return BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
        }
    }
}
