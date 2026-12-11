package com.fallahibagaskara.museswitcher

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.webkit.CookieManager
import android.webkit.RenderProcessGoneDetail
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.CookieManagerCompat
import androidx.webkit.Profile
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import org.json.JSONObject
import kotlin.coroutines.resume
import kotlin.math.roundToInt

/**
 * Per-account isolation on Android: the AndroidX WebKit Multi-Profile API.
 * One profile named by the account UUID per account, set on the WebView
 * before anything else happens to it; one WebView instance belongs to one
 * account for its whole life and is never recycled across accounts. The
 * default profile and CookieManager.getInstance() are never used for
 * accounts, and there is deliberately no cookie-swapping fallback — if
 * MULTI_PROFILE is missing the app shows a blocking screen instead
 * (MainActivity), because a silent fallback would mix logins.
 */
class WebViewManager(
    private val context: Context,
    private val store: AppStore,
    val scripts: Scripts,
    private val scope: CoroutineScope
) {
    companion object {
        const val MUSE_URL = "https://muse.ai"
        // Same desktop UA as iOS, so muse.ai serves the real desktop UI.
        // User-Agent Client Hints metadata (WebSettingsCompat
        // .setUserAgentMetadata) is deliberately NOT set: its builder
        // surface could not be verified signature-exact for this build,
        // and a mismatched UA-CH set is worse than Chromium's default.
        const val DESKTOP_UA =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"
        /** Live manual-switch WebViews kept at most; group waves are protected. */
        const val MAX_CACHED = 4
        /**
         * URLs queried for cookie export. getCookieInfo answers per URL, so
         * this is every muse.ai host/path the Mac/iOS code knows: home,
         * the API base and logout, settings, spaces, and the thread URL
         * patterns from the site adapter (/c/ /chat/ /thread/ /s/).
         * Mirror-derived host/path URLs are added at export time.
         */
        val COOKIE_EXPORT_URLS = listOf(
            "https://muse.ai/",
            "https://muse.ai/api/",
            "https://muse.ai/api/logout",
            "https://muse.ai/settings",
            "https://muse.ai/spaces",
            "https://muse.ai/c/",
            "https://muse.ai/chat/",
            "https://muse.ai/thread/",
            "https://muse.ai/s/"
        )
    }

    lateinit var quota: QuotaService
    /** Set by MainActivity so muse.ai file uploads can open a picker. */
    var fileChooserHandler: ((ValueCallback<Array<Uri>>, WebChromeClient.FileChooserParams) -> Boolean)? = null
    /** Accounts whose WebView must not be evicted (on screen / in a group wave). */
    var protectedIds: () -> Set<String> = { emptySet() }
    var onRendererGone: ((String) -> Unit)? = null

    private val webViews = mutableMapOf<String, WebView>()
    private val lastUsed = mutableMapOf<String, Long>()
    private val ready = mutableSetOf<String>()

    fun profile(accountId: String): Profile =
        ProfileStore.getInstance().getOrCreateProfile(accountId)

    fun existing(accountId: String): WebView? = webViews[accountId]
    fun liveIds(): List<String> = webViews.keys.toList()

    @SuppressLint("SetJavaScriptEnabled")
    fun webView(account: MuseAccount): WebView {
        webViews[account.id]?.let {
            lastUsed[account.id] = System.currentTimeMillis()
            return it
        }
        val profile = profile(account.id)
        val view = WebView(context)
        // Before settings, clients, scripts or any load: bind the profile.
        WebViewCompat.setProfile(view, account.id)
        val s = view.settings
        s.javaScriptEnabled = true
        s.domStorageEnabled = true
        s.userAgentString = DESKTOP_UA
        s.useWideViewPort = true
        s.loadWithOverviewMode = true
        s.builtInZoomControls = true
        s.displayZoomControls = false
        s.mediaPlaybackRequiresUserGesture = false
        s.setSupportMultipleWindows(false)
        s.javaScriptCanOpenWindowsAutomatically = false
        profile.cookieManager.setAcceptCookie(true)
        profile.cookieManager.setAcceptThirdPartyCookies(view, true)
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
            // Quota runtime at document start, like the WKUserScript on iOS.
            // The script itself also refuses non-muse.ai / non-https pages.
            WebViewCompat.addDocumentStartJavaScript(
                view, scripts.quota,
                setOf("https://muse.ai", "https://*.muse.ai")
            )
        }
        view.webViewClient = Client(account.id)
        view.webChromeClient = object : WebChromeClient() {
            override fun onShowFileChooser(
                webView: WebView?,
                filePathCallback: ValueCallback<Array<Uri>>?,
                fileChooserParams: FileChooserParams?
            ): Boolean {
                val handler = fileChooserHandler
                return if (handler != null && filePathCallback != null && fileChooserParams != null) {
                    handler(filePathCallback, fileChooserParams)
                } else false
            }
        }
        webViews[account.id] = view
        lastUsed[account.id] = System.currentTimeMillis()
        evictIfNeeded(keep = account.id)
        scope.launch {
            // Seed only cookies MISSING from the profile (a live, possibly
            // rotated session is never overwritten by the mirror), then load.
            val live = readProfileCookies(account.id, includeMirrorUrls = true)
                .map { CookieLogic.cookieKey(it) }.toSet()
            val missing = account.cookies.filter {
                !CookieLogic.isExpired(it) && CookieLogic.cookieKey(it) !in live
            }
            if (missing.isNotEmpty()) importCookies(account.id, missing)
            if (webViews[account.id] === view) {
                ready.add(account.id)
                if (view.url == null) view.loadUrl(MUSE_URL)
            }
        }
        return view
    }

    private fun evictIfNeeded(keep: String) {
        val protectedSet = protectedIds() + keep
        while (webViews.size > MAX_CACHED) {
            val victim = webViews.keys.filter { it !in protectedSet }
                .minByOrNull { lastUsed[it] ?: 0L } ?: return
            discard(victim)
        }
    }

    /** Drops the WebView from memory; the profile (the login) is untouched. */
    fun discard(accountId: String) {
        val view = webViews.remove(accountId) ?: return
        ready.remove(accountId)
        lastUsed.remove(accountId)
        try {
            view.stopLoading()
            (view.parent as? android.view.ViewGroup)?.removeView(view)
            view.destroy()
        } catch (e: Exception) { /* already gone */ }
    }

    /**
     * Account deletion, step one (this process): destroy the WebView, wipe
     * cookies and web storage now, and record the UUID for
     * ProfileStore.deleteProfile at next startup — deleteProfile is only
     * clean when the profile has not been touched this process. UUIDs are
     * never reused, so nothing can inherit the remains.
     */
    fun purgeAccount(accountId: String) {
        discard(accountId)
        try {
            val p = ProfileStore.getInstance().getProfile(accountId)
            p?.cookieManager?.removeAllCookies(null)
            p?.cookieManager?.flush()
            p?.webStorage?.deleteAllData()
        } catch (e: Exception) { /* recorded below either way */ }
        store.addPendingProfileDeletions(listOf(accountId))
    }

    // ---- Cookies in / out of a profile ----

    data class ImportReport(val accepted: Int, val rejected: List<String>, val expired: List<String>) {
        fun summary(): String {
            val bits = mutableListOf("$accepted cookies accepted")
            if (expired.isNotEmpty()) bits.add("${expired.size} already expired (${expired.joinToString(", ")})")
            if (rejected.isNotEmpty()) bits.add("${rejected.size} rejected by WebView (${rejected.joinToString(", ")})")
            return bits.joinToString("; ") + "."
        }
    }

    suspend fun importCookies(accountId: String, cookies: List<StoredCookie>): ImportReport {
        val cm: CookieManager = profile(accountId).cookieManager
        var accepted = 0
        val rejected = mutableListOf<String>()
        val expired = mutableListOf<String>()
        for (c in cookies) {
            // Chromium ignores expired cookies silently; report them ourselves.
            if (CookieLogic.isExpired(c)) { expired.add(c.name); continue }
            val (url, header) = CookieLogic.setCookiePair(c)
            val ok = suspendCancellableCoroutine<Boolean> { cont ->
                try {
                    cm.setCookie(url, header) { value -> if (cont.isActive) cont.resume(value == true) }
                } catch (e: Exception) {
                    if (cont.isActive) cont.resume(false)
                }
            }
            if (ok) accepted++ else rejected.add(c.name)
        }
        cm.flush()
        return ImportReport(accepted, rejected, expired)
    }

    /**
     * Live cookies out of the profile via getCookieInfo over the known
     * muse.ai URLs (plus any host/path the mirror knows), deduplicated by
     * (name, domain, path). Empty when GET_COOKIE_INFO is unsupported —
     * callers then fall back to the mirror and say so.
     */
    fun readProfileCookies(accountId: String, includeMirrorUrls: Boolean = false): List<StoredCookie> {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO)) return emptyList()
        val cm = profile(accountId).cookieManager
        val urls = COOKIE_EXPORT_URLS.toMutableList()
        if (includeMirrorUrls) {
            store.account(accountId)?.cookies?.forEach { c ->
                val host = c.domain.trimStart('.')
                if (host.isNotEmpty()) urls.add("https://$host${c.path.ifEmpty { "/" }}")
            }
        }
        val byKey = linkedMapOf<String, StoredCookie>()
        for (url in urls.distinct()) {
            val host = Uri.parse(url).host ?: "muse.ai"
            val infos = try {
                CookieManagerCompat.getCookieInfo(cm, url)
            } catch (e: Exception) { emptyList() }
            for (info in infos) {
                val c = CookieLogic.parseSetCookie(info, host) ?: continue
                byKey.putIfAbsent(CookieLogic.cookieKey(c), c)
            }
        }
        return byKey.values.toList()
    }

    /** Refreshes the guarded mirror from the profile; true when live data was read. */
    fun syncMirror(accountId: String): Boolean {
        val live = readProfileCookies(accountId, includeMirrorUrls = true)
        if (live.isEmpty()) return false
        store.updateCookieMirror(accountId, live)
        return true
    }

    private inner class Client(private val accountId: String) : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
            val url = request?.url ?: return false
            val host = url.host ?: ""
            if (url.scheme == "about" || host == "muse.ai" || host.endsWith(".muse.ai")) return false
            if (url.scheme == "http" || url.scheme == "https") {
                // Outside muse.ai goes to the real browser, like iOS -> Safari.
                try {
                    context.startActivity(Intent(Intent.ACTION_VIEW, url)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                } catch (e: Exception) { /* no browser */ }
                return true
            }
            return false
        }

        override fun onPageFinished(view: WebView?, url: String?) {
            if (view == null || webViews[accountId] !== view) return
            if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
                // Old WebView without document-start scripts: inject late.
                // The quota runtime's fetch hook may miss early traffic, so
                // quota can stay blank there — degraded, never invented.
                view.evaluateJavascript(scripts.quota, null)
            }
            scope.launch {
                delay(2000)
                if (webViews[accountId] === view && accountId in ready) syncMirror(accountId)
            }
            quota.refresh(accountId, view)
            scope.launch {
                delay(6000)
                if (webViews[accountId] === view) quota.refresh(accountId, view)
            }
        }

        override fun onRenderProcessGone(view: WebView?, detail: RenderProcessGoneDetail?): Boolean {
            // A dead renderer must not take the app down with it. The
            // WebView is unusable afterwards, so drop it; reopening the
            // account builds a fresh one on the same profile.
            if (view != null && webViews[accountId] === view) {
                webViews.remove(accountId); ready.remove(accountId)
                try {
                    (view.parent as? android.view.ViewGroup)?.removeView(view)
                    view.destroy()
                } catch (e: Exception) { }
                onRendererGone?.invoke(accountId)
            }
            return true
        }
    }
}

