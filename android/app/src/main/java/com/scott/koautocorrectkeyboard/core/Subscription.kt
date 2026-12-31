package com.scott.koautocorrectkeyboard.core

import kotlin.math.ceil

enum class ManagedSubscriptionPlan(val rawValue: String) {
    MONTHLY("monthly"),
    YEARLY("yearly");

    val productID: String
        get() = when (this) {
            MONTHLY -> monthlyProductID
            YEARLY -> yearlyProductID
        }

    val usdPriceText: String
        get() = when (this) {
            MONTHLY -> "$1.99"
            YEARLY -> "$14.99"
        }

    val krwPriceText: String
        get() = when (this) {
            MONTHLY -> "₩2,900"
            YEARLY -> "₩22,000"
        }

    val periodText: String
        get() = when (this) {
            MONTHLY -> "월"
            YEARLY -> "년"
        }

    val displayPrice: String
        get() = "$usdPriceText / $krwPriceText"

    companion object {
        const val trialDays = 7
        const val trialDailyLimit = 50
        const val trialMonthlyLimit = 350
        const val proDailyLimit = 150
        const val proMonthlyLimit = 3000

        const val monthlyProductID = "com.ubion.haily.pro.monthly"
        const val yearlyProductID = "com.ubion.haily.pro.yearly"

        val pricingSummary: String
            get() = "월 $1.99 (₩2,900) · 연 $14.99 (₩22,000) · 7일 무료체험 · 일 150회 / 월 3,000회"

        fun planForProductID(productID: String): ManagedSubscriptionPlan? = when (productID) {
            monthlyProductID -> MONTHLY
            yearlyProductID -> YEARLY
            else -> null
        }
    }
}

enum class ManagedSubscriptionStatus(val badgeText: String) {
    NONE("미구독"),
    TRIAL("7일 무료체험"),
    PRO("Pro 구독 중"),
    EXPIRED("만료됨")
}

data class ManagedUsageSnapshot(
    val plan: String,
    val expiresAtMillis: Long? = null,
    val dailyUsed: Int = 0,
    val dailyLimit: Int = 0,
    val monthlyUsed: Int = 0,
    val monthlyLimit: Int = 0
) {
    fun status(now: Long = System.currentTimeMillis()): ManagedSubscriptionStatus {
        val normalized = plan.trim().lowercase()
        if (expiresAtMillis != null && expiresAtMillis <= now) {
            return ManagedSubscriptionStatus.EXPIRED
        }
        return when (normalized) {
            "trial" -> ManagedSubscriptionStatus.TRIAL
            "pro" -> ManagedSubscriptionStatus.PRO
            "expired" -> ManagedSubscriptionStatus.EXPIRED
            else -> ManagedSubscriptionStatus.NONE
        }
    }

    fun daysRemaining(now: Long = System.currentTimeMillis()): Int? {
        val expires = expiresAtMillis ?: return null
        val remaining = expires - now
        if (remaining <= 0) return 0
        return maxOf(1, ceil(remaining / 86_400_000.0).toInt())
    }

    fun summaryText(now: Long = System.currentTimeMillis()): String {
        return when (status(now)) {
            ManagedSubscriptionStatus.NONE -> "미구독"
            ManagedSubscriptionStatus.EXPIRED -> "만료됨"
            ManagedSubscriptionStatus.TRIAL -> {
                val days = daysRemaining(now) ?: ManagedSubscriptionPlan.trialDays
                "7일 무료체험 D-$days · $dailyUsed/$dailyLimit"
            }
            ManagedSubscriptionStatus.PRO ->
                "Pro 구독 중 · $dailyUsed/$dailyLimit · 월 $monthlyUsed/$monthlyLimit"
        }
    }

    fun compactKeyboardStatus(now: Long = System.currentTimeMillis()): String {
        return when (status(now)) {
            ManagedSubscriptionStatus.TRIAL -> {
                val days = daysRemaining(now) ?: ManagedSubscriptionPlan.trialDays
                "간편구독 · 체험 D-$days · $dailyUsed/$dailyLimit"
            }
            ManagedSubscriptionStatus.PRO ->
                "간편구독 · Pro · $dailyUsed/$dailyLimit"
            ManagedSubscriptionStatus.EXPIRED ->
                "간편구독 · 만료됨"
            ManagedSubscriptionStatus.NONE ->
                "간편구독 · 준비 중"
        }
    }
}

interface ManagedSubscriptionStorage {
    val proxyBaseUrl: String
    fun getProxyToken(): String?
    fun saveProxyToken(rawToken: String)
    fun managedDeviceId(): String
    fun loadManagedUsageSnapshot(): ManagedUsageSnapshot?
    fun saveManagedUsageSnapshot(snapshot: ManagedUsageSnapshot)
    fun clearManagedUsageSnapshot()
}
