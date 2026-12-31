package com.scott.koautocorrectkeyboard

import com.scott.koautocorrectkeyboard.core.ManagedProxySentenceCorrector
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionClient
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionException
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionPlan
import com.scott.koautocorrectkeyboard.core.ManagedSubscriptionStatus
import com.scott.koautocorrectkeyboard.core.ManagedUsageSnapshot
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.time.Instant
import java.util.UUID

class SubscriptionTest {
    private val trialAuthJson = JSONObject().apply {
        put("token", "trial.jwt.token")
        put("plan", "trial")
        put("expiresAt", "2027-01-03T00:00:00Z")
        put("limits", JSONObject().put("daily", 50).put("monthly", 350))
    }.toString()

    private val trialUsageJson = JSONObject().apply {
        put("plan", "trial")
        put("expiresAt", "2027-01-03T00:00:00Z")
        put("dailyUsed", 0)
        put("dailyLimit", 50)
        put("monthlyUsed", 0)
        put("monthlyLimit", 350)
        put("daily", JSONObject().put("used", 0).put("limit", 50))
        put("monthly", JSONObject().put("used", 0).put("limit", 350))
    }.toString()

    @Test
    fun testPlanPricingAndProductIDs() {
        assertEquals(7, ManagedSubscriptionPlan.trialDays)
        assertEquals(50, ManagedSubscriptionPlan.trialDailyLimit)
        assertEquals(350, ManagedSubscriptionPlan.trialMonthlyLimit)
        assertEquals(150, ManagedSubscriptionPlan.proDailyLimit)
        assertEquals(3000, ManagedSubscriptionPlan.proMonthlyLimit)
        assertEquals("com.ubion.haily.pro.monthly", ManagedSubscriptionPlan.MONTHLY.productID)
        assertEquals("com.ubion.haily.pro.yearly", ManagedSubscriptionPlan.YEARLY.productID)
        assertEquals("$1.99", ManagedSubscriptionPlan.MONTHLY.usdPriceText)
        assertEquals("₩2,900", ManagedSubscriptionPlan.MONTHLY.krwPriceText)
        assertEquals("$14.99", ManagedSubscriptionPlan.YEARLY.usdPriceText)
        assertEquals("₩22,000", ManagedSubscriptionPlan.YEARLY.krwPriceText)
        assertEquals("$1.99 / ₩2,900", ManagedSubscriptionPlan.MONTHLY.displayPrice)
        assertEquals("월", ManagedSubscriptionPlan.MONTHLY.periodText)
        assertEquals("년", ManagedSubscriptionPlan.YEARLY.periodText)
        assertEquals(
            "월 $1.99 (₩2,900) · 연 $14.99 (₩22,000) · 7일 무료체험 · 일 150회 / 월 3,000회",
            ManagedSubscriptionPlan.pricingSummary
        )
        assertEquals(
            ManagedSubscriptionPlan.MONTHLY,
            ManagedSubscriptionPlan.planForProductID("com.ubion.haily.pro.monthly")
        )
        assertEquals(
            ManagedSubscriptionPlan.YEARLY,
            ManagedSubscriptionPlan.planForProductID("com.ubion.haily.pro.yearly")
        )
        assertNull(ManagedSubscriptionPlan.planForProductID("unknown"))
        assertEquals(
            "https://ko-autocorrect-proxy.scottnaddle.workers.dev",
            ManagedProxySentenceCorrector.defaultBaseUrl
        )
    }

    @Test
    fun testUsageSnapshotSummaryAndDaysRemaining() {
        val now = 1_800_000_000_000L
        val trial = ManagedUsageSnapshot(
            plan = "trial",
            expiresAtMillis = now + (6.2 * 86_400_000.0).toLong(),
            dailyUsed = 12,
            dailyLimit = 50,
            monthlyUsed = 12,
            monthlyLimit = 350
        )
        assertEquals(ManagedSubscriptionStatus.TRIAL, trial.status(now))
        assertEquals(7, trial.daysRemaining(now))
        assertTrue(trial.summaryText(now).contains("무료체험"))
        assertEquals("간편구독 · 체험 D-7 · 12/50", trial.compactKeyboardStatus(now))

        val pro = ManagedUsageSnapshot(
            plan = "pro",
            expiresAtMillis = now + 10 * 86_400_000L,
            dailyUsed = 12,
            dailyLimit = 150,
            monthlyUsed = 40,
            monthlyLimit = 3000
        )
        assertEquals(ManagedSubscriptionStatus.PRO, pro.status(now))
        assertEquals("간편구독 · Pro · 12/150", pro.compactKeyboardStatus(now))

        val expired = ManagedUsageSnapshot(
            plan = "trial",
            expiresAtMillis = now - 1_000L,
            dailyUsed = 1,
            dailyLimit = 50
        )
        assertEquals(ManagedSubscriptionStatus.EXPIRED, expired.status(now))
        assertEquals(0, expired.daysRemaining(now))
        assertEquals("간편구독 · 만료됨", expired.compactKeyboardStatus(now))

        assertEquals("미구독", ManagedSubscriptionStatus.NONE.badgeText)
        assertEquals("7일 무료체험", ManagedSubscriptionStatus.TRIAL.badgeText)
        assertEquals("Pro 구독 중", ManagedSubscriptionStatus.PRO.badgeText)
        assertEquals("만료됨", ManagedSubscriptionStatus.EXPIRED.badgeText)
    }