/**
 * Quota reads, ported from iOS QuotaService: trigger the in-page backend
 * fetch, wait for the in-flight flag, read the detail back. Failure leaves
 * the previous snapshot untouched; nothing is invented. 30 s auto throttle,
 * manual refresh forces, deleted accounts are tombstoned for the session.
 */
class QuotaService(
    private val store: AppStore,
    private val scope: CoroutineScope,
    private val onUpdate: () -> Unit
) {
    private val refreshing = mutableSetOf<String>()
    private val lastSuccessfulReadAt = mutableMapOf<String, Long>()
    private val forgotten = mutableSetOf<String>()

    fun isRefreshing(id: String) = id in refreshing

    fun refresh(accountId: String, webView: WebView, force: Boolean = false) {
        if (accountId in forgotten || accountId in refreshing) return
        if (!force && store.quota[accountId] != null) {
            val last = lastSuccessfulReadAt[accountId] ?: 0L
            if (System.currentTimeMillis() - last < 30_000) return
        }
        refreshing.add(accountId)
        scope.launch {
            try { perform(accountId, webView) } finally {
                refreshing.remove(accountId); onUpdate()
            }
        }
    }

    fun forget(ids: Set<String>) {
        if (ids.isEmpty()) return
        forgotten.addAll(ids)
        ids.forEach { store.quota.remove(it); lastSuccessfulReadAt.remove(it) }
        refreshing.removeAll(ids)
        store.saveQuota()
    }

    private suspend fun perform(accountId: String, webView: WebView) {
        webView.evalJs(
            """
            (() => {
              try {
                if (typeof window.__museVerifySession === 'function') window.__museVerifySession(true);
                if (typeof window.__museRefreshBackendQuota === 'function') window.__museRefreshBackendQuota(true);
              } catch (_) {}
            })();
            """.trimIndent()
        )
        for (i in 0 until 8) {
            delay(720)
            if (!JsResult.asBoolean(webView.evalJs("Boolean(window.__museQuotaInflight)"))) break
        }
        val result = webView.evalJson(READ_DETAIL_JS) ?: return
        if (accountId in forgotten) return
        val detail = result.optJSONObject("detail") ?: return
        val snapshot = snapshotFrom(detail, result.optDouble("at", 0.0)) ?: return
        lastSuccessfulReadAt[accountId] = System.currentTimeMillis()
        val existing = store.quota[accountId]
        if (existing != null && existing.checkedAt > snapshot.checkedAt) return
        store.quota[accountId] = snapshot
        store.saveQuota()
    }

    private fun snapshotFrom(d: JSONObject, at: Double): QuotaSnapshot? {
        fun text(k: String): String? = d.optString(k).trim().ifEmpty { null }
        fun percent(k: String): Int? {
            if (!d.has(k) || d.isNull(k)) return null
            val v = d.opt(k)
            val n = when (v) {
                is Number -> v.toDouble()
                is String -> v.trim().trim('%').toDoubleOrNull()
                else -> null
            } ?: return null
            return if (n.isFinite()) n.roundToInt().coerceIn(0, 100) else null
        }
        val planLabel = text("planLabel") ?: return null
        val now = System.currentTimeMillis()
        var checkedAt = now
        if (at > 0) {
            checkedAt = at.toLong()
            if (checkedAt > now + 60_000) checkedAt = now
        }
        return QuotaSnapshot(
            planLabel = planLabel,
            planValue = text("planValue") ?: planLabel,
            planSubtext = text("planSubtext"),
            planUsedPercent = percent("planUsedPercent"),
            extraLabel = text("extraLabel"),
            extraValue = text("extraValue"),
            extraSubtext = text("extraSubtext"),
            extraUsedPercent = percent("extraUsedPercent"),
            checkedAt = checkedAt
        )
    }

    companion object {
        private val READ_DETAIL_JS = """
            (() => {
              try {
                let detail = window.__museQuotaDetail || null;
                let at = (typeof window.__museQuotaDetailAt === 'number') ? window.__museQuotaDetailAt : null;
                if (!detail) {
                  const c = localStorage.getItem('__muse_cached_quota_detail_v2__');
                  const ca = Number(localStorage.getItem('__muse_cached_quota_detail_v2_at__'));
                  if (c && ca > 0) { detail = JSON.parse(c); at = ca; }
                }
                if (!detail) return null;
                return JSON.stringify({ detail: detail, at: at || Date.now() });
              } catch (_) { return null; }
            })();
        """.trimIndent()
    }
}
