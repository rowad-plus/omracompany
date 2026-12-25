import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/departure_point_sheet.dart';
import '../../widgets/shared_widgets.dart';
import 'ticket_edit_screen.dart';
import '../../services/chat_backend.dart';

/// شاشة الحجوزات: تعرض البرامج أولًا، وجوه كل برنامج تظهر المعتمرين
/// الحاجزين فيه مع إمكانية تسكين الفندق/الغرفة/الباص وتسجيل الحضور.
class BookingsScreen extends StatefulWidget {
  const BookingsScreen({super.key});

  @override
  State<BookingsScreen> createState() => _BookingsScreenState();
}

class _BookingsScreenState extends State<BookingsScreen> {
  String query = '';

  @override
  void initState() {
    super.initState();
    context.read<AppState>().fetchApiTrips();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final trips = state.apiTrips.where((tr) => query.isEmpty || tr.title.contains(query)).toList();
    final totalBookings = state.apiTrips.fold<int>(0, (sum, tr) => sum + tr.bookingsCount);

    return RefreshIndicator(
      onRefresh: () => context.read<AppState>().fetchApiTrips(),
      child: state.apiTripsLoading && state.apiTrips.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(top: 12, bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Text(t('bookings_title'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                  child: Text('$totalBookings ${t('bookings_count_suffix')}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: TextField(
                    onChanged: (v) => setState(() => query = v),
                    decoration: InputDecoration(
                      hintText: t('bookings_search_hint'),
                      prefixIcon: const Icon(Icons.search, size: 20),
                      filled: true,
                      fillColor: AppColors.surface,
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (trips.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: Center(child: Text(t('no_trips_yet'), style: const TextStyle(color: AppColors.textSecondary))),
                  )
                else
                  // Each departure day of the next two weeks is its own row:
                  // "today's trip", "tomorrow's trip", …
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Column(
                      children: [
                        for (final trip in trips)
                          TripDaysCard(
                            trip: trip,
                            collapsible: true,
                            onOpen: (day) => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => TripBookingsScreen(trip: trip, day: day)),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// حجوزات برنامج معيّن — لكل معتمر: تسكين فندق/غرفة، تسكين باص، وحضور.
class TripBookingsScreen extends StatefulWidget {
  final ApiTrip trip;

  /// Departure day (Y-m-d) this screen is for; null = all days.
  final String? day;
  const TripBookingsScreen({super.key, required this.trip, this.day});

  @override
  State<TripBookingsScreen> createState() => _TripBookingsScreenState();
}

class _TripBookingsScreenState extends State<TripBookingsScreen> {
  String query = '';
  String? pay; // paid | part | none

  @override
  void initState() {
    super.initState();
    context.read<AppState>().fetchBookings();
  }

  StatusPill _pillFor(String status, String label) {
    switch (status) {
      case 'confirmed':
        return StatusPill.success(label);
      case 'cancelled':
        return StatusPill.danger(label);
      default:
        return StatusPill.warning(label);
    }
  }

  Widget _payFilter(String label, int n, String? value) {
    final on = pay == value;
    final color = value == null ? AppColors.primary : payColors(value).$1;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => pay = value),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: on ? color : AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? color : AppColors.border)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('$n', style: TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w700, color: on ? Colors.white : color)),
          FittedBox(child: Text(label, style: TextStyle(fontSize: 12, height: 1.4, color: on ? Colors.white : AppColors.text))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final ofTrip = state.bookingsList
        .where((b) => b['trip_id'] == widget.trip.id && (widget.day == null || b['departure_date'] == widget.day))
        .toList();
    // Who paid and who did not; cancelled bookings are not counted.
    final live = ofTrip.where((b) => b['pay_state'] != null && b['status'] != 'cancelled').toList();
    int count(String s) => live.where((b) => b['pay_state'] == s).length;
    final showsMoney = live.any((b) => b['pay_left'] != null);
    final left = live.fold<num>(0, (sum, b) => sum + (num.tryParse('${b['pay_left'] ?? 0}') ?? 0));
    final bookings = ofTrip.where((b) {
      if (pay != null && (b['pay_state'] != pay || b['status'] == 'cancelled')) return false;
      if (query.isEmpty) return true;
      final phone = (b['customer_phone'] ?? (b['user'] as Map<String, dynamic>?)?['phone'] ?? '') as String;
      return bookingName(b).contains(query) || (b['ref'] as String? ?? '').contains(query) || phone.contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.trip.title, style: const TextStyle(fontSize: 16)),
            if (widget.day != null)
              Text(departureDayLabel(context, widget.day!),
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
        foregroundColor: AppColors.text,
      ),
      body: RefreshIndicator(
        onRefresh: () => context.read<AppState>().fetchBookings(),
        child: state.bookingsLoading && state.bookingsData == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  GridView.count(
                    crossAxisCount: 5,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 6,
                    childAspectRatio: 0.8,
                    children: [
                      _TripActionButton(
                        icon: Icons.apartment_outlined,
                        label: t('action_assign_hotel'),
                        onTap: () => _openActionSelection(context, widget.trip, _TripAction.hotel, widget.day),
                      ),
                      _TripActionButton(
                        icon: Icons.meeting_room_outlined,
                        label: t('action_assign_room'),
                        onTap: () => _openActionSelection(context, widget.trip, _TripAction.room, widget.day),
                      ),
                      _TripActionButton(
                        icon: Icons.directions_bus_outlined,
                        label: t('action_assign_buses'),
                        onTap: () => _openActionSelection(context, widget.trip, _TripAction.bus, widget.day),
                      ),
                      _TripActionButton(
                        icon: Icons.how_to_reg_outlined,
                        label: t('action_attendance'),
                        onTap: () => _openActionSelection(context, widget.trip, _TripAction.attendance, widget.day),
                      ),
                      _TripActionButton(
                        icon: Icons.location_on_outlined,
                        label: t('action_departure_point'),
                        onTap: () => showModalBottomSheet(
                          context: context,
                          isScrollControlled: true,
                          // The map needs vertical drags (pan) — don't let the sheet take them.
                          enableDrag: false,
                          backgroundColor: AppColors.surface,
                          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
                          builder: (ctx) => DeparturePointSheet(trip: widget.trip),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    onChanged: (v) => setState(() => query = v),
                    decoration: InputDecoration(
                      hintText: t('bookings_search_hint'),
                      prefixIcon: const Icon(Icons.search, size: 20),
                    ),
                  ),
                  if (live.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(children: [
                      for (final (i, k) in const [null, 'paid', 'part', 'none'].indexed) ...[
                        if (i > 0) const SizedBox(width: 6),
                        Expanded(child: _payFilter(t(k == null ? 'filter_all' : 'pay_$k'), k == null ? live.length : count(k), k)),
                      ],
                    ]),
                    if (showsMoney)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                            left > 0
                                ? '${t('pay_left_total')} ${left.toStringAsFixed(left % 1 == 0 ? 0 : 2)} ${live.first['tripCurrency'] == 'SAR' ? t('currency_sar') : live.first['tripCurrency'] ?? ''}'
                                : t('pay_left_nothing'),
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.text)),
                      ),
                  ],
                  const SizedBox(height: 14),
                  if (bookings.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Center(child: Text(t('no_bookings_yet'), style: const TextStyle(color: AppColors.textSecondary))),
                    )
                  else
                    AppCard(
                      child: Column(
                        children: [
                          for (var i = 0; i < bookings.length; i++) ...[
                            if (i > 0) const Divider(height: 25),
                            _BookingRow(booking: bookings[i], pillFor: _pillFor),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _TripActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _TripActionButton({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: AppColors.primary),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: AppColors.text)),
          ],
        ),
      ),
    );
  }
}

class _BookingRow extends StatelessWidget {
  final Map<String, dynamic> booking;
  final StatusPill Function(String, String) pillFor;
  const _BookingRow({required this.booking, required this.pillFor});

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    final name = (booking['user'] as Map<String, dynamic>?)?['name'] as String? ?? '—';
    final status = booking['status'] as String? ?? 'pending';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openBookingDetail(context, booking),
      child: InfoRow(
        leading: InitialsAvatar(initials: name.isNotEmpty ? name.substring(0, 1) : '؟'),
        title: name,
        subtitle: [
          '${booking['persons_count']} ${t('unit_seat')}',
          if (((booking['extra_rooms'] as num?)?.toInt() ?? 0) > 0) '+${booking['extra_rooms']} ${t('unit_extra_room')}',
          if (booking['source'] == 'whatsapp') t('whatsapp_booking'),
          if (booking['total_price'] != null) '${booking['total_price']} ${booking['tripCurrency'] ?? ''}',
          if (booking['departure_date'] != null) booking['departure_date'],
          if (booking['ref'] != null) booking['ref'],
        ].join(' · '),
        trailing: pillFor(status, t('status_$status')),
        below: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [roomTypeBadge(booking, t), payBadge(booking)]),
      ),
    );
  }
}

enum _TripAction { hotel, room, bus, attendance }

void _openActionSelection(BuildContext context, ApiTrip trip, _TripAction action, [String? day]) {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => _ActionSelectionScreen(trip: trip, action: action, initialDay: day)),
  );
}

/// شاشة اختيار المعتمرين لتنفيذ إجراء واحد (فندق/غرفة/باص/حضور) على أكتر
/// من حجز مرة واحدة — بدل ما تدخل على كل حجز لوحده.
class _ActionSelectionScreen extends StatefulWidget {
  final ApiTrip trip;
  final _TripAction action;
  final String? initialDay;
  const _ActionSelectionScreen({required this.trip, required this.action, this.initialDay});

  @override
  State<_ActionSelectionScreen> createState() => _ActionSelectionScreenState();
}

class _ActionSelectionScreenState extends State<_ActionSelectionScreen> {
  final Set<int> selected = {};
  String query = '';

  /// Departure day being worked on — daily/recurring trips must never mix
  /// pilgrims of different days in one room / bus.
  late String? day = widget.initialDay;

  /// Whether this booking is already handled for the current action.
  bool _isDone(Map<String, dynamic> b) => switch (widget.action) {
        _TripAction.hotel => b['hotel_id'] != null,
        _TripAction.room => b['hotel_id'] != null && (b['room_number'] ?? '').toString().isNotEmpty,
        _TripAction.bus => b['bus_id'] != null,
        _TripAction.attendance => (b['attendance_status'] ?? 'pending') != 'pending',
      };

  /// Current hotel / room / bus of a booking, so the list shows who is done.
  String _statusLine(Map<String, dynamic> b, String Function(String) t) {
    final hotel = (b['hotel'] as Map<String, dynamic>?)?['name'] as String?;
    final room = b['room_number'] as String?;
    final bus = (b['bus'] as Map<String, dynamic>?)?['bus_number'];
    switch (widget.action) {
      case _TripAction.hotel:
      case _TripAction.room:
        if (hotel == null) return '';
        return room == null ? hotel : '$hotel · ${t('room_word')} $room';
      case _TripAction.bus:
        return bus == null ? '' : '${t('bus_word')} $bus';
      case _TripAction.attendance:
        final a = b['attendance_status'] as String?;
        return a == 'present' ? t('attendance_present') : a == 'absent' ? t('attendance_absent') : '';
    }
  }

  String _titleFor(String Function(String) t) {
    switch (widget.action) {
      case _TripAction.hotel:
        return t('action_assign_hotel');
      case _TripAction.room:
        return t('action_assign_room');
      case _TripAction.bus:
        return t('action_assign_buses');
      case _TripAction.attendance:
        return t('action_attendance');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final allTrip = state.bookingsList
        .where((b) => b['trip_id'] == widget.trip.id && b['status'] != 'cancelled')
        .toList();
    final days = departureDaysOf(allTrip);
    final currentDay = days.contains(day) ? day : defaultDepartureDay(days);
    final dayCounts = {for (final d in days) d: allTrip.where((b) => b['departure_date'] == d).length};
    final bookings = allTrip.where((b) {
      if (days.length > 1 && b['departure_date'] != currentDay) return false;
      if (query.isEmpty) return true;
      final phone = (b['customer_phone'] ?? (b['user'] as Map<String, dynamic>?)?['phone'] ?? '') as String;
      return bookingName(b).contains(query) || (b['ref'] as String? ?? '').contains(query) || phone.contains(query);
    }).toList();
    // Who still needs doing comes first; done ones sink to the bottom.
    final pending = bookings.where((b) => !_isDone(b)).toList();
    final done = bookings.where(_isDone).toList();
    bookings
      ..clear()
      ..addAll(pending)
      ..addAll(done);

    return Scaffold(
      appBar: AppBar(title: Text(_titleFor(t)), foregroundColor: AppColors.text),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Text(widget.trip.title, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                const SizedBox(height: 12),
                if (days.length > 1) ...[
                  DepartureDayBar(
                    days: days,
                    selected: currentDay,
                    counts: dayCounts,
                    onSelect: (d) => setState(() {
                      day = d;
                      selected.clear();
                    }),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  onChanged: (v) => setState(() => query = v),
                  decoration: InputDecoration(
                    hintText: t('search_traveler_by_name'),
                    prefixIcon: const Icon(Icons.search, size: 20),
                  ),
                ),
                const SizedBox(height: 14),
                if (bookings.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 40),
                    child: Center(child: Text(t('no_bookings_yet'), style: const TextStyle(color: AppColors.textSecondary))),
                  )
                else ...[
                  // Bulk pick for hotel / bus / attendance (rooms are small
                  // hand-picked groups, so no select-all there).
                  if (widget.action != _TripAction.room)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Checkbox(
                            tristate: true,
                            activeColor: AppColors.primary,
                            value: bookings.every((b) => selected.contains(b['id']))
                                ? true
                                : bookings.any((b) => selected.contains(b['id']))
                                    ? null
                                    : false,
                            onChanged: (_) => setState(() {
                              final all = bookings.every((b) => selected.contains(b['id']));
                              if (all) {
                                selected.removeAll(bookings.map((b) => b['id'] as int));
                              } else {
                                selected.addAll(bookings.map((b) => b['id'] as int));
                              }
                            }),
                          ),
                          Expanded(
                            child: Text('${t('select_all')} (${bookings.length})',
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                          ),
                          if (pending.isNotEmpty && done.isNotEmpty)
                            TextButton(
                              onPressed: () => setState(() {
                                selected
                                  ..clear()
                                  ..addAll(pending.map((b) => b['id'] as int));
                              }),
                              child: Text('${t('select_pending_only')} (${pending.length})',
                                  style: const TextStyle(fontSize: 12)),
                            ),
                        ],
                      ),
                    ),
                  AppCard(
                    child: Column(
                      children: [
                        for (var i = 0; i < bookings.length; i++) ...[
                          if (i > 0) const Divider(height: 8),
                          CheckboxListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                            tileColor: _isDone(bookings[i]) ? AppColors.successLight : null,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            activeColor: AppColors.primary,
                            value: selected.contains(bookings[i]['id']),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    bookingName(bookings[i]),
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                                  ),
                                ),
                                if (_isDone(bookings[i]))
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                        color: AppColors.success, borderRadius: BorderRadius.circular(20)),
                                    child: Text('✓ ${t('done_label')}',
                                        style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w700)),
                                  ),
                              ],
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(bookingDetails(bookings[i], t('unit_seat')), style: const TextStyle(fontSize: 11.5)),
                                if (_statusLine(bookings[i], t).isNotEmpty)
                                  Text(_statusLine(bookings[i], t),
                                      style: const TextStyle(fontSize: 11.5, color: AppColors.success, fontWeight: FontWeight.w700)),
                              ],
                            ),
                            onChanged: (v) => setState(() {
                              if (v == true) {
                                selected.add(bookings[i]['id'] as int);
                              } else {
                                selected.remove(bookings[i]['id']);
                              }
                            }),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Choose → act right here: hotel / room / bus / attendance controls
          // sit under the list (no extra sheet hidden behind "continue").
          _ActionPanel(
            action: widget.action,
            selectedBookings: state.bookingsList.where((b) => selected.contains(b['id'])).toList(),
            onDone: () => setState(() => selected.clear()),
          ),
        ],
      ),
    );
  }
}

