import 'package:cloud_firestore/cloud_firestore.dart';

class TournamentModel {
  final String id;
  final String name;
  final String club;
  final String location;
  final String dateString;
  final double distance;
  final String category; // e.g., BT250, BT1000
  
  // Nouveaux champs détaillés (optionnels)
  final String? address;
  final String? balls;
  final String? referee;
  final String? contactPhone;
  final String? contactEmail;
  final String? registrationType;
  final String? registrationUrl;
  final String? price;
  final String? scheduleDetails;
  final String? dotation;
  
  final String? country;
  final String? circuit;
  final bool isIndoor;
  final String? clubId;
  final List<String> formats;
  final String? status;
  
  // Geocoding cache in-memory & Firestore
  double? latitude;
  double? longitude;

  static const Map<String, int> _frenchMonths = {
    'janvier': 1, 'fevrier': 2, 'février': 2, 'mars': 3, 'avril': 4,
    'mai': 5, 'juin': 6, 'juillet': 7, 'aout': 8, 'août': 8,
    'septembre': 9, 'octobre': 10, 'novembre': 11, 'decembre': 12, 'décembre': 12
  };

  DateTime? get startDate => _parseDatePart(false);
  DateTime? get endDate => _parseDatePart(true);

  DateTime? _parseDatePart(bool getEnd) {
    if (dateString.isEmpty || dateString == 'Inconnue') return null;
    try {
      String s = dateString.trim();
      if (s.toLowerCase().startsWith('du ')) {
        s = s.substring(3).trim();
      }

      // 1. Format 'DD - DD Month YYYY' ex: '08 - 15 Novembre 2026'
      final mRangeSameMonth = RegExp(r'(\d{1,2})\s*[-–]\s*(\d{1,2})\s+([a-zA-ZÀ-ÿ]+)\s+(\d{4})').firstMatch(s);
      if (mRangeSameMonth != null) {
        final d1 = int.parse(mRangeSameMonth.group(1)!);
        final d2 = int.parse(mRangeSameMonth.group(2)!);
        final monthStr = mRangeSameMonth.group(3)!.toLowerCase();
        final year = int.parse(mRangeSameMonth.group(4)!);
        final m = _frenchMonths[monthStr];
        if (m != null) {
          final day = getEnd ? d2 : d1;
          return DateTime(year, m, day);
        }
      }

      // 2. Format 'DD Month - DD Month YYYY' ex: '31 Octobre - 01 Novembre 2026'
      final mRangeDiffMonth = RegExp(r'(\d{1,2})\s+([a-zA-ZÀ-ÿ]+)\s*[-–]\s*(\d{1,2})\s+([a-zA-ZÀ-ÿ]+)\s+(\d{4})').firstMatch(s);
      if (mRangeDiffMonth != null) {
        final d1 = int.parse(mRangeDiffMonth.group(1)!);
        final m1Str = mRangeDiffMonth.group(2)!.toLowerCase();
        final d2 = int.parse(mRangeDiffMonth.group(3)!);
        final m2Str = mRangeDiffMonth.group(4)!.toLowerCase();
        final year = int.parse(mRangeDiffMonth.group(5)!);
        final m1 = _frenchMonths[m1Str];
        final m2 = _frenchMonths[m2Str];
        if (m1 != null && m2 != null) {
          return getEnd ? DateTime(year, m2, d2) : DateTime(year, m1, d1);
        }
      }

      // 3. Format 'DD Month YYYY' ex: '15 Octobre 2026'
      final mSingle = RegExp(r'(\d{1,2})\s+([a-zA-ZÀ-ÿ]+)\s+(\d{4})').firstMatch(s);
      if (mSingle != null) {
        final d = int.parse(mSingle.group(1)!);
        final mStr = mSingle.group(2)!.toLowerCase();
        final year = int.parse(mSingle.group(3)!);
        final m = _frenchMonths[mStr];
        if (m != null) {
          return DateTime(year, m, d);
        }
      }

      String target = s;
      if (s.toLowerCase().contains(' au ')) {
        final parts = s.split(RegExp(r'\s+au\s+', caseSensitive: false));
        if (parts.length >= 2) {
          target = getEnd ? parts[1].trim() : parts[0].trim();
        }
      } else if (s.contains(' - ')) {
        final parts = s.split(' - ');
        if (parts.length >= 2) {
          target = getEnd ? parts[1].trim() : parts[0].trim();
        }
      }

      // Format DD/MM/YYYY or DD/MM/YY
      final frMatch = RegExp(r'(\d{1,2})/(\d{1,2})/(\d{2,4})').firstMatch(target);
      if (frMatch != null) {
        final day = int.parse(frMatch.group(1)!);
        final month = int.parse(frMatch.group(2)!);
        var year = int.parse(frMatch.group(3)!);
        if (year < 100) year += 2000;
        return DateTime(year, month, day);
      }

      // Format YYYY-MM-DD
      final isoMatch = RegExp(r'(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(target);
      if (isoMatch != null) {
        final year = int.parse(isoMatch.group(1)!);
        final month = int.parse(isoMatch.group(2)!);
        final day = int.parse(isoMatch.group(3)!);
        return DateTime(year, month, day);
      }
    } catch (_) {}
    return null;
  }

  bool get isPassed {
    final end = endDate ?? startDate;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // 🛡️ RÈGLE D'OR VERROUILLÉE :
    // Jamais d'archivage / statut passé si la date textuelle (endDate ou startDate) est future ou aujourd'hui !
    if (end != null && !end.isBefore(today)) {
      return false;
    }

    final s = (status ?? '').toUpperCase().trim();
    if (s == 'COMPLETED' || s == 'FINISHED' || s == 'TERMINÉ' || s == 'TERMINE') {
      return true;
    }
    if (end == null) return false;
    return end.isBefore(today);
  }

  bool get isItf =>
      id.startsWith('ITF_') ||
      circuit?.toUpperCase() == 'ITF' ||
      category.toUpperCase().contains('ITF') ||
      (registrationUrl ?? '').toLowerCase().contains('world.tennis') ||
      (registrationUrl ?? '').toLowerCase().contains('itftennis');

  String get city {
    if (location.isNotEmpty) return location.split(',').first.trim();
    if (club.isNotEmpty) return club;
    return 'France';
  }

  TournamentModel({
    required this.id,
    required this.name,
    required this.club,
    required this.location,
    required this.dateString,
    required this.distance,
    required this.category,
    this.address,
    this.balls,
    this.referee,
    this.contactPhone,
    this.contactEmail,
    this.registrationType,
    this.registrationUrl,
    this.price,
    this.scheduleDetails,
    this.dotation,
    this.country,
    this.circuit,
    this.isIndoor = false,
    this.clubId,
    this.formats = const ['DH', 'DD'],
    this.status,
    this.latitude,
    this.longitude,
  });

  factory TournamentModel.fromFirestore(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return TournamentModel.fromMap(data, doc.id);
  }

  factory TournamentModel.fromMap(Map<String, dynamic> data, String id) {
    double? lat;
    double? lng;
    if (data['latitude'] != null) {
      if (data['latitude'] is num) {
        lat = (data['latitude'] as num).toDouble();
      } else {
        lat = double.tryParse(data['latitude'].toString());
      }
    }
    if (data['longitude'] != null) {
      if (data['longitude'] is num) {
        lng = (data['longitude'] as num).toDouble();
      } else {
        lng = double.tryParse(data['longitude'].toString());
      }
    }

    double distance = 0.0;
    if (data['distance'] != null) {
      if (data['distance'] is num) {
        distance = (data['distance'] as num).toDouble();
      } else {
        distance = double.tryParse(data['distance'].toString()) ?? 0.0;
      }
    }

    List<String> formats = [];
    if (data['formats'] != null && data['formats'] is List) {
      for (final raw in (data['formats'] as List)) {
        final upper = raw.toString().toUpperCase().trim();
        if (upper == 'DH' || upper == 'DM' || upper.contains('DOUBLE HOMME') || upper.contains('HOMME') || upper.contains('MESSIEURS')) {
          if (!formats.contains('DH')) formats.add('DH');
        } else if (upper == 'DD' || upper == 'DF' || upper.contains('DOUBLE DAME') || upper.contains('DAME') || upper.contains('FEMME')) {
          if (!formats.contains('DD')) formats.add('DD');
        } else if (upper == 'DX' || upper.contains('MIXTE')) {
          if (!formats.contains('DX')) formats.add('DX');
        } else if (upper.contains('JEUNE') || upper.contains('U1')) {
          if (!formats.contains('Jeunes')) formats.add('Jeunes');
        } else if (raw.toString().isNotEmpty && !formats.contains(raw.toString())) {
          formats.add(raw.toString());
        }
      }
    }
    if (formats.isEmpty) {
      final nameUpper = (data['name'] ?? data['title'] ?? '').toString().toUpperCase();
      final catUpper = (data['category'] ?? data['level'] ?? '').toString().toUpperCase();

      // Règle spécifique Octobre Rose : dédié aux femmes, DD uniquement sauf si Mixte expressément mentionné
      if ((nameUpper.contains('ROSE') || catUpper.contains('ROSE')) && !nameUpper.contains('MIXTE') && !nameUpper.contains(' DX')) {
        formats.add('DD');
      } else {
        if (nameUpper.contains('MIXTE') || nameUpper.contains(' DX') || catUpper.contains('MIXTE')) formats.add('DX');
        if (nameUpper.contains('HOMMES') || nameUpper.contains(' DH') || nameUpper.contains(' DM') || nameUpper.contains('(DM') || catUpper.contains('HOMMES') || catUpper.contains('MESSIEURS')) formats.add('DH');
        if (nameUpper.contains('DAMES') || nameUpper.contains(' DD') || nameUpper.contains(' DF') || nameUpper.contains('(DF') || catUpper.contains('DAMES') || catUpper.contains('FEMMES')) formats.add('DD');
        if (nameUpper.contains('JEUNES') || catUpper.contains('JEUNES')) formats.add('Jeunes');
        if (formats.isEmpty) formats = ['DH', 'DD'];
      }
    }

    final rawIndoor = data['isIndoor'];
    final descLow = (data['description'] ?? '').toString().toLowerCase();
    final clubLow = (data['club'] ?? data['clubName'] ?? '').toString().toLowerCase();
    final bool resolvedIndoor = rawIndoor is bool
        ? rawIndoor
        : (clubLow.contains('indoor') || descLow.contains('complexe indoor'));

    return TournamentModel(
      id: id,
      name: data['name'] ?? data['title'] ?? '',
      club: data['club'] ?? data['clubName'] ?? '',
      location: data['location'] ?? data['city'] ?? '',
      dateString: data['dateString'] ?? (data['startDate'] != null ? '${data['startDate']}' : ''),
      distance: distance,
      category: data['category'] ?? data['level'] ?? '',
      address: data['address'],
      balls: data['balls'],
      referee: data['referee'],
      contactPhone: data['contactPhone'],
      contactEmail: data['contactEmail'],
      registrationType: data['registrationType'],
      registrationUrl: data['registrationUrl'],
      price: data['price']?.toString(),
      scheduleDetails: data['scheduleDetails'],
      dotation: (data['dotation'] ?? data['prizeMoney'] ?? data['prizes'])?.toString(),
      country: data['country'],
      circuit: data['circuit']?.toString(),
      isIndoor: resolvedIndoor,
      clubId: data['clubId'],
      formats: formats,
      status: data['status']?.toString(),
      latitude: lat,
      longitude: lng,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'club': club,
      'location': location,
      'dateString': dateString,
      'distance': distance,
      'category': category,
      'formats': formats,
      if (status != null) 'status': status,
      if (clubId != null) 'clubId': clubId,
      if (address != null) 'address': address,
      if (balls != null) 'balls': balls,
      if (referee != null) 'referee': referee,
      if (contactPhone != null) 'contactPhone': contactPhone,
      if (contactEmail != null) 'contactEmail': contactEmail,
      if (registrationType != null) 'registrationType': registrationType,
      if (registrationUrl != null) 'registrationUrl': registrationUrl,
      if (price != null) 'price': price,
      if (scheduleDetails != null) 'scheduleDetails': scheduleDetails,
      if (dotation != null) 'dotation': dotation,
      if (country != null) 'country': country,
      if (circuit != null) 'circuit': circuit,
      'isIndoor': isIndoor,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
    };
  }
}
