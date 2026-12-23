package ca.sunny9781.courtside

import android.app.Activity
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClient.ProductType
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.PurchasesUpdatedListener
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import com.android.billingclient.api.QueryProductDetailsResult
import com.android.billingclient.api.UnfetchedProduct

/**
 * TipoffTV (Google Play) Premium purchases (3.110), with Google Play Billing. Only used while `Premium.enforcing`.
 *
 * Play Console set-up (ids in [Premium]): one subscription `premium` with base plans `monthly` and `yearly` (a free
 * trial, if wanted, is an offer on a base plan: the app uses it when [Premium.USE_TRIAL] is true), and one one-time
 * product `premium_lifetime`. Prices shown come from Play, in the person's own currency.
 *
 * Ownership is checked with Play at every start and return to the app (so a cancelled or refunded purchase stops
 * counting), and kept on the device so the app opens unlocked offline. No server: purchases are checked on the device
 * only (fine at these prices; a server check can come later).
 */
object Billing {
    /** True on TipoffTV: buying is possible here. */
    const val available = true

    var plans by mutableStateOf<List<Premium.Plan>>(emptyList())
        private set
    /** A short message for the panel ("Couldn't reach Google Play", "Purchase pending"…), or null. */
    var message by mutableStateOf<String?>(null)
        private set
    /** 3.161: a plan Play didn't send, and Play's own reason ("Lifetime isn't available…: … (Google Play code 4)"), or null. */
    var missing by mutableStateOf<String?>(null)
    var busy by mutableStateOf(false)
        private set

    private var client: BillingClient? = null
    private var appContext: Context? = null
    private val details = mutableMapOf<String, Pair<ProductDetails, String?>>()  // plan key → product + offer token

    /** 3.152: Play answers on its own threads; everything the screens read is changed on the main one. */
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    /** "Restore purchases" was pressed and is waiting for Play to connect. */
    private var restoreAsked = false

    private val updated = PurchasesUpdatedListener { result, purchases ->
        main.post {
            busy = false
            when (result.responseCode) {
                BillingResponseCode.OK -> handle(purchases.orEmpty(), complete = false)
                BillingResponseCode.USER_CANCELED -> message = null
                BillingResponseCode.ITEM_ALREADY_OWNED -> restore()
                else -> message = "The purchase didn't go through. Please try again."
            }
        }
    }