/// The bottom panel of the selection screen. The selected pilgrims are
/// housed in one hotel / one room / one bus, or marked present / absent.
class _ActionPanel extends StatefulWidget {
  final _TripAction action;
  final List<Map<String, dynamic>> selectedBookings;
  final VoidCallback onDone;
  const _ActionPanel({required this.action, required this.selectedBookings, required this.onDone});

  @override
  State<_ActionPanel> createState() => _ActionPanelState();
}

class _ActionPanelState extends State<_ActionPanel> {
  final roomCtrl = TextEditingController();
  final capacityCtrl = TextEditingController();
  int? hotelId;
  int? busId;
  bool saving = false;
  String? error;
  Set<int> _lastIds = {};

  List<Map<String, dynamic>> get _sel => widget.selectedBookings;
  int get _people => _sel.fold<int>(0, (n, b) => n + ((b['persons_count'] as num?)?.toInt() ?? 1));

  @override
  void didUpdateWidget(covariant _ActionPanel old) {
    super.didUpdateWidget(old);
    final ids = _sel.map((b) => b['id'] as int).toSet();
    if (ids.length == _lastIds.length && ids.containsAll(_lastIds)) return;
    _lastIds = ids;
    error = null;
    // Pre-fill from what the selected pilgrims already share.
    final hotels = _sel.map((b) => b['hotel_id'] as int?).toSet();
    if (hotels.length == 1 && hotels.first != null) hotelId = hotels.first;
    final rooms = _sel.map((b) => b['room_number'] as String?).toSet();
    roomCtrl.text = rooms.length == 1 && rooms.first != null ? rooms.first! : '';
    capacityCtrl.text = _sel.isEmpty ? '' : '${_people.clamp(1, 20)}';
    final buses = _sel.map((b) => b['bus_id'] as int?).toSet();
    if (buses.length == 1 && buses.first != null) busId = buses.first;
  }

