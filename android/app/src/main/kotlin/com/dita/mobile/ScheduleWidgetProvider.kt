package com.dita.mobile

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.graphics.Typeface
import android.os.Bundle
import android.text.SpannableString
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.StyleSpan
import android.util.Log
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.ceil

class ScheduleWidgetProvider : HomeWidgetProvider() {

    companion object {
        private const val TAG = "DITA_WIDGET"
        private const val PAYLOAD_KEY = "schedule_payload"
        private const val ACTION_WIDGET_TICK = "com.dita.mobile.ACTION_WIDGET_TICK"
        private const val EXAM_CLUSTER_GAP_DAYS = 30L
        private const val DEFAULT_EXAM_DURATION_MS = 2L * 3_600_000L
        private const val REFRESH_INTERVAL_MS = 15L * 60_000L
        private const val TRANSITION_BUFFER_MS = 3_000L
        private const val MIN_ALARM_DELAY_MS = 5_000L
        private const val ALARM_REQUEST_CODE = 4012

        private val COLOR_GOLD = Color.parseColor("#FFD700")
        private val COLOR_NAVY = Color.parseColor("#003366")
        private val COLOR_LIVE = Color.parseColor("#00FF88")
        private val COLOR_MUTED = Color.parseColor("#94A3B8")
        private val COLOR_MUTED_LIGHT = Color.parseColor("#CBD5E1")
        private val COLOR_SEPARATOR = Color.parseColor("#80FFFFFF")

        private val HEADER_DATE_FMT = DateTimeFormatter.ofPattern("EEE, d MMM", Locale.ENGLISH)
        private val TIME_NO_PERIOD_FMT = DateTimeFormatter.ofPattern("h:mm", Locale.ENGLISH)
        private val TIME_WITH_PERIOD_FMT = DateTimeFormatter.ofPattern("h:mm a", Locale.ENGLISH)
    }

    private data class WidgetClass(
        val code: String?,
        val title: String,
        val venue: String,
        val dayNum: Int,
        val startMin: Int,
        val endMin: Int,
    )

    private data class WidgetExam(
        val code: String?,
        val title: String,
        val venue: String,
        val startMs: Long,
        val endMs: Long?,
        val hasEnd: Boolean,
    ) {
        fun effectiveEndMs(): Long =
            if (hasEnd && endMs != null && endMs > startMs) endMs else startMs + DEFAULT_EXAM_DURATION_MS

        fun isPast(nowMs: Long): Boolean = nowMs > effectiveEndMs()

        fun isInSession(nowMs: Long): Boolean = nowMs >= startMs && nowMs < effectiveEndMs()
    }

