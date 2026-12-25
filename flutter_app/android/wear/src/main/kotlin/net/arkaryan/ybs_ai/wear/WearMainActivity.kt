package net.arkaryan.ybs_ai.wear

import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.Wearable

/**
 * Minimal Wear OS companion: shows the next stop of the phone's
 * active trip. Reads the latest Data Layer item on launch and falls
 * back to the last persisted state (TripDataListenerService).
 */
class WearMainActivity : Activity() {
    private lateinit var titleView: TextView
    private lateinit var bodyView: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        titleView = TextView(this).apply {
            text = "YBS AI"
            textSize = 18f
            setTextColor(Color.rgb(245, 158, 11))
            gravity = Gravity.CENTER
        }
        bodyView = TextView(this).apply {
            textSize = 15f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        }
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(24, 24, 24, 24)
            addView(titleView)
            addView(bodyView)
        }
        setContentView(ScrollView(this).apply { addView(layout) })
        render(TripStore.load(this))
        refreshFromDataLayer()
    }

    override fun onResume() {
        super.onResume()
        render(TripStore.load(this))
        refreshFromDataLayer()
    }

    private fun refreshFromDataLayer() {
        Wearable.getDataClient(this).dataItems
            .addOnSuccessListener { items ->
                for (item in items) {
                    if (item.uri.path == "/ybs/trip") {
                        val map = DataMapItem.fromDataItem(item).dataMap
                        TripStore.save(
                            this,
                            active = map.getBoolean("active", false),
                            nextStop = map.getString("nextStop", "") ?: "",
                            remaining = map.getInt("remaining", 0),
                            destination = map.getString("destination", "") ?: "",
                        )
                    }
                }
                items.release()
                render(TripStore.load(this))
            }
    }

    private fun render(trip: TripStore.Trip) {
        bodyView.text = if (!trip.active || trip.nextStop.isEmpty()) {
            "ခရီး မစရသေးပါ\nဖုန်းမှာ Trip Mode စပါ"
        } else {
            "နောက်မှတ်တိုင်\n${trip.nextStop}\n" +
                "ကျန် ${trip.remaining} မှတ်တိုင်" +
                if (trip.destination.isNotEmpty()) "\n→ ${trip.destination}" else ""
        }
    }
}
