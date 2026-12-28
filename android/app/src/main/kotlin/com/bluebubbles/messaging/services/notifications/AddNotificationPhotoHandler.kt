package com.bluebubbles.messaging.services.notifications

import android.app.NotificationManager
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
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

        val photo = File(call.argument<String>("path")!!)
        val rotation: Int = call.argument("rotation")!!
        if (rotation != 0) {
            val bitmap = BitmapFactory.decodeFile(photo.path)
            val matrix = Matrix().apply { postRotate(rotation.toFloat()) }
            val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
            photo.outputStream().use { rotated.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        }
        val uri = FileProvider.getUriForFile(context, context.getString(R.string.file_provider), photo)
        message.setData("image/*", uri)
        val notification = NotificationCompat.Builder(context, active.notification)
            .setStyle(style)
            .setOnlyAlertOnce(true)
            .build()
        notificationManager.notify(active.tag, notificationId, notification)
        result.success(null)
    }
}