    private data class SchedulePayload(
        val classes: List<WidgetClass>,
        val exams: List<WidgetExam>,
    )

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        val action = intent.action ?: return
        if (action == ACTION_WIDGET_TICK ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED ||
            action == Intent.ACTION_DATE_CHANGED ||
            action == Intent.ACTION_BOOT_COMPLETED
        ) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, ScheduleWidgetProvider::class.java))
            if (ids.isNotEmpty()) {
                onUpdate(context, manager, ids, HomeWidgetPlugin.getData(context))
            } else {
                cancelNextTick(context)
            }
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val widgetData = HomeWidgetPlugin.getData(context)
        val payload = parsePayload(widgetData.getString(PAYLOAD_KEY, null))
        val nowMs = System.currentTimeMillis()
        val zone = ZoneId.systemDefault()
        updateSingleWidget(context, appWidgetManager, appWidgetId, newOptions, payload, nowMs, zone)
    }

    override fun onDisabled(context: Context) {
        super.onDisabled(context)
        cancelNextTick(context)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        if (appWidgetIds.isEmpty()) {
            cancelNextTick(context)
            return
        }

        val payload = parsePayload(widgetData.getString(PAYLOAD_KEY, null))
        val nowMs = System.currentTimeMillis()
        val zone = ZoneId.systemDefault()

        for (appWidgetId in appWidgetIds) {
            try {
                val options = appWidgetManager.getAppWidgetOptions(appWidgetId)
                updateSingleWidget(context, appWidgetManager, appWidgetId, options, payload, nowMs, zone)
            } catch (e: Exception) {
                Log.e(TAG, "Failed updating widget ID $appWidgetId: ${e.message}", e)
            }
        }

        val nextTickMs = computeNextTickMs(payload, nowMs, zone)
        scheduleNextTick(context, nextTickMs)
    }

    private fun updateSingleWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        options: Bundle?,
        payload: SchedulePayload?,
        nowMs: Long,
        zone: ZoneId,
    ) {
        val views = RemoteViews(context.packageName, R.layout.schedule_widget)

        // Tap anywhere on the widget to launch the DITA app
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let { launchIntent ->
            val pendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)
        }

        val minHeightDp = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0) ?: 0
        val isCompactHeight = minHeightDp in 1..129
        val isTall = minHeightDp >= 185

        val titleSizeSp = when {
            isCompactHeight -> 14.5f
            isTall -> 18f
            else -> 15.5f
        }
        views.setTextViewTextSize(R.id.widget_title, TypedValue.COMPLEX_UNIT_SP, titleSizeSp)
        views.setInt(R.id.widget_title, "setMaxLines", if (isCompactHeight) 1 else 2)

        val nowZoned = Instant.ofEpochMilli(nowMs).atZone(zone)
        val today = nowZoned.toLocalDate()
        views.setTextViewText(R.id.widget_date_pill, HEADER_DATE_FMT.format(nowZoned))

        if (payload == null || (payload.classes.isEmpty() && payload.exams.isEmpty())) {
            bindEmptyState(
                views = views,
                dotRes = R.drawable.widget_dot_gold,
                status = "NOT SYNCED",
                statusColor = COLOR_GOLD,
                title = "No Schedule Yet",
                subtitle = "Tap to open DITA and sync your timetable.",
                footerText = "Tap anywhere to open DITA",
                isCompactHeight = isCompactHeight,
            )
            appWidgetManager.updateAppWidget(appWidgetId, views)
            return
        }

        val activeCluster = findActiveExamCluster(payload.exams, today, zone)
        if (activeCluster != null) {
            val exam = pickRelevantExam(activeCluster, today, nowMs, zone)
            if (exam != null) {
                bindExamState(views, exam, today, nowMs, zone, isCompactHeight)
                appWidgetManager.updateAppWidget(appWidgetId, views)
                return
            }
        }

        bindClassState(views, payload.classes, nowZoned, today, nowMs, zone, isCompactHeight)
        appWidgetManager.updateAppWidget(appWidgetId, views)
    }

    private fun bindExamState(
        views: RemoteViews,
        exam: WidgetExam,
        today: LocalDate,
        nowMs: Long,
        zone: ZoneId,
        isCompactHeight: Boolean,
    ) {
        val startZoned = Instant.ofEpochMilli(exam.startMs).atZone(zone)
        val examDate = startZoned.toLocalDate()
        val daysUntil = ChronoUnit.DAYS.between(today, examDate)
        val isInSession = exam.isInSession(nowMs)
        val isPast = exam.isPast(nowMs)

        views.setViewVisibility(R.id.widget_subtitle, View.GONE)
        views.setViewVisibility(R.id.widget_details_card, View.VISIBLE)
        views.setViewVisibility(R.id.widget_top_badge, View.VISIBLE)
        views.setTextViewText(R.id.widget_top_badge, "EXAM SEASON")

        views.setTextViewText(R.id.widget_title, buildDisplayTitle(exam.code, exam.title))
        views.setTextViewText(R.id.widget_time_text, formatExamTimeRange(exam, zone))
        views.setTextViewText(R.id.widget_venue_text, exam.venue)

        val footerText: String
        when {
            isInSession -> {
                views.setImageViewResource(R.id.widget_status_dot, R.drawable.widget_dot_live)
                views.setTextViewText(R.id.widget_status_text, "IN PROGRESS")
                views.setTextColor(R.id.widget_status_text, COLOR_LIVE)
                views.setInt(R.id.widget_details_card, "setBackgroundResource", R.drawable.widget_card_surface_live)
                views.setTextViewText(R.id.widget_action_pill, formatRemaining(exam.effectiveEndMs() - nowMs))
                views.setInt(R.id.widget_action_pill, "setBackgroundResource", R.drawable.widget_pill_gold_soft)
                views.setTextColor(R.id.widget_action_pill, COLOR_GOLD)
                footerText = "Exam in progress — stay focused!"
            }

            isPast -> {
                views.setImageViewResource(R.id.widget_status_dot, R.drawable.widget_dot_muted)
                views.setTextViewText(R.id.widget_status_text, "COMPLETED")
                views.setTextColor(R.id.widget_status_text, COLOR_MUTED)
                views.setInt(R.id.widget_details_card, "setBackgroundResource", R.drawable.widget_card_surface)
                views.setTextViewText(R.id.widget_action_pill, "DONE")
                views.setInt(R.id.widget_action_pill, "setBackgroundResource", R.drawable.widget_pill_muted)
                views.setTextColor(R.id.widget_action_pill, COLOR_MUTED_LIGHT)
                footerText = "Exams complete for today — well done!"
            }

            daysUntil == 0L -> {
                views.setImageViewResource(R.id.widget_status_dot, R.drawable.widget_dot_gold)
                views.setTextViewText(R.id.widget_status_text, "TODAY'S EXAM")
                views.setTextColor(R.id.widget_status_text, COLOR_GOLD)
                views.setInt(R.id.widget_details_card, "setBackgroundResource", R.drawable.widget_card_surface)
                views.setTextViewText(R.id.widget_action_pill, formatCountdown(exam.startMs - nowMs))
                views.setInt(R.id.widget_action_pill, "setBackgroundResource", R.drawable.widget_pill_gold)
                views.setTextColor(R.id.widget_action_pill, COLOR_NAVY)
                footerText = "Exam day! Success in your ${exam.code ?: exam.title} exam."
            }

            else -> {
                views.setImageViewResource(R.id.widget_status_dot, R.drawable.widget_dot_gold)
                views.setTextViewText(R.id.widget_status_text, "UPCOMING EXAM")
                views.setTextColor(R.id.widget_status_text, COLOR_GOLD)
                views.setInt(R.id.widget_details_card, "setBackgroundResource", R.drawable.widget_card_surface)
                views.setTextViewText(R.id.widget_action_pill, HEADER_DATE_FMT.format(startZoned).uppercase(Locale.ENGLISH))
                views.setInt(R.id.widget_action_pill, "setBackgroundResource", R.drawable.widget_pill_gold_soft)
                views.setTextColor(R.id.widget_action_pill, COLOR_GOLD)
                footerText = if (daysUntil == 1L) {
                    "Study hard — next exam is tomorrow."
                } else {
                    "Study hard — next exam in $daysUntil days."
                }
            }
        }

        if (isCompactHeight) {
            views.setViewVisibility(R.id.widget_footer_container, View.GONE)
        } else {
            views.setViewVisibility(R.id.widget_footer_container, View.VISIBLE)
            views.setViewVisibility(R.id.widget_progress_row, View.GONE)
            views.setViewVisibility(R.id.widget_footer_text, View.VISIBLE)
            views.setTextViewText(R.id.widget_footer_text, footerText)
        }
    }

    private fun bindClassState(
        views: RemoteViews,
        allClasses: List<WidgetClass>,
        nowZoned: ZonedDateTime,
        today: LocalDate,
        nowMs: Long,
        zone: ZoneId,
        isCompactHeight: Boolean,
    ) {
        val todayIso = today.dayOfWeek.value // 1 = Monday .. 7 = Sunday
        val todayClasses = allClasses
            .filter { it.dayNum == todayIso }
            .sortedBy { it.startMin }

        val nowMin = nowZoned.hour * 60 + nowZoned.minute
        val currentClass = todayClasses.firstOrNull { nowMin >= it.startMin && nowMin < it.endMin }
        val nextClass = todayClasses.firstOrNull { nowMin < it.startMin }
        val total = todayClasses.size
        val completed = todayClasses.count { nowMin >= it.endMin }

        views.setViewVisibility(R.id.widget_top_badge, View.GONE)

        when {
            currentClass != null -> {
                val endMs = todayMinuteToEpochMs(today, currentClass.endMin, zone)
                views.setViewVisibility(R.id.widget_subtitle, View.GONE)
                views.setViewVisibility(R.id.widget_details_card, View.VISIBLE)
                views.setImageViewResource(R.id.widget_status_dot, R.drawable.widget_dot_live)
                views.setTextViewText(R.id.widget_status_text, "IN SESSION")
                views.setTextColor(R.id.widget_status_text, COLOR_LIVE)
                views.setTextViewText(R.id.widget_title, buildDisplayTitle(currentClass.code, currentClass.title))
                views.setTextViewText(R.id.widget_time_text, formatClassTimeRange(currentClass.startMin, currentClass.endMin))
                views.setTextViewText(R.id.widget_venue_text, currentClass.venue)
                views.setInt(R.id.widget_details_card, "setBackgroundResource", R.drawable.widget_card_surface_live)
                views.setTextViewText(R.id.widget_action_pill, formatRemaining(endMs - nowMs))
                views.setInt(R.id.widget_action_pill, "setBackgroundResource", R.drawable.widget_pill_gold_soft)
                views.setTextColor(R.id.widget_action_pill, COLOR_GOLD)
                bindProgressBar(views, completed, total, isCompactHeight)
            }

            nextClass != null -> {
                val startMs = todayMinuteToEpochMs(today, nextClass.startMin, zone)
                views.setViewVisibility(R.id.widget_subtitle, View.GONE)
                views.setViewVisibility(R.id.widget_details_card, View.VISIBLE)
                views.setImageViewResource(R.id.widget_status_dot, R.drawable.widget_dot_gold)
                views.setTextViewText(R.id.widget_status_text, "NEXT UP")
                views.setTextColor(R.id.widget_status_text, COLOR_GOLD)
                views.setTextViewText(R.id.widget_title, buildDisplayTitle(nextClass.code, nextClass.title))
                views.setTextViewText(R.id.widget_time_text, formatClassTimeRange(nextClass.startMin, nextClass.endMin))
                views.setTextViewText(R.id.widget_venue_text, nextClass.venue)
                views.setInt(R.id.widget_details_card, "setBackgroundResource", R.drawable.widget_card_surface)
                views.setTextViewText(R.id.widget_action_pill, formatCountdown(startMs - nowMs))
                views.setInt(R.id.widget_action_pill, "setBackgroundResource", R.drawable.widget_pill_gold)
                views.setTextColor(R.id.widget_action_pill, COLOR_NAVY)
                bindProgressBar(views, completed, total, isCompactHeight)
            }

            total > 0 -> {
                val noun = if (total == 1) "class" else "classes"
                bindEmptyState(
                    views = views,
                    dotRes = R.drawable.widget_dot_gold,
                    status = "ALL DONE",
                    statusColor = COLOR_GOLD,
                    title = "All Done!",
                    subtitle = "You completed all $total $noun for today. Great work!",
                    footerText = null,
                    isCompactHeight = isCompactHeight,
                )
                bindProgressBar(views, completed, total, isCompactHeight)
            }

            else -> {
                val dayLabel = today.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.ENGLISH)
                bindEmptyState(
                    views = views,
                    dotRes = R.drawable.widget_dot_muted,
                    status = "RESTING MODE",
                    statusColor = COLOR_MUTED,
                    title = "No Classes Today",
                    subtitle = "No classes scheduled for $dayLabel. Enjoy your free time!",
                    footerText = "Schedule synced · Tap to view full week",
                    isCompactHeight = isCompactHeight,
                )
            }
        }
    }

    private fun bindEmptyState(
        views: RemoteViews,
        dotRes: Int,
        status: String,
        statusColor: Int,
        title: String,
        subtitle: String,
        footerText: String?,
        isCompactHeight: Boolean,
    ) {
        views.setViewVisibility(R.id.widget_top_badge, View.GONE)
        views.setViewVisibility(R.id.widget_details_card, View.GONE)
        views.setViewVisibility(R.id.widget_subtitle, View.VISIBLE)
        views.setImageViewResource(R.id.widget_status_dot, dotRes)
        views.setTextViewText(R.id.widget_status_text, status)
        views.setTextColor(R.id.widget_status_text, statusColor)
        views.setTextViewText(R.id.widget_title, title)
        views.setTextViewText(R.id.widget_subtitle, subtitle)

        if (isCompactHeight || footerText.isNullOrEmpty()) {
            views.setViewVisibility(R.id.widget_footer_container, View.GONE)
        } else {
            views.setViewVisibility(R.id.widget_footer_container, View.VISIBLE)
            views.setViewVisibility(R.id.widget_progress_row, View.GONE)
            views.setViewVisibility(R.id.widget_footer_text, View.VISIBLE)
            views.setTextViewText(R.id.widget_footer_text, footerText)
        }
    }

    private fun bindProgressBar(
        views: RemoteViews,
        completed: Int,
        total: Int,
        isCompactHeight: Boolean,
    ) {
        if (isCompactHeight || total <= 0) {
            views.setViewVisibility(R.id.widget_footer_container, View.GONE)
            return
        }
        val pct = ((completed.toFloat() / total.toFloat()) * 100f).toInt().coerceIn(0, 100)
        views.setViewVisibility(R.id.widget_footer_container, View.VISIBLE)
        views.setViewVisibility(R.id.widget_footer_text, View.GONE)
        views.setViewVisibility(R.id.widget_progress_row, View.VISIBLE)
        views.setProgressBar(R.id.widget_progress_bar, 100, pct, false)
        views.setTextViewText(R.id.widget_progress_label, "$completed of $total")
    }

    private fun findActiveExamCluster(
        exams: List<WidgetExam>,
        today: LocalDate,
        zone: ZoneId,
    ): List<WidgetExam>? {
        if (exams.isEmpty()) return null
        val sorted = exams.sortedBy { it.startMs }
        val clusters = mutableListOf<MutableList<WidgetExam>>()

        for (exam in sorted) {
            if (clusters.isEmpty()) {
                clusters.add(mutableListOf(exam))
                continue
            }
            val prevDate = Instant.ofEpochMilli(clusters.last().last().startMs).atZone(zone).toLocalDate()
            val currDate = Instant.ofEpochMilli(exam.startMs).atZone(zone).toLocalDate()
            if (ChronoUnit.DAYS.between(prevDate, currDate) > EXAM_CLUSTER_GAP_DAYS) {
                clusters.add(mutableListOf(exam))
            } else {
                clusters.last().add(exam)
            }
        }

        return clusters.firstOrNull { cluster ->
            val firstDay = Instant.ofEpochMilli(cluster.first().startMs).atZone(zone).toLocalDate()
            val lastDay = Instant.ofEpochMilli(cluster.last().startMs).atZone(zone).toLocalDate()
            !today.isBefore(firstDay) && !today.isAfter(lastDay)
        }
    }

    private fun pickRelevantExam(
        cluster: List<WidgetExam>,
        today: LocalDate,
        nowMs: Long,
        zone: ZoneId,
    ): WidgetExam? {
        val todayExams = cluster.filter {
            Instant.ofEpochMilli(it.startMs).atZone(zone).toLocalDate() == today
        }
        val activeToday = todayExams.firstOrNull { !it.isPast(nowMs) }
        if (activeToday != null) return activeToday

        val nextFuture = cluster.firstOrNull {
            Instant.ofEpochMilli(it.startMs).atZone(zone).toLocalDate().isAfter(today)
        }
        if (nextFuture != null) return nextFuture

        return todayExams.lastOrNull()
    }

    private fun buildDisplayTitle(code: String?, rawTitle: String): CharSequence {
        val cleanTitle = rawTitle.trim().replace(Regex("^Class:\\s*", RegexOption.IGNORE_CASE), "")
        val cleanCode = code?.trim()
        if (cleanCode.isNullOrEmpty()) return cleanTitle.ifEmpty { "Scheduled Item" }
        if (cleanTitle.isEmpty()) return cleanCode

        val normCode = cleanCode.uppercase(Locale.ENGLISH).replace(Regex("[^A-Z0-9]"), "")
        val normTitle = cleanTitle.uppercase(Locale.ENGLISH).replace(Regex("[^A-Z0-9]"), "")
        if (normCode == normTitle) return cleanCode

        val combined = "$cleanCode · $cleanTitle"
        return SpannableString(combined).apply {
            setSpan(ForegroundColorSpan(COLOR_GOLD), 0, cleanCode.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            setSpan(StyleSpan(Typeface.BOLD), 0, cleanCode.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            setSpan(
                ForegroundColorSpan(COLOR_SEPARATOR),
                cleanCode.length,
                cleanCode.length + 3,
                Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
            )
        }
    }

    private fun formatExamTimeRange(exam: WidgetExam, zone: ZoneId): String {
        val start = Instant.ofEpochMilli(exam.startMs).atZone(zone).toLocalTime()
        if (!exam.hasEnd || exam.endMs == null || exam.endMs <= exam.startMs) {
            return TIME_WITH_PERIOD_FMT.format(start)
        }
        val end = Instant.ofEpochMilli(exam.endMs).atZone(zone).toLocalTime()
        return formatLocalTimeRange(start, end)
    }

    private fun formatClassTimeRange(startMin: Int, endMin: Int): String {
        val start = LocalTime.of((startMin / 60).coerceIn(0, 23), (startMin % 60).coerceIn(0, 59))
        if (endMin <= startMin || endMin >= 24 * 60) {
            return TIME_WITH_PERIOD_FMT.format(start)
        }
        val end = LocalTime.of((endMin / 60).coerceIn(0, 23), (endMin % 60).coerceIn(0, 59))
        return formatLocalTimeRange(start, end)
    }

    private fun formatLocalTimeRange(start: LocalTime, end: LocalTime): String {
        val samePeriod = (start.hour < 12) == (end.hour < 12)
        return if (samePeriod) {
            "${TIME_NO_PERIOD_FMT.format(start)} – ${TIME_WITH_PERIOD_FMT.format(end)}"
        } else {
            "${TIME_WITH_PERIOD_FMT.format(start)} – ${TIME_WITH_PERIOD_FMT.format(end)}"
        }
    }

    private fun formatRemaining(diffMs: Long): String {
        val totalMin = ceil(diffMs.coerceAtLeast(60_000L) / 60_000.0).toInt()
        return if (totalMin < 60) {
            "${totalMin}m left"
        } else {
            val h = totalMin / 60
            val m = totalMin % 60
            if (m == 0) "${h}h left" else "${h}h ${m}m left"
        }
    }

    private fun formatCountdown(diffMs: Long): String {
        val totalMin = ceil(diffMs.coerceAtLeast(60_000L) / 60_000.0).toInt()
        return if (totalMin < 60) {
            "in ${totalMin}m"
        } else {
            val h = totalMin / 60
            val m = totalMin % 60
            if (m == 0) "in ${h}h" else "in ${h}h ${m}m"
        }
    }

    private fun todayMinuteToEpochMs(today: LocalDate, minuteOfDay: Int, zone: ZoneId): Long =
        today.atStartOfDay(zone).plusMinutes(minuteOfDay.toLong()).toInstant().toEpochMilli()

    private fun computeNextTickMs(payload: SchedulePayload?, nowMs: Long, zone: ZoneId): Long {
        val today = Instant.ofEpochMilli(nowMs).atZone(zone).toLocalDate()
        val nextMidnightMs = today.plusDays(1).atStartOfDay(zone).plusMinutes(1).toInstant().toEpochMilli()
        if (payload == null) return nextMidnightMs

        val activeCluster = findActiveExamCluster(payload.exams, today, zone)
        if (activeCluster != null) {
            val exam = pickRelevantExam(activeCluster, today, nowMs, zone)
            if (exam != null) {
                val examDay = Instant.ofEpochMilli(exam.startMs).atZone(zone).toLocalDate()
                if (examDay == today && !exam.isPast(nowMs)) {
                    val boundary = if (exam.isInSession(nowMs)) {
                        exam.effectiveEndMs() + TRANSITION_BUFFER_MS
                    } else {
                        exam.startMs + TRANSITION_BUFFER_MS
                    }
                    return minOf(nowMs + REFRESH_INTERVAL_MS, boundary)
                        .coerceAtLeast(nowMs + MIN_ALARM_DELAY_MS)
                }
            }
            return nextMidnightMs
        }

        val todayIso = today.dayOfWeek.value
        val todayClasses = payload.classes
            .filter { it.dayNum == todayIso }
            .sortedBy { it.startMin }
        val nowZoned = Instant.ofEpochMilli(nowMs).atZone(zone)
        val nowMin = nowZoned.hour * 60 + nowZoned.minute

        val current = todayClasses.firstOrNull { nowMin >= it.startMin && nowMin < it.endMin }
        if (current != null) {
            val endMs = todayMinuteToEpochMs(today, current.endMin, zone) + TRANSITION_BUFFER_MS
            return minOf(nowMs + REFRESH_INTERVAL_MS, endMs)
                .coerceAtLeast(nowMs + MIN_ALARM_DELAY_MS)
        }

        val next = todayClasses.firstOrNull { nowMin < it.startMin }
        if (next != null) {
            val startMs = todayMinuteToEpochMs(today, next.startMin, zone) + TRANSITION_BUFFER_MS
            return minOf(nowMs + REFRESH_INTERVAL_MS, startMs)
                .coerceAtLeast(nowMs + MIN_ALARM_DELAY_MS)
        }

        return nextMidnightMs
    }

    private fun scheduleNextTick(context: Context, triggerAtMs: Long) {
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            alarmManager.set(AlarmManager.RTC, triggerAtMs, buildTickPendingIntent(context))
        } catch (e: Exception) {
            Log.w(TAG, "Unable to schedule widget refresh alarm: ${e.message}")
        }
    }

    private fun cancelNextTick(context: Context) {
        try {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            alarmManager.cancel(buildTickPendingIntent(context))
        } catch (e: Exception) {
            Log.w(TAG, "Unable to cancel widget refresh alarm: ${e.message}")
        }
    }

    private fun buildTickPendingIntent(context: Context): PendingIntent {
        val intent = Intent(context, ScheduleWidgetProvider::class.java).apply {
            action = ACTION_WIDGET_TICK
        }
        return PendingIntent.getBroadcast(
            context,
            ALARM_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun parsePayload(raw: String?): SchedulePayload? {
        if (raw.isNullOrBlank()) return null
        return try {
            val root = JSONObject(raw)
            val classes = mutableListOf<WidgetClass>()
            val classesArr = root.optJSONArray("classes")
            if (classesArr != null) {
                for (i in 0 until classesArr.length()) {
                    val obj = classesArr.optJSONObject(i) ?: continue
                    val dayNum = obj.optInt("dayNum", -1)
                    val startMin = obj.optInt("startMin", -1)
                    val endMin = obj.optInt("endMin", -1)
                    if (dayNum !in 1..7 || startMin !in 0..1439) continue
                    val safeEnd = if (endMin > startMin) endMin.coerceAtMost(24 * 60) else (startMin + 120).coerceAtMost(24 * 60)
                    classes.add(
                        WidgetClass(
                            code = optCleanString(obj, "code"),
                            title = optCleanString(obj, "title") ?: optCleanString(obj, "code") ?: "Class",
                            venue = optCleanString(obj, "venue") ?: "TBA",
                            dayNum = dayNum,
                            startMin = startMin,
                            endMin = safeEnd,
                        ),
                    )
                }
            }

            val exams = mutableListOf<WidgetExam>()
            val examsArr = root.optJSONArray("exams")
            if (examsArr != null) {
                for (i in 0 until examsArr.length()) {
                    val obj = examsArr.optJSONObject(i) ?: continue
                    if (obj.isNull("startMs")) continue
                    val startMs = obj.optLong("startMs", Long.MIN_VALUE)
                    if (startMs == Long.MIN_VALUE) continue
                    val endMs = if (!obj.isNull("endMs")) obj.optLong("endMs", Long.MIN_VALUE).takeIf { it != Long.MIN_VALUE } else null
                    val hasEnd = obj.optBoolean("hasEnd", false) && endMs != null && endMs > startMs
                    exams.add(
                        WidgetExam(
                            code = optCleanString(obj, "code"),
                            title = optCleanString(obj, "title") ?: optCleanString(obj, "code") ?: "Exam",
                            venue = optCleanString(obj, "venue") ?: "TBA",
                            startMs = startMs,
                            endMs = endMs,
                            hasEnd = hasEnd,
                        ),
                    )
                }
            }

            SchedulePayload(classes = classes, exams = exams)
        } catch (e: Exception) {
            Log.e(TAG, "Error parsing widget schedule payload: ${e.message}", e)
            null
        }
    }

    private fun optCleanString(obj: JSONObject, key: String): String? {
        if (obj.isNull(key)) return null
        val value = obj.optString(key, "").trim()
        return value.ifEmpty { null }
    }
}
