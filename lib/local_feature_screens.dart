import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'controllers/farm_profile_controller.dart';
import 'controllers/pi_controller.dart';

const _green = Color(0xFF173D30);
const _ink = Color(0xFF20372E);
const _muted = Color(0xFF6A786F);
const _line = Color(0xFFE4EAE2);

class MultiFieldScreen extends StatelessWidget {
  const MultiFieldScreen({
    required this.profile,
    required this.controller,
    required this.onSetup,
    required this.onPump,
    super.key,
  });

  final FarmProfileController profile;
  final PiController controller;
  final VoidCallback onSetup;
  final VoidCallback onPump;

  Future<void> _edit(BuildContext context, {FarmField? field}) async {
    final edited = await showDialog<FarmField>(
      context: context,
      builder: (_) => FarmFieldEditorDialog(field: field),
    );
    if (edited == null) return;
    try {
      await profile.saveField(edited);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Field saved on this device.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content:
                  Text(error.toString().replaceFirst('FormatException: ', ''))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final fields = profile.profile.allFields;
    final current = profile.profile.activeField;
    final snapshot = controller.snapshot;
    final fresh = controller.connected && snapshot?.hasFreshTimestamp == true;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          child: Row(children: [
            const Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('My fields',
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: _ink)),
                    SizedBox(height: 3),
                    Text('Choose a field or add another one',
                        style: TextStyle(color: _muted, fontSize: 12.5)),
                  ]),
            ),
            IconButton(
              tooltip: 'Connect farm controller',
              onPressed: onSetup,
              icon: const Icon(Icons.settings_outlined),
              style: IconButton.styleFrom(
                  backgroundColor: Colors.white, foregroundColor: _green),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (fields.isEmpty)
              _Notice(
                text:
                    'Add your first field with its crop and location. Weather can use the place name or an optional GPS pin.',
                icon: Icons.location_on_outlined,
              )
            else ...[
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: _FieldCard(
                    field: field,
                    selected: field.id == current.id,
                    onTap: () => profile.selectField(field.id),
                    onEdit: () => _edit(context, field: field),
                    onDelete: () => _remove(context, field),
                  ),
                ),
              const SizedBox(height: 7),
              Row(children: [
                Expanded(
                    child: _MiniMetric(
                        label: 'Crop',
                        value:
                            current.crop.isEmpty ? 'Not added' : current.crop,
                        icon: Icons.grass_outlined)),
                const SizedBox(width: 9),
                Expanded(
                    child: _MiniMetric(
                        label: 'Area',
                        value: current.areaAcres.isEmpty
                            ? 'Not added'
                            : '${current.areaAcres} acres',
                        icon: Icons.square_foot_outlined)),
              ]),
              const SizedBox(height: 10),
              _MiniMetric(
                  label: 'Field location',
                  value: current.location.isEmpty
                      ? (current.hasCoordinates ? 'GPS pin saved' : 'Not added')
                      : current.location,
                  icon: Icons.place_outlined,
                  wide: true),
              const SizedBox(height: 16),
              const Text('Latest soil readings',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: _MiniMetric(
                        label: 'Soil • 15 cm',
                        value: fresh && snapshot?.soilMoisture15cm != null
                            ? '${snapshot!.soilMoisture15cm!.toStringAsFixed(1)}%'
                            : 'No fresh reading',
                        icon: Icons.water_drop_outlined)),
                const SizedBox(width: 9),
                Expanded(
                    child: _MiniMetric(
                        label: 'Soil • 30 cm',
                        value: fresh && snapshot?.soilMoisture30cm != null
                            ? '${snapshot!.soilMoisture30cm!.toStringAsFixed(1)}%'
                            : 'No fresh reading',
                        icon: Icons.layers_outlined)),
              ]),
              const SizedBox(height: 9),
              const _Notice(
                  text:
                      'These readings are not linked to one field. They are general readings from the farm controller.',
                  icon: Icons.info_outline),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _edit(context),
                icon: const Icon(Icons.add_rounded),
                label: Text(fields.isEmpty
                    ? 'Add your first field'
                    : 'Add another field'),
              ),
            ),
            if (fields.isNotEmpty) ...[
              const SizedBox(height: 9),
              OutlinedButton.icon(
                onPressed: onPump,
                icon: const Icon(Icons.water_drop_outlined),
                label: const Text('Pump safety and status'),
                style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48)),
              ),
            ],
            const SizedBox(height: 10),
            const _Notice(
                text:
                    'Field details, including map pins, are saved on this phone. They are backed up only if you turn on private backup in Farm tools.',
                icon: Icons.lock_outline),
          ]),
        ),
      ],
    );
  }

  Future<void> _remove(BuildContext context, FarmField field) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this field?'),
        content: const Text(
            'This also deletes soil-test records saved for this field on this phone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (confirmed == true) await profile.removeField(field.id);
  }
}

