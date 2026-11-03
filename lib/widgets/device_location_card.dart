import 'package:flutter/material.dart';

import '../services/device_location_service.dart';

/// User-initiated, foreground-only location request and optional weather setup.
/// The callback is never invoked unless the user opts in and a real fix exists.
class DeviceLocationCard extends StatefulWidget {
  const DeviceLocationCard({
    super.key,
    this.onLocationReceived,
    this.locationService,
    this.isHindi = false,
    this.onWeatherRequested,
  });

  final Future<void> Function(double latitude, double longitude)?
  onLocationReceived;
  final DeviceLocationService? locationService;
  final bool isHindi;
  final Future<void> Function(double latitude, double longitude)?
  onWeatherRequested;

  @override
  State<DeviceLocationCard> createState() => _DeviceLocationCardState();
}

class _DeviceLocationCardState extends State<DeviceLocationCard> {
  late final DeviceLocationService _service =
      widget.locationService ?? DeviceLocationService();
  DeviceLocationFix? _fix;
  DeviceLocationException? _error;
  bool _busy = false;
  bool _shareWithWeather = false;
  bool _callbackFailed = false;

  Future<void> _requestLocation() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _fix = null;
      _callbackFailed = false;
    });
    try {
      final result = await _service.getCurrentLocation();
      if (!mounted) return;
      setState(() => _fix = result);
      if (_shareWithWeather && widget.onLocationReceived != null) {
        try {
          await widget.onLocationReceived!(result.latitude, result.longitude);
        } catch (_) {
          if (mounted) setState(() => _callbackFailed = true);
        }
      }
    } on DeviceLocationException catch (error) {
      if (mounted) setState(() => _error = error);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = const DeviceLocationException(
            DeviceLocationFailure.unavailable,
            'Could not get a location fix. Please try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSettings({required bool app}) async {
    // No settings intent is launched automatically; this handler is user-tapped.
    try {
      final opened = app
          ? await _service.openAppSettings()
          : await _service.openLocationSettings();
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open settings on this device.'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open settings on this device.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hi = widget.isHindi;
    final error = _error;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.my_location, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hi ? 'आपके फ़ोन का स्थान' : 'Device location',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              hi
                  ? 'बटन दबाने पर Android से location permission माँगी जाएगी। यह फ़ोन का स्थान है, ज़रूरी नहीं कि आपके खेत का हो। Background tracking नहीं होती।'
                  : 'Tap to ask Android for location permission. This is your device position, not necessarily your farm. No background tracking.',
              style: theme.textTheme.bodySmall,
            ),
            if (widget.onLocationReceived != null) ...[
              const SizedBox(height: 6),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _shareWithWeather,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _shareWithWeather = value ?? false),
                title: Text(
                  hi
                      ? 'स्थान app में सहेजें'
                      : 'Use these coordinates for weather setup',
                ),
                subtitle: Text(
                  hi ? 'अभी केवल फ़ोन पर; मौसम के लिए अलग अनुमति।' : 'Save locally only. Weather sharing is a separate action.',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _requestLocation,
                icon: _busy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.location_searching),
                label: Text(
                  _busy
                      ? (hi ? 'स्थान मिल रहा है…' : 'Getting location…')
                      : (hi
                            ? 'असली स्थान प्राप्त करें'
                            : 'Get device location'),
                ),
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              _StatusMessage(text: error.message, isError: true),
              if (error.failure ==
                  DeviceLocationFailure.permissionDeniedForever)
                TextButton.icon(
                  onPressed: () => _openSettings(app: true),
                  icon: const Icon(Icons.settings),
                  label: Text(hi ? 'App settings खोलें' : 'Open app settings'),
                ),
              if (error.failure == DeviceLocationFailure.servicesDisabled)
                TextButton.icon(
                  onPressed: () => _openSettings(app: false),
                  icon: const Icon(Icons.settings),
                  label: Text(
                    hi ? 'Location settings खोलें' : 'Open location settings',
                  ),
                ),
            ],
            if (_fix case final fix?) ...[
              const SizedBox(height: 12),
              _StatusMessage(
                text: hi
                    ? 'फ़ोन से स्थान मिला'
                    : 'Location fix received from this device',
                isError: false,
              ),
              const SizedBox(height: 8),
              _CoordinateLine(
                label: hi ? 'अक्षांश' : 'Latitude',
                value: fix.latitude,
              ),
              _CoordinateLine(
                label: hi ? 'देशांतर' : 'Longitude',
                value: fix.longitude,
              ),
              _CoordinateLine(
                label: hi ? 'अनुमानित सटीकता' : 'Reported accuracy',
                value: fix.accuracyMeters,
                suffix: 'm radius',
              ),
              Text(
                hi
                    ? 'सटीकता फ़ोन बताता है; approximate location कम सटीक हो सकती है।'
                    : 'Accuracy is reported by the device; approximate location may be less precise.',
                style: theme.textTheme.bodySmall,
              ),
              if (widget.onWeatherRequested != null) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.cloud_outlined),
                  label: Text(
                    hi
                        ? 'इस स्थान का खेत-मौसम देखें'
                        : 'Use this as my field weather location',
                  ),
                  onPressed: () =>
                      widget.onWeatherRequested!(fix.latitude, fix.longitude),
                ),
              ],
              if (_callbackFailed)
                const _StatusMessage(
                  text: 'Location was read, but weather setup could not be saved.',
                  isError: true,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CoordinateLine extends StatelessWidget {
  const _CoordinateLine({
    required this.label,
    required this.value,
    this.suffix = '°',
  });

  final String label;
  final double value;
  final String suffix;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 142,
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        Expanded(
          child: SelectableText(
            '${value.toStringAsFixed(6)} $suffix',
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontFeatures: const []),
          ),
        ),
      ],
    ),
  );
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage({required this.text, required this.isError});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          isError ? Icons.error_outline : Icons.check_circle_outline,
          size: 19,
          color: isError ? colors.error : colors.primary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: isError ? colors.error : null),
          ),
        ),
      ],
    );
  }
}