  @override
  void dispose() {
    roomCtrl.dispose();
    capacityCtrl.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function(AppState) job) async {
    setState(() {
      saving = true;
      error = null;
    });
    final state = context.read<AppState>();
    final result = await job(state);
    if (!mounted) return;
    setState(() => saving = false);
    if (result == null) {
      widget.onDone();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(state.t('saved_ok'))));
    } else {
      setState(() => error = result);
    }
  }

  Future<String?> _firstError(Iterable<Future<String?>> jobs) async =>
      (await Future.wait(jobs)).whereType<String>().firstOrNull;

  void _saveHotel() {
    final t = context.read<AppState>().t;
    if (hotelId == null) return setState(() => error = t('err_select_hotel'));
    _run((s) => _firstError(_sel.map((b) => s.assignBookingHotel(bookingId: b['id'] as int, hotelId: hotelId!))));
  }

  void _saveRoom() {
    final t = context.read<AppState>().t;
    if (hotelId == null) return setState(() => error = t('err_select_hotel'));
    if (roomCtrl.text.trim().isEmpty) return setState(() => error = t('err_room_number_required'));
    final capacity = (int.tryParse(capacityCtrl.text.trim()) ?? _people).clamp(1, 20);
    _run((s) => s.assignBookingHotel(
          bookingId: _sel.first['id'] as int,
          hotelId: hotelId!,
          roomNumber: roomCtrl.text.trim(),
          // Capacity counts PEOPLE, not bookings.
          roomCapacity: capacity,
          companionIds: _sel.skip(1).map((b) => b['id'] as int).toList(),
        ));
  }

  void _saveBus() {
    if (busId == null) return;
    _run((s) => _firstError(_sel.map((b) => s.assignBookingBus(b['id'] as int, busId!))));
  }

  void _saveAttendance(String status) =>
      _run((s) => _firstError(_sel.map((b) => s.markAttendance(b['id'] as int, status))));

  Future<void> _addHotel() async {
    final id = await showDialog<int>(context: context, builder: (_) => const _QuickAddHotelDialog());
    if (id != null) setState(() => hotelId = id);
  }

  Future<void> _addBus() async {
    final id = await showDialog<int>(context: context, builder: (_) => const _QuickAddBusDialog());
    if (id != null) setState(() => busId = id);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final none = _sel.isEmpty;
    final busy = none || saving;

    Widget mainButton(String label, VoidCallback onTap) => ElevatedButton(
          onPressed: busy ? null : onTap,
          child: saving
              ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(label),
        );

    final hotelPicker = Row(children: [
      Expanded(
        child: DropdownButtonFormField<int>(
          value: state.bookingHotels.any((h) => h.id == hotelId) ? hotelId : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: t('hotel_label'), isDense: true),
          items: state.bookingHotels.map((h) => DropdownMenuItem(value: h.id, child: Text(h.name))).toList(),
          onChanged: (v) => setState(() => hotelId = v),
        ),
      ),
      IconButton(
        tooltip: t('action_add_new_hotel'),
        onPressed: _addHotel,
        icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
      ),
    ]);

    final List<Widget> controls;
    switch (widget.action) {
      case _TripAction.hotel:
        controls = [hotelPicker, const SizedBox(height: 10), mainButton(t('action_house_hotel'), _saveHotel)];
      case _TripAction.room:
        controls = [
          hotelPicker,
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: roomCtrl,
                decoration: InputDecoration(labelText: t('field_room_number'), isDense: true),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 130,
              child: TextField(
                controller: capacityCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: t('room_capacity_label'), isDense: true),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          mainButton(t('action_house_room'), _saveRoom),
        ];
      case _TripAction.bus:
        controls = [
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: state.bookingBuses.any((b) => b.id == busId) ? busId : null,
                isExpanded: true,
                decoration: InputDecoration(labelText: t('bus_word'), isDense: true),
                items: state.bookingBuses
                    .map((bus) => DropdownMenuItem(
                          value: bus.id,
                          child: Text(bus.company.isEmpty ? bus.number : '${bus.number} — ${bus.company}'),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => busId = v),
              ),
            ),
            IconButton(
              tooltip: t('add_bus_title'),
              onPressed: _addBus,
              icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
            ),
          ]),
          const SizedBox(height: 10),
          mainButton(t('action_house_bus'), _saveBus),
        ];
      case _TripAction.attendance:
        controls = [
          Row(children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                onPressed: busy ? null : () => _saveAttendance('present'),
                icon: const Icon(Icons.check, size: 18),
                label: Text(t('attendance_present')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
                onPressed: busy ? null : () => _saveAttendance('absent'),
                icon: const Icon(Icons.close, size: 18),
                label: Text(t('attendance_absent')),
              ),
            ),
          ]),
        ];
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
        boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              none
                  ? t('select_pilgrims_hint')
                  : '${t('selected_count_prefix')} ${_sel.length} ${t('unit_booking')} · $_people ${t('unit_person')}',
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: none ? AppColors.textMuted : AppColors.primary),
            ),
            if (error != null) ...[
              const SizedBox(height: 4),
              Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
            ],
            const SizedBox(height: 8),
            ...controls,
          ],
        ),
      ),
    );
  }
}

