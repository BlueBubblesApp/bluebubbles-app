package com.bluebubbles.messaging.services.notifications

import android.app.NotificationManager
import android.content.Context
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import com.bluebubbles.messaging.R
import com.bluebubbles.messaging.models.MethodCallHandlerImpl
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Silently adds a photo to a message in a chat's notification, if it's still showing
class AddNotificationPhotoHandler: MethodCallHandlerImpl() {
    companion object {
        const val tag = "add-notification-photo"
    }

    override fun handleMethodCall(call: MethodCall, result: MethodChannel.Result, context: Context) {
        val notificationId: Int = call.argument("chat_id")!!
        val messageDate = call.argument<Number>("message_date")!!.toLong()

        val notificationManager = context.getSystemService(NotificationManager::class.java)
        val active = notificationManager.activeNotifications.firstOrNull {
            it.id == notificationId && !it.notification.extras.getBoolean(DeleteNotificationHandler.readHiddenExtra)
        } ?: return result.success(null)
        val style = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(active.notification)
        val message = style?.messages?.lastOrNull { it.timestamp == messageDate } ?: return result.success(null)

        val uri = FileProvider.getUriForFile(context, context.getString(R.string.file_provider), File(call.argument<String>("path")!!))
        if (call.argument("keep_text")!!) {
            // Android draws a photo in place of its message's text, so it gets a message of its own
            val photo = NotificationCompat.MessagingStyle.Message("Link", messageDate, message.person).setData("image/*", uri)
            style.messages.add(style.messages.indexOf(message), photo)
        } else {
            message.setData("image/*", uri)
        }
        val notification = NotificationCompat.Builder(context, active.notification)
            .setStyle(style)
            .setOnlyAlertOnce(true)
            .build()
        notificationManager.notify(active.tag, notificationId, notification)
        result.success(null)
    }
}
