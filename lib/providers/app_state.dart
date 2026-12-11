import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user.dart';
import '../models/court.dart';
import '../models/match.dart';
import '../models/tournament.dart';

String translateAuthError(String code) {
  switch (code) {
    case 'email-already-in-use':
      return 'Cette adresse email est déjà utilisée.';
    case 'invalid-email':
      return 'Adresse email invalide.';
    case 'operation-not-allowed':
      return 'Opération non autorisée.';
    case 'weak-password':
      return 'Le mot de passe est trop faible.';
    case 'user-disabled':
      return 'Ce compte a été désactivé.';
    case 'user-not-found':
      return 'Aucun compte trouvé avec cet email.';
    case 'wrong-password':
      return 'Mot de passe incorrect.';
    case 'invalid-credential':
      return 'Email ou mot de passe incorrect.';
    case 'popup-closed-by-user':
      return 'La fenêtre de connexion a été fermée.';
    case 'popup-blocked':
      return 'La fenêtre de connexion a été bloquée par le navigateur. Veuillez autoriser les pop-ups.';
    case 'account-exists-with-different-credential':
      return 'Un compte existe déjà avec cette adresse email via un autre mode de connexion.';
    case 'network-request-failed':
      return 'Erreur de connexion réseau.';
    default:
      return 'Une erreur est survenue ($code).';
  }
}

class AppState extends ChangeNotifier {
  AppState() {
    _loadSavedLocale();
    _determinePosition();
    // Chargement immédiat et résilient de TOUTES les données (tournois, terrains, matchs) pour visiteurs et connectés
    loadData();

    if (kIsWeb) {
      () async {
        try {
          await FirebaseAuth.instance.getRedirectResult();
        } catch (e) {
          debugPrint("getRedirectResult: $e");
        }
      }();
    }

    FirebaseAuth.instance.authStateChanges().listen((user) async {
      if (_isExplicitAuthFlow) return;
      try {
        if (user != null) {
          final userDoc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
          if (userDoc.exists && userDoc.data() != null) {
            final data = Map<String, dynamic>.from(userDoc.data()!);
            bool needsSync = false;
            if ((data['displayName'] == null || (data['displayName'] as String).isEmpty) && (user.displayName?.isNotEmpty == true)) {
              data['displayName'] = user.displayName;
              data['name'] = user.displayName;
              needsSync = true;
            }
            if ((data['email'] == null || (data['email'] as String).isEmpty) && (user.email?.isNotEmpty == true)) {
              data['email'] = user.email;
              needsSync = true;
            }
            if (data['country'] == null || (data['country'] as String).trim().isEmpty) {
              data['country'] = _detectDefaultCountry();
              needsSync = true;
            }
            if (data['createdAt'] == null && user.metadata.creationTime != null) {
              data['createdAt'] = user.metadata.creationTime;
              needsSync = true;
            }
            if (needsSync) {
              await FirebaseFirestore.instance.collection('users').doc(user.uid).set(data, SetOptions(merge: true));
            }
            _currentUser = UserModel.fromMap(data, userDoc.id);
            if (_currentUser != null && _currentUser!.isBanned) {
              await FirebaseAuth.instance.signOut();
              _currentUser = null;
              _isLoading = false;
              notifyListeners();
              return;
            }
            final bool hasCompleted = data['onboardingCompleted'] == true || data['onboardingSkipped'] == true;
            final bool hasLicence = (data['licenceNumber'] != null && data['licenceNumber'].toString().trim().isNotEmpty);
            _needsOnboarding = !hasCompleted && !hasLicence;
            if (!kIsWeb) {
              await _updateFCMToken();
            }
          } else {
            final detectedCountry = _detectDefaultCountry();
            final defaultLocation = detectedCountry == 'BR'
                ? 'Brasil'
                : (detectedCountry == 'ES'
                    ? 'España'
                    : (detectedCountry == 'IT'
                        ? 'Italia'
                        : (detectedCountry == 'RE' ? 'La Réunion' : 'France')));
            final newUserData = <String, dynamic>{
              'displayName': user.displayName ?? '',
              'name': user.displayName ?? '',
              'email': user.email ?? '',
              'photoUrl': user.photoURL,
              'country': detectedCountry,
              'location': defaultLocation,
              'createdAt': FieldValue.serverTimestamp(),
            };
            await FirebaseFirestore.instance.collection('users').doc(user.uid).set(newUserData, SetOptions(merge: true));
            _currentUser = UserModel.fromMap(newUserData, user.uid);
            _needsOnboarding = true;
            if (!kIsWeb) {
              await _updateFCMToken();
            }
          }
          if (_currentUser != null) {
            // Priorité absolue à la préférence de langue enregistrée par l'utilisateur
            final prefs = await SharedPreferences.getInstance();
            final savedLocale = prefs.getString('app_locale');
            if (savedLocale == null || savedLocale.isEmpty) {
              if (_currentLocale == null) {
                if (_currentUser!.isBrazilian || _currentUser!.country.toUpperCase() == 'BR') {
                  _currentLocale = const Locale('pt', 'BR');
                } else if (_currentUser!.country.toUpperCase() == 'ES') {
                  _currentLocale = const Locale('es');
                } else if (_currentUser!.country.toUpperCase() == 'IT') {
                  _currentLocale = const Locale('it');
                } else if (_currentUser!.country.toUpperCase() == 'FR' || _currentUser!.country.toUpperCase() == 'RE' || _currentUser!.country.toUpperCase() == 'ANT') {
                  _currentLocale = const Locale('fr');
                } else if (_currentUser!.country.isNotEmpty) {
                  _currentLocale = const Locale('en');
                }
              }
            }
          }
          await _checkAndApplyPreauthorizedRoles(user.uid, user.email);
          await loadData();
        } else {
          _tokenRefreshSub?.cancel();
          _tokenRefreshSub = null;
          _currentUser = null;
          _needsOnboarding = false;
          _isLoading = false;
          notifyListeners();
        }
      } catch (e) {
        debugPrint("Erreur authStateChanges: $e");
      }
    });
  }

  Future<void> _checkAndApplyPreauthorizedRoles(String uid, String? email) async {
    if (email == null || email.trim().isEmpty) return;
    final cleanEmail = email.toLowerCase().trim();
    try {
      final preauthDoc = await FirebaseFirestore.instance.collection('preauthorized_jats').doc(cleanEmail).get();
      bool isPreauth = preauthDoc.exists;
      String jatName = isPreauth ? (preauthDoc.data()!['name'] ?? 'JAT Officiel') : 'JAT Officiel';
      if (!isPreauth && cleanEmail == 'massalbrice@gmail.com') {
        isPreauth = true;
        jatName = 'Brice MASSAL (JAT Marana)';
      }

      if (isPreauth) {
        final userDoc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
        if (userDoc.exists) {
          final currentIsReferee = userDoc.data()?['isReferee'] == true;
          if (!currentIsReferee) {
            await FirebaseFirestore.instance.collection('users').doc(uid).set({
              'isReferee': true,
              'role': 'JAT',
              'verifiedJat': true,
              'jatName': jatName,
            }, SetOptions(merge: true));
            if (_currentUser != null) {
              _currentUser = _currentUser!.copyWith(isReferee: true);
              notifyListeners();
            }
          }
        }
      }
    } catch (e) {
      debugPrint("Erreur preauthorized_jats auto-promotion: $e");
    }
  }

  String _detectDefaultCountry() {
    if (_currentPosition != null) {
      final pos = _currentPosition!;
      if (pos.latitude >= -22.0 && pos.latitude <= -20.0 && pos.longitude >= 55.0 && pos.longitude <= 56.5) return 'RE';
      if (pos.latitude >= -34.0 && pos.latitude <= 6.0 && pos.longitude >= -74.0 && pos.longitude <= -34.0) return 'BR';
      if (pos.latitude >= 35.5 && pos.latitude <= 47.5 && pos.longitude >= 6.5 && pos.longitude <= 19.0) return 'IT';
      if (pos.latitude >= 36.0 && pos.latitude <= 44.0 && pos.longitude >= -9.5 && pos.longitude <= 3.5) return 'ES';
      if (pos.latitude >= 14.0 && pos.latitude <= 18.5 && pos.longitude >= -63.5 && pos.longitude <= -60.5) return 'ANT';
      if (pos.latitude >= 41.0 && pos.latitude <= 51.5 && pos.longitude >= -5.5 && pos.longitude <= 10.0) return 'FR';
    }

    try {
      final locale = WidgetsBinding.instance.platformDispatcher.locale;
      final countryCode = (locale.countryCode ?? '').toUpperCase();
      final lang = locale.languageCode.toLowerCase();

      if (countryCode == 'BR' || lang == 'pt') return 'BR';
      if (countryCode == 'RE') return 'RE';
      if (countryCode == 'IT' || lang == 'it') return 'IT';
      if (countryCode == 'ES' || lang == 'es') return 'ES';
      if (countryCode == 'AW' || countryCode == 'VE') return 'VE';
      if (countryCode == 'FR' || lang == 'fr') return 'FR';
    } catch (_) {}

    try {
      final offset = DateTime.now().timeZoneOffset.inHours;
      if (offset >= -4 && offset <= -2) return 'BR';
      if (offset == 4) return 'RE';
    } catch (_) {}

    return 'FR';
  }