class FarmFieldEditorDialog extends StatefulWidget {
  const FarmFieldEditorDialog({this.field, super.key});
  final FarmField? field;

  @override
  State<FarmFieldEditorDialog> createState() => _FarmFieldEditorDialogState();
}

class _FarmFieldEditorDialogState extends State<FarmFieldEditorDialog> {
  late final TextEditingController _name;
  late final TextEditingController _crop;
  late final TextEditingController _area;
  late final TextEditingController _location;
  late double? _latitude;
  late double? _longitude;
  bool _locating = false;
  String? _locationError;

  @override
  void initState() {
    super.initState();
    final field = widget.field ?? const FarmField(id: '');
    _name = TextEditingController(text: field.name);
    _crop = TextEditingController(text: field.crop);
    _area = TextEditingController(text: field.areaAcres);
    _location = TextEditingController(text: field.location);
    _latitude = field.latitude;
    _longitude = field.longitude;
  }

  @override
  void dispose() {
    _name.dispose();
    _crop.dispose();
    _area.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _captureLocation() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Turn on phone location services and try again.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(
            'Location permission is needed only to save this field pin.');
      }
      final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.medium,
              timeLimit: Duration(seconds: 20)));
      if (!mounted) return;
      setState(() {
        _latitude = position.latitude;
        _longitude = position.longitude;
      });
    } catch (error) {
      if (mounted) {
        setState(() =>
            _locationError = error.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.field == null ? 'Add a field' : 'Edit field'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Field name')),
            const SizedBox(height: 9),
            TextField(
                controller: _crop,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Main crop')),
            const SizedBox(height: 9),
            TextField(
                controller: _area,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Area (acres)')),
            const SizedBox(height: 9),
            TextField(
                controller: _location,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                    labelText: 'Village / town for weather')),
            const SizedBox(height: 6),
            Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                    onPressed: _locating ? null : _captureLocation,
                    icon: _locating
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location),
                    label: Text(_latitude == null
                        ? 'Use phone location for this field'
                        : 'Update field GPS pin'))),
            if (_latitude != null && _longitude != null)
              Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                      'Pin saved: ${_latitude!.toStringAsFixed(5)}, ${_longitude!.toStringAsFixed(5)}',
                      style: const TextStyle(fontSize: 11, color: _muted))),
            if (_locationError != null)
              Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_locationError!,
                      style: const TextStyle(fontSize: 11, color: Colors.red))),
            const SizedBox(height: 6),
            const Text(
                'Location is requested only when you tap the GPS button. It is stored on this phone and used for field weather.',
                style: TextStyle(fontSize: 11, color: _muted, height: 1.35)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () {
                final now = DateTime.now().microsecondsSinceEpoch;
                Navigator.pop(
                    context,
                    FarmField(
                        id: widget.field?.id ?? 'field-$now',
                        name: _name.text,
                        crop: _crop.text,
                        areaAcres: _area.text,
                        location: _location.text,
                        latitude: _latitude,
                        longitude: _longitude));
              },
              child: const Text('Save field')),
        ],
      );
}

class SoilTestRecordsSection extends StatefulWidget {
  const SoilTestRecordsSection({required this.profile, super.key});
  final FarmProfileController profile;

  @override
  State<SoilTestRecordsSection> createState() => _SoilTestRecordsSectionState();
}

