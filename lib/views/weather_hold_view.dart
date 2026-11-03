import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/agrimind_state.dart';

class WeatherHoldView extends StatefulWidget {
  final AgriMindState state;
  const WeatherHoldView({super.key, required this.state});

  @override
  State<WeatherHoldView> createState() => _WeatherHoldViewState();
}

class _WeatherHoldViewState extends State<WeatherHoldView> {
  late int _simulatedRainProbability;
  late double _simulatedRainMm;

  @override
  void initState() {
    super.initState();
    _simulatedRainProbability = widget.state.rainProbability72h.clamp(0, 100);
    _simulatedRainMm = widget.state.rainForecastMm.clamp(0.0, 60.0);
  }

  Future<void> _refreshWeather() async {
    await widget.state.syncRealWeatherAndLocation();
    if (!mounted) return;
    setState(() {
      _simulatedRainProbability = widget.state.rainProbability72h.clamp(0, 100);
      _simulatedRainMm = widget.state.rainForecastMm.clamp(0.0, 60.0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final isHi = s.isHindi;
    final hasForecast = s.weatherTimeline.isNotEmpty;
    final isHold =
        hasForecast && s.rainProbability72h >= 60 && s.rainForecastMm >= 8.0;

    return Scaffold(
      backgroundColor: AppTheme.bgDark,
      appBar: AppBar(
        backgroundColor: AppTheme.surfaceDark,
        elevation: 0,
        title: Text(
          isHi ? "72h मौसम व वर्षा रोक (P3)" : "72h Weather & Rain Hold (P3)",
          style: const TextStyle(
            color: AppTheme.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            onPressed: s.isWeatherLoading ? null : _refreshWeather,
            icon: s.isWeatherLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.accentYellow,
                    ),
                  )
                : const Icon(Icons.sync_rounded, color: AppTheme.accentYellow),
            tooltip: isHi ? "मौसम अपडेट करें" : "Refresh Weather",
          ),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildRealGeoBanner(s, isHi),
            const SizedBox(height: 14),
            _buildHoldStatusCard(s, isHold, hasForecast, isHi),
            const SizedBox(height: 14),
            _buildRealForecastTimeline(s, isHi),
            const SizedBox(height: 14),
            _buildForecastTuner(s, isHi),
            const SizedBox(height: 14),
            _buildVerificationRuleCard(isHi),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildRealGeoBanner(AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(
        color: AppTheme.surfaceCard,
        borderColor: AppTheme.accentYellow.withValues(alpha: 0.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.accentYellow.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.location_on_rounded,
                  color: AppTheme.accentYellow,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Text(
                          isHi ? "मौसम स्थान:" : "WEATHER LOCATION:",
                          style: const TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.accentGreen.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            s.weatherTimeline.isEmpty
                                ? (isHi ? "सत्यापित नहीं" : "UNVERIFIED")
                                : (isHi ? "पूर्वानुमान" : "FORECAST"),
                            style: TextStyle(
                              color: s.weatherTimeline.isEmpty
                                  ? AppTheme.accentYellow
                                  : AppTheme.accentGreen,
                              fontSize: 8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "${s.weatherCity}, ${s.weatherRegion}",
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      s.hasWeatherLocation
                          ? 'Lat: ${s.weatherLat.toStringAsFixed(4)} • Lon: ${s.weatherLon.toStringAsFixed(4)}'
                          : (isHi
                                ? 'स्थान उपलब्ध नहीं'
                                : 'Location unavailable'),
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(color: AppTheme.borderSubtle, height: 1),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.thermostat_rounded,
                    size: 16,
                    color: Colors.orangeAccent,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    "${s.weatherTempC.toStringAsFixed(1)}°C",
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const Icon(
                    Icons.water_drop_rounded,
                    size: 16,
                    color: AppTheme.accentCyan,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    "${s.weatherHumidity}% RH",
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  const Icon(
                    Icons.wb_cloudy_rounded,
                    size: 16,
                    color: AppTheme.accentYellow,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    s.weatherCondition,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            s.weatherTimeline.isEmpty
                ? (isHi ? "स्रोत: अभी सत्यापित नहीं" : "Source: not verified")
                : "Source: ${s.weatherSource}",
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 9),
          ),
        ],
      ),
    );
  }

  Widget _buildHoldStatusCard(
    AgriMindState s,
    bool isHold,
    bool hasForecast,
    bool isHi,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(
        color: isHold ? AppTheme.surfaceCard : AppTheme.surfaceDark,
        borderColor: isHold ? AppTheme.accentYellow : AppTheme.borderLight,
        glow: isHold,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isHold
                      ? AppTheme.accentYellow.withValues(alpha: 0.2)
                      : AppTheme.surfaceCardHigh,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isHold
                        ? AppTheme.accentYellow
                        : AppTheme.borderSubtle,
                  ),
                ),
                child: Text(
                  !hasForecast
                      ? (isHi
                            ? "पूर्वानुमान सत्यापित नहीं"
                            : "FORECAST UNVERIFIED")
                      : (isHold
                            ? (isHi ? "सिंचाई होल्ड सक्रिय" : "IRRIGATION HOLD")
                            : (isHi
                                  ? "पूर्वानुमान सीमा के नीचे"
                                  : "BELOW HOLD THRESHOLD")),
                  style: TextStyle(
                    color: isHold
                        ? AppTheme.accentYellow
                        : AppTheme.accentGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                "RAIN PROB: ${s.rainProbability72h}%",
                style: TextStyle(
                  color: s.rainProbability72h >= 60
                      ? AppTheme.accentYellow
                      : AppTheme.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            !hasForecast
                ? (isHi
                      ? "किसी सत्यापित पूर्वानुमान के बिना मौसम-आधारित सिंचाई अनुमति नहीं दी जा सकती। अपडेट करें या मानों को केवल मैनुअल सिमुलेशन मानें।"
                      : "No verified forecast is available. Do not treat these values as permission to irrigate; refresh weather or use the sliders only as a manual simulation.")
                : (isHold
                      ? (isHi
                            ? "पूर्वानुमान सीमा पार हुई (${s.rainProbability72h}% संभावना, ${s.rainForecastMm.toStringAsFixed(0)} मिमी)। यह मौसम अलर्ट है; उपकरण पर पंप रोकना यहां से सत्यापित नहीं है।"
                            : "Forecast threshold crossed (${s.rainProbability72h}% probability, ${s.rainForecastMm.toStringAsFixed(0)}mm). This is a weather alert; pump inhibition by hardware is not verified here.")
                      : (isHi
                            ? "पूर्वानुमान होल्ड सीमा से नीचे है। उपकरण कनेक्टिविटी और खेत की स्थिति अलग से जांचें।"
                            : "Forecast is below the hold threshold. Verify field conditions and hardware separately before irrigation.")),
            style: const TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildMetricTile(
                  isHi ? "अनुमानित बचत" : "Estimated Avoided Volume",
                  "Not measured",
                  AppTheme.accentCyan,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMetricTile(
                  isHi ? "अनुमानित कुल वर्षा" : "Forecasted Rainfall",
                  "${s.rainForecastMm.toStringAsFixed(1)} mm",
                  AppTheme.accentYellow,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRealForecastTimeline(AgriMindState s, bool isHi) {
    final points = s.weatherTimeline;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceDark),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                isHi
                    ? "72-घंटे वास्तविक मौसम टाइमलाइन"
                    : "72-HOUR FORECAST TIMELINE",
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
              const Icon(
                Icons.satellite_alt_outlined,
                size: 14,
                color: AppTheme.accentCyan,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (points.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  isHi
                      ? "पूर्वानुमान उपलब्ध नहीं — अपडेट करें"
                      : "No forecast available — refresh weather",
                  style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 12,
                  ),
                ),
              ),
            )
          else
            SizedBox(
              height: 110,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: points.length,
                itemBuilder: (context, idx) {
                  final p = points[idx];
                  return Container(
                    width: 72,
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceCard,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: p.rainProbPercent >= 50
                            ? AppTheme.accentYellow.withValues(alpha: 0.6)
                            : AppTheme.borderSubtle,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          p.time,
                          style: const TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Icon(
                          p.rainProbPercent >= 50
                              ? Icons.thunderstorm_outlined
                              : (p.rainProbPercent >= 20
                                    ? Icons.cloud_queue_rounded
                                    : Icons.wb_sunny_outlined),
                          size: 18,
                          color: p.rainProbPercent >= 50
                              ? AppTheme.accentYellow
                              : AppTheme.accentGreen,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          "${p.rainProbPercent}%",
                          style: TextStyle(
                            color: p.rainProbPercent >= 50
                                ? AppTheme.accentYellow
                                : AppTheme.accentCyan,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          "${p.tempC.toStringAsFixed(0)}°C",
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildForecastTuner(AgriMindState s, bool isHi) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.glassBox(color: AppTheme.surfaceCard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isHi
                ? "मैनुअल वर्षा सिमुलेशन (पूर्वानुमान नहीं)"
                : "MANUAL RAIN SIMULATION (NOT A FORECAST)",
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 12),

          // Rain probability slider
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                isHi
                    ? "वर्षा संभाव्यता (Rain Probability)"
                    : "Precipitation Probability",
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 12,
                ),
              ),
              Text(
                "$_simulatedRainProbability%",
                style: const TextStyle(
                  color: AppTheme.accentYellow,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            value: _simulatedRainProbability.toDouble(),
            min: 0,
            max: 100,
            activeColor: AppTheme.accentYellow,
            onChanged: (val) =>
                setState(() => _simulatedRainProbability = val.toInt()),
          ),

          const SizedBox(height: 8),

          // Expected Rain mm slider
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                isHi
                    ? "अनुमानित वर्षा (Expected Rain)"
                    : "Expected Rainfall Volume",
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 12,
                ),
              ),
              Text(
                "${_simulatedRainMm.toStringAsFixed(0)} mm",
                style: const TextStyle(
                  color: AppTheme.accentCyan,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            value: _simulatedRainMm,
            min: 0,
            max: 60,
            activeColor: AppTheme.accentCyan,
            onChanged: (val) => setState(() => _simulatedRainMm = val),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricTile(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerificationRuleCard(bool isHi) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppTheme.accentCyan, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isHi
                  ? 'पूर्वानुमान वास्तविक वर्षा का माप नहीं है। सिंचाई से पहले ताज़ी मिट्टी की नमी और खेत की स्थिति जांचें। इस बिल्ड में सुबह 06:00 बजे स्वचालित जांच या बिना पुष्टि सिंचाई शुरू करने की सुविधा नहीं है।'
                  : 'A forecast is not measured rainfall. Check fresh soil readings and field conditions before irrigation. This build has no scheduled 06:00 check or unattended automatic irrigation restart.',
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