/// Opens the same booking sheet as the bookings list (confirm / mark paid / cancel …).
void openBookingDetail(BuildContext context, Map<String, dynamic> booking) => _openBookingDetail(context, booking);

void _openBookingDetail(BuildContext context, Map<String, dynamic> booking) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _BookingDetailSheet(booking: booking),
  );
}

class _BookingDetailSheet extends StatefulWidget {
  final Map<String, dynamic> booking;
  const _BookingDetailSheet({required this.booking});

  @override
  State<_BookingDetailSheet> createState() => _BookingDetailSheetState();
}

class _BookingDetailSheetState extends State<_BookingDetailSheet> {
  bool busy = false;

  Future<void> _run(Future<String?> Function() action) async {
    setState(() => busy = true);
    final result = await action();
    if (!mounted) return;
    setState(() => busy = false);
    if (result != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Company adds extra room(s) to this booking: rooms + price per room
  /// (pre-filled from the trip's extra room price). The total goes up and the
  /// difference is collected by the company directly.
  Future<void> _showAddRoomDialog(BuildContext context, Map<String, dynamic> b) async {
    final state = context.read<AppState>();
    final t = state.t;
    final roomsCtrl = TextEditingController(text: '1');
    final def = b['trip_extra_room_price'];
    final priceCtrl = TextEditingController(
        text: def == null ? '' : '$def'.replaceAll(RegExp(r'\.0+$'), ''));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('action_add_room')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: roomsCtrl,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: t('field_rooms_count')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: priceCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: t('field_extra_room_price'), suffixText: '${b['tripCurrency'] ?? ''}'),
          ),
          const SizedBox(height: 8),
          Text(t('add_room_note'), style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('action_cancel'))),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('action_confirm'))),
        ],
      ),
    );
    final rooms = int.tryParse(roomsCtrl.text.trim()) ?? 0;
    final price = double.tryParse(priceCtrl.text.trim());
    if (ok != true || !mounted) return;
    if (rooms < 1 || price == null || price <= 0) {
      ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(content: Text(t('add_room_invalid'))));
      return;
    }
    _run(() => state.addBookingExtraRooms(b['id'] as int, rooms: rooms, price: price));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    final b = widget.booking;
    final name = (b['user'] as Map<String, dynamic>?)?['name'] as String? ?? '—';
    final status = b['status'] as String? ?? 'pending';
    final hotelId = b['hotel_id'] as int?;
    final busId = b['bus_id'] as int?;
    final phone = (b['customer_phone'] ?? (b['user'] as Map<String, dynamic>?)?['phone'] ?? '').toString().trim();
    final paid = b['payment_status'] == 'paid';
    final travelers = ((b['travelers'] as List<dynamic>?) ?? []).cast<Map<String, dynamic>>();
    final hotelName = (b['hotel'] as Map<String, dynamic>?)?['name'] as String?;
    final room = (b['room_number'] ?? '').toString();
    final busNumber = (b['bus'] as Map<String, dynamic>?)?['bus_number']?.toString();
    final pill = switch (status) {
      'confirmed' => StatusPill.success(t('status_confirmed')),
      'cancelled' => StatusPill.danger(t('status_cancelled')),
      _ => StatusPill.warning(t('status_pending')),
    };
    // RLM around each part keeps the Arabic/Latin pieces in reading order.
    final meta = [
      '${b['persons_count'] ?? 1} ${t('unit_person')}',
      if (((b['extra_rooms'] as num?)?.toInt() ?? 0) > 0) '+${b['extra_rooms']} ${t('unit_extra_room')}',
      if (b['source'] == 'whatsapp') t('whatsapp_booking'),
      if (b['total_price'] != null) '${b['total_price']} ${b['tripCurrency'] ?? ''}',
      if (b['payment_status'] == 'partially_paid' && b['amount_remaining'] != null)
        '${t('remaining_word')} ${b['amount_remaining']}',
      if (b['departure_date'] != null) b['departure_date'],
      if (b['ref'] != null) b['ref'],
    ].map((p) => '‏$p‏').join(' · ');

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(12))),
              ),
              // ── Header: who, which trip, status ──
              Row(
                children: [
                  InitialsAvatar(initials: name.isNotEmpty ? name.substring(0, 1) : '؟'),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 2),
                        Text('${b['tripTitle'] ?? ''}',
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  pill,
                ],
              ),
              const SizedBox(height: 8),
              Text(meta, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              roomTypeBadge(b, t),
              const SizedBox(height: 14),

              // ── Contact ──
              if (phone.isNotEmpty) ...[
                _SheetCard(
                  child: Row(
                    children: [
                      const Icon(Icons.phone_iphone, size: 20, color: AppColors.textSecondary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(t('booking_contact_label'),
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                            const SizedBox(height: 2),
                            Text(phone,
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                      _RoundIconButton(
                        icon: Icons.call,
                        tooltip: t('action_call'),
                        color: AppColors.primary,
                        onTap: () => launchUrl(Uri.parse('tel:$phone')),
                      ),
                      const SizedBox(width: 8),
                      _RoundIconButton(
                        icon: Icons.chat,
                        tooltip: t('action_whatsapp'),
                        color: AppColors.success,
                        onTap: () => launchUrl(Uri.parse('https://wa.me/${whatsappDigits(phone)}'),
                            mode: LaunchMode.externalApplication),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // ── Payment + pilgrims ──
              _SheetCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (b['pay_state'] != null) payBadge(b, large: true),
                    if (b['pay_state'] == null && b['payment_status_label'] != null)
                      Row(
                        children: [
                          const Icon(Icons.payments_outlined, size: 20, color: AppColors.textSecondary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(t('booking_payment_label'),
                                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                          ),
                          paid
                              ? StatusPill.success('${b['payment_status_label']}')
                              : StatusPill.warning('${b['payment_status_label']}'),
                        ],
                      ),
                    if (b['pay_state'] == null && b['payment_mode_label'] != null && b['payment_mode_label'] != '—')
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 30, top: 4),
                        child: Text('${b['payment_mode_label']}',
                            style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                      ),
                    if (travelers.isNotEmpty) ...[
                      const Divider(height: 22),
                      Row(
                        children: [
                          const Icon(Icons.groups_outlined, size: 20, color: AppColors.textSecondary),
                          const SizedBox(width: 10),
                          Text('${t('booking_pilgrims_label')} (${travelers.length})',
                              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (var i = 0; i < travelers.length; i++)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(start: 30, top: 3),
                          child: Text('${i + 1}. ${travelers[i]['name'] ?? '—'}',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // ── Housing: current value + assign / change ──
              _SheetCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Column(
                  children: [
                    _AssignRow(
                      icon: Icons.apartment_outlined,
                      label: t('hotel_label'),
                      value: hotelId != null ? (hotelName ?? '—') : null,
                      emptyText: t('supervisor_none_selected'),
                      actionText: hotelId != null ? t('action_change') : t('action_assign'),
                      onAction: busy ? null : () => _showHotelOnlySheet(context, b),
                    ),
                    const Divider(height: 1),
                    _AssignRow(
                      icon: Icons.meeting_room_outlined,
                      label: t('room_word'),
                      value: room.isNotEmpty
                          ? '$room${b['room_capacity'] != null ? ' · ${b['room_capacity']} ${t('unit_person')}' : ''}'
                          : null,
                      emptyText: t('supervisor_none_selected'),
                      actionText: room.isNotEmpty ? t('action_change') : t('action_assign'),
                      onAction: busy || hotelId == null ? null : () => _showRoomOnlySheet(context, b),
                      onClear: busy || hotelId == null ? null : () => _run(() => state.clearBookingHotel(b['id'] as int)),
                    ),
                    const Divider(height: 1),
                    _AssignRow(
                      icon: Icons.directions_bus_outlined,
                      label: t('bus_word'),
                      value: busId != null ? (busNumber ?? '—') : null,
                      emptyText: t('supervisor_none_selected'),
                      actionText: busId != null ? t('action_change') : t('action_assign'),
                      onAction: busy ? null : () => _showBusAssignSheet(context, b),
                      onClear: busy || busId == null ? null : () => _run(() => state.clearBookingBus(b['id'] as int)),
                    ),
                  ],
                ),
              ),

              // ── Stay extension request from the pilgrim (2026-11-24) ──
              if (!busy && _pendingExtension(b) != null) ...[
                const SizedBox(height: 14),
                Builder(builder: (_) {
                  final e = _pendingExtension(b)!;
                  String n(dynamic v) => (v is num ? v : num.tryParse('$v') ?? 0).toStringAsFixed(0);
                  return _SheetCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          const Icon(Icons.event_repeat, size: 20, color: AppColors.accent),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text(t('extension_request_title'),
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                            '${e['days']} ${t('unit_days')} × ${e['persons']} ${t('unit_person')} × ${n(e['rate'])} = ${n(e['amount'])} ${e['currency'] ?? ''}',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                        if (e['is_family'] == true)
                          Text(t('extension_family_rate'),
                              style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                        const SizedBox(height: 4),
                        Text(t('extension_note'), style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                              onPressed: () => _run(() => state.decideBookingExtension(b['id'] as int, e['id'] as int, 'confirm')),
                              child: Text(t('action_confirm_extension')),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => _run(() => state.decideBookingExtension(b['id'] as int, e['id'] as int, 'reject')),
                              child: Text(t('action_reject')),
                            ),
                          ),
                        ]),
                      ],
                    ),
                  );
                }),
              ],

              // ── Extra room(s) for this booking (2026-11-08) ──
              // Only for staff who see money (owner / bookings.manage).
              if (!busy && b.containsKey('total_amount') && status != 'cancelled' && status != 'rejected') ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: () => _showAddRoomDialog(context, b),
                  icon: const Icon(Icons.bed_outlined, size: 18),
                  label: Text(t('action_add_room')),
                ),
                if (status == 'confirmed' && b['payment_status'] == 'partially_paid') ...[
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          content: Text(t('mark_remaining_paid_question')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('action_cancel'))),
                            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('action_confirm'))),
                          ],
                        ),
                      );
                      if (ok == true) _run(() => state.markBookingPaid(b['id'] as int));
                    },
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: Text(t('action_mark_remaining_paid')),
                  ),
                ],
              ],

              // ── booking-ticket-20261209: «التذكرة — عرض وتعديل» ──
              if (!busy && status != 'cancelled' && status != 'rejected') ...[
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () async {
                    final changed = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(builder: (_) => TicketEditScreen(bookingId: b['id'] as int)));
                    if (changed == true) {
                      await state.fetchBookings();
                      if (context.mounted) Navigator.of(context).pop();
                    }
                  },
                  icon: const Icon(Icons.confirmation_number_outlined, size: 18),
                  label: Text(t('ticket_edit_btn')),
                ),
              ],

              // ── ticket-chat-20261219: WhatsApp-style chat with the pilgrim ──
              if (!busy) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: const Color(0xFF008069)),
                  onPressed: () => openOfficeChat(context, b['id'] as int),
                  icon: const Icon(Icons.chat_outlined, size: 18),
                  label: const Text('محادثة العميل'),
                ),
              ],

              // ── office-commission-20261204: the pilgrim says the booking was made with us ──
              if (!busy && status == 'pending' && b['office_check_status'] == 'customer_yes') ...[
                const SizedBox(height: 14),
                _SheetCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.record_voice_over_outlined, size: 20, color: AppColors.success),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(t('office_check_title'),
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
                      ]),
                      const SizedBox(height: 6),
                      Text(t('office_check_body'), style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                      if (b['office_check_deadline'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                              '${t('office_check_deadline')}: ${'${b['office_check_deadline']}'.replaceFirst('T', ' ').substring(0, 16)}',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                        ),
                      const SizedBox(height: 10),
                      Row(children: [
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                            onPressed: () => _run(() => state.decideOfficeCheck(b['id'] as int, 'approve')),
                            child: Text(t('office_check_yes')),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                            onPressed: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  content: Text(t('office_check_no_question')),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('action_cancel'))),
                                    ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('action_confirm'))),
                                  ],
                                ),
                              );
                              if (ok == true) _run(() => state.decideOfficeCheck(b['id'] as int, 'reject'));
                            },
                            child: Text(t('office_check_no')),
                          ),
                        ),
                      ]),
                    ],
                  ),
                ),
              ],
              if (!busy && b['office_check_status'] == 'office_rejected') ...[
                const SizedBox(height: 10),
                Text(t('office_check_disputed'),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.danger)),
              ],

              // ── Booking decisions (pending only) ──
              if (busy)
                const Padding(padding: EdgeInsets.only(top: 18), child: Center(child: CircularProgressIndicator()))
              else if (status == 'pending') ...[
                const SizedBox(height: 16),
                // Booking without payment: the company collected the money
                // itself → mark it paid and confirm in one tap.
                // office-commission-20261204: «تم الحجز» for every unpaid booking (abandoned online payment too).
                if (!paid && b['payment_status'] != 'partially_paid') ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          content: Text(t('mark_paid_question')),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('action_cancel'))),
                            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t('action_confirm'))),
                          ],
                        ),
                      );
                      if (ok == true) _run(() => state.markBookingPaid(b['id'] as int));
                    },
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: Text(t('action_mark_paid_confirm')),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    // Paid online → plain confirm; unpaid → «تم الحجز» above does it.
                    if (paid) ...[
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _run(() => state.confirmBooking(b['id'] as int)),
                          child: Text(t('action_confirm_booking')),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                        onPressed: () => _run(() => state.cancelBooking(b['id'] as int)),
                        child: Text(t('action_cancel_booking')),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The pilgrim's pending «تمديد الإقامة» request on this booking, if any.
Map<String, dynamic>? _pendingExtension(Map<String, dynamic> b) {
  for (final e in (b['extensions'] as List<dynamic>? ?? const [])) {
    if (e is Map<String, dynamic> && e['status'] == 'pending') return e;
  }
  return null;
}

class _SheetCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const _SheetCard({required this.child, this.padding = const EdgeInsets.all(14)});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;
  const _RoundIconButton({required this.icon, required this.tooltip, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color.withValues(alpha: 0.12),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.all(10), child: Icon(icon, size: 20, color: color)),
        ),
      ),
    );
  }
}

