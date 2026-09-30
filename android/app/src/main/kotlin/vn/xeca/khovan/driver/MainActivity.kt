package vn.xeca.khovan.driver

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createJobsChannel()
    }

    // Kênh thông báo việc của tài xế (server gửi android.notification.channelId = "xeca_jobs", SPEC app §4.7).
    // Tạo native để không cần thêm package flutter_local_notifications. Gọi lại nhiều lần vô hại.
    private fun createJobsChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel("xeca_jobs", "Việc được giao", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Thông báo việc cần làm tiếp của tài xế XECA"
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }
}