class _SoilTestRecordsSectionState extends State<SoilTestRecordsSection> {
  Future<void> _add() async {
    if (widget.profile.profile.allFields.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Add a field before recording a soil test.')));
      return;
    }
    final record = await showDialog<SoilTestRecord>(
        context: context,
        builder: (_) => _SoilTestDialog(profile: widget.profile));
    if (record == null) return;
    try {
      await widget.profile.addSoilTest(record);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content:
                Text(error.toString().replaceFirst('FormatException: ', ''))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile.profile;
    final fieldsById = {for (final field in profile.allFields) field.id: field};
    final records = widget.profile.soilTests;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(19)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.science_outlined, color: _green),
          const SizedBox(width: 9),
          const Expanded(
              child: Text('Soil-test records',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
          IconButton(
              onPressed: _add,
              tooltip: 'Add soil test',
              icon: const Icon(Icons.add_circle_outline, color: _green)),
        ]),
        const SizedBox(height: 4),
        const Text(
            'Manual or lab values you choose to enter. They stay on this phone unless private cloud backup is enabled.',
            style: TextStyle(color: _muted, fontSize: 11.5, height: 1.35)),
        const SizedBox(height: 10),
        if (records.isEmpty)
          const Text('No soil tests saved yet. Tap + to record a result.',
              style: TextStyle(color: _muted, fontSize: 12.5))
        else
          for (final record in records.take(12))
            _SoilRecordTile(
                record: record,
                fieldName: fieldsById[record.fieldId]?.name ?? 'Removed field',
                onDelete: () => widget.profile.deleteSoilTest(record.id)),
        if (records.length > 12)
          Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Text(
                  '${records.length - 12} older records saved on this device.',
                  style: const TextStyle(color: _muted, fontSize: 11))),
      ]),
    );
  }
}

class _SoilTestDialog extends StatefulWidget {
  const _SoilTestDialog({required this.profile});
  final FarmProfileController profile;
  @override
  State<_SoilTestDialog> createState() => _SoilTestDialogState();
}

class _SoilTestDialogState extends State<_SoilTestDialog> {
  late String _fieldId = widget.profile.profile.activeField.id;
  late final _depth = TextEditingController();
  late final _moisture = TextEditingController();
  late final _ph = TextEditingController();
  late final _ec = TextEditingController();
  late final _nitrogen = TextEditingController();
  late final _phosphorus = TextEditingController();
  late final _potassium = TextEditingController();
  late final _notes = TextEditingController();

  @override
  void dispose() {
    _depth.dispose();
    _moisture.dispose();
    _ph.dispose();
    _ec.dispose();
    _nitrogen.dispose();
    _phosphorus.dispose();
    _potassium.dispose();
    _notes.dispose();
    super.dispose();
  }

  Widget _numeric(TextEditingController controller, String label) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label)));

  @override
  Widget build(BuildContext context) {
    final fields = widget.profile.profile.allFields;
    return AlertDialog(
      title: const Text('Add soil-test record'),
      content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
                initialValue: fields.any((field) => field.id == _fieldId)
                    ? _fieldId
                    : fields.first.id,
                decoration: const InputDecoration(labelText: 'Field'),
                items: fields
                    .map((field) => DropdownMenuItem(
                        value: field.id,
                        child: Text(
                            field.name.isEmpty ? 'Unnamed field' : field.name)))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _fieldId = value);
                }),
            const SizedBox(height: 8),
            _numeric(_depth, 'Sample depth (cm)'),
            _numeric(_moisture, 'Soil moisture (%)'),
            _numeric(_ph, 'pH'),
            _numeric(_ec, 'EC (optional, unit as reported)'),
            _numeric(_nitrogen, 'Nitrogen (optional)'),
            _numeric(_phosphorus, 'Phosphorus (optional)'),
            _numeric(_potassium, 'Potassium (optional)'),
            TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                decoration:
                    const InputDecoration(labelText: 'Notes / lab reference')),
            const SizedBox(height: 7),
            const Text(
                'Values are stored as entered; units and local agronomy interpretation remain your responsibility.',
                style: TextStyle(color: _muted, fontSize: 10.5, height: 1.35)),
          ]))),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.pop(
                context,
                SoilTestRecord(
                    id: 'soil-${DateTime.now().microsecondsSinceEpoch}',
                    fieldId: _fieldId,
                    createdAt: DateTime.now(),
                    depthCm: _depth.text,
                    moisturePercent: _moisture.text,
                    ph: _ph.text,
                    ec: _ec.text,
                    nitrogen: _nitrogen.text,
                    phosphorus: _phosphorus.text,
                    potassium: _potassium.text,
                    notes: _notes.text)),
            child: const Text('Save record'))
      ],
    );
  }
}