/// One housing line: icon · label / current value · [assign|change] (· clear).
class _AssignRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final String emptyText;
  final String actionText;
  final VoidCallback? onAction;
  final VoidCallback? onClear;
  const _AssignRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.emptyText,
    required this.actionText,
    required this.onAction,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final done = value != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: done ? AppColors.primaryLight : AppColors.surface2,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: done ? AppColors.primary : AppColors.textMuted),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                const SizedBox(height: 2),
                Text(
                  value ?? emptyText,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: done ? FontWeight.w700 : FontWeight.w400,
                    color: done ? AppColors.text : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (done && onClear != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: context.read<AppState>().t('action_clear_assignment'),
              onPressed: onClear,
              icon: const Icon(Icons.close, size: 18, color: AppColors.textMuted),
            ),
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              backgroundColor: done ? Colors.transparent : AppColors.primaryLight,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              minimumSize: const Size(0, 34),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(actionText, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

/// wa.me wants the number in international form, digits only.
String whatsappDigits(String phone) => phone.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');

void _showHotelOnlySheet(BuildContext context, Map<String, dynamic> booking) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _HotelOnlySheet(booking: booking),
  );
}

/// تسكين الفندق بس — بدون رقم/سعة الغرفة. الاتنين إجراءان منفصلان في
/// الواجهة حسب طلب المستخدم، رغم إن الـ API بتاعهم واحد.
class _HotelOnlySheet extends StatefulWidget {
  final Map<String, dynamic> booking;
  const _HotelOnlySheet({required this.booking});