    /** Connects to Play, loads the prices and checks what this person owns. Safe to call again (on every resume). */
    fun start(context: Context) {
        if (!Premium.enforcing) return
        appContext = context.applicationContext
        Premium.loadSaved(context)
        val c = client ?: BillingClient.newBuilder(context.applicationContext)
            .setListener(updated)
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .enableAutoServiceReconnection()
            .build().also { client = it }
        if (c.isReady) { loadPlans(); restore(); return }
        if (c.connectionState == BillingClient.ConnectionState.CONNECTING) return   // its answer is on the way
        c.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                main.post {
                    val asked = restoreAsked
                    restoreAsked = false
                    if (result.responseCode == BillingResponseCode.OK) {
                        if (message == UNREACHABLE) message = null
                        loadPlans(); restore(asked)
                    } else message = UNREACHABLE
                }
            }
            override fun onBillingServiceDisconnected() {}
        })
    }

    /** Why a product didn't come back, by its id (main thread only). */
    private val reasons = mutableMapOf<String, String>()

    /** How long to wait before each new try after an error. The panel only shows the error once [QUIET_TRIES] have failed. */
    private val retryDelays = longArrayOf(1_000, 4_000, 10_000, 30_000)
    private const val QUIET_TRIES = 3
    /** The one waiting retry, and the newest round of price questions (late answers to an older round's errors are ignored). */
    private var retry: Runnable? = null
    private var round = 0

    /**
     * Notes what Play said about a product that didn't arrive. 3.161: Lifetime was missing on a TV and nothing said why.
     * An error (not "we don't have it") usually passes, so it's asked again first and only shown if it keeps failing:
     * it used to show at once, next to the built-in US prices, and vanish when the retry worked.
     */
    private fun answered(product: String, r: BillingResult, result: QueryProductDetailsResult, got: Boolean, tries: Int, asked: Int) {
        val code = result.unfetchedProductList.firstOrNull { it.productId == product }?.statusCode
        main.post {
            if (!got && asked != round) return@post
            val error = r.responseCode != BillingResponseCode.OK
            if (got || (error && tries < QUIET_TRIES)) reasons.remove(product)
            else reasons[product] = when {
                error -> "Google Play answered with an error (code ${r.responseCode})"
                code == UnfetchedProduct.StatusCode.PRODUCT_NOT_FOUND -> "Google Play can't find it (code $code)"
                code == UnfetchedProduct.StatusCode.NO_ELIGIBLE_OFFER -> "Google Play doesn't offer it to this account or country (code $code)"
                code != null -> "Google Play didn't send it (code $code)"
                else -> "Google Play sent it without a price"
            }
            if (!got && error && tries < retryDelays.size) {
                // Both products are asked together, so when both fail there is still only one retry.
                retry?.let(main::removeCallbacks)
                retry = Runnable { loadPlans(tries + 1) }.also { main.postDelayed(it, retryDelays[tries]) }
            }
            val same = reasons.values.distinct().singleOrNull()
            missing = if (reasons.size == 2 && same != null) "You can't buy Premium right now: $same." else listOf(Premium.SUBSCRIPTION to "Monthly and yearly aren't", Premium.LIFETIME to "Lifetime isn't")
                .mapNotNull { (id, name) -> reasons[id]?.let { "$name available right now: $it." } }.joinToString(" ").ifEmpty { null }
        }
    }

    /** Main thread only. */
    private fun loadPlans(tries: Int = 0) {
        val c = client ?: return
        retry?.let(main::removeCallbacks)
        retry = null
        val asked = ++round
        val subs = QueryProductDetailsParams.newBuilder().setProductList(listOf(
            QueryProductDetailsParams.Product.newBuilder().setProductId(Premium.SUBSCRIPTION).setProductType(ProductType.SUBS).build()
        )).build()
        val once = QueryProductDetailsParams.newBuilder().setProductList(listOf(
            QueryProductDetailsParams.Product.newBuilder().setProductId(Premium.LIFETIME).setProductType(ProductType.INAPP).build()
        )).build()
        c.queryProductDetailsAsync(subs) { r, result ->
            if (r.responseCode == BillingResponseCode.OK) result.productDetailsList.forEach(::addSubscription)
            answered(Premium.SUBSCRIPTION, r, result, synchronized(details) { Premium.PLAN_MONTHLY in details || Premium.PLAN_YEARLY in details }, tries, asked)
            publish()
        }
        c.queryProductDetailsAsync(once) { r, result ->
            if (r.responseCode == BillingResponseCode.OK) result.productDetailsList.forEach { pd ->
                val offer = lifetimeOffer(pd)
                if (offer != null) synchronized(details) { details[Premium.LIFETIME] = pd to (if (pd.oneTimePurchaseOfferDetails != null) null else offer.offerToken) }
            }
            answered(Premium.LIFETIME, r, result, synchronized(details) { Premium.LIFETIME in details }, tries, asked)
            publish()
        }
    }

    /**
     * The price of Lifetime: the single field first, bought without an offer token, which is proven against the real store
     * (Sunny's TV, 3.157). Only when that's empty, Play's list of "purchase options" (3.161), bought with that option's token.
     */
    private fun lifetimeOffer(pd: ProductDetails): ProductDetails.OneTimePurchaseOfferDetails? =
        pd.oneTimePurchaseOfferDetails ?: pd.oneTimePurchaseOfferDetailsList?.minByOrNull { it.priceAmountMicros }

    /** Monthly and yearly: the trial offer when there is one (and [Premium.USE_TRIAL]), else the plain base plan. */
    private fun addSubscription(pd: ProductDetails) {
        for (plan in listOf(Premium.PLAN_MONTHLY, Premium.PLAN_YEARLY)) {
            val offers = pd.subscriptionOfferDetails.orEmpty().filter { it.basePlanId == plan }
            val trial = if (Premium.USE_TRIAL) offers.firstOrNull { o -> o.pricingPhases.pricingPhaseList.any { it.priceAmountMicros == 0L } } else null
            val offer = trial ?: offers.firstOrNull { it.offerId == null } ?: continue
            synchronized(details) { details[plan] = pd to offer.offerToken }
        }
    }

    private fun publish() { main.post(::showPlans) }

    private fun showPlans() {
        val list = synchronized(details) { details.toMap() }
        plans = listOf(Premium.PLAN_MONTHLY, Premium.PLAN_YEARLY, Premium.LIFETIME).mapNotNull { key ->
            val (pd, token) = list[key] ?: return@mapNotNull null
            if (key == Premium.LIFETIME) {
                Premium.Plan(key, "Lifetime", lifetimeOffer(pd)?.formattedPrice, "one time", null)
            } else {
                val offer = pd.subscriptionOfferDetails.orEmpty().firstOrNull { it.offerToken == token } ?: return@mapNotNull null
                val phases = offer.pricingPhases.pricingPhaseList
                val regular = phases.last()
                val free = phases.firstOrNull { it.priceAmountMicros == 0L }
                Premium.Plan(key, if (key == Premium.PLAN_MONTHLY) "Monthly" else "Yearly", regular.formattedPrice,
                    period(regular.billingPeriod), free?.let { "${length(it.billingPeriod)} free" })
            }
        }
    }

    /** "P1M" → "month", "P1Y" → "year" (what the price is per). */
    private fun period(iso: String) = when (iso) {
        "P1W" -> "week"; "P1M" -> "month"; "P3M" -> "3 months"; "P6M" -> "6 months"; "P1Y" -> "year"; else -> length(iso)
    }

    /** "P7D" → "7 days", "P1W" → "1 week", "P1M" → "1 month". */
    private fun length(iso: String): String {
        val m = Regex("P(\\d+)([DWMY])").matchEntire(iso) ?: return iso
        val n = m.groupValues[1].toInt()
        val unit = when (m.groupValues[2]) { "D" -> "day"; "W" -> "week"; "M" -> "month"; else -> "year" }
        return "$n $unit" + if (n == 1) "" else "s"
    }

    /** Opens Google Play's purchase sheet for a plan. */
    fun buy(activity: Activity, plan: Premium.Plan) {
        val c = client ?: return
        val (pd, token) = synchronized(details) { details[plan.key] } ?: run { message = "Not available right now."; return }
        val p = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(pd)
        if (!token.isNullOrEmpty()) p.setOfferToken(token)
        message = null
        busy = true
        val r = c.launchBillingFlow(activity, BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(p.build())).build())
        if (r.responseCode != BillingResponseCode.OK) { busy = false; message = "Couldn't open Google Play's purchase screen." }
    }

    /**
     * Asks Play what this person owns (subscriptions and the lifetime product). `asked` = "Restore purchases" was
     * pressed in the panel, so it always says how it went (3.152; it used to do nothing visible).
     */
    fun restore(asked: Boolean = false) {
        val c = client
        if (c == null || !c.isReady) {
            if (asked) { restoreAsked = true; message = "Checking with Google Play…" }
            appContext?.let(::start)
            return
        }
        if (asked) message = "Checking with Google Play…"
        val found = mutableListOf<Purchase>()
        var left = 2
        var failed = false
        fun done(r: BillingResult, list: List<Purchase>) {
            main.post {
                if (r.responseCode == BillingResponseCode.OK) found += list else failed = true
                left--
                if (left > 0) return@post
                if (!failed) {
                    if (asked) message = null
                    handle(found.toList(), complete = true)
                    if (asked && !Premium.owned && message == null) message = "No purchases found on this Google account."
                } else {
                    // One of the two answers is missing: what did arrive still counts, but nothing is taken away.
                    handle(found.toList(), complete = false)
                    if (asked && !Premium.owned) message = UNREACHABLE
                }
            }
        }
        c.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(ProductType.SUBS).build(), ::done)
        c.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(ProductType.INAPP).build(), ::done)
    }

    /**
     * Purchases from Play. `complete` = the full list of what's owned (from [restore]), so nothing in it means
     * nothing is owned; otherwise (a new purchase) it only ever adds.
     */
    private fun handle(purchases: List<Purchase>, complete: Boolean) {
        val ours = purchases.filter { p -> p.products.any { it == Premium.SUBSCRIPTION || it == Premium.LIFETIME } }
        val bought = ours.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        // Play refunds purchases that aren't acknowledged within 3 days.
        bought.filter { !it.isAcknowledged }.forEach { acknowledge(it.purchaseToken) }
        if (ours.any { it.purchaseState == Purchase.PurchaseState.PENDING } && bought.isEmpty())
            message = "Your purchase is pending. Premium turns on once Google Play confirms it."
        val owns = bought.isNotEmpty()
        if (complete || owns) {
            Premium.owned = owns
            appContext?.getSharedPreferences("courtside", Context.MODE_PRIVATE)?.edit()?.putBoolean("premiumOwned", owns)?.apply()
            if (owns) message = null
        }
    }

    /** 3.152: tried again after 5 s and 30 s if Play doesn't answer (and at every return to the app, from [restore]). */
    private fun acknowledge(token: String, tries: Int = 0) {
        client?.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()) { r ->
            if (r.responseCode != BillingResponseCode.OK && tries < 2)
                main.postDelayed({ acknowledge(token, tries + 1) }, if (tries == 0) 5_000L else 30_000L)
        }
    }

    private const val UNREACHABLE = "Couldn't reach Google Play. Check the connection and try again."

    /** Google Play's own page to manage or cancel the subscription. */
    fun manageUrl(packageName: String): String =
        "https://play.google.com/store/account/subscriptions?sku=${Premium.SUBSCRIPTION}&package=$packageName"
}
