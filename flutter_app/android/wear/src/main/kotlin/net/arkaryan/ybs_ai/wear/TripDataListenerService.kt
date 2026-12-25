package net.arkaryan.ybs_ai.wear

import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.WearableListenerService

/** Receives /ybs/trip data items pushed by the phone app. */
class TripDataListenerService : WearableListenerService() {
    override fun onDataChanged(events: DataEventBuffer) {
        for (event in events) {
            if (event.type != DataEvent.TYPE_CHANGED) continue
            val item = event.dataItem
            if (item.uri.path != "/ybs/trip") continue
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
}
