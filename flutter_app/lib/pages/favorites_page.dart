import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config.dart';
import '../data/combined_routes.dart';
import '../models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/nav.dart';
import '../widgets/route_badge.dart';
import '../widgets/mascot.dart';

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key});

  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> {
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final favRoutes = state.routes
        .where((r) => state.isFavRoute(r.id))
        .toList();
    final favStops = state.stops.where((s) => state.isFavStop(s.id)).toList();
    final trips = state.savedTrips;
    final hasAny =
        trips.isNotEmpty || favStops.isNotEmpty || favRoutes.isNotEmpty;

    final strings = state.strings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        MascotPageHeader(
          title: strings.favoritesTitle,
          subtitle: strings.en
              ? 'Saved trips, stops and lines'
              : 'သိမ်းထားသော ခရီးစဉ်၊ မှတ်တိုင်နှင့် လိုင်းများ',
          pose: MascotPose.heart,
        ),
        const SizedBox(height: 16),
        if (!hasAny)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 60),
            child: Column(
              children: [
                const Mascot(pose: MascotPose.heart, size: 104),
                const SizedBox(height: 12),
                Text(
                  strings.favoritesEmpty,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.slate500,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        if (trips.isNotEmpty) ...[
          Text(strings.savedTrips, style: UI.sectionTitle),
          const SizedBox(height: 2),
          Text(
            strings.savedTripsHint,
            style: const TextStyle(fontSize: 12, color: AppColors.slate500),
          ),
          const SizedBox(height: 8),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: trips.length,
            onReorderItem: (oldIndex, newIndex) {
              // onReorderItem's newIndex is already adjusted for the
              // removed item (unlike the deprecated onReorder).
              final reordered = [...trips];
              final moved = reordered.removeAt(oldIndex);
              reordered.insert(newIndex, moved);
              state.reorderTrips(reordered);
            },
            itemBuilder: (context, index) => _tripCard(
              context,
              state,
              trips[index],
              key: ValueKey(trips[index].id),
              dragIndex: index,
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (favStops.isNotEmpty) ...[
          Text(strings.favStopsTitle, style: UI.sectionTitle),
          const SizedBox(height: 8),
          ...favStops.map((s) => _stopCard(context, state, s)),
          const SizedBox(height: 16),
        ],
        if (favRoutes.isNotEmpty) ...[
          Text(strings.favRoutesTitle, style: UI.sectionTitle),
          const SizedBox(height: 8),
          ...favRoutes.map((r) => _routeCard(context, state, r)),
        ],
      ],
    );
  }

  Widget _tripCard(
    BuildContext context,
    AppState state,
    FavoriteTrip trip, {
    Key? key,
    int? dragIndex,
  }) {
    final first = trip.steps.isNotEmpty ? trip.steps.first : null;
    final last = trip.steps.isNotEmpty ? trip.steps.last : null;
    final defaultLabel = '${first?.fromStop ?? ''} → ${last?.toStop ?? ''}';
    final hasCustomName = trip.name != null && trip.name!.trim().isNotEmpty;
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: UI.card(),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Nav.openRoutePlan(context, trip.steps, canSave: false),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (int i = 0; i < trip.steps.length; i++) ...[
                            RouteBadge(
                              // A saved train leg shows its short title
                              // (ဇ-၂), never the raw synthetic id.
                              routeId: trip.steps[i].isTrain
                                  ? trainRouteTitle(trip.steps[i].route)
                                  : trip.steps[i].route.id,
                              color: trip.steps[i].route.color,
                              small: true,
                            ),
                            if (i < trip.steps.length - 1)
                              const Icon(
                                Icons.chevron_right,
                                size: 14,
                                color: AppColors.slate300,
                              ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      hasCustomName ? trip.name!.trim() : defaultLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (hasCustomName)
                      Text(
                        defaultLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.slate500,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'အမည်ပြောင်းရန်',
                onPressed: () => _renameTrip(context, state, trip),
                icon: const Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: AppColors.slate500,
                ),
              ),
              IconButton(
                tooltip: 'ခရီးစဉ် ဖျက်ရန်',
                onPressed: () => state.deleteTrip(trip.id),
                icon: const Icon(
                  Icons.delete_outline,
                  color: AppColors.slate500,
                ),
              ),
              if (dragIndex != null)
                ReorderableDragStartListener(
                  index: dragIndex,
                  child: const Tooltip(
                    message: 'အစဉ် ပြောင်းရန် ဆွဲပါ',
                    child: Padding(
                      // 12+24+12 = 48dp drag target (was 40dp).
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.drag_handle, color: AppColors.slate500),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _renameTrip(
    BuildContext context,
    AppState state,
    FavoriteTrip trip,
  ) async {
    final controller = TextEditingController(text: trip.name ?? '');
    final newName = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(state.strings.renameTrip),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'ဥပမာ - အလုပ်သွားလမ်း'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(state.strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(state.strings.save),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newName == null) return;
    await state.renameTrip(trip.id, newName);
  }

  Widget _stopCard(BuildContext context, AppState state, BusStop stop) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: UI.card(),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => Nav.openStop(context, stop),
          leading: const Icon(
            Icons.location_on_outlined,
            color: AppColors.brand,
          ),
          title: Text(
            stop.nameMm,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14),
          ),
          subtitle: Text(stop.townshipMm, style: const TextStyle(fontSize: 12)),
          trailing: IconButton(
            tooltip: 'အကြိုက်ဆုံး မှတ်တိုင် ဖြုတ်ရန်',
            onPressed: () => state.toggleFavStop(stop.id),
            icon: const Icon(Icons.star, color: AppColors.amber),
          ),
        ),
      ),
    );
  }

  Widget _routeCard(BuildContext context, AppState state, BusRoute r) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: UI.card(),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          onTap: () => Nav.openRoute(context, r),
          leading: RouteBadge(routeId: r.id, color: r.color),
          title: Text(
            r.operator?.isNotEmpty == true ? r.operator! : r.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            r.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          trailing: IconButton(
            tooltip: 'အကြိုက်ဆုံး လိုင်း ဖြုတ်ရန်',
            onPressed: () => state.toggleFavRoute(r.id),
            icon: const Icon(Icons.star, color: AppColors.amber),
          ),
        ),
      ),
    );
  }
}
