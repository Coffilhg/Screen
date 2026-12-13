/*
    Screen V0.1.0
    Copyright © 2026 Coffilhg (Roblox UserId 517222346)

    This program is free software: you can redistribute it and/or modify it
    under the terms of the GNU Affero General Public License as published by
    the Free Software Foundation, either version 3 of the License, or (at
    your option) any later version.

    This program is distributed in the hope that it will be useful, but
    WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero
    General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program. If not, see https://www.gnu.org/licenses/.

    SPDX-License-Identifier: AGPL-3.0-or-later

    GitHub Repository/Branch with latest version, documentation, etc:
    https://github.com/Coffilhg/Screen
    Stars are appreciated!
*/

package io.github.coffilhg.screen

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

// Screen's notifications, in one place:
// - "Sharing your screen" (the capture service's own, record 0005);
// - "In a room" while watching, so picture-in-picture is one tap away;
// - "Sharing stopped when the screen locked", to share again (record 0009).
// Their buttons open MainActivity with an action, which passes it to Dart.
object Notifications {
    const val SHARING_ID = 1
    const val WATCHING_ID = 2
    const val RESUME_ID = 3

    // The actions a notification can ask the app for.
    const val ACTION_PIP = "io.github.coffilhg.screen.PIP"
    const val ACTION_RESUME = "io.github.coffilhg.screen.RESUME"
    const val ACTION_OPEN = "io.github.coffilhg.screen.OPEN"

    private const val QUIET = "room"
    private const val URGENT = "resume"

    /** Creates the channels once; Android ignores repeats. */
    fun channels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(QUIET, "Rooms", NotificationManager.IMPORTANCE_LOW),
        )
        manager.createNotificationChannel(
            NotificationChannel(
                URGENT,
                "Sharing interrupted",
                NotificationManager.IMPORTANCE_HIGH,
            ),
        )
    }

    /** An intent that opens Screen and hands it [action]. */
    fun intent(context: Context, action: String): PendingIntent = PendingIntent.getActivity(
        context,
        action.hashCode(),
        Intent(context, MainActivity::class.java)
            .setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun builder(context: Context, channel: String): Notification.Builder {
        channels(context)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
    }

    private fun pipButton(context: Context, label: String): Notification.Action =
        Notification.Action.Builder(
            null,
            label,
            intent(context, ACTION_PIP),
        ).build()

    fun sharing(context: Context): Notification = builder(context, QUIET)
        .setContentTitle("Sharing your screen")
        .setContentText("Everyone in your room can see your screen. It stays on while you share.")
        .setSmallIcon(android.R.drawable.ic_menu_view)
        .setContentIntent(intent(context, ACTION_OPEN))
        .addAction(pipButton(context, "Chat in a small window"))
        .setOngoing(true)
        .build()

    fun showWatching(context: Context, room: String) {
        val notification = builder(context, QUIET)
            .setContentTitle("In the room \"$room\"")
            .setContentText("Tap to go back. Leave the room from its menu.")
            .setSmallIcon(android.R.drawable.ic_menu_view)
            .setContentIntent(intent(context, ACTION_OPEN))
            .addAction(pipButton(context, "Small window"))
            .setOngoing(true)
            .build()
        manager(context).notify(WATCHING_ID, notification)
    }

    fun showResume(context: Context) {
        val notification = builder(context, URGENT)
            .setContentTitle("Sharing stopped when the screen locked")
            .setContentText("Android stops screen sharing on the lock screen. Tap to share again.")
            .setSmallIcon(android.R.drawable.ic_menu_view)
            .setContentIntent(intent(context, ACTION_RESUME))
            .setAutoCancel(true)
            .build()
        manager(context).notify(RESUME_ID, notification)
    }

    fun cancel(context: Context, id: Int) = manager(context).cancel(id)

    private fun manager(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
}
