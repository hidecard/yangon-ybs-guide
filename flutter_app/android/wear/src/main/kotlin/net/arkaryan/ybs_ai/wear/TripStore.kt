package net.arkaryan.ybs_ai.wear

import android.content.Context

/** Last trip state received from the phone, persisted for the watch UI. */
object TripStore {
    private const val PREFS = "ybs_wear_trip"

    fun save(
        context: Context,
        active: Boolean,
        nextStop: String,
        remaining: Int,
        destination: String,
    ) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putBoolean("active", active)
            .putString("nextStop", nextStop)
            .putInt("remaining", remaining)
            .putString("destination", destination)
            .apply()
    }

    data class Trip(
        val active: Boolean,
        val nextStop: String,
        val remaining: Int,
        val destination: String,
    )

    fun load(context: Context): Trip {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        return Trip(
            active = p.getBoolean("active", false),
            nextStop = p.getString("nextStop", "") ?: "",
            remaining = p.getInt("remaining", 0),
            destination = p.getString("destination", "") ?: "",
        )
    }
}
