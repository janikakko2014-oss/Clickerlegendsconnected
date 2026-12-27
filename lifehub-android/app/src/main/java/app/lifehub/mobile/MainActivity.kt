package app.lifehub.mobile

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.GeolocationPermissions
import android.webkit.ConsoleMessage
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.util.Log
import android.widget.Toast
import java.time.LocalDate

class MainActivity : Activity(), SensorEventListener {
    private lateinit var webView: WebView
    private lateinit var sensorManager: SensorManager
    private var stepSensor: Sensor? = null
    private var geoCallback: GeolocationPermissions.Callback? = null
    private var geoOrigin: String? = null
    private val geoRequestCode = 4107
    private val notificationRequestCode = 4108
    private val activityRequestCode = 4109
    private val familyChannel = "lifehub_family_messages"
    private val reminderChannel = "lifehub_reminders"
    private val prefs by lazy { getSharedPreferences("lifehub_native", Context.MODE_PRIVATE) }

    @Suppress("SetJavaScriptEnabled")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applySystemBars(false)
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        sensorManager = getSystemService(SENSOR_SERVICE) as SensorManager
        stepSensor = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        createNotificationChannels()

        webView = createLifeHubWebView()
        setContentView(webView)
        val callbackUri = intent?.data
        if (callbackUri?.scheme == "app.lifehub.mobile" && callbackUri.host == "auth" && callbackUri.path == "/callback") {
            loadLifeHubPage(webView, callbackUri)
        } else {
            loadLifeHubPage(webView)
        }
        updateWidget()
    }

    @Suppress("SetJavaScriptEnabled")
    private fun createLifeHubWebView(): WebView {
        return WebView(this).apply {
            setBackgroundColor(Color.rgb(244, 245, 250))
            isVerticalScrollBarEnabled = false
            overScrollMode = View.OVER_SCROLL_NEVER
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                setGeolocationEnabled(true)
                loadsImagesAutomatically = true
                allowFileAccess = true
                allowContentAccess = false
                allowFileAccessFromFileURLs = false
                allowUniversalAccessFromFileURLs = false
                javaScriptCanOpenWindowsAutomatically = false
                setSupportMultipleWindows(false)
                builtInZoomControls = false
                displayZoomControls = false
                setSupportZoom(false)
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                cacheMode = WebSettings.LOAD_DEFAULT
                if (Build.VERSION.SDK_INT >= 26) safeBrowsingEnabled = true
            }
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                    val uri = request.url
                    return when (uri.scheme?.lowercase()) {
                        "https", "http" -> false
                        "file" -> !uri.toString().startsWith("file:///android_asset/www/")
                        else -> true
                    }
                }

                override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
                    Log.e("LifeHub", "WebView renderer exited; crashed=${detail.didCrash()}")
                    recoverLifeHubWebView(view)
                    return true
                }
            }
            webChromeClient = object : WebChromeClient() {
                override fun onConsoleMessage(message: ConsoleMessage): Boolean {
                    val level = message.messageLevel().name
                    Log.e("LifeHub-JS", "$level: ${message.message()} (${message.sourceId()}:${message.lineNumber()})")
                    return true
                }

                override fun onGeolocationPermissionsShowPrompt(origin: String, callback: GeolocationPermissions.Callback) {
                    val fine = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
                    val coarse = checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
                    if (fine || coarse) callback.invoke(origin, true, false)
                    else {
                        geoOrigin = origin
                        geoCallback = callback
                        requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), geoRequestCode)
                    }
                }
            }
            addJavascriptInterface(LifeHubBridge(), "LifeHubNative")
        }
    }

    private fun loadLifeHubPage(target: WebView, callbackUri: android.net.Uri? = null) {
        val base = "file:///android_asset/www/index.html"
        if (callbackUri == null) {
            target.loadUrl(base)
            return
        }
        // Forward Supabase PKCE query codes or token fragments to supabase-js.
        val query = callbackUri.encodedQuery?.let { "?$it" } ?: ""
        val fragment = callbackUri.encodedFragment?.let { "#$it" } ?: ""
        target.loadUrl(base + query + fragment)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val callbackUri = intent.data
        if (::webView.isInitialized && callbackUri?.scheme == "app.lifehub.mobile" &&
            callbackUri.host == "auth" && callbackUri.path == "/callback") {
            loadLifeHubPage(webView, callbackUri)
        }
    }

    private fun recoverLifeHubWebView(oldView: WebView) {
        runOnUiThread {
            try {
                (oldView.parent as? ViewGroup)?.removeView(oldView)
                oldView.stopLoading()
                oldView.removeJavascriptInterface("LifeHubNative")
                oldView.removeAllViews()
                oldView.destroy()
            } catch (error: Exception) {
                Log.w("LifeHub", "Could not fully dispose the previous WebView", error)
            }
            webView = createLifeHubWebView()
            setContentView(webView)
            loadLifeHubPage(webView)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            geoRequestCode -> {
                geoCallback?.invoke(geoOrigin, grantResults.any { it == PackageManager.PERMISSION_GRANTED }, false)
                geoCallback = null
                geoOrigin = null
            }
            notificationRequestCode -> if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                notifyUser("LifeHub notifications enabled", "You're all set to receive LifeHub alerts.", familyChannel)
            }
            activityRequestCode -> if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) startStepSensor()
        }
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= 26) {
            val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(NotificationChannel(familyChannel, "Family messages", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Requests and announcements from your family group"
                enableVibration(true)
            })
            manager.createNotificationChannel(NotificationChannel(reminderChannel, "Reminders and habits", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "LifeHub task, habit and focus reminders"
            })
        }
    }

    private fun notifyUser(title: String, body: String, channel: String) {
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channel) else Notification.Builder(this)
        val notification = builder.setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(title.take(80)).setContentText(body.take(180))
            .setStyle(Notification.BigTextStyle().bigText(body.take(600))).setAutoCancel(true).build()
        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).notify((System.currentTimeMillis() % Int.MAX_VALUE).toInt(), notification)
    }

    private fun startStepSensor() {
        if (Build.VERSION.SDK_INT >= 29 && checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.ACTIVITY_RECOGNITION), activityRequestCode)
            return
        }
        stepSensor?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
        webView.evaluateJavascript("window.lifeHubStepsUpdated && window.lifeHubStepsUpdated(${prefs.getInt("daily_steps", 0)})", null)
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type != Sensor.TYPE_STEP_COUNTER || event.values.isEmpty()) return
        val today = if (Build.VERSION.SDK_INT >= 26) LocalDate.now().toString() else java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
        val totalSinceBoot = event.values[0].toInt()
        val savedDay = prefs.getString("step_day", null)
        var baseline = prefs.getInt("step_baseline", -1)
        if (savedDay != today || baseline < 0 || totalSinceBoot < baseline) {
            baseline = totalSinceBoot
            prefs.edit().putString("step_day", today).putInt("step_baseline", baseline).apply()
        }
        val daily = (totalSinceBoot - baseline).coerceAtLeast(0)
        prefs.edit().putInt("daily_steps", daily).apply()
        webView.evaluateJavascript("window.lifeHubStepsUpdated && window.lifeHubStepsUpdated($daily)", null)
        updateWidget()
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun updateWidget() {
        LifeHubWidgetProvider.update(this)
    }

    private fun applySystemBars(dark: Boolean) {
        window.statusBarColor = if (dark) Color.rgb(16, 19, 29) else Color.rgb(244, 245, 250)
        window.navigationBarColor = if (dark) Color.rgb(16, 19, 29) else Color.rgb(244, 245, 250)
        var flags = 0
        if (!dark) {
            flags = flags or View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
            if (Build.VERSION.SDK_INT >= 26) flags = flags or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        }
        window.decorView.systemUiVisibility = flags
    }

    inner class LifeHubBridge {
        @JavascriptInterface fun setDarkMode(enabled: Boolean) { runOnUiThread { applySystemBars(enabled) } }
        @JavascriptInterface fun copyText(text: String) {
            runOnUiThread {
                try {
                    val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                    clipboard.setPrimaryClip(ClipData.newPlainText("LifeHub invite", text.take(2000)))
                    Toast.makeText(this@MainActivity, "Copied to clipboard", Toast.LENGTH_SHORT).show()
                } catch (error: Exception) {
                    Log.e("LifeHub", "Clipboard copy failed", error)
                    Toast.makeText(this@MainActivity, "Could not copy text", Toast.LENGTH_SHORT).show()
                }
            }
        }
        @JavascriptInterface fun shareText(title: String, text: String) {
            runOnUiThread {
                val send = Intent(Intent.ACTION_SEND).apply { type = "text/plain"; putExtra(Intent.EXTRA_SUBJECT, title.take(120)); putExtra(Intent.EXTRA_TEXT, text) }
                startActivity(Intent.createChooser(send, title.take(120)))
            }
        }
        @JavascriptInterface fun requestNotifications() {
            runOnUiThread {
                if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
                    requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), notificationRequestCode)
            }
        }
        @JavascriptInterface fun showNotification(title: String, body: String) {
            runOnUiThread { notifyUser(title, body, familyChannel) }
        }
        @JavascriptInterface fun showReminder(title: String, body: String) {
            runOnUiThread { notifyUser(title, body, reminderChannel) }
        }
        @JavascriptInterface fun requestStepCounter() { runOnUiThread { startStepSensor() } }
        @JavascriptInterface fun getDailySteps(): Int = prefs.getInt("daily_steps", 0)
        @JavascriptInterface fun openWifiPanel() {
            runOnUiThread {
                try {
                    if (Build.VERSION.SDK_INT >= 29) startActivity(Intent(Settings.Panel.ACTION_INTERNET_CONNECTIVITY))
                    else startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                } catch (_: Exception) { startActivity(Intent(Settings.ACTION_WIFI_SETTINGS)) }
            }
        }
        @JavascriptInterface fun openBluetoothSettings() {
            runOnUiThread { startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) }
        }
        @JavascriptInterface fun openNotificationSettings() {
            runOnUiThread {
                val intent = if (Build.VERSION.SDK_INT >= 26) Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName"))
                startActivity(intent)
            }
        }
        @JavascriptInterface fun openAppSettings() {
            runOnUiThread { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:$packageName"))) }
        }
    }

    override fun onResume() {
        super.onResume()
        if (::webView.isInitialized) webView.onResume()
        if (::sensorManager.isInitialized) {
            val allowed = Build.VERSION.SDK_INT < 29 || checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED
            if (allowed) stepSensor?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
        }
        updateWidget()
    }

    override fun onPause() {
        if (::sensorManager.isInitialized) sensorManager.unregisterListener(this)
        if (::webView.isInitialized) webView.onPause()
        super.onPause()
    }

    override fun onSaveInstanceState(outState: Bundle) {
        if (::webView.isInitialized) webView.saveState(outState)
        super.onSaveInstanceState(outState)
    }

    @Deprecated("Deprecated in Android API")
    override fun onBackPressed() {
        if (::webView.isInitialized) webView.evaluateJavascript("window.LifeHubApp && window.LifeHubApp.back()") { handled ->
            if (handled != "true") super.onBackPressed()
        } else super.onBackPressed()
    }

    override fun onDestroy() {
        if (::webView.isInitialized) {
            (webView.parent as? android.view.ViewGroup)?.removeView(webView)
            webView.stopLoading()
            webView.loadUrl("about:blank")
            webView.removeAllViews()
            webView.destroy()
        }
        super.onDestroy()
    }
}
