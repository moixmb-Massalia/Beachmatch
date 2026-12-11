import 'dart:ui';
import 'package:flutter/material.dart';
import '../services/weather_service.dart';
import '../theme/colors.dart';
import '../utils/l10n_helper.dart';

class BeachWeatherWidget extends StatelessWidget {
  final double latitude;
  final double longitude;
  final bool compact;

  const BeachWeatherWidget({
    super.key,
    required this.latitude,
    required this.longitude,
    this.compact = false,
  });

  String _getSandComfortText(BuildContext context, BeachWeatherData weather) {
    if (weather.temperature > 30 && weather.uvIndex > 6) {
      return AppL10n.tr(
        context,
        fr: "Sable très chaud ☀️",
        en: "Very hot sand ☀️",
        pt: "Areia muito quente ☀️",
        es: "Arena muy caliente ☀️",
        it: "Sabbia molto calda ☀️",
      );
    }
    if (weather.temperature >= 20) {
      return AppL10n.tr(
        context,
        fr: "Sable parfait 🏖️",
        en: "Perfect sand 🏖️",
        pt: "Areia perfeita 🏖️",
        es: "Arena perfecta 🏖️",
        it: "Sabbia perfetta 🏖️",
      );
    }
    return AppL10n.tr(
      context,
      fr: "Sable frais 🌊",
      en: "Cool sand 🌊",
      pt: "Areia fresca 🌊",
      es: "Arena fresca 🌊",
      it: "Sabbia fresca 🌊",
    );
  }

  String _getBeachConditionText(BuildContext context, BeachWeatherData weather) {
    if (weather.isIdeal) {
      return AppL10n.tr(
        context,
        fr: "Conditions idéales 🏖️",
        en: "Ideal conditions 🏖️",
        pt: "Condições ideais 🏖️",
        es: "Condiciones ideales 🏖️",
        it: "Condizioni ideali 🏖️",
      );
    }
    if (weather.isPlayable) {
      return AppL10n.tr(
        context,
        fr: "Vent modéré 🌬️",
        en: "Moderate wind 🌬️",
        pt: "Vento moderado 🌬️",
        es: "Viento moderado 🌬️",
        it: "Vento moderato 🌬️",
      );
    }
    return AppL10n.tr(
      context,
      fr: "Fortes rafales ⚠️",
      en: "Strong gusts ⚠️",
      pt: "Rajadas fortes ⚠️",
      es: "Ráfagas fuertes ⚠️",
      it: "Forti raffiche ⚠️",
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<BeachWeatherData?>(
      future: WeatherService.getWeather(latitude, longitude),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(color: Colors.white70, strokeWidth: 1.8),
                ),
                const SizedBox(width: 8),
                Text(
                  AppL10n.tr(
                    context,
                    fr: "Météo du sable...",
                    en: "Sand weather...",
                    pt: "Previsão na areia...",
                    es: "Clima en la arena...",
                    it: "Meteo sulla sabbia...",
                  ),
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ],
            ),
          );
        }

        final weather = snapshot.data;
        if (weather == null) return const SizedBox.shrink();

        final windColor = weather.isIdeal
            ? const Color(0xFF10B981) // Vert émeraude
            : (weather.isPlayable
                ? const Color(0xFFF59E0B) // Orange
                : const Color(0xFFEF4444)); // Rouge

        if (compact) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "${weather.temperature.round()}°C",
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: windColor.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: windColor.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.air_rounded, size: 12, color: windColor),
                      const SizedBox(width: 3),
                      Text(
                        "${weather.windSpeed.round()} km/h",
                        style: TextStyle(color: windColor, fontWeight: FontWeight.bold, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  // Icône & Température
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.gold.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.wb_sunny_rounded, color: AppColors.gold, size: 21),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              "${weather.temperature.round()}°C",
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _getSandComfortText(context, weather),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _getBeachConditionText(context, weather),
                          style: TextStyle(
                            color: windColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Pastille Vent
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: windColor.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: windColor.withValues(alpha: 0.6)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(Icons.air_rounded, size: 13, color: windColor),
                            const SizedBox(width: 3),
                            Text(
                              "${weather.windSpeed.round()} km/h",
                              style: TextStyle(
                                color: windColor,
                                fontWeight: FontWeight.w900,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          weather.windDirectionLabel,
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 9.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