    @Test
    fun testDeviceIdIsStableAndSnapshotPersists() {
        val storage = FakeManagedSubscriptionStorage()
        val first = storage.managedDeviceId()
        val second = storage.managedDeviceId()
        assertEquals(first, second)
        assertNotNull(UUID.fromString(first))

        val snapshot = ManagedUsageSnapshot(
            plan = "trial",
            expiresAtMillis = 1_800_000_086_400_000L,
            dailyUsed = 3,
            dailyLimit = 50,
            monthlyUsed = 3,
            monthlyLimit = 350
        )
        storage.saveManagedUsageSnapshot(snapshot)
        assertEquals(3, storage.loadManagedUsageSnapshot()?.dailyUsed)
        storage.clearManagedUsageSnapshot()
        assertNull(storage.loadManagedUsageSnapshot())
    }

    @Test
    fun testStartFreeTrialStoresTokenAndUsage() = runBlocking {
        val storage = FakeManagedSubscriptionStorage("https://proxy.example.com")
        val transport = FakeHttpTransport(
            listOf(
                com.scott.koautocorrectkeyboard.core.HttpResponse(200, trialAuthJson),
                com.scott.koautocorrectkeyboard.core.HttpResponse(200, trialUsageJson)
            )
        )
        val client = ManagedSubscriptionClient(storage, transport)

        val snapshot = client.startFreeTrial()
        assertEquals("trial.jwt.token", storage.token)
        assertEquals("trial", snapshot.plan)
        assertEquals(50, snapshot.dailyLimit)
        assertEquals(350, storage.loadManagedUsageSnapshot()?.monthlyLimit)

        assertEquals(2, transport.requests.size)
        val trialRequest = transport.requests[0]
        assertEquals("POST", trialRequest.method)
        assertTrue(trialRequest.url.endsWith("/v1/auth/trial"))
        assertNull(trialRequest.headers["Authorization"])
        val body = JSONObject(trialRequest.body!!)
        assertEquals(storage.managedDeviceId(), body.getString("deviceId"))

        val usageRequest = transport.requests[1]
        assertEquals("GET", usageRequest.method)
        assertTrue(usageRequest.url.endsWith("/v1/usage"))
        assertEquals("Bearer trial.jwt.token", usageRequest.headers["Authorization"])
    }

    @Test
    fun testUsageRefreshUsesManagedProxySlot() = runBlocking {
        val storage = FakeManagedSubscriptionStorage("https://proxy.example.com")
        storage.token = "existing.jwt"
        val usageJson = JSONObject().apply {
            put("plan", "pro")
            put("expiresAt", "2027-01-01T00:00:00Z")
            put("daily", JSONObject().put("used", 12).put("limit", 150))
            put("monthly", JSONObject().put("used", 40).put("limit", 3000))
        }.toString()
        val transport = FakeHttpTransport(
            listOf(com.scott.koautocorrectkeyboard.core.HttpResponse(200, usageJson))
        )
        val client = ManagedSubscriptionClient(storage, transport)

        val snapshot = client.refreshUsage()
        assertEquals("pro", snapshot.plan)
        assertEquals(12, snapshot.dailyUsed)
        assertEquals(150, snapshot.dailyLimit)
        assertEquals(40, snapshot.monthlyUsed)
        assertEquals(3000, snapshot.monthlyLimit)
        assertEquals("existing.jwt", storage.token)
        assertEquals(
            "Bearer existing.jwt",
            transport.lastRequest?.headers?.get("Authorization")
        )
        assertEquals(snapshot, storage.loadManagedUsageSnapshot())
    }