  @override
  State<_HotelOnlySheet> createState() => _HotelOnlySheetState();
}

class _HotelOnlySheetState extends State<_HotelOnlySheet> {
  int? hotelId;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    hotelId = widget.booking['hotel_id'] as int?;
    if (context.read<AppState>().saudiCities.isEmpty) {
      context.read<AppState>().fetchCompanyHotels();
    }
  }

  Future<void> _save() async {
    if (hotelId == null) {
      setState(() => error = context.read<AppState>().t('err_select_hotel'));
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final result = await context.read<AppState>().assignBookingHotel(
          bookingId: widget.booking['id'] as int,
          hotelId: hotelId!,
        );
    if (!mounted) return;
    setState(() => saving = false);
    if (result == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => error = result);
    }
  }

  Future<void> _addNewHotel() async {
    final newId = await showDialog<int>(context: context, builder: (ctx) => const _QuickAddHotelDialog());
    if (newId != null) setState(() => hotelId = newId);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('action_assign_hotel'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              if (error != null) ...[
                const SizedBox(height: 6),
                Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              ],
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: hotelId,
                      decoration: InputDecoration(labelText: t('hotel_label')),
                      items: state.bookingHotels.map((h) => DropdownMenuItem(value: h.id, child: Text(h.name))).toList(),
                      onChanged: (v) => setState(() => hotelId = v),
                    ),
                  ),
                  IconButton(
                    tooltip: t('action_add_new_hotel'),
                    onPressed: _addNewHotel,
                    icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: saving ? null : _save,
                child: saving
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(t('action_save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// إضافة فندق سريعة — بتظهر جوه شاشة تسكين الفندق لو الفندق المطلوب مش
/// موجود في القايمة، وبترجع id الفندق الجديد عشان يتحدد تلقائيًا.
class _QuickAddHotelDialog extends StatefulWidget {
  const _QuickAddHotelDialog();

  @override
  State<_QuickAddHotelDialog> createState() => _QuickAddHotelDialogState();
}

class _QuickAddHotelDialogState extends State<_QuickAddHotelDialog> {
  final nameCtrl = TextEditingController();
  final distanceCtrl = TextEditingController();
  int? cityId;
  int stars = 5;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final cities = context.read<AppState>().saudiCities;
    if (cities.isNotEmpty) cityId = cities.first.id;
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    distanceCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (nameCtrl.text.trim().isEmpty || cityId == null || distanceCtrl.text.trim().isEmpty) {
      setState(() => error = context.read<AppState>().t('err_hotel_fields_required'));
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final (newId, err) = await context.read<AppState>().quickAddHotelForBooking(
          name: nameCtrl.text.trim(),
          cityId: cityId!,
          stars: stars,
          distanceHaram: distanceCtrl.text.trim(),
        );
    if (!mounted) return;
    setState(() => saving = false);
    if (err == null) {
      Navigator.of(context).pop(newId);
    } else {
      setState(() => error = err);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    return AlertDialog(
      title: Text(t('add_hotel_title')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ...[
              Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              const SizedBox(height: 8),
            ],
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: t('field_hotel_name'))),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: cityId,
              decoration: InputDecoration(labelText: t('field_city')),
              items: state.saudiCities.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
              onChanged: (v) => setState(() => cityId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: stars,
              decoration: InputDecoration(labelText: t('field_star_count')),
              items: [5, 4, 3, 2, 1].map((s) => DropdownMenuItem(value: s, child: Text('$s ${t('unit_stars')}'))).toList(),
              onChanged: (v) => setState(() => stars = v ?? stars),
            ),
            const SizedBox(height: 12),
            TextField(controller: distanceCtrl, decoration: InputDecoration(labelText: t('field_distance_from_haram'))),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('action_cancel'))),
        ElevatedButton(
          onPressed: saving ? null : _save,
          child: saving
              ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(t('action_save')),
        ),
      ],
    );
  }
}

