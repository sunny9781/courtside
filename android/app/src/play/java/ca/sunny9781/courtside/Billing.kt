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
    var busy by mutableStateOf(false)
        private set

    private var client: BillingClient? = null
    private var appContext: Context? = null
    private val details = mutableMapOf<String, Pair<ProductDetails, String?>>()  // plan key → product + offer token

    private val updated = PurchasesUpdatedListener { result, purchases ->
        busy = false
        when (result.responseCode) {
            BillingResponseCode.OK -> handle(purchases.orEmpty(), complete = false)
            BillingResponseCode.USER_CANCELED -> message = null
            BillingResponseCode.ITEM_ALREADY_OWNED -> restore()
            else -> message = "The purchase didn't go through. Please try again."
        }
    }

    /** Connects to Play, loads the prices and checks what this person owns. Safe to call again (on every resume). */
    fun start(context: Context) {
        if (!Premium.enforcing) return
        appContext = context.applicationContext
        val prefs = context.getSharedPreferences("courtside", Context.MODE_PRIVATE)
        if (client == null) Premium.owned = prefs.getBoolean("premiumOwned", false)
        val c = client ?: BillingClient.newBuilder(context.applicationContext)
            .setListener(updated)
            .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
            .enableAutoServiceReconnection()
            .build().also { client = it }
        if (c.isReady) { loadPlans(); restore(); return }
        c.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                if (result.responseCode == BillingResponseCode.OK) { loadPlans(); restore() }
                else message = "Couldn't reach Google Play."
            }
            override fun onBillingServiceDisconnected() {}
        })
    }

    private fun loadPlans() {
        val c = client ?: return
        val subs = QueryProductDetailsParams.newBuilder().setProductList(listOf(
            QueryProductDetailsParams.Product.newBuilder().setProductId(Premium.SUBSCRIPTION).setProductType(ProductType.SUBS).build()
        )).build()
        val once = QueryProductDetailsParams.newBuilder().setProductList(listOf(
            QueryProductDetailsParams.Product.newBuilder().setProductId(Premium.LIFETIME).setProductType(ProductType.INAPP).build()
        )).build()
        c.queryProductDetailsAsync(subs) { r, result ->
            if (r.responseCode == BillingResponseCode.OK) result.productDetailsList.forEach(::addSubscription)
            publish()
        }
        c.queryProductDetailsAsync(once) { r, result ->
            if (r.responseCode == BillingResponseCode.OK) result.productDetailsList.forEach { pd ->
                if (pd.oneTimePurchaseOfferDetails != null) synchronized(details) { details[Premium.LIFETIME] = pd to null }
            }
            publish()
        }
    }

    /** Monthly and yearly: the trial offer when there is one (and [Premium.USE_TRIAL]), else the plain base plan. */
    private fun addSubscription(pd: ProductDetails) {
        for (plan in listOf(Premium.PLAN_MONTHLY, Premium.PLAN_YEARLY)) {
            val offers = pd.subscriptionOfferDetails.orEmpty().filter { it.basePlanId == plan }
            val trial = if (Premium.USE_TRIAL) offers.firstOrNull { o -> o.pricingPhases.pricingPhaseList.any { it.priceAmountMicros == 0L } } else null
            val offer = trial ?: offers.firstOrNull { it.offerId == null } ?: continue
            synchronized(details) { details[plan] = pd to offer.offerToken }
        }
    }

    private fun publish() {
        val list = synchronized(details) { details.toMap() }
        plans = listOf(Premium.PLAN_MONTHLY, Premium.PLAN_YEARLY, Premium.LIFETIME).mapNotNull { key ->
            val (pd, token) = list[key] ?: return@mapNotNull null
            if (key == Premium.LIFETIME) {
                Premium.Plan(key, "Lifetime", pd.oneTimePurchaseOfferDetails?.formattedPrice, "one time", null)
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
        if (token != null) p.setOfferToken(token)
        message = null
        busy = true
        val r = c.launchBillingFlow(activity, BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(p.build())).build())
        if (r.responseCode != BillingResponseCode.OK) { busy = false; message = "Couldn't open Google Play's purchase screen." }
    }

    /** Asks Play what this person owns (subscriptions and the lifetime product). "Restore purchases" in the panel. */
    fun restore() {
        val c = client ?: return
        if (!c.isReady) return
        val found = mutableListOf<Purchase>()
        var left = 2
        var failed = false
        fun done(r: BillingResult, list: List<Purchase>) {
            synchronized(found) {
                if (r.responseCode == BillingResponseCode.OK) found += list else failed = true
                left--
                if (left == 0 && !failed) handle(found.toList(), complete = true)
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
        bought.filter { !it.isAcknowledged }.forEach { p ->
            client?.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(p.purchaseToken).build()) {}
        }
        if (ours.any { it.purchaseState == Purchase.PurchaseState.PENDING } && bought.isEmpty())
            message = "Your purchase is pending. Premium turns on once Google Play confirms it."
        val owns = bought.isNotEmpty()
        if (complete || owns) {
            Premium.owned = owns
            appContext?.getSharedPreferences("courtside", Context.MODE_PRIVATE)?.edit()?.putBoolean("premiumOwned", owns)?.apply()
            if (owns) message = null
        }
    }

    /** Google Play's own page to manage or cancel the subscription. */
    fun manageUrl(packageName: String): String =
        "https://play.google.com/store/account/subscriptions?sku=${Premium.SUBSCRIPTION}&package=$packageName"
}