    @Test
    fun testNotFoundTrialEndpointSurfacesKoreanMessage() = runBlocking {
        val storage = FakeManagedSubscriptionStorage("https://proxy.example.com")
        val transport = FakeHttpTransport(
            listOf(
                com.scott.koautocorrectkeyboard.core.HttpResponse(
                    404,
                    JSONObject().put("error", "Not found").toString()
                )
            )
        )
        val client = ManagedSubscriptionClient(storage, transport)
        try {
            client.startFreeTrial()
            fail("Expected error")
        } catch (error: ManagedSubscriptionException) {
            assertEquals(
                ManagedProxySentenceCorrector.SERVER_NOT_READY_MESSAGE,
                error.message
            )
        }
    }

    @Test
    fun testTrialHttpErrorSurfacesKoreanMessage() = runBlocking {
        val storage = FakeManagedSubscriptionStorage("https://proxy.example.com")
        val transport = FakeHttpTransport(
            listOf(
                com.scott.koautocorrectkeyboard.core.HttpResponse(
                    409,
                    JSONObject()
                        .put("error", "이 기기의 7일 무료체험이 이미 종료되었습니다. 간편구독을 시작해 주세요.")
                        .toString()
                )
            )
        )
        val client = ManagedSubscriptionClient(storage, transport)
        try {
            client.startFreeTrial()
            fail("Expected error")
        } catch (error: ManagedSubscriptionException) {
            val message = error.message ?: ""
            assertTrue(message.contains("HTTP 409"))
            assertTrue(!message.contains("이 기기의 7일 무료체험"))
        }
    }

    @Test
    fun testIsoDatesWithAndWithoutFractionalSeconds() = runBlocking {
        val cases = listOf(
            "2027-01-03T00:00:00Z",
            "2027-01-03T00:00:00.123Z"
        )
        for (raw in cases) {
            val storage = FakeManagedSubscriptionStorage("https://proxy.example.com")
            storage.token = "token"
            val body = JSONObject().apply {
                put("plan", "trial")
                put("expiresAt", raw)
                put("daily", JSONObject().put("used", 1).put("limit", 50))
                put("monthly", JSONObject().put("used", 1).put("limit", 350))
            }.toString()
            val transport = FakeHttpTransport(
                listOf(com.scott.koautocorrectkeyboard.core.HttpResponse(200, body))
            )
            val snapshot = ManagedSubscriptionClient(storage, transport).refreshUsage()
            assertEquals(Instant.parse(raw).toEpochMilli(), snapshot.expiresAtMillis)
        }
    }

    @Test
    fun testNumericEpochSecondsAndMillis() = runBlocking {
        val cases = listOf(
            1_800_000_000L to 1_800_000_000_000L,
            1_800_000_000_123L to 1_800_000_000_123L
        )
        for ((raw, expected) in cases) {
            val storage = FakeManagedSubscriptionStorage("https://proxy.example.com")
            storage.token = "token"
            val body = JSONObject().apply {
                put("plan", "pro")
                put("expiresAt", raw)
                put("daily", JSONObject().put("used", 1).put("limit", 150))
                put("monthly", JSONObject().put("used", 1).put("limit", 3000))
            }.toString()
            val transport = FakeHttpTransport(
                listOf(com.scott.koautocorrectkeyboard.core.HttpResponse(200, body))
            )
            val snapshot = ManagedSubscriptionClient(storage, transport).refreshUsage()
            assertEquals(expected, snapshot.expiresAtMillis)
        }
    }

    @Test
    fun testNetworkFailuresAreMappedWithCorrectionErrors() = runBlocking {
        val cases = listOf<Pair<Exception, String>>(
            java.net.SocketTimeoutException("slow") to
                com.scott.koautocorrectkeyboard.core.CorrectionErrors.TIMEOUT_MESSAGE,
            java.net.UnknownHostException("example.invalid") to
                com.scott.koautocorrectkeyboard.core.CorrectionErrors.NO_INTERNET_MESSAGE,
            javax.net.ssl.SSLHandshakeException("handshake") to
                com.scott.koautocorrectkeyboard.core.CorrectionErrors.TLS_MESSAGE,
            java.io.IOException("boom") to "네트워크 오류 (IOException)"
        )
        for ((failure, expected) in cases) {
            val storage = FakeManagedSubscriptionStorage("https://proxy.example.com")
            val transport = FakeHttpTransport()
            transport.error = failure
            val client = ManagedSubscriptionClient(storage, transport)
            try {
                client.startFreeTrial()
                fail("Expected network error")
            } catch (error: ManagedSubscriptionException) {
                assertTrue(error is ManagedSubscriptionException.Network)
                assertEquals(expected, error.message)
            }
        }
    }
}