void _showRoomOnlySheet(BuildContext context, Map<String, dynamic> booking) {
  if (booking['hotel_id'] == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.read<AppState>().t('assign_hotel_first_hint'))),
    );
    return;
  }
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _RoomOnlySheet(booking: booking),
  );
}

/// تسكين الغرفة بس — بيفترض إن الفندق متسكن بالفعل ويبعت نفس الـ hotel_id
/// الحالي مع رقم/سعة الغرفة الجديدة.
class _RoomOnlySheet extends StatefulWidget {
  final Map<String, dynamic> booking;
  const _RoomOnlySheet({required this.booking});

  @override
  State<_RoomOnlySheet> createState() => _RoomOnlySheetState();
}

class _RoomOnlySheetState extends State<_RoomOnlySheet> {
  final roomCtrl = TextEditingController();
  final capacityCtrl = TextEditingController();
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    roomCtrl.text = widget.booking['room_number'] as String? ?? '';
    final capacity = widget.booking['room_capacity'];
    if (capacity != null) capacityCtrl.text = '$capacity';
  }

  @override
  void dispose() {
    roomCtrl.dispose();
    capacityCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final capacity = int.tryParse(capacityCtrl.text);
    if (roomCtrl.text.trim().isEmpty || capacity == null) {
      setState(() => error = context.read<AppState>().t('err_room_number_capacity_required'));
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final result = await context.read<AppState>().assignBookingHotel(
          bookingId: widget.booking['id'] as int,
          hotelId: widget.booking['hotel_id'] as int,
          roomNumber: roomCtrl.text.trim(),
          roomCapacity: capacity,
        );
    if (!mounted) return;
    setState(() => saving = false);
    if (result == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => error = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('action_assign_room'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              if (error != null) ...[
                const SizedBox(height: 6),
                Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              ],
              const SizedBox(height: 12),
              TextField(controller: roomCtrl, decoration: InputDecoration(labelText: t('field_room_number'))),
              const SizedBox(height: 12),
              TextField(
                controller: capacityCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: t('room_occupant_count_label')),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: saving ? null : _save,
                child: saving
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(t('action_save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _showBusAssignSheet(BuildContext context, Map<String, dynamic> booking) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _BusAssignSheet(booking: booking),
  );
}

class _BusAssignSheet extends StatefulWidget {
  final Map<String, dynamic> booking;
  const _BusAssignSheet({required this.booking});

  @override
  State<_BusAssignSheet> createState() => _BusAssignSheetState();
}

class _BusAssignSheetState extends State<_BusAssignSheet> {
  int? busId;
  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    busId = widget.booking['bus_id'] as int?;
  }

  Future<void> _save() async {
    if (busId == null) return;
    setState(() {
      saving = true;
      error = null;
    });
    final result = await context.read<AppState>().assignBookingBus(widget.booking['id'] as int, busId!);
    if (!mounted) return;
    setState(() => saving = false);
    if (result == null) {
      Navigator.of(context).pop();
    } else {
      setState(() => error = result);
    }
  }

  Future<void> _addNewBus() async {
    final newId = await showDialog<int>(context: context, builder: (ctx) => const _QuickAddBusDialog());
    if (newId != null) setState(() => busId = newId);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = state.t;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('action_assign_buses'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              if (error != null) ...[
                const SizedBox(height: 6),
                Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              ],
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: busId,
                      hint: Text(t('supervisor_none_selected')),
                      items: state.bookingBuses
                          .map((bus) => DropdownMenuItem(
                                value: bus.id,
                                child: Text(bus.company.isEmpty ? bus.number : '${bus.number} — ${bus.company}'),
                              ))
                          .toList(),
                      onChanged: (v) => setState(() => busId = v),
                    ),
                  ),
                  IconButton(
                    tooltip: t('add_bus_title'),
                    onPressed: _addNewBus,
                    icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: saving ? null : _save,
                child: saving
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Text(t('action_save')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// إضافة باص سريعة — بس رقم الباص (وسعة اختيارية)، مفيش شركة نقل مطلوبة.
/// بترجع id الباص الجديد عشان يتحدد تلقائيًا.
class _QuickAddBusDialog extends StatefulWidget {
  const _QuickAddBusDialog();

  @override
  State<_QuickAddBusDialog> createState() => _QuickAddBusDialogState();
}

class _QuickAddBusDialogState extends State<_QuickAddBusDialog> {
  final numberCtrl = TextEditingController();
  final plateCtrl = TextEditingController();
  final capacityCtrl = TextEditingController();
  bool saving = false;
  String? error;

  @override
  void dispose() {
    numberCtrl.dispose();
    capacityCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (numberCtrl.text.trim().isEmpty) {
      setState(() => error = context.read<AppState>().t('err_bus_number_required'));
      return;
    }

    setState(() {
      saving = true;
      error = null;
    });

    final (newBusId, busErr) = await context.read<AppState>().quickAddBusForBooking(
          busNumber: numberCtrl.text.trim(),
          plateNumber: plateCtrl.text.trim().isEmpty ? null : plateCtrl.text.trim(),
          capacity: int.tryParse(capacityCtrl.text.trim()),
        );

    if (!mounted) return;
    setState(() => saving = false);

    if (busErr == null) {
      Navigator.of(context).pop(newBusId);
    } else {
      setState(() => error = busErr);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    return AlertDialog(
      title: Text(t('add_bus_title')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error != null) ...[
              Text(error!, style: const TextStyle(fontSize: 12, color: AppColors.danger)),
              const SizedBox(height: 8),
            ],
            TextField(controller: numberCtrl, decoration: InputDecoration(labelText: t('field_name_or_plate'))),
            const SizedBox(height: 12),
            TextField(controller: plateCtrl, decoration: InputDecoration(labelText: t('field_plate_number'))),
            const SizedBox(height: 12),
            TextField(
              controller: capacityCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: t('field_capacity')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('action_cancel'))),
        ElevatedButton(
          onPressed: saving ? null : _save,
          child: saving
              ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(t('action_save')),
        ),
      ],
    );
  }
}

/// What a trip-level shortcut opens for one departure day.
enum PilgrimAction { bookings, rooms, hotel, bus, attendance }

/// From a program page: when the trip has more than one departure day in
/// the next two weeks, first ask which day; then open that day's pilgrims
/// for [action]. A single-day trip opens straight away.
Future<void> openPilgrimAction(BuildContext context, ApiTrip trip, PilgrimAction action) async {
  final days = trip.upcomingDays;
  String? day;
  if (days.length > 1) {
    day = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => _DayPickerSheet(trip: trip),
    );
    if (day == null) return; // dismissed
  } else if (days.length == 1) {
    day = days.first.date;
  }
  if (!context.mounted) return;
  final Widget screen = switch (action) {
    PilgrimAction.bookings => TripBookingsScreen(trip: trip, day: day),
    PilgrimAction.rooms => _ActionSelectionScreen(trip: trip, action: _TripAction.room, initialDay: day),
    PilgrimAction.hotel => _ActionSelectionScreen(trip: trip, action: _TripAction.hotel, initialDay: day),
    PilgrimAction.bus => _ActionSelectionScreen(trip: trip, action: _TripAction.bus, initialDay: day),
    PilgrimAction.attendance => _ActionSelectionScreen(trip: trip, action: _TripAction.attendance, initialDay: day),
  };
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
}

class _DayPickerSheet extends StatelessWidget {
  final ApiTrip trip;
  const _DayPickerSheet({required this.trip});

  @override
  Widget build(BuildContext context) {
    final t = context.watch<AppState>().t;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('choose_departure_day'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              Text(trip.title, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final d in trip.upcomingDays)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          width: 6,
                          height: 34,
                          decoration: BoxDecoration(
                            color: d.bookings > 0 ? AppColors.primary : AppColors.border,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        title: Text(departureDayLabel(context, d.date),
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                        subtitle: Text('${d.bookings} ${t('unit_booking')} · ${d.persons} ${t('unit_person')}'),
                        trailing: const ForwardChevron(),
                        onTap: () => Navigator.of(context).pop(d.date),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