class _SoilRecordTile extends StatelessWidget {
  const _SoilRecordTile(
      {required this.record, required this.fieldName, required this.onDelete});
  final SoilTestRecord record;
  final String fieldName;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) {
    final date =
        '${record.createdAt.day.toString().padLeft(2, '0')}/${record.createdAt.month.toString().padLeft(2, '0')}/${record.createdAt.year}';
    final metrics = <String>[];
    if (record.ph.isNotEmpty) metrics.add('pH ${record.ph}');
    if (record.moisturePercent.isNotEmpty) {
      metrics.add('Moisture ${record.moisturePercent}%');
    }
    if (record.depthCm.isNotEmpty) metrics.add('${record.depthCm} cm');
    if (record.nitrogen.isNotEmpty ||
        record.phosphorus.isNotEmpty ||
        record.potassium.isNotEmpty) {
      metrics.add(
          'N-P-K ${record.nitrogen.isEmpty ? '—' : record.nitrogen}/${record.phosphorus.isEmpty ? '—' : record.phosphorus}/${record.potassium.isEmpty ? '—' : record.potassium}');
    }
    return Padding(
        padding: const EdgeInsets.only(top: 7),
        child: Container(
            padding: const EdgeInsets.fromLTRB(11, 10, 4, 10),
            decoration: BoxDecoration(
                color: const Color(0xFFF7F9F5),
                borderRadius: BorderRadius.circular(13)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.science_outlined, size: 18, color: _green),
              const SizedBox(width: 8),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text('$fieldName · $date',
                        style: const TextStyle(
                            fontSize: 11,
                            color: _muted,
                            fontWeight: FontWeight.w700)),
                    if (metrics.isNotEmpty)
                      Text(metrics.join('  ·  '),
                          style: const TextStyle(
                              fontSize: 12, color: _ink, height: 1.4)),
                    if (record.notes.trim().isNotEmpty)
                      Text(record.notes,
                          style: const TextStyle(
                              fontSize: 11, color: _muted, height: 1.35))
                  ])),
              IconButton(
                  tooltip: 'Delete this soil record',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline,
                      size: 18, color: _muted)),
            ])));
  }
}

