import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/trip_style.dart';
import '../wizard/add_trip_screen.dart';
import 'trip_detail_screen.dart';
import 'trip_days_screen.dart';
import 'bus_assign_screen.dart';
import 'hotel_assign_screen.dart';
import 'supervisor_assign_screen.dart';

class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key});

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  String? filterTier; // null = الكل

  @override
  void initState() {
    super.initState();
    context.read<AppState>().fetchApiTrips();
  }

  Future<void> _openTierFilter() async {
    final t = context.read<AppState>().t;
    final result = await showModalBottomSheet<String?>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('tier_filter_title'), style: TripStyle.text(16, FontWeight.w700)),
              const SizedBox(height: 14),
              _tierOption(ctx, null, t('tier_all')),
              _tierOption(ctx, 'economy', t('tier_economy')),
              _tierOption(ctx, 'premium', t('tier_premium')),
              _tierOption(ctx, 'vip', t('tier_vip')),
            ],
          ),
        ),
      ),
    );
    setState(() => filterTier = result);
  }

  Widget _tierOption(BuildContext ctx, String? tier, String label) {
    final selected = filterTier == tier;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => Navigator.pop(ctx, tier),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? TripStyle.cream : Colors.white,
            border: Border.all(color: selected ? TripStyle.gold : TripStyle.edge),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(label, style: TripStyle.text(14, FontWeight.w600)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final roles = state.currentRoles;
    final trips = state.apiTrips.where((trip) => filterTier == null || trip.type == filterTier).toList();
    final canCreate = roles.contains(UserRole.owner);

    return Scaffold(
      backgroundColor: TripStyle.page,
      body: RefreshIndicator(
        color: TripStyle.gold,
        onRefresh: () => context.read<AppState>().fetchApiTrips(),
        child: state.apiTripsLoading && state.apiTrips.isEmpty
            ? const Center(child: CircularProgressIndicator(color: TripStyle.gold))
            : ListView(
                padding: const EdgeInsets.only(top: 12, bottom: 88),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(t('trips_title'), style: TripStyle.text(19, FontWeight.w700)),
                        ),
                        IconButton(onPressed: _openTierFilter, icon: const Icon(Icons.filter_list)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final trip in trips) _TripCard(trip: trip, roles: roles),
                ],
              ),
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton(
              backgroundColor: TripStyle.gold,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const TripFormGate()),
              ),
              child: const Icon(Icons.add, color: Colors.white),
            )
          : null,
    );
  }
}

class _TripCard extends StatelessWidget {
  final ApiTrip trip;
  final Set<UserRole> roles;
  const _TripCard({required this.trip, required this.roles});

  bool _canSee(List<UserRole> allowed) => allowed.any(roles.contains);

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    final active = trip.status == 'active';
    return Container(
      margin: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      decoration: TripStyle.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => TripDetailScreen(trip: trip)),
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
              child: SizedBox(
                height: 90,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (trip.thumbnail != null && trip.thumbnail!.isNotEmpty)
                      Image.network(
                        trip.thumbnail!,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) => _cardHeroGradient(active),
                        loadingBuilder: (context, child, progress) => progress == null ? child : _cardHeroGradient(active),
                      )
                    else
                      _cardHeroGradient(active),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .92),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(active ? t('status_active') : t('status_draft'),
                            style: TripStyle.text(11, FontWeight.w600, active ? TripStyle.gold : TripStyle.grey)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trip.title, style: TripStyle.text(16, FontWeight.w700)),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text('${trip.durationDays} ${t('unit_days')}', style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
                    if (trip.hotelStars > 0) const SizedBox(width: 10),
                    if (trip.hotelStars > 0) Text('${trip.hotelStars} ${t('unit_stars')}', style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
                    const SizedBox(width: 10),
                    _tierBadge(trip.type, t),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${trip.price.toStringAsFixed(0).replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',')} ${trip.currency}',
                        style: TripStyle.text(16, FontWeight.w700, TripStyle.gold)),
                    Text('${trip.bookingsCount} ${t('bookings_count_suffix')}',
                        style: TripStyle.text(13, FontWeight.w400, TripStyle.grey)),
                  ],
                ),
                if (context.watch<AppState>().officeTools && _canSee([UserRole.owner, UserRole.tripManager])) ...[
                  const SizedBox(height: 12),
                  FilledButton(
                    style: TripStyle.main,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => TripDaysScreen(trip: trip)),
                    ),
                    child: Text(t('action_daily_program')),
                  ),
                ],
                const Divider(height: 24, color: TripStyle.line),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (_canSee([UserRole.owner, UserRole.tripManager]))
                      _ActionIcon(
                        icon: Icons.apartment_outlined,
                        label: t('action_assign_hotel'),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => HotelAssignScreen(trip: trip)),
                        ),
                      ),
                    if (_canSee([UserRole.owner, UserRole.tripManager, UserRole.departureManager]))
                      _ActionIcon(
                        icon: Icons.directions_bus_outlined,
                        label: t('action_assign_buses'),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => BusAssignScreen(trip: trip)),
                        ),
                      ),
                    if (_canSee([UserRole.owner, UserRole.tripManager]))
                      _ActionIcon(
                        icon: Icons.stars_outlined,
                        label: t('action_assign_supervisors'),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => SupervisorAssignScreen(trip: trip)),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardHeroGradient(bool active) => Container(
        color: active ? TripStyle.cream : TripStyle.page,
        alignment: Alignment.center,
        child: Icon(Icons.nightlight_round, color: active ? TripStyle.gold : TripStyle.grey, size: 28),
      );

  Widget _tierBadge(String tier, String Function(String) t) {
    switch (tier) {
      case 'premium':
        return _pill(t('tier_premium'));
      case 'vip':
        return _pill(t('tier_vip'));
      default:
        return _pill(t('tier_economy'));
    }
  }

  Widget _pill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: TripStyle.cream, borderRadius: BorderRadius.circular(20), border: Border.all(color: TripStyle.creamEdge)),
        child: Text(text, style: TripStyle.text(11, FontWeight.w600, TripStyle.gold)),
      );
}

class _ActionIcon extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _ActionIcon({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: TripStyle.cream, borderRadius: BorderRadius.circular(12), border: Border.all(color: TripStyle.creamEdge)),
              alignment: Alignment.center,
              child: Icon(icon, size: 20, color: TripStyle.gold),
            ),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center, style: TripStyle.text(12, FontWeight.w500, TripStyle.grey)),
          ],
        ),
      ),
    );
  }
}