  Future<void> _determinePosition() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return;
      }
      
      if (permission == LocationPermission.deniedForever) return;

      _currentPosition = await Geolocator.getCurrentPosition();
      notifyListeners();
    } catch (e) {
      debugPrint("Erreur geolocator: $e");
    }
  }

  Future<void> refreshLocation() async {
    await _determinePosition();
  }

  bool _isLoading = false;
  bool _isJoiningMatch = false;
  bool _isExplicitAuthFlow = false;
  String? _error;

  Position? _currentPosition;
  Position? get currentPosition => _currentPosition;
  
  // Provide a default fallback location (Nice) if GPS is unavailable
  LatLng get mapCenter => _currentPosition != null 
      ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude) 
      : const LatLng(43.6961, 7.2717);

  UserModel? _currentUser;
  UserModel? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  bool get isJoiningMatch => _isJoiningMatch;
  String? get error => _error;

  Locale? _currentLocale;
  Locale? get currentLocale => _currentLocale;

  Future<void> _loadSavedLocale() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedLocale = prefs.getString('app_locale');
      if (savedLocale != null && savedLocale.isNotEmpty) {
        final parts = savedLocale.split('_');
        if (parts.length > 1) {
          _currentLocale = Locale(parts[0], parts[1]);
        } else {
          _currentLocale = Locale(parts[0]);
        }
        notifyListeners();
      } else {
        final sysLocale = WidgetsBinding.instance.platformDispatcher.locale;
        final lang = sysLocale.languageCode.toLowerCase();
        if (lang == 'pt') {
          _currentLocale = const Locale('pt', 'BR');
        } else if (lang == 'it') {
          _currentLocale = const Locale('it');
        } else if (lang == 'es') {
          _currentLocale = const Locale('es');
        } else if (lang == 'fr') {
          _currentLocale = const Locale('fr');
        } else {
          _currentLocale = const Locale('en');
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint("Error loading saved locale: $e");
    }
  }

  Future<void> setLocale(Locale newLocale) async {
    _currentLocale = newLocale;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = newLocale.countryCode != null && newLocale.countryCode!.isNotEmpty
          ? '${newLocale.languageCode}_${newLocale.countryCode}'
          : newLocale.languageCode;
      await prefs.setString('app_locale', code);
    } catch (e) {
      debugPrint("Error saving locale: $e");
    }
  }

  List<CourtModel> _courts = [];
  List<CourtModel> get courts => _courts;

  List<MatchModel> _matches = [];
  List<MatchModel> get matches => _matches;

  List<TournamentModel> _tournaments = [];
  List<TournamentModel> get tournaments => _tournaments;
  bool _isLoadingTournaments = false;
  bool get isLoadingTournaments => _isLoadingTournaments;

  // Filtres
  bool _filterFree = false;
  bool get filterFree => _filterFree;

  String _playerSearchQuery = "";
  String get playerSearchQuery => _playerSearchQuery;

  bool _needsOnboarding = false;
  bool get needsOnboarding => _needsOnboarding;
  set needsOnboarding(bool val) {
    _needsOnboarding = val;
    notifyListeners();
  }

  void skipOnboarding() {
    _needsOnboarding = false;
    if (_currentUser != null) {
      final safeLevel = _currentUser!.level > 0 ? _currentUser!.level : 1;
      final tokens = _generateSearchTokens(_currentUser!.displayName, _currentUser!.licenceNumber);
      FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
        'onboardingSkipped': true,
        'onboardingCompleted': true,
        'level': safeLevel,
        if (tokens.isNotEmpty) 'searchTokens': tokens,
      }, SetOptions(merge: true));
    }
    notifyListeners();
  }

  // --- Auth ---
  Future<bool> loginWithGoogle() async {
    _isLoading = true;
    _isExplicitAuthFlow = true;
    notifyListeners();
    bool isNewUser = false;

    try {
      final UserCredential userCredential;
      if (kIsWeb) {
        final GoogleAuthProvider googleProvider = GoogleAuthProvider();
        googleProvider.addScope('email');
        googleProvider.addScope('profile');
        googleProvider.setCustomParameters({'prompt': 'select_account'});
        try {
          userCredential = await FirebaseAuth.instance.signInWithPopup(googleProvider);
        } on FirebaseAuthException catch (e) {
          if (e.code == 'popup-closed-by-user') {
            throw "Connexion Google annulée.";
          }
          if (e.code == 'popup-blocked') {
            await FirebaseAuth.instance.signInWithRedirect(googleProvider);
            return false;
          }
          rethrow;
        }
      } else {
        final googleSignIn = GoogleSignIn(
          clientId: !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
              ? '975202518106-qijjobo87h14c619mqt4861ms7u6lcph.apps.googleusercontent.com'
              : null,
          serverClientId: '975202518106-h4h5ea4dghlgv258n1pg4t1dl8p5vhfp.apps.googleusercontent.com',
        );
        await googleSignIn.signOut().catchError((_) => null); // Force account picker safely
        
        final GoogleSignInAccount? googleUser = await googleSignIn.signIn();
        if (googleUser == null) {
          throw "Connexion Google annulée";
        }
        
        final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
        final AuthCredential credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );
        
        userCredential = await FirebaseAuth.instance.signInWithCredential(credential);
      }
      
      if (userCredential.user != null) {
        // Sync with Firestore
        final userRef = FirebaseFirestore.instance.collection('users').doc(userCredential.user!.uid);
        final userDoc = await userRef.get();
        
        if (!userDoc.exists) {
          isNewUser = true;
          _needsOnboarding = true;
          // We don't save yet, we let onboarding do it. We just store the partial model in memory.
          _currentUser = UserModel(
            id: userCredential.user!.uid,
            displayName: userCredential.user!.displayName ?? "Nouveau Joueur",
            level: 1,
            eloScore: 0,
            location: _currentPosition != null ? "Ma Position" : "Non définie",
            isPremium: false,
            createdAt: DateTime.now(),
            isAdmin: userCredential.user!.email == 'moixmb@gmail.com',
          );
        } else {
          _currentUser = UserModel.fromMap(userDoc.data()!, userDoc.id);
          if (_currentUser!.isBanned) {
            await FirebaseAuth.instance.signOut();
            _currentUser = null;
            throw "Votre compte a été banni.";
          }
          final bool hasCompleted = userDoc.data()!['onboardingCompleted'] == true || userDoc.data()!['onboardingSkipped'] == true;
          final bool hasLic = (userDoc.data()!['licenceNumber'] != null && (userDoc.data()!['licenceNumber'] as String).trim().isNotEmpty);
          if (!hasCompleted && !hasLic) {
            _needsOnboarding = true;
          }
          // Override if this is the admin account, in case it was created before this feature
          if (userCredential.user!.email == 'moixmb@gmail.com') {
            _currentUser = _currentUser!.copyWith(isAdmin: true);
            // Save it back silently
            FirebaseFirestore.instance.collection('users').doc(userCredential.user!.uid).update({'isAdmin': true});
          }
        }
        
        // Ensure FCM Token is saved on login
        if (!kIsWeb) {
          await _updateFCMToken();
        }
      }
    } on FirebaseAuthException catch (e) {
      debugPrint("Erreur FirebaseAuth Google : ${e.code} - ${e.message}");
      throw translateAuthError(e.code);
    } on PlatformException catch (e) {
      debugPrint("PlatformException Google Sign-In : ${e.code} - ${e.message}");
      if (e.code == 'sign_in_canceled') {
        throw "Connexion Google annulée";
      } else if (e.code == 'sign_in_failed' || (e.message != null && e.message!.contains('10'))) {
        throw "Configuration Google Play requise (Erreur 10) : L'empreinte SHA-1 de signature Google Play Store doit être ajoutée dans Firebase Console.";
      } else if (e.code == 'network_error' || (e.message != null && e.message!.contains('7'))) {
        throw "Erreur réseau Google Play Services. Vérifiez votre connexion internet.";
      }
      throw "Échec de l'authentification Google (${e.code}).";
    } catch (e) {
      debugPrint("Erreur de connexion : $e");
      rethrow; // Rethrow to let the UI know it failed
    } finally {
      _isExplicitAuthFlow = false;
      _isLoading = false;
      notifyListeners();
    }
    return isNewUser;
  }

  Future<bool> loginWithApple() async {
    _isLoading = true;
    _isExplicitAuthFlow = true;
    notifyListeners();
    bool isNewUser = false;

    try {
      final UserCredential userCredential;
      String displayName = "Joueur Apple";

      if (kIsWeb) {
        final OAuthProvider appleProvider = OAuthProvider('apple.com');
        appleProvider.addScope('email');
        appleProvider.addScope('name');
        try {
          userCredential = await FirebaseAuth.instance.signInWithPopup(appleProvider);
        } on FirebaseAuthException catch (e) {
          if (e.code == 'popup-closed-by-user') {
            throw "Connexion Apple annulée.";
          }
          if (e.code == 'popup-blocked') {
            await FirebaseAuth.instance.signInWithRedirect(appleProvider);
            return false;
          }
          rethrow;
        }
        if (userCredential.user?.displayName != null && userCredential.user!.displayName!.isNotEmpty) {
          displayName = userCredential.user!.displayName!;
        }
      } else {
        final appleCredential = await SignInWithApple.getAppleIDCredential(
          scopes: [
            AppleIDAuthorizationScopes.email,
            AppleIDAuthorizationScopes.fullName,
          ],
        );

        final OAuthProvider oAuthProvider = OAuthProvider('apple.com');
        final AuthCredential credential = oAuthProvider.credential(
          idToken: appleCredential.identityToken,
          accessToken: appleCredential.authorizationCode,
        );

        userCredential = await FirebaseAuth.instance.signInWithCredential(credential);

        if (appleCredential.givenName != null || appleCredential.familyName != null) {
          displayName = "${appleCredential.givenName ?? ''} ${appleCredential.familyName ?? ''}".trim();
          if (displayName.isEmpty) displayName = "Joueur Apple";
        } else if (userCredential.user?.displayName != null && userCredential.user!.displayName!.isNotEmpty) {
          displayName = userCredential.user!.displayName!;
        }
      }

      if (userCredential.user != null) {
        final userRef = FirebaseFirestore.instance.collection('users').doc(userCredential.user!.uid);
        final userDoc = await userRef.get();
        final bool hasRealAppleName = displayName != "Joueur Apple" && displayName.trim().isNotEmpty;
        final String? resolvedFirst = hasRealAppleName
            ? (displayName.contains(' ') ? displayName.split(' ').first : displayName)
            : null;
        final String? resolvedLast = hasRealAppleName
            ? (displayName.contains(' ') ? displayName.split(' ').sublist(1).join(' ') : '')
            : null;

        if (!userDoc.exists) {
          isNewUser = true;
          _needsOnboarding = true;
          final detectedCountry = _detectDefaultCountry();
          final loc = _currentPosition != null ? "Ma Position" : "Non définie";
          final tokens = _generateSearchTokens(displayName, null);
          final isAdm = userCredential.user!.email == 'moixmb@gmail.com';
          _currentUser = UserModel(
            id: userCredential.user!.uid,
            email: userCredential.user!.email,
            displayName: displayName,
            firstName: resolvedFirst,
            lastName: resolvedLast,
            level: 1,
            eloScore: 0,
            location: loc,
            country: detectedCountry,
            isPremium: false,
            createdAt: DateTime.now(),
            isAdmin: isAdm,
          );
          await userRef.set({
            'id': userCredential.user!.uid,
            'email': userCredential.user!.email ?? '',
            'displayName': displayName,
            'name': displayName,
            if (resolvedFirst != null) 'firstName': resolvedFirst,
            if (resolvedLast != null) 'lastName': resolvedLast,
            'level': 1,
            'eloScore': 0,
            'location': loc,
            'country': detectedCountry,
            'isPremium': false,
            'createdAt': FieldValue.serverTimestamp(),
            'isAdmin': isAdm,
            'searchTokens': tokens,
            'onboardingCompleted': false,
          }, SetOptions(merge: true));
          if (hasRealAppleName) {
            try {
              await userCredential.user!.updateDisplayName(displayName);
            } catch (_) {}
          }
        } else {
          _currentUser = UserModel.fromMap(userDoc.data()!, userDoc.id);
          if (_currentUser!.isBanned) {
            await FirebaseAuth.instance.signOut();
            _currentUser = null;
            throw "Votre compte a été banni.";
          }
          if (_currentUser!.displayName.trim().isEmpty && hasRealAppleName) {
            final tokens = _generateSearchTokens(displayName, null);
            _currentUser = _currentUser!.copyWith(
              displayName: displayName,
              firstName: resolvedFirst,
              lastName: resolvedLast,
            );
            await userRef.set({
              'displayName': displayName,
              'name': displayName,
              if (resolvedFirst != null) 'firstName': resolvedFirst,
              if (resolvedLast != null) 'lastName': resolvedLast,
              'searchTokens': tokens,
            }, SetOptions(merge: true));
            try {
              await userCredential.user!.updateDisplayName(displayName);
            } catch (_) {}
          }
          final bool hasCompleted = userDoc.data()!['onboardingCompleted'] == true || userDoc.data()!['onboardingSkipped'] == true;
          final bool hasLic = (userDoc.data()!['licenceNumber'] != null && (userDoc.data()!['licenceNumber'] as String).trim().isNotEmpty);
          if (!hasCompleted && !hasLic) {
            _needsOnboarding = true;
          }
          if (userCredential.user!.email == 'moixmb@gmail.com') {
            _currentUser = _currentUser!.copyWith(isAdmin: true);
            FirebaseFirestore.instance.collection('users').doc(userCredential.user!.uid).update({'isAdmin': true});
          }
        }

        if (!kIsWeb) {
          await _updateFCMToken();
        }
      }
      return isNewUser;
    } on FirebaseAuthException catch (e) {
      debugPrint("Erreur FirebaseAuth Apple : ${e.code} - ${e.message}");
      throw translateAuthError(e.code);
    } catch (e) {
      debugPrint("Erreur de connexion Apple : $e");
      rethrow;
    } finally {
      _isExplicitAuthFlow = false;
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> signUpWithEmail(
    String name,
    String email,
    String password, {
    String? firstName,
    String? lastName,
  }) async {
    _isLoading = true;
    _isExplicitAuthFlow = true;
    notifyListeners();
    bool success = false;
    
    try {
      final userCredential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      if (userCredential.user != null) {
        await userCredential.user!.updateDisplayName(name);
        
        final resolvedFirst = firstName ?? (name.contains(' ') ? name.split(' ').first : name);
        final resolvedLast = lastName ?? (name.contains(' ') ? name.split(' ').sublist(1).join(' ') : '');

        // Prepare memory user for onboarding
        _currentUser = UserModel(
          id: userCredential.user!.uid,
          email: userCredential.user!.email ?? email,
          displayName: name,
          firstName: resolvedFirst,
          lastName: resolvedLast,
          level: 1,
          eloScore: 0,
          location: _currentPosition != null ? "Ma Position" : "Non définie",
          isPremium: false,
          createdAt: DateTime.now(),
          isAdmin: userCredential.user!.email == 'moixmb@gmail.com',
        );

        // Pre-create user in Firestore with proper casing and search tokens
        final tokens = _generateSearchTokens(name, null);
        await FirebaseFirestore.instance.collection('users').doc(userCredential.user!.uid).set({
          'id': userCredential.user!.uid,
          'email': email,
          'displayName': name,
          'name': name,
          'firstName': resolvedFirst,
          'lastName': resolvedLast,
          'level': 1,
          'eloScore': 0,
          'location': _currentPosition != null ? "Ma Position" : "Non définie",
          'isPremium': false,
          'createdAt': FieldValue.serverTimestamp(),
          'isAdmin': userCredential.user!.email == 'moixmb@gmail.com',
          'searchTokens': tokens,
          'onboardingCompleted': false,
        }, SetOptions(merge: true));

        success = true;
      }
    } on FirebaseAuthException catch (e) {
      debugPrint("Erreur d'inscription : ${e.code}");
      throw translateAuthError(e.code);
    } catch (e) {
      debugPrint("Erreur d'inscription : $e");
      throw "Une erreur est survenue lors de l'inscription.";
    } finally {
      _isExplicitAuthFlow = false;
      _isLoading = false;
      notifyListeners();
    }
    return success;
  }

  Future<bool> loginWithEmail(String email, String password) async {
    _isLoading = true;
    notifyListeners();
    bool isNewUser = false;
    
    try {
      final userCredential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      if (userCredential.user != null) {
        final user = userCredential.user!;
        final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
        final userDoc = await userRef.get();
        
        if (!userDoc.exists || userDoc.data() == null) {
          isNewUser = true;
          final detectedCountry = _detectDefaultCountry();
          _currentUser = UserModel(
            id: user.uid,
            displayName: user.displayName ?? "Nouveau Joueur",
            level: 1,
            eloScore: 0,
            location: _currentPosition != null
                ? "Ma Position"
                : (detectedCountry == 'BR' ? 'Brasil' : 'Non définie'),
            country: detectedCountry,
            isPremium: false,
            createdAt: DateTime.now(),
            isAdmin: user.email == 'moixmb@gmail.com',
          );
        } else {
          _currentUser = UserModel.fromMap(userDoc.data()!, userDoc.id);
          if (_currentUser != null && _currentUser!.isBanned) {
            await FirebaseAuth.instance.signOut();
            _currentUser = null;
            throw "Votre compte a été banni.";
          }
          // Override if this is the admin account, in case it was created before this feature
          if (user.email == 'moixmb@gmail.com' && _currentUser != null) {
            _currentUser = _currentUser!.copyWith(isAdmin: true);
            // Save it back silently
            FirebaseFirestore.instance.collection('users').doc(user.uid).update({'isAdmin': true});
          }
        }
        if (!kIsWeb) {
          await _updateFCMToken();
        }
        await loadData();
      }
    } on FirebaseAuthException catch (e) {
      debugPrint("Erreur de connexion par email : ${e.code}");
      throw translateAuthError(e.code);
    } catch (e) {
      debugPrint("Erreur de connexion par email : $e");
      if (e is String) rethrow;
      throw "Une erreur est survenue lors de la connexion.";
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    return isNewUser;
  }

  Future<void> completeOnboarding(
    String pseudo, 
    int level, {
    String? licenceNumber, 
    int? eloScore, 
    String? ranking,
    String? cbtId,
    String? cbtCategory,
    String? arena,
    String? club,
  }) async {
    if (_currentUser == null) return;
    
    final isBr = _currentUser!.isBrazilian || _currentUser!.country == 'BR';
    final cbtIdVal = isBr ? (cbtId ?? licenceNumber) : null;
    final cbtCatVal = isBr ? (cbtCategory ?? ranking ?? 'Iniciante') : null;
    final frenchLicence = isBr ? null : licenceNumber;
    final String finalClub = arena ?? club ?? _currentUser?.clubName ?? '';

    // Update model
    _currentUser = _currentUser!.copyWith(
      email: _currentUser!.email ?? FirebaseAuth.instance.currentUser?.email,
      displayName: pseudo,
      level: level,
      eloScore: eloScore ?? _currentUser!.eloScore,
      ranking: isBr ? cbtCatVal : (ranking ?? _currentUser!.ranking),
      licenceNumber: frenchLicence ?? _currentUser!.licenceNumber,
      cbtId: cbtIdVal ?? _currentUser!.cbtId,
      cbtCategory: cbtCatVal ?? _currentUser!.cbtCategory,
      clubName: finalClub.isNotEmpty ? finalClub : _currentUser!.clubName,
    );
    
    // Save to Firestore
    final userData = _currentUser!.toMap();
    userData['searchTokens'] = _generateSearchTokens(pseudo, isBr ? cbtIdVal : frenchLicence);
    userData['onboardingCompleted'] = true;
    userData['onboardingSkipped'] = false;
    if (finalClub.isNotEmpty) {
      userData['club'] = finalClub;
      userData['clubName'] = finalClub;
    }
    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set(userData, SetOptions(merge: true));
    await _checkAndApplyPreauthorizedRoles(_currentUser!.id, FirebaseAuth.instance.currentUser?.email);
    if (isBr) {
      await _ensureBrazilianWelcomeChat(_currentUser!);
    }
    _needsOnboarding = false;
    notifyListeners();
    await loadData();
  }

  Future<void> _ensureBrazilianWelcomeChat(UserModel user) async {
    try {
      final isBr = user.isBrazilian || user.country.toUpperCase() == 'BR';
      if (!isBr) return;

      final chatId = 'support_beachmatch_${user.id}';
      final chatDoc = await FirebaseFirestore.instance.collection('chats').doc(chatId).get();
      if (chatDoc.exists) return;

      final firstName = user.displayName.isNotEmpty ? user.displayName.split(' ')[0] : 'Atleta';
      final welcomeMessage =
          "Olá $firstName! 🇧🇷🎾 Bem-vindo(a) ao BeachMatch Brasil!\n\n"
          "Estamos muito felizes em ter você na comunidade oficial de Beach Tennis no país!\n\n"
          "✨ O que você encontra no BeachMatch :\n"
          "• 🇧🇷 Tour Guiado Completo : Disponível na tela inicial e no seu Perfil para conhecer todas as funcionalidades de uma vez só!\n"
          "• 🏆 Perfil & Ranking CBT : Vincule sua categoria oficial (Iniciante, D, C, B, A, PRO) e acompanhe seu nível.\n"
          "• 🏖️ Arenas & Vento ao Vivo : Encontre quadras públicas e arenas privadas com previsão de vento em tempo real.\n"
          "• 💸 Rei da Praia & Divisão PIX : Crie partidas na sua arena favorita e divida o valor da locação via Pix em segundos.\n"
          "• 👥 SOS Parceiro : Encontre duplas para treinos ou torneios sem complicação.\n\n"
          "🎁 CONVIDE SEUS AMIGOS E PARCEIROS DE TREINO :\n"
          "O BeachMatch fica ainda melhor quando a sua galera está conectada! Chame seus amigos e parceiros de arena para baixarem o app e jogarem juntos.\n\n"
          "💬 Dúvidas, feedback ou quer cadastrar sua arena ?\n"
          "Basta responder diretamente aqui neste chat oficial da nossa equipe. Bom jogo e nos vemos na areia! ☀️🏖️🎾";

      await FirebaseFirestore.instance.collection('chats').doc(chatId).set({
        'users': [user.id, 'beachmatch_support'],
        'participants': [user.id, 'beachmatch_support'],
        'participantNames': {
          user.id: user.displayName,
          'beachmatch_support': 'BeachMatch Suporte 🇧🇷',
        },
        'participantPhotos': {
          user.id: user.photoUrl,
          'beachmatch_support': '',
        },
        'lastMessage': welcomeMessage,
        'lastMessageSenderId': 'beachmatch_support',
        'lastTimestamp': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'unreadBy': [user.id],
        'isSupportChat': true,
      }, SetOptions(merge: true));

      await FirebaseFirestore.instance.collection('chats').doc(chatId).collection('messages').add({
        'senderId': 'beachmatch_support',
        'senderName': 'BeachMatch Suporte 🇧🇷',
        'text': welcomeMessage,
        'timestamp': FieldValue.serverTimestamp(),
        'readBy': ['beachmatch_support'],
      });
    } catch (e) {
      debugPrint("Erreur bienvenue support brésil: $e");
    }
  }
  
  StreamSubscription<String>? _tokenRefreshSub;

  Future<void> _updateFCMToken() async {
    if (kIsWeb || _currentUser == null) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token != _currentUser!.fcmToken) {
        // Use copyWith to preserve ALL existing fields (especially eloScore and friends)
        _currentUser = _currentUser!.copyWith(fcmToken: token);
        // We only save to Firestore if the user doc already exists (to avoid breaking onboarding)
        final doc = await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).get();
        if (doc.exists) {
          await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
            'fcmToken': token
          }, SetOptions(merge: true));
        }
      }

      _tokenRefreshSub?.cancel();
      _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
        if (_currentUser != null && newToken != _currentUser!.fcmToken) {
          _currentUser = _currentUser!.copyWith(fcmToken: newToken);
          await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
            'fcmToken': newToken
          }, SetOptions(merge: true));
        }
      });
    } catch (e) {
      debugPrint("Erreur FCM Token: $e");
    }
  }

  Future<void> updateUserPseudo(String newPseudo) async {
    if (_currentUser == null) return;
    final trimmed = newPseudo.trim();
    if (trimmed.isEmpty) return;
    _currentUser = _currentUser!.copyWith(displayName: trimmed);
    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
      'displayName': trimmed,
      'name': trimmed,
    }, SetOptions(merge: true));
    notifyListeners();
  }

  Future<void> updateProfile({
    required String displayName,
    required String location,
    required int level,
    String? photoUrl,
    bool clearPhoto = false,
    String? licenceNumber,
    String? ranking,
    int? eloScore,
    String? preferredPosition,
    String? availability,
    String? racket,
    String? racketBrand,
    String? racketModel,
    String? racketMaterial,
    String? racketBalance,
    String? racketSurface,
    int? racketWeight,
    int? racketPower,
    int? racketControl,
    int? racketSpin,
    String? racketPlayStyle,
    bool clearRacket = false,
    String? clubId,
    String? clubName,
    String? cbtId,
    String? cbtCategory,
  }) async {
    if (_currentUser == null) return;
    final locNorm = location.toLowerCase();
    String updatedCountry = _currentUser!.country;
    if (locNorm.contains('bresil') ||
        locNorm.contains('brasil') ||
        locNorm.contains('sao paulo') ||
        locNorm.contains('rio de janeiro') ||
        locNorm.contains('curitiba') ||
        locNorm.contains('florianopolis') ||
        locNorm.contains('fortaleza') ||
        locNorm.contains('salvador') ||
        locNorm.contains('belo horizonte') ||
        locNorm.contains('brasilia') ||
        locNorm.contains('cuiaba') ||
        locNorm.contains('palmas') ||
        locNorm.contains('manaus') ||
        locNorm.contains('goiania') ||
        locNorm.contains('vitoria') ||
        locNorm.contains('natal') ||
        locNorm.contains('recife') ||
        locNorm.contains('campinas') ||
        locNorm.contains('santos') ||
        locNorm.contains('balneario')) {
      updatedCountry = 'BR';
    }

    final isBr = updatedCountry.toUpperCase() == 'BR' || _currentUser!.isBrazilian;
    final finalCbtId = (cbtId != null && cbtId.trim().isNotEmpty)
        ? cbtId.trim()
        : (isBr && licenceNumber != null && licenceNumber.trim().isNotEmpty
            ? licenceNumber.trim()
            : _currentUser!.cbtId);
    final finalCbtCat = (cbtCategory != null && cbtCategory.trim().isNotEmpty)
        ? cbtCategory.trim()
        : (isBr && ranking != null && ranking.trim().isNotEmpty
            ? ranking.trim()
            : _currentUser!.cbtCategory);
    final finalLicence = isBr ? null : (licenceNumber?.trim().isNotEmpty == true ? licenceNumber!.trim() : null);

    String formattedDisplayName = displayName.trim();
    String? newFirstName;
    String? newLastName;
    if (formattedDisplayName.contains(' ')) {
      final parts = formattedDisplayName.split(' ');
      newFirstName = formatFirstName(parts.first);
      newLastName = formatLastName(parts.sublist(1).join(' '));
      formattedDisplayName = "$newFirstName $newLastName";
    }

    _currentUser = _currentUser!.copyWith(
      displayName: formattedDisplayName,
      firstName: newFirstName ?? _currentUser!.firstName,
      lastName: newLastName ?? _currentUser!.lastName,
      location: location,
      country: updatedCountry,
      level: level,
      photoUrl: photoUrl,
      clearPhoto: clearPhoto,
      licenceNumber: finalLicence,
      ranking: isBr ? (finalCbtCat ?? ranking) : ranking,
      eloScore: eloScore ?? _currentUser!.eloScore,
      preferredPosition: preferredPosition ?? _currentUser!.preferredPosition,
      availability: availability ?? _currentUser!.availability,
      racket: clearRacket ? null : (racket ?? _currentUser!.racket),
      racketBrand: clearRacket ? null : (racketBrand ?? _currentUser!.racketBrand),
      racketModel: clearRacket ? null : (racketModel ?? _currentUser!.racketModel),
      racketMaterial: clearRacket ? null : (racketMaterial ?? _currentUser!.racketMaterial),
      racketBalance: clearRacket ? null : (racketBalance ?? _currentUser!.racketBalance),
      racketSurface: clearRacket ? null : (racketSurface ?? _currentUser!.racketSurface),
      racketWeight: clearRacket ? null : (racketWeight ?? _currentUser!.racketWeight),
      racketPower: clearRacket ? null : (racketPower ?? _currentUser!.racketPower),
      racketControl: clearRacket ? null : (racketControl ?? _currentUser!.racketControl),
      racketSpin: clearRacket ? null : (racketSpin ?? _currentUser!.racketSpin),
      racketPlayStyle: clearRacket ? null : (racketPlayStyle ?? _currentUser!.racketPlayStyle),
      clearRacket: clearRacket,
      clubId: clubId ?? _currentUser!.clubId,
      clubName: clubName ?? _currentUser!.clubName,
      cbtId: finalCbtId,
      cbtCategory: finalCbtCat,
    );
    
    final searchTokens = _generateSearchTokens(formattedDisplayName, isBr ? finalCbtId : finalLicence);

    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
      'displayName': formattedDisplayName,
      'name': formattedDisplayName,
      if (newFirstName != null) 'firstName': newFirstName,
      if (newLastName != null) 'lastName': newLastName,
      'location': location,
      'country': updatedCountry,
      'level': level,
      'searchTokens': searchTokens,
      if (clearPhoto) 'photoUrl': FieldValue.delete() else if (photoUrl != null) 'photoUrl': photoUrl,
      if (!isBr && finalLicence != null) 'licenceNumber': finalLicence,
      if (isBr) 'licenceNumber': FieldValue.delete(),
      if (ranking != null || finalCbtCat != null) 'ranking': isBr ? finalCbtCat : ranking,
      if (eloScore != null) 'eloScore': eloScore,
      if (preferredPosition != null) 'preferredPosition': preferredPosition,
      if (availability != null) 'availability': availability,
      if (clearRacket) ...{
        'racket': FieldValue.delete(),
        'racketBrand': FieldValue.delete(),
        'racketModel': FieldValue.delete(),
        'racketMaterial': FieldValue.delete(),
        'racketBalance': FieldValue.delete(),
        'racketSurface': FieldValue.delete(),
        'racketWeight': FieldValue.delete(),
        'racketPower': FieldValue.delete(),
        'racketControl': FieldValue.delete(),
        'racketSpin': FieldValue.delete(),
        'racketPlayStyle': FieldValue.delete(),
      } else ...{
        if (racket != null) 'racket': racket,
        if (racketBrand != null) 'racketBrand': racketBrand,
        if (racketModel != null) 'racketModel': racketModel,
        if (racketMaterial != null) 'racketMaterial': racketMaterial,
        if (racketBalance != null) 'racketBalance': racketBalance,
        if (racketSurface != null) 'racketSurface': racketSurface,
        if (racketWeight != null) 'racketWeight': racketWeight,
        if (racketPower != null) 'racketPower': racketPower,
        if (racketControl != null) 'racketControl': racketControl,
        if (racketSpin != null) 'racketSpin': racketSpin,
        if (racketPlayStyle != null) 'racketPlayStyle': racketPlayStyle,
      },
      if (clubId != null) 'clubId': clubId,
      if (clubName != null && clubName.isNotEmpty) 'clubName': clubName,
      if (finalCbtId != null && finalCbtId.isNotEmpty) 'cbtId': finalCbtId,
      if (finalCbtCat != null && finalCbtCat.isNotEmpty) 'cbtCategory': finalCbtCat,
    }, SetOptions(merge: true));
    
    if (clubId != null) {
      await FirebaseFirestore.instance.collection('clubs').doc(clubId).update({
        'memberIds': FieldValue.arrayUnion([_currentUser!.id]),
      }).catchError((_) {});
    } else if (_currentUser!.isBrazilian) {
      _smartMatchBrazilianPlayerArena();
    }

    notifyListeners();
  }

  Future<void> updateUserPreferences({
    required bool tournamentAlertsEnabled,
    String? alertRegion,
  }) async {
    if (_currentUser == null) return;
    
    _currentUser = _currentUser!.copyWith(
      tournamentAlertsEnabled: tournamentAlertsEnabled,
      alertRegion: alertRegion ?? _currentUser!.alertRegion,
    );
    
    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
      'tournamentAlertsEnabled': tournamentAlertsEnabled,
      if (alertRegion != null) 'alertRegion': alertRegion,
    }, SetOptions(merge: true));
    
    notifyListeners();
  }

  Future<void> updateGamePreferences({
    String? preferredPosition,
    String? availability,
    int? level,
    bool? isLookingForPartner,
    String? racket,
    String? racketBrand,
    String? racketModel,
    String? racketMaterial,
    String? racketBalance,
    String? racketSurface,
    int? racketWeight,
    int? racketPower,
    int? racketControl,
    int? racketSpin,
    String? racketPlayStyle,
    bool clearRacket = false,
  }) async {
    if (_currentUser == null) return;
    
    _currentUser = _currentUser!.copyWith(
      preferredPosition: preferredPosition ?? _currentUser!.preferredPosition,
      availability: availability ?? _currentUser!.availability,
      level: level ?? _currentUser!.level,
      isLookingForPartner: isLookingForPartner ?? _currentUser!.isLookingForPartner,
      racket: clearRacket ? null : (racket ?? _currentUser!.racket),
      racketBrand: clearRacket ? null : (racketBrand ?? _currentUser!.racketBrand),
      racketModel: clearRacket ? null : (racketModel ?? _currentUser!.racketModel),
      racketMaterial: clearRacket ? null : (racketMaterial ?? _currentUser!.racketMaterial),
      racketBalance: clearRacket ? null : (racketBalance ?? _currentUser!.racketBalance),
      racketSurface: clearRacket ? null : (racketSurface ?? _currentUser!.racketSurface),
      racketWeight: clearRacket ? null : (racketWeight ?? _currentUser!.racketWeight),
      racketPower: clearRacket ? null : (racketPower ?? _currentUser!.racketPower),
      racketControl: clearRacket ? null : (racketControl ?? _currentUser!.racketControl),
      racketSpin: clearRacket ? null : (racketSpin ?? _currentUser!.racketSpin),
      racketPlayStyle: clearRacket ? null : (racketPlayStyle ?? _currentUser!.racketPlayStyle),
      clearRacket: clearRacket,
    );
    
    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
      if (preferredPosition != null) 'preferredPosition': preferredPosition,
      if (availability != null) 'availability': availability,
      if (level != null) 'level': level,
      if (isLookingForPartner != null) 'isLookingForPartner': isLookingForPartner,
      if (clearRacket) ...{
        'racket': FieldValue.delete(),
        'racketBrand': FieldValue.delete(),
        'racketModel': FieldValue.delete(),
        'racketMaterial': FieldValue.delete(),
        'racketBalance': FieldValue.delete(),
        'racketSurface': FieldValue.delete(),
        'racketWeight': FieldValue.delete(),
        'racketPower': FieldValue.delete(),
        'racketControl': FieldValue.delete(),
        'racketSpin': FieldValue.delete(),
        'racketPlayStyle': FieldValue.delete(),
      } else ...{
        if (racket != null) 'racket': racket,
        if (racketBrand != null) 'racketBrand': racketBrand,
        if (racketModel != null) 'racketModel': racketModel,
        if (racketMaterial != null) 'racketMaterial': racketMaterial,
        if (racketBalance != null) 'racketBalance': racketBalance,
        if (racketSurface != null) 'racketSurface': racketSurface,
        if (racketWeight != null) 'racketWeight': racketWeight,
        if (racketPower != null) 'racketPower': racketPower,
        if (racketControl != null) 'racketControl': racketControl,
        if (racketSpin != null) 'racketSpin': racketSpin,
        if (racketPlayStyle != null) 'racketPlayStyle': racketPlayStyle,
      },
    }, SetOptions(merge: true));
    
    notifyListeners();
  }

  Future<void> logout() async {
    _currentUser = null;
    _needsOnboarding = false;
    _isLoading = false;
    if (!kIsWeb) {
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
    }
    await FirebaseAuth.instance.signOut();
    notifyListeners();
  }

  Future<void> deleteAccount() async {
    if (_currentUser == null) return;
    _isLoading = true;
    notifyListeners();
    try {
      final userId = _currentUser!.id;
      final user = FirebaseAuth.instance.currentUser;
      
      // Delete user document in Firestore
      try {
        await FirebaseFirestore.instance.collection('users').doc(userId).delete();
      } catch (_) {}
      
      // Sign out from Google if signed in
      if (!kIsWeb) {
        try {
          await GoogleSignIn().signOut();
        } catch (_) {}
      }

      // Delete Firebase Auth user if active
      if (user != null) {
        await user.delete();
      }
      
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    } finally {
      _currentUser = null;
      _isLoading = false;
      notifyListeners();
    }
  }

  // --- Apple UGC Guideline 1.2: Block / Unblock Users ---
  Future<void> blockUser(String targetUserId) async {
    if (_currentUser == null || targetUserId.isEmpty) return;
    if (_currentUser!.blockedUserIds.contains(targetUserId)) return;

    final updatedBlocked = List<String>.from(_currentUser!.blockedUserIds)..add(targetUserId);
    _currentUser = _currentUser!.copyWith(blockedUserIds: updatedBlocked);
    notifyListeners();

    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).update({
        'blockedUserIds': FieldValue.arrayUnion([targetUserId]),
      });
    } catch (e) {
      debugPrint("Erreur blockUser: $e");
    }
  }

  Future<void> unblockUser(String targetUserId) async {
    if (_currentUser == null || targetUserId.isEmpty) return;
    if (!_currentUser!.blockedUserIds.contains(targetUserId)) return;

    final updatedBlocked = List<String>.from(_currentUser!.blockedUserIds)..remove(targetUserId);
    _currentUser = _currentUser!.copyWith(blockedUserIds: updatedBlocked);
    notifyListeners();

    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).update({
        'blockedUserIds': FieldValue.arrayRemove([targetUserId]),
      });
    } catch (e) {
      debugPrint("Erreur unblockUser: $e");
    }
  }

  bool isUserBlocked(String userId) {
    return _currentUser?.blockedUserIds.contains(userId) ?? false;
  }

  List<UserModel> _players = [];
  List<UserModel> get players => _players;

  // --- Password Reset ---
  Future<void> resetPassword(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw translateAuthError(e.code);
    } catch (e) {
      throw "Erreur lors de l'envoi de l'email : $e";
    }
  }

  // --- Data Loading ---
  Future<void> loadTournaments({bool notify = true}) async {
    _isLoadingTournaments = true;
    if (notify) notifyListeners();

    try {
      final tournamentsSnapshot = await FirebaseFirestore.instance
          .collection('tournaments')
          .limit(300)
          .get()
          .timeout(const Duration(seconds: 12));

      final List<TournamentModel> list = [];
      for (var doc in tournamentsSnapshot.docs) {
        try {
          list.add(TournamentModel.fromMap(doc.data(), doc.id));
        } catch (e) {
          debugPrint("Erreur parsing tournoi ${doc.id}: $e");
        }
      }
      if (list.isNotEmpty) {
        list.sort((a, b) {
          final dateA = a.startDate ?? DateTime(2099);
          final dateB = b.startDate ?? DateTime(2099);
          final cmp = dateA.compareTo(dateB);
          if (cmp != 0) return cmp;
          return a.name.compareTo(b.name);
        });
        _tournaments = list;
      }
    } catch (e) {
      debugPrint("Erreur chargement tournois: $e");
      // Fallback offline cache
      try {
        final cacheSnapshot = await FirebaseFirestore.instance
            .collection('tournaments')
            .get(const GetOptions(source: Source.cache));
        if (cacheSnapshot.docs.isNotEmpty) {
          final List<TournamentModel> cacheList = [];
          for (var doc in cacheSnapshot.docs) {
            try {
              cacheList.add(TournamentModel.fromMap(doc.data(), doc.id));
            } catch (_) {}
          }
          if (cacheList.isNotEmpty) {
            cacheList.sort((a, b) {
              final dateA = a.startDate ?? DateTime(2099);
              final dateB = b.startDate ?? DateTime(2099);
              final cmp = dateA.compareTo(dateB);
              if (cmp != 0) return cmp;
              return a.name.compareTo(b.name);
            });
            _tournaments = cacheList;
          }
        }
      } catch (_) {}
    } finally {
      _isLoadingTournaments = false;
      if (notify) notifyListeners();
    }
  }

  Future<void> _loadCourtsInternal() async {
    try {
      final courtSnapshot = await FirebaseFirestore.instance
          .collection('courts')
          .get()
          .timeout(const Duration(seconds: 10));
      _courts = courtSnapshot.docs.map((doc) => CourtModel.fromMap(doc.data(), doc.id)).toList();
    } catch (e) {
      debugPrint("Erreur chargement terrains: $e");
    }
  }

  Future<void> _loadPlayersInternal() async {
    try {
      final usersSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .limit(500)
          .get()
          .timeout(const Duration(seconds: 10));
      _players = usersSnapshot.docs
          .where((doc) {
            if (doc.id == _currentUser?.id) return false;
            final data = doc.data();
            final name = (data['displayName'] ?? data['name'] ?? '').toString().trim();
            return name.isNotEmpty && name != 'Joueur Inconnu';
          })
          .map((doc) => UserModel.fromMap(doc.data(), doc.id))
          .toList();
    } catch (e) {
      debugPrint("Erreur chargement joueurs: $e");
    }
  }

  Future<void> _loadMatchesInternal() async {
    try {
      final matchesSnapshot = await FirebaseFirestore.instance
          .collection('matches')
          .limit(60)
          .get()
          .timeout(const Duration(seconds: 10));
      _matches = matchesSnapshot.docs.map((doc) => MatchModel.fromMap(doc.data(), doc.id)).toList();
    } catch (e) {
      debugPrint("Erreur chargement matchs: $e");
    }
  }

  String _normalizeClubString(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[àâä]'), 'a')
        .replaceAll(RegExp(r'[îï]'), 'i')
        .replaceAll(RegExp(r'[ôö]'), 'o')
        .replaceAll(RegExp(r'[ùûü]'), 'u')
        .replaceAll(RegExp(r'[ç]'), 'c')
        .replaceAll(RegExp(r'[^a-z0-9]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  void _syncUserRankingWithFFT() async {
    if (_currentUser == null || _currentUser!.licenceNumber == null || _currentUser!.licenceNumber!.isEmpty) return;
    if (_currentUser!.isBrazilian) return; // Ne pas synchroniser les licences/IDs brésiliens avec la FFT
    final cleanLic = _currentUser!.licenceNumber!.replaceAll(RegExp(r'\D'), '');
    if (cleanLic.isEmpty) return;
    try {
      final fftDoc = await FirebaseFirestore.instance.collection('fft_rankings').doc(cleanLic).get();
      if (fftDoc.exists && fftDoc.data() != null) {
        final fftData = fftDoc.data()!;
        final officialRank = (fftData['level'] ?? fftData['ranking'] ?? fftData['rank'])?.toString();
        final rawClub = (fftData['club'] ?? '').toString().trim();

        bool needUpdate = false;
        String? newRank = _currentUser!.ranking;
        String? newClubId = _currentUser!.clubId;
        String? newClubName = _currentUser!.clubName;

        if (officialRank != null && officialRank.isNotEmpty && officialRank != _currentUser!.ranking) {
          newRank = officialRank;
          needUpdate = true;
        }

        if (rawClub.isNotEmpty && (_currentUser!.clubName == null || _currentUser!.clubName!.isEmpty || _currentUser!.clubId == null)) {
          newClubName = rawClub;
          needUpdate = true;

          try {
            // 1. Direct match by name in clubs collection
            final directQuery = await FirebaseFirestore.instance
                .collection('clubs')
                .where('name', isEqualTo: rawClub)
                .limit(1)
                .get();

            if (directQuery.docs.isNotEmpty) {
              newClubId = directQuery.docs.first.id;
              newClubName = directQuery.docs.first.data()['name'] ?? rawClub;
            } else {
              // 2. Fuzzy match across clubs
              final allClubsSnap = await FirebaseFirestore.instance.collection('clubs').limit(400).get();
              final normRaw = _normalizeClubString(rawClub);
              for (var cDoc in allClubsSnap.docs) {
                final cName = (cDoc.data()['name'] ?? '').toString();
                final normC = _normalizeClubString(cName);
                if (normC == normRaw ||
                    (normC.length > 4 && normRaw.contains(normC)) ||
                    (normRaw.length > 4 && normC.contains(normRaw))) {
                  newClubId = cDoc.id;
                  newClubName = cName;
                  break;
                }
              }
            }
          } catch (e) {
            debugPrint("Erreur matching club: $e");
          }
        }

        if (needUpdate) {
          _currentUser = _currentUser!.copyWith(
            ranking: newRank,
            clubId: newClubId,
            clubName: newClubName,
          );
          final Map<String, dynamic> updateData = {
            if (newRank != null) 'ranking': newRank,
            if (newClubName != null) 'clubName': newClubName,
            if (newClubId != null) 'clubId': newClubId,
          };
          await FirebaseFirestore.instance
              .collection('users')
              .doc(_currentUser!.id)
              .set(updateData, SetOptions(merge: true));

          if (newClubId != null) {
            await FirebaseFirestore.instance.collection('clubs').doc(newClubId).update({
              'memberIds': FieldValue.arrayUnion([_currentUser!.id])
            }).catchError((_) {});
          }
          notifyListeners();
        }
      }
    } catch (_) {}
  }

  void _smartMatchBrazilianPlayerArena() async {
    if (_currentUser == null || !_currentUser!.isBrazilian) return;
    if (_currentUser!.clubId != null && _currentUser!.clubId!.isNotEmpty) return;

    final loc = _currentUser!.location.toLowerCase().trim();
    if (loc.isEmpty || loc == 'non renseigné' || loc == 'non définie' || loc == 'cidade não definida') return;

    try {
      final brClubsSnap = await FirebaseFirestore.instance
          .collection('clubs')
          .where('country', isEqualTo: 'BR')
          .limit(50)
          .get();

      if (brClubsSnap.docs.isEmpty) return;

      String? matchedClubId;
      String? matchedClubName;

      for (var cDoc in brClubsSnap.docs) {
        final data = cDoc.data();
        final city = (data['city'] ?? '').toString().toLowerCase();
        final name = (data['name'] ?? '').toString().toLowerCase();
        final state = (data['state'] ?? '').toString().toLowerCase();

        if (city.isNotEmpty && (loc.contains(city) || city.contains(loc))) {
          matchedClubId = cDoc.id;
          matchedClubName = data['name'] ?? city;
          break;
        } else if (name.isNotEmpty && loc.contains(name)) {
          matchedClubId = cDoc.id;
          matchedClubName = data['name'] ?? name;
          break;
        } else if (state.isNotEmpty && loc.endsWith(state)) {
          matchedClubId = cDoc.id;
          matchedClubName = data['name'];
        }
      }

      if (matchedClubId != null && matchedClubName != null) {
        _currentUser = _currentUser!.copyWith(
          clubId: matchedClubId,
          clubName: matchedClubName,
        );
        await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
          'clubId': matchedClubId,
          'clubName': matchedClubName,
        }, SetOptions(merge: true));

        await FirebaseFirestore.instance.collection('clubs').doc(matchedClubId).update({
          'memberIds': FieldValue.arrayUnion([_currentUser!.id]),
        }).catchError((_) {});

        notifyListeners();
      }
    } catch (e) {
      debugPrint("Erreur smartMatchBrazilianPlayerArena: $e");
    }
  }

  Future<void> loadData() async {
    // 1. Chargement parallèle ultra-rapide et résilient
    await Future.wait([
      loadTournaments(notify: false),
      _loadCourtsInternal(),
      _loadPlayersInternal(),
      _loadMatchesInternal(),
    ]);
    notifyListeners();

    // 2. Synchronisation profil & FFT / CBT en arrière-plan sans bloquer l'UI
    if (_currentUser != null) {
      if (_currentUser!.isBrazilian) {
        _smartMatchBrazilianPlayerArena();
      } else {
        _syncUserRankingWithFFT();
      }
    }
  }

  Future<void> markTutorialAsSeen() async {
    if (_currentUser == null) return;
    
    _currentUser = _currentUser!.copyWith(hasSeenTutorial: true);
    
    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).set({
      'hasSeenTutorial': true,
    }, SetOptions(merge: true));
    
    notifyListeners();
  }

  Future<void> addFriend(String friendId) async {
    if (_currentUser == null) return;
    if (_currentUser!.friendsIds.contains(friendId)) return;

    final updatedFriends = List<String>.from(_currentUser!.friendsIds)..add(friendId);
    
    // Optimistic update
    _currentUser = _currentUser!.copyWith(friendsIds: updatedFriends);
    notifyListeners();

    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).update({
      'friendsIds': FieldValue.arrayUnion([friendId])
    });
  }

  Future<void> removeFriend(String friendId) async {
    if (_currentUser == null) return;
    if (!_currentUser!.friendsIds.contains(friendId)) return;

    final updatedFriends = List<String>.from(_currentUser!.friendsIds)..remove(friendId);
    
    // Optimistic update
    _currentUser = _currentUser!.copyWith(friendsIds: updatedFriends);
    notifyListeners();

    await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).update({
      'friendsIds': FieldValue.arrayRemove([friendId])
    });
  }
  
  Future<String?> createMatch({
    required String courtId,
    required DateTime scheduledTime,
    required int targetLevel,
    required int maxPlayers,
    List<String>? invitedPlayerIds,
    bool isPrivate = false,
    String description = '',
    String? pixKey,
    double? courtCost,
  }) async {
    if (_currentUser == null) return null;
    
    List<String> participants = [_currentUser!.id];
    if (invitedPlayerIds != null) {
      participants.addAll(invitedPlayerIds);
    }
    
    final newMatch = <String, dynamic>{
      'hostId': _currentUser!.id,
      'courtId': courtId,
      'scheduledTime': scheduledTime,
      'targetLevel': targetLevel,
      'maxPlayers': maxPlayers,
      'participantsIds': participants,
      'isPrivate': isPrivate,
      'description': description,
    };
    if (pixKey != null && pixKey.trim().isNotEmpty) {
      newMatch['pixKey'] = pixKey.trim();
    }
    if (courtCost != null && courtCost > 0) {
      newMatch['courtCost'] = courtCost;
    }
    
    final docRef = await FirebaseFirestore.instance.collection('matches').add(newMatch);
    await loadData();
    return docRef.id;
  }
  
  Future<void> joinMatch(String matchId) async {
    if (_currentUser == null || _isJoiningMatch) return;
    
    // Check locally first to avoid unnecessary writes
    final matchIdx = _matches.indexWhere((m) => m.id == matchId);
    if (matchIdx != -1 && _matches[matchIdx].participantsIds.contains(_currentUser!.id)) return;
    
    _isJoiningMatch = true;
    notifyListeners();
    
    try {
      await FirebaseFirestore.instance.collection('matches').doc(matchId).update({
        'participantsIds': FieldValue.arrayUnion([_currentUser!.id])
      });
      await loadData();
    } finally {
      _isJoiningMatch = false;
      notifyListeners();
    }
  }

  Future<void> confirmMatch(String matchId, List<String> presentUserIds) async {
    if (_currentUser == null) return;
    
    try {
      final HttpsCallable callable = FirebaseFunctions.instanceFor(region: 'europe-west1').httpsCallable('confirmMatchScore');
      await callable.call({
        'matchId': matchId,
        'presentUserIds': presentUserIds,
      });

      // Update local state if current user was present
      if (presentUserIds.contains(_currentUser!.id)) {
        _currentUser = _currentUser!.copyWith(eloScore: _currentUser!.eloScore + 40);
        notifyListeners();
      }
    } catch (e) {
      throw "Impossible de valider le match : $e";
    }
  }

  Future<void> leaveMatch(String matchId) async {
    if (_currentUser == null) return;
    
    final matchRef = FirebaseFirestore.instance.collection('matches').doc(matchId);
    await matchRef.update({
      'participantsIds': FieldValue.arrayRemove([_currentUser!.id])
    });
    
    await loadData();
  }
  
  Future<void> cancelMatch(String matchId) async {
    if (_currentUser == null) return;
    final matchIdx = _matches.indexWhere((m) => m.id == matchId);
    if (matchIdx == -1) return;
    final match = _matches[matchIdx];
    if (match.hostId != _currentUser!.id) return; // Only host can cancel
    
    // Optimistic update
    _matches.removeWhere((m) => m.id == matchId);
    notifyListeners();

    await FirebaseFirestore.instance.collection('matches').doc(matchId).delete();
  }

  Future<void> kickPlayer(String matchId, String playerId) async {
    if (_currentUser == null) return;
    final matchIndex = _matches.indexWhere((m) => m.id == matchId);
    if (matchIndex == -1) return;
    final match = _matches[matchIndex];
    if (match.hostId != _currentUser!.id) return; // Only host can kick

    final updatedParticipants = List<String>.from(match.participantsIds)..remove(playerId);
    
    // Optimistic update
    _matches[matchIndex] = MatchModel(
      id: match.id,
      hostId: match.hostId,
      courtId: match.courtId,
      scheduledTime: match.scheduledTime,
      targetLevel: match.targetLevel,
      maxPlayers: match.maxPlayers,
      participantsIds: updatedParticipants,
      isPrivate: match.isPrivate,
      description: match.description,
      pixKey: match.pixKey,
      courtCost: match.courtCost,
    );
    notifyListeners();

    await FirebaseFirestore.instance.collection('matches').doc(matchId).update({
      'participantsIds': FieldValue.arrayRemove([playerId])
    });
  }

  // --- Filters ---
  String _selectedCourtFilter = 'ALL';
  String get selectedCourtFilter => _selectedCourtFilter;
  String _selectedCourtCountry = 'ALL';
  String get selectedCourtCountry => _selectedCourtCountry;
  bool _courtFilterHasNet = false;
  bool get courtFilterHasNet => _courtFilterHasNet;
  bool _courtFilterHasLights = false;
  bool get courtFilterHasLights => _courtFilterHasLights;
  bool _courtFilterIndoor = false;
  bool get courtFilterIndoor => _courtFilterIndoor;

  void setCourtFilter(String filter) {
    _selectedCourtFilter = filter;
    notifyListeners();
  }

  void setCourtCountry(String country) {
    _selectedCourtCountry = country;
    notifyListeners();
  }

  void toggleCourtNetFilter() {
    _courtFilterHasNet = !_courtFilterHasNet;
    notifyListeners();
  }

  void toggleCourtLightsFilter() {
    _courtFilterHasLights = !_courtFilterHasLights;
    notifyListeners();
  }

  void toggleCourtIndoorFilter() {
    _courtFilterIndoor = !_courtFilterIndoor;
    notifyListeners();
  }

  void resetCourtFilters() {
    _selectedCourtFilter = 'ALL';
    _selectedCourtCountry = 'ALL';
    _courtFilterHasNet = false;
    _courtFilterHasLights = false;
    _courtFilterIndoor = false;
    notifyListeners();
  }

  void toggleFreeFilter() {
    _filterFree = !_filterFree;
    notifyListeners();
  }

  List<CourtModel> get filteredCourts {
    return _courts.where((c) {
      // Country filter
      if (_selectedCourtCountry == 'FR') {
        final ctry = c.country.toLowerCase();
        if (ctry != 'france' && ctry != 'fr' && !ctry.contains('reunion') && !ctry.contains('réunion') && !ctry.contains('guadeloupe') && !ctry.contains('martinique') && !ctry.contains('caledonie') && !ctry.contains('calédonie')) return false;
      } else if (_selectedCourtCountry == 'ES') {
        if (!c.country.toLowerCase().contains('espagne') && !c.country.toLowerCase().contains('spain')) return false;
      } else if (_selectedCourtCountry == 'IT') {
        if (!c.country.toLowerCase().contains('italie') && !c.country.toLowerCase().contains('italy')) return false;
      } else if (_selectedCourtCountry == 'BR') {
        final ctry = c.country.toLowerCase();
        if (ctry != 'br' && !ctry.contains('bresil') && !ctry.contains('brésil') && !ctry.contains('brazil') && !ctry.contains('brasil')) return false;
      } else if (_selectedCourtCountry == 'WORLD') {
        final ctry = c.country.toLowerCase();
        final isFr = ctry == 'france' || ctry == 'fr' || ctry.contains('reunion') || ctry.contains('réunion') || ctry.contains('guadeloupe') || ctry.contains('martinique') || ctry.contains('caledonie') || ctry.contains('calédonie');
        final isEs = ctry.contains('espagne') || ctry.contains('spain');
        final isIt = ctry.contains('italie') || ctry.contains('italy');
        final isBr = ctry == 'br' || ctry.contains('bresil') || ctry.contains('brésil') || ctry.contains('brazil') || ctry.contains('brasil');
        if (isFr || isEs || isIt || isBr) return false;
      }

      // Access Type filter
      if (_selectedCourtFilter == 'BEACH_FREE') {
        if (c.accessType != 'BEACH_FREE') return false;
      } else if (_selectedCourtFilter == 'CLUB_FACILITY') {
        if (c.accessType != 'CLUB_ONLY' && c.accessType != 'RENTAL' && c.accessType != 'PUBLIC_FREE') return false;
      } else if (_selectedCourtFilter == 'RENTAL') {
        if (c.accessType != 'RENTAL') return false;
      } else if (_selectedCourtFilter == 'CLUB_ONLY') {
        if (c.accessType != 'CLUB_ONLY') return false;
      }
      
      // Feature filters
      if (_courtFilterHasNet && !c.hasNet) return false;
      if (_courtFilterHasLights && !c.hasLights) return false;
      if (_courtFilterIndoor && !c.isIndoor) return false;

      if (_filterFree) {
        return c.isFree;
      }
      return true;
    }).toList();
  }

  List<Map<String, dynamic>> _fftSearchResults = [];
  List<Map<String, dynamic>> get fftSearchResults => _fftSearchResults;
  bool _isSearchingFFT = false;
  bool get isSearchingFFT => _isSearchingFFT;

  Timer? _searchDebounce;

  static String formatFirstName(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.split('-').map((hyphenPart) {
      return hyphenPart.split(' ').where((w) => w.isNotEmpty).map((word) {
        if (word.isEmpty) return '';
        return word[0].toUpperCase() + (word.length > 1 ? word.substring(1).toLowerCase() : '');
      }).join(' ');
    }).join('-');
  }

  static String formatLastName(String input) {
    return input.trim().toUpperCase();
  }

  String _normalizeSearch(String s) {
    return s.toLowerCase()
        .replaceAll(RegExp(r'[éèêë]'), 'e')
        .replaceAll(RegExp(r'[àâä]'), 'a')
        .replaceAll(RegExp(r'[îï]'), 'i')
        .replaceAll(RegExp(r'[ôö]'), 'o')
        .replaceAll(RegExp(r'[ùûü]'), 'u')
        .replaceAll(RegExp(r'[ç]'), 'c')
        .trim();
  }

  List<String> _generateSearchTokens(String name, String? licence) {
    final tokens = <String>{};
    final normName = _normalizeSearch(name);
    final normLic = licence != null ? _normalizeSearch(licence).replaceAll(' ', '') : '';

    if (normName.isNotEmpty) {
      final parts = normName.split(RegExp(r'[\s\-]+'));
      for (var part in parts) {
        if (part.length >= 2) {
          for (int i = 2; i <= part.length && i <= 15; i++) {
            tokens.add(part.substring(0, i));
          }
        }
      }
      for (int i = 2; i <= normName.length && i <= 15; i++) {
        tokens.add(normName.substring(0, i));
      }
    }

    if (normLic.isNotEmpty) {
      for (int i = 3; i <= normLic.length && i <= 12; i++) {
        tokens.add(normLic.substring(0, i));
      }
    }

    return tokens.take(100).toList();
  }

  int _parseRankInt(dynamic val) {
    if (val == null) return 99999;
    if (val is int) return val;
    final s = val.toString().replaceAll(RegExp(r'\D'), '');
    return int.tryParse(s) ?? 99999;
  }

  void updatePlayerSearch(String query) {
    _playerSearchQuery = query;
    notifyListeners();
    
    if (_searchDebounce?.isActive ?? false) _searchDebounce!.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      searchFFTPlayers(query);
    });
  }

  Future<void> searchFFTPlayers(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.length < 2) {
      _fftSearchResults = [];
      _isSearchingFFT = false;
      notifyListeners();
      return;
    }

    _isSearchingFFT = true;
    notifyListeners();

    try {
      final Map<String, Map<String, dynamic>> resultMap = {};
      void addCandidate(Map<String, dynamic> data, String docId) {
        final fName = (data['firstName'] ?? '').toString().trim();
        final lName = (data['lastName'] ?? '').toString().trim();
        final rawName = (data['name'] ?? '$fName $lName').toString().trim();
        final nameKey = _normalizeSearch(rawName);
        final lic = (data['licenceNumber'] ?? '').toString().trim();

        if (nameKey.isNotEmpty && resultMap.containsKey(nameKey)) {
          final existing = resultMap[nameKey]!;
          final existingLic = (existing['licenceNumber'] ?? '').toString().trim();
          if (existingLic.isEmpty && lic.isNotEmpty) {
            resultMap[nameKey] = data;
          }
          return;
        }

        final key = nameKey.isNotEmpty ? nameKey : (lic.isNotEmpty ? lic : docId);
        resultMap[key] = data;
      }

      final normalizedQuery = _normalizeSearch(cleanQuery);
      final tokens = normalizedQuery.split(RegExp(r'\s+')).where((t) => t.length >= 2).toList();
      final digits = cleanQuery.replaceAll(RegExp(r'\D'), '');

      // 1. Recherche par numéro de licence si chiffres présents
      if (digits.length >= 3) {
        final licenceDoc = await FirebaseFirestore.instance.collection('fft_rankings').doc(digits).get();
        if (licenceDoc.exists && licenceDoc.data() != null) {
          addCandidate(Map<String, dynamic>.from(licenceDoc.data()!), digits);
        }

        final licenceSnap = await FirebaseFirestore.instance
            .collection('fft_rankings')
            .where('searchTokens', arrayContains: digits)
            .limit(30)
            .get();
        for (var doc in licenceSnap.docs) {
          addCandidate(Map<String, dynamic>.from(doc.data()), doc.id);
        }
      }

      // 2. Recherche rapide indexée par searchTokens (insensible aux accents et à la casse)
      for (var token in tokens) {
        final tokenSnap = await FirebaseFirestore.instance
            .collection('fft_rankings')
            .where('searchTokens', arrayContains: token)
            .limit(80)
            .get();
        for (var doc in tokenSnap.docs) {
          addCandidate(Map<String, dynamic>.from(doc.data()), doc.id);
        }
      }

      // 3. Fallback direct par préfixes majuscules & TitleCase si peu de résultats
      if (resultMap.length < 10) {
        final upperQ = cleanQuery.toUpperCase();
        final titleQ = cleanQuery[0].toUpperCase() + cleanQuery.substring(1).toLowerCase();

        final snapshots = await Future.wait([
          FirebaseFirestore.instance
              .collection('fft_rankings')
              .where('lastName', isGreaterThanOrEqualTo: upperQ)
              .where('lastName', isLessThanOrEqualTo: '$upperQ\uf8ff')
              .limit(30)
              .get(),
          FirebaseFirestore.instance
              .collection('fft_rankings')
              .where('firstName', isGreaterThanOrEqualTo: upperQ)
              .where('firstName', isLessThanOrEqualTo: '$upperQ\uf8ff')
              .limit(30)
              .get(),
          FirebaseFirestore.instance
              .collection('fft_rankings')
              .where('firstName', isGreaterThanOrEqualTo: titleQ)
              .where('firstName', isLessThanOrEqualTo: '$titleQ\uf8ff')
              .limit(30)
              .get(),
          FirebaseFirestore.instance
              .collection('fft_rankings')
              .where('lastName', isGreaterThanOrEqualTo: titleQ)
              .where('lastName', isLessThanOrEqualTo: '$titleQ\uf8ff')
              .limit(30)
              .get(),
        ]);

        for (var snap in snapshots) {
          for (var doc in snap.docs) {
            addCandidate(Map<String, dynamic>.from(doc.data()), doc.id);
          }
        }
      }

      // 4. Filtrage multi-tokens en mémoire
      List<Map<String, dynamic>> filtered = resultMap.values.where((data) {
        if (tokens.isEmpty) return true;
        final fName = _normalizeSearch((data['firstName'] ?? '').toString());
        final lName = _normalizeSearch((data['lastName'] ?? '').toString());
        final fullName = _normalizeSearch((data['name'] ?? '$fName $lName').toString());
        final club = _normalizeSearch((data['club'] ?? '').toString());
        final lic = (data['licenceNumber'] ?? '').toString();

        return tokens.every((tok) =>
            fullName.contains(tok) ||
            fName.contains(tok) ||
            lName.contains(tok) ||
            club.contains(tok) ||
            lic.contains(tok));
      }).toList();

      // 5. Tri intelligent : correspondance exacte d'abord, puis par meilleur classement FFT
      filtered.sort((a, b) {
        final aLic = (a['licenceNumber'] ?? '').toString();
        final bLic = (b['licenceNumber'] ?? '').toString();
        final aExactLic = aLic == cleanQuery;
        final bExactLic = bLic == cleanQuery;
        if (aExactLic && !bExactLic) return -1;
        if (!aExactLic && bExactLic) return 1;

        final rankA = _parseRankInt(a['rank'] ?? a['level']);
        final rankB = _parseRankInt(b['rank'] ?? b['level']);
        return rankA.compareTo(rankB);
      });

      _fftSearchResults = filtered.take(60).toList();
    } catch (e) {
      debugPrint("Erreur recherche FFT : $e");
    } finally {
      _isSearchingFFT = false;
      notifyListeners();
    }
  }

  Future<void> toggleLookingForPartner() async {
    if (_currentUser == null) return;
    final newValue = !_currentUser!.isLookingForPartner;
    _currentUser = _currentUser!.copyWith(isLookingForPartner: newValue);
    notifyListeners();
    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).update({
        'isLookingForPartner': newValue,
      });
    } catch (e) {
      debugPrint("Erreur mise à jour recherche partenaire: $e");
    }
  }

  Future<void> toggleCourtSubscription(String courtId) async {
    if (_currentUser == null) return;
    
    final currentCourts = List<String>.from(_currentUser!.subscribedCourts);
    final isSubscribed = currentCourts.contains(courtId);
    
    if (isSubscribed) {
      currentCourts.remove(courtId);
      if (!kIsWeb) {
        try {
          await FirebaseMessaging.instance.unsubscribeFromTopic('court_$courtId');
        } catch (e) {
          debugPrint("Erreur unsubscribeFromTopic: $e");
        }
      }
    } else {
      currentCourts.add(courtId);
      if (!kIsWeb) {
        try {
          await FirebaseMessaging.instance.subscribeToTopic('court_$courtId');
        } catch (e) {
          debugPrint("Erreur subscribeToTopic: $e");
        }
      }
    }
    
    _currentUser = _currentUser!.copyWith(subscribedCourts: currentCourts);
    notifyListeners();
    
    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUser!.id).update({
        'subscribedCourts': currentCourts,
      });
    } catch (e) {
      debugPrint("Erreur mise à jour abonnements terrains: $e");
    }
  }
}