class HardwareStatusScreen extends StatelessWidget {
  const HardwareStatusScreen({required this.controller, super.key});
  final PiController controller;
  @override
  Widget build(BuildContext context) {
    final data = controller.snapshot;
    final fresh = controller.connected && data?.hasFreshTimestamp == true;
    return ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Equipment status',
          style: TextStyle(
              fontSize: 20, fontWeight: FontWeight.w900, color: _ink)),
      const SizedBox(height: 5),
      const Text(
          'What the farm controller last reported. The app cannot confirm that equipment is physically working.',
          style: TextStyle(color: _muted, fontSize: 14, height: 1.45)),
      const SizedBox(height: 14),
      _StatusCard(
          icon: Icons.water_drop_outlined,
          title: 'Pump',
          status: fresh
              ? (data!.pumpOutputVerified
                  ? 'Controller confirms pump output'
                  : 'Pump operation not confirmed')
              : 'No recent update',
          detail: fresh
              ? (data!.pumpStateKnown
                  ? 'Reported pump state: ${data.pumpState}'
                  : 'Pump state not confirmed')
              : 'Connect the farm controller to see an update.',
          warning: !fresh || data?.pumpOutputVerified != true),
      const SizedBox(height: 9),
      _StatusCard(
          icon: Icons.health_and_safety_outlined,
          title: 'Safety checks',
          status: !fresh
              ? 'Not confirmed'
              : (data!.safetyLatched || !data.interlocksOk
                  ? 'Attention required'
                  : 'Controller reports checks passed'),
          detail: !fresh
              ? 'Current safety-lock and safety-check information is not available.'
              : 'Safety lock: ${data!.safetyLatched ? 'on' : 'off'} · Safety checks: ${data.interlocksOk ? 'reported as passed' : 'not passed or not confirmed'}',
          warning: !fresh ||
              data?.safetyLatched == true ||
              data?.interlocksOk != true),
      const SizedBox(height: 9),
      _StatusCard(
          icon: Icons.sensors_outlined,
          title: 'Soil moisture',
          status: fresh ? 'Recent update' : 'No recent reading',
          detail: fresh
              ? '15 cm: ${data!.soilMoisture15cm?.toStringAsFixed(1) ?? '—'}% · 30 cm: ${data.soilMoisture30cm?.toStringAsFixed(1) ?? '—'}%'
              : 'No soil reading is available.',
          warning: !fresh ||
              (data?.soilMoisture15cm == null &&
                  data?.soilMoisture30cm == null)),
      const SizedBox(height: 9),
      _StatusCard(
          icon: Icons.videocam_outlined,
          title: 'Camera',
          status: fresh && data!.cameraConnected
              ? 'Controller says connected'
              : 'Not confirmed',
          detail: fresh && data!.detectionAvailable
              ? 'Animal watch is reported as ready'
              : 'Camera or animal watch is not active.',
          warning: !fresh || data?.cameraConnected != true),
      if (fresh && data!.faults.isNotEmpty) ...[
        const SizedBox(height: 12),
        _Notice(
            text: 'Controller warnings: ${data.faults.join(', ')}',
            icon: Icons.warning_amber_rounded,
            warning: true),
      ],
      const SizedBox(height: 14),
      FilledButton.icon(
          onPressed: controller.busy ? null : controller.refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Refresh controller status')),
      const SizedBox(height: 9),
      const _Notice(
          text:
              'This page only shows controller reports. It does not test wiring, clear safety locks, calibrate sensors or run the pump.',
          icon: Icons.lock_outline,
          warning: true),
    ]);
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard(
      {required this.icon,
      required this.title,
      required this.status,
      required this.detail,
      required this.warning});
  final IconData icon;
  final String title;
  final String status;
  final String detail;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(16)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: warning ? const Color(0xFF9B6529) : _green),
        const SizedBox(width: 10),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 3),
          Text(status,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: warning ? const Color(0xFF8A5A26) : _green)),
          const SizedBox(height: 3),
          Text(detail,
              style: const TextStyle(fontSize: 13, color: _muted, height: 1.45))
        ]))
      ]));
}

class _FieldCard extends StatelessWidget {
  const _FieldCard(
      {required this.field,
      required this.selected,
      required this.onTap,
      required this.onEdit,
      required this.onDelete});
  final FarmField field;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) => Material(
      color: selected ? const Color(0xFFEAF1E6) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 5, 12),
              decoration: BoxDecoration(
                  border: Border.all(color: selected ? _green : _line),
                  borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                    color: _green, size: 20),
                const SizedBox(width: 9),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(field.name.isEmpty ? 'Unnamed field' : field.name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, color: _ink)),
                      Text(
                          [
                            if (field.crop.isNotEmpty) field.crop,
                            if (field.location.isNotEmpty)
                              field.location
                            else if (field.hasCoordinates)
                              'GPS pin saved'
                          ].join(' · ').ifEmpty('Add crop and location'),
                          style: const TextStyle(fontSize: 12.5, color: _muted))
                    ])),
                IconButton(
                    tooltip: 'Edit field',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 19)),
                IconButton(
                    tooltip: 'Remove field',
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline,
                        size: 19, color: _muted))
              ]))));
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric(
      {required this.label,
      required this.value,
      required this.icon,
      this.wide = false});
  final String label;
  final String value;
  final IconData icon;
  final bool wide;
  @override
  Widget build(BuildContext context) => Container(
      width: wide ? double.infinity : null,
      constraints: const BoxConstraints(minHeight: 82),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(15)),
      child: Row(children: [
        Icon(icon, size: 19, color: _green),
        const SizedBox(width: 8),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 12, color: _muted)),
          Text(value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w800, color: _ink))
        ]))
      ]));
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.icon, this.warning = false});
  final String text;
  final IconData icon;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: warning ? const Color(0xFFFFF2E0) : const Color(0xFFEAF0E5),
          borderRadius: BorderRadius.circular(14)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 17, color: warning ? const Color(0xFF87551F) : _green),
        const SizedBox(width: 8),
        Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: warning ? const Color(0xFF87551F) : _green)))
      ]));
}

extension _NonEmptyString on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
