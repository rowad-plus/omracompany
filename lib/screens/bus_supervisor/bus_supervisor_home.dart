import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/shared_widgets.dart';
import 'attendance_screen.dart';
import '../scan/scan_screen.dart';

class BusSupervisorHome extends StatefulWidget {
  const BusSupervisorHome({super.key});

  @override
  State<BusSupervisorHome> createState() => _BusSupervisorHomeState();
}

class _BusSupervisorHomeState extends State<BusSupervisorHome> {
  @override
  void initState() {
    super.initState();
    context.read<AppState>().fetchApiTrips();
    context.read<AppState>().fetchBookings();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final bookings = state.bookingsList.where((b) => b['status'] != 'cancelled').toList();
    final present = bookings.where((b) => b['attendance_status'] == 'present').length;
    final absent = bookings.where((b) => b['attendance_status'] == 'absent').length;
    final activeTrips = state.apiTrips.where((tr) => tr.status == 'active').take(3).toList();

    return RefreshIndicator(
      onRefresh: () async {
        await state.fetchApiTrips();
        await state.fetchBookings();
      },
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${t('greeting_hello')}، ${state.accountName}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                const SizedBox(height: 2),
                Text(t('bs_home_subtitle'), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                // ticket-chat-20261219: scan the pilgrim's ticket at the bus door
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ScanTicketScreen())),
                    icon: const Icon(Icons.qr_code_scanner, size: 26),
                    label: const Text('مسح تذكرة المعتمر', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
          // Until the first load lands show progress / the error, never
          // "0" and "no trips" (which read as "your data is gone").
          const SizedBox(height: 12),
          if (state.bookingsData == null || (state.apiTrips.isEmpty && state.apiTripsError != null))
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: (state.bookingsError ?? state.apiTripsError) != null && !state.bookingsLoading && !state.apiTripsLoading
                  ? LoadErrorView(
                      message: (state.bookingsError ?? state.apiTripsError)!,
                      onRetry: () {
                        state.fetchApiTrips();
                        state.fetchBookings();
                      })
                  : const Center(child: CircularProgressIndicator()),
            )
          else ...[
          SizedBox(
            height: 92,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              children: [
                StatChip(label: t('stat_total_present'), value: '$present', valueColor: AppColors.success),
                const SizedBox(width: 10),
                StatChip(label: t('stat_total_absent'), value: '$absent', valueColor: AppColors.danger),
              ],
            ),
          ),
          SectionHeader(title: t('nav_trips')),
          if (activeTrips.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(t('no_trips_yet'), style: const TextStyle(color: AppColors.textSecondary)),
            )
          else
            AppCard(
              margin: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                children: [
                  for (var i = 0; i < activeTrips.length; i++) ...[
                    if (i > 0) const Divider(height: 21, thickness: 1, color: AppColors.border),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InfoRow(
                        leading: InitialsAvatar(initials: '🌙', size: 32, imageUrl: activeTrips[i].thumbnail),
                        title: activeTrips[i].title,
                        subtitle: '${activeTrips[i].bookingsCount} ${t('unit_seat')}',
                        trailing: const ForwardChevron(),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => AttendanceScreen(trip: activeTrips[i])),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
