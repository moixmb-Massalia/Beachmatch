import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../theme/colors.dart';
import '../utils/l10n_helper.dart';
import '../providers/app_state.dart';
import '../l10n/app_localizations.dart';
import '../widgets/smart_city_autocomplete_field.dart';
import '../widgets/smart_racket_picker_dialog.dart';

class ProfileEditScreen extends StatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _locationController;
  late TextEditingController _licenceController;
  late TextEditingController _rankingController;
  late TextEditingController _clubController;
  late TextEditingController _racketController;
  int _selectedLevel = 1;
  bool _isSaving = false;
  bool _isVerifying = false;
  bool _isLicenceVerified = false;
  int _verifiedEloScore = 0;
  Uint8List? _selectedImageBytes;
  String? _existingPhotoUrl;
  bool _photoRemoved = false;
  bool _isLookingForPartner = false;
  String? _preferredPosition;
  String? _availability;
  String? _clubId;
  String? _clubName;

  @override
  void initState() {
    super.initState();
    final appState = context.read<AppState>();
    final user = appState.currentUser;
    final isBr = (user?.isBrazilian == true) || (appState.currentLocale?.languageCode == 'pt');
    _nameController = TextEditingController(text: user?.displayName ?? "");
    _locationController = TextEditingController(text: user?.location ?? "");
    _licenceController = TextEditingController(text: isBr ? (user?.cbtId ?? user?.licenceNumber ?? '') : (user?.licenceNumber ?? ''));
    _rankingController = TextEditingController(text: isBr ? (user?.cbtCategory ?? user?.ranking ?? '') : (user?.ranking ?? ''));
    _clubController = TextEditingController(text: user?.clubName ?? "");
    _racketController = TextEditingController(text: user?.racket ?? "");
    _selectedLevel = user?.level ?? 1;
    _existingPhotoUrl = user?.photoUrl;
    _isLookingForPartner = user?.isLookingForPartner ?? false;
    _preferredPosition = user?.preferredPosition;
    _availability = user?.availability;
    _isLicenceVerified = (!isBr && user?.licenceNumber != null && user!.licenceNumber!.trim().isNotEmpty);
    _verifiedEloScore = user?.eloScore ?? 0;
    _clubId = user?.clubId;
    _clubName = user?.clubName;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _locationController.dispose();
    _licenceController.dispose();
    _rankingController.dispose();
    _clubController.dispose();
    _racketController.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: source, maxWidth: 800, maxHeight: 800, imageQuality: 85);
      if (pickedFile != null) {
        final bytes = await pickedFile.readAsBytes();
        setState(() {
          _selectedImageBytes = bytes;
          _photoRemoved = false;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).profileEditPhotoError(e.toString()))),
        );
      }
    }
  }

  void _removePhoto() {
    setState(() {
      _selectedImageBytes = null;
      _existingPhotoUrl = null;
      _photoRemoved = true;
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).profileEditPhotoDeleted)),
      );
    }
  }

  void _showPhotoOptionsBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF141923),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppLocalizations.of(context).profileEditPhotoTitle, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            ListTile(
              leading: const Icon(Icons.photo_library, color: AppColors.gold),
              title: Text(AppLocalizations.of(context).profileEditPhotoGallery, style: const TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                _pickImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: AppColors.gold),
              title: Text(AppLocalizations.of(context).profileEditPhotoCamera, style: const TextStyle(color: Colors.white)),
              onTap: () {
                Navigator.pop(ctx);
                _pickImage(ImageSource.camera);
              },
            ),
            if (_selectedImageBytes != null || (_existingPhotoUrl != null && _existingPhotoUrl!.isNotEmpty))
              ListTile(
                leading: const Icon(Icons.delete_forever, color: Colors.redAccent),
                title: Text(AppLocalizations.of(context).profileEditPhotoRemove, style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(ctx);
                  _removePhoto();
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _verifyLicence() async {
    final licence = _licenceController.text.trim().toUpperCase();
    if (licence.isEmpty) return;

    setState(() => _isVerifying = true);
    try {
      final response = await http.post(
        Uri.parse('https://europe-west1-beach-tennis-216f4.cloudfunctions.net/verifyLicence'),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'data': {'licenceNumber': licence}
        }),
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> responseBody = json.decode(response.body);
        if (responseBody.containsKey('result') && responseBody['result'] != null) {
          final data = responseBody['result'] as Map<String, dynamic>;
          setState(() {
            _nameController.text = "${data['firstName']} ${data['lastName']}";
            _rankingController.text = data['ranking']?.toString() ?? "NC";
            if (data['club'] != null && data['club'].toString().isNotEmpty) {
              _clubName = data['club'].toString().trim();
            }
            _isLicenceVerified = true;
          });
          
          _verifiedEloScore = int.tryParse(data['elo'].toString()) ?? 0;

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(AppLocalizations.of(context).profileEditLicenceSuccess), backgroundColor: Colors.green),
            );
          }
        } else {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(AppLocalizations.of(context).profileEditLicenceNotFound), backgroundColor: Colors.orange),
            );
          }
        }
      } else {
        throw Exception("Erreur Serveur: ${response.statusCode}");
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context).profileEditLicenceError(e.toString())), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isVerifying = false);
    }
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    
    try {
      final appState = context.read<AppState>();
      String? photoUrl = _existingPhotoUrl;

      bool storageFailed = false;
      // Upload image if selected
      if (_selectedImageBytes != null && appState.currentUser != null) {
        try {
          final ref = FirebaseStorage.instance.ref().child('user_avatars/${appState.currentUser!.id}.jpg');
          await ref.putData(_selectedImageBytes!, SettableMetadata(contentType: 'image/jpeg'));
          photoUrl = await ref.getDownloadURL();
        } catch (storageErr) {
          debugPrint("Firebase Storage upload error: $storageErr");
          storageFailed = true;
        }
      }

      if (_photoRemoved && appState.currentUser != null) {
        try {
          await FirebaseStorage.instance.ref().child('user_avatars/${appState.currentUser!.id}.jpg').delete();
        } catch (_) {}
        try {
          await FirebaseAuth.instance.currentUser?.updatePhotoURL(null);
        } catch (_) {}
      }

      final isBr = (appState.currentUser?.isBrazilian == true) || (appState.currentLocale?.languageCode == 'pt');
      final currentLicence = _licenceController.text.trim();
      final licenceToSave = currentLicence.isNotEmpty ? currentLicence : null;
      final clubNameToSave = _clubController.text.trim().isNotEmpty ? _clubController.text.trim() : _clubName;

      await appState.updateProfile(
        displayName: _nameController.text.trim(),
        location: _locationController.text.trim(),
        level: _selectedLevel,
        photoUrl: _photoRemoved ? null : photoUrl,
        clearPhoto: _photoRemoved,
        licenceNumber: isBr ? null : licenceToSave,
        ranking: _rankingController.text.trim().isNotEmpty ? _rankingController.text.trim() : null,
        eloScore: (_isLicenceVerified && _verifiedEloScore > 0) ? _verifiedEloScore : appState.currentUser?.eloScore,
        preferredPosition: _preferredPosition,
        availability: _availability,
        racket: _racketController.text.trim().isNotEmpty ? _racketController.text.trim() : null,
        clearRacket: _racketController.text.trim().isEmpty,
        clubId: _clubId,
        clubName: clubNameToSave,
        cbtId: isBr ? licenceToSave : null,
        cbtCategory: isBr && _rankingController.text.trim().isNotEmpty ? _rankingController.text.trim() : null,
      );

      if (_isLookingForPartner != appState.currentUser?.isLookingForPartner) {
        await appState.toggleLookingForPartner();
      }

      if (mounted) {
        if (storageFailed) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.amber,
              content: Text("Profil enregistré ! Pour enregistrer la photo, activez Firebase Storage dans la console."),
              duration: Duration(seconds: 4),
            ),
          );
        }
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context).profileEditSaveError(e.toString()))));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AppState>().currentUser;
    final isBr = (user?.isBrazilian == true) || (Localizations.localeOf(context).languageCode == 'pt');

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // Background Image
          Positioned.fill(
            child: Image.asset(
              'assets/images/beach_tennis_ball_1785052281869.jpg',
              fit: BoxFit.cover,
              cacheWidth: 1080,
            ),
          ),
          Positioned.fill(
            child: Container(
              color: Colors.black.withValues(alpha: 0.65),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Top AppBar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white),
                        onPressed: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        AppLocalizations.of(context).profileEditTitle,
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ElevatedButton.icon(
                          onPressed: _isSaving ? null : _saveProfile,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Icon(Icons.check_rounded, color: Colors.white, size: 16),
                          label: Text(
                            AppL10n.tr(context, fr: "Enregistrer", en: "Save", pt: "Salvar", es: "Guardar", it: "Salva"),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.coral,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            elevation: 4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24.0),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Avatar
                          Center(
                            child: GestureDetector(
                              onTap: _showPhotoOptionsBottomSheet,
                              child: Stack(
                                children: [
                                  Container(
                                    width: 100,
                                    height: 100,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white24,
                                      border: Border.all(color: AppColors.gold, width: 3),
                                      boxShadow: [
                                        BoxShadow(color: AppColors.gold.withValues(alpha: 0.3), blurRadius: 15, spreadRadius: 2)
                                      ],
                                    ),
                                    child: ClipOval(
                                      child: _selectedImageBytes != null
                                          ? Image.memory(_selectedImageBytes!, width: 100, height: 100, fit: BoxFit.cover)
                                          : (_existingPhotoUrl != null && _existingPhotoUrl!.isNotEmpty
                                              ? Image.network(
                                                  _existingPhotoUrl!,
                                                  width: 100,
                                                  height: 100,
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, __, ___) => const Icon(Icons.person, size: 50, color: Colors.white70),
                                                )
                                              : const Icon(Icons.person, size: 50, color: Colors.white70)),
                                    ),
                                  ),
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: const BoxDecoration(color: AppColors.gold, shape: BoxShape.circle),
                                      child: const Icon(Icons.camera_alt, color: Colors.black, size: 16),
                                    ),
                                  )
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Center(
                            child: TextButton.icon(
                              onPressed: _showPhotoOptionsBottomSheet,
                              icon: const Icon(Icons.photo_camera_rounded, color: AppColors.gold, size: 16),
                              label: Text(
                                AppL10n.tr(context, fr: "Changer la photo", en: "Change photo", pt: "Alterar foto", es: "Cambiar foto", it: "Cambia foto"),
                                style: const TextStyle(color: AppColors.gold, fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),

                          // Nom et Prénom
                          Text(AppLocalizations.of(context).profileEditName, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _nameController,
                            readOnly: _isLicenceVerified,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: _isLicenceVerified ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.15),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
                            ),
                            validator: (val) {
                              if (val == null || val.trim().isEmpty) return AppL10n.tr(context, fr: "Le pseudo est obligatoire", en: "Username is required", pt: "O nome é obrigatório", es: "El nombre es obligatorio", it: "Il nome utente è obbligatorio");
                              if (val.trim().length < 2) return isBr ? "Pelo menos 2 caracteres necessários" : "Au moins 2 caractères requis";
                              if (val.trim().toLowerCase() == 'joueur inconnu') return isBr ? "Escolha um nome válido" : "Veuillez choisir un vrai pseudo";
                              return null;
                            },
                          ),
                          const SizedBox(height: 18),

                          // Section Spécifique Fédération (CBT pour le Brésil, FFT pour la France)
                          if (isBr) ...[
                            // Categoria CBT
                            const Text("Categoria CBT · Beach Tennis 🇧🇷", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                            const SizedBox(height: 4),
                            Text("Selecione sua categoria oficial de torneios ou nível de jogo", style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.6))),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                'Iniciante',
                                'Categoria D',
                                'Categoria C',
                                'Categoria B',
                                'Categoria A',
                                'PRO',
                              ].map((cat) {
                                final isSelected = _rankingController.text.trim().toLowerCase() == cat.toLowerCase();
                                return InkWell(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _rankingController.text = cat;
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isSelected ? AppColors.gold : Colors.white.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isSelected ? AppColors.gold : Colors.white.withValues(alpha: 0.25),
                                        width: isSelected ? 1.5 : 1,
                                      ),
                                    ),
                                    child: Text(
                                      cat,
                                      style: TextStyle(
                                        color: isSelected ? Colors.black : Colors.white,
                                        fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 10),
                            TextFormField(
                              controller: _rankingController,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.15),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
                                hintText: 'Ex: Categoria B, Sub-18, +40, etc.',
                                hintStyle: const TextStyle(color: Colors.white54),
                              ),
                            ),
                            const SizedBox(height: 18),

                            // ID Filiação CBT
                            const Text("ID / Filiação CBT (Opcional)", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                            const SizedBox(height: 4),
                            Text("Seu número de registro oficial na Confederação Brasileira de Tênis", style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.6))),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _licenceController,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                hintText: "Ex: 207929",
                                hintStyle: const TextStyle(color: Colors.white54),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.15),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
                              ),
                            ),
                            const SizedBox(height: 18),

                            // Arena / Clube
                            const Text("Arena / Clube de Beach Tennis", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                            const SizedBox(height: 4),
                            Text("Sua arena principal ou centro de treinamento habitual", style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.6))),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _clubController,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                hintText: "Ex: Arena Ipanema, Calçadão, etc.",
                                hintStyle: const TextStyle(color: Colors.white54),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.15),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
                              ),
                            ),
                            const SizedBox(height: 18),

                            // Ville
                            const Text("Cidade (busca inteligente)", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                            const SizedBox(height: 8),
                            SmartCityAutocompleteField(
                              controller: _locationController,
                              validator: (val) => val == null || val.trim().isEmpty ? "Cidade obrigatória" : null,
                            ),
                            const SizedBox(height: 28),
                          ] else ...[
                            // N° Licence FFT
                            Text(AppLocalizations.of(context).profileEditLicence, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _licenceController,
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                    decoration: InputDecoration(
                                      hintText: "Ex: 1234567A",
                                      hintStyle: const TextStyle(color: Colors.white54),
                                      filled: true,
                                      fillColor: Colors.white.withValues(alpha: 0.15),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                ElevatedButton(
                                  onPressed: _isVerifying ? null : _verifyLicence,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.gold,
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  ),
                                  child: _isVerifying 
                                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                                      : Text(AppLocalizations.of(context).profileEditVerifyBtn, style: const TextStyle(fontWeight: FontWeight.bold)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 18),

                            // Ville
                            const Text("Ville (recherche intelligente)", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                            const SizedBox(height: 8),
                            SmartCityAutocompleteField(
                              controller: _locationController,
                              validator: (val) => val == null || val.trim().isEmpty ? "Ville requise" : null,
                            ),
                            const SizedBox(height: 18),

                            // Club FFT (si détecté ou rattaché)
                            if (_clubName != null && _clubName!.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.gold.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: AppColors.gold.withValues(alpha: 0.4)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.shield_rounded, color: AppColors.gold, size: 24),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            "Club Officiel FFT",
                                            style: TextStyle(color: AppColors.gold, fontSize: 11, fontWeight: FontWeight.w900),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _clubName!,
                                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.verified_rounded, color: Colors.greenAccent, size: 18),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 18),
                            ],

                            // Classement FFT Ten'Up
                            Text(AppLocalizations.of(context).profileEditFft, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                            const SizedBox(height: 8),
                            TextFormField(
                              controller: _rankingController,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.15),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: AppColors.gold, width: 1.5)),
                                hintText: 'Optionnel (ex: 250, NC)',
                                hintStyle: const TextStyle(color: Colors.white54),
                              ),
                            ),
                            const SizedBox(height: 28),
                          ],

                          // Niveau auto-évalué
                          Text(AppLocalizations.of(context).profileEditLevel, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: List.generate(5, (index) {
                              final level = index + 1;
                              final isSelected = _selectedLevel == level;
                              return ChoiceChip(
                                label: Text(AppLocalizations.of(context).profileEditLevelBtn(level), style: TextStyle(color: isSelected ? Colors.white : Colors.white70, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                                selected: isSelected,
                                selectedColor: AppColors.coral,
                                backgroundColor: Colors.white.withValues(alpha: 0.12),
                                onSelected: (selected) {
                                  if (selected) setState(() => _selectedLevel = level);
                                },
                              );
                            }),
                          ),
                          const SizedBox(height: 24),

                          // Côté de jeu
                          Text(AppLocalizations.of(context).profileEditPosition, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                          const SizedBox(height: 8),
                          Builder(
                            builder: (context) {
                              final normPos = AppL10n.normalizePositionId(_preferredPosition);
                              final currentPos = (normPos == 'LEFT' || normPos == 'RIGHT' || normPos == 'BOTH') ? normPos : null;
                              return DropdownButtonFormField<String>(
                                value: currentPos,
                                dropdownColor: const Color(0xFF1E2638),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white.withValues(alpha: 0.15),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                ),
                                items: [
                                  DropdownMenuItem(value: 'LEFT', child: Text(AppL10n.tr(context, fr: "Gauche", en: "Left", pt: "Esquerda", es: "Izquierda", it: "Sinistra"), style: const TextStyle(color: Colors.white))),
                                  DropdownMenuItem(value: 'RIGHT', child: Text(AppL10n.tr(context, fr: "Droite", en: "Right", pt: "Direita", es: "Derecha", it: "Destra"), style: const TextStyle(color: Colors.white))),
                                  DropdownMenuItem(value: 'BOTH', child: Text(AppL10n.tr(context, fr: "Polyvalent", en: "Both sides", pt: "Polivalente", es: "Polivalente", it: "Polivalente"), style: const TextStyle(color: Colors.white))),
                                ],
                                onChanged: (val) => setState(() => _preferredPosition = val),
                                hint: Text(AppLocalizations.of(context).profileEditSelect, style: const TextStyle(color: Colors.white54)),
                              );
                            },
                          ),
                          const SizedBox(height: 18),

                          // Disponibilités
                          Text(AppLocalizations.of(context).profileEditAvailability, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                          const SizedBox(height: 8),
                          Builder(
                            builder: (context) {
                              final normAvail = AppL10n.normalizeAvailabilityId(_availability);
                              final currentAvail = (normAvail == 'EVENINGS_WEEKENDS' || normAvail == 'WEEKDAYS' || normAvail == 'ALWAYS' || normAvail == 'VARIABLE') ? normAvail : null;
                              return DropdownButtonFormField<String>(
                                value: currentAvail,
                                dropdownColor: const Color(0xFF1E2638),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: Colors.white.withValues(alpha: 0.15),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                                ),
                                items: [
                                  DropdownMenuItem(value: 'EVENINGS_WEEKENDS', child: Text(AppL10n.tr(context, fr: "Soirs & Week-ends", en: "Evenings & Weekends", pt: "Noites & Fins de semana", es: "Tardes y Fines de semana", it: "Sere e Fine settimana"), style: const TextStyle(color: Colors.white))),
                                  DropdownMenuItem(value: 'WEEKDAYS', child: Text(AppL10n.tr(context, fr: "En semaine", en: "Weekdays", pt: "Dias de semana", es: "Entre semana", it: "In settimana"), style: const TextStyle(color: Colors.white))),
                                  DropdownMenuItem(value: 'ALWAYS', child: Text(AppL10n.tr(context, fr: "Tout le temps", en: "Always available", pt: "Sempre disponível", es: "Siempre disponible", it: "Sempre disponibile"), style: const TextStyle(color: Colors.white))),
                                  DropdownMenuItem(value: 'VARIABLE', child: Text(AppL10n.tr(context, fr: "Variable", en: "Flexible", pt: "Horários flexíveis", es: "Horarios flexibles", it: "Orari flessibili"), style: const TextStyle(color: Colors.white))),
                                ],
                                onChanged: (val) => setState(() => _availability = val),
                                hint: Text(AppLocalizations.of(context).profileEditSelect, style: const TextStyle(color: Colors.white54)),
                              );
                            },
                          ),
                          const SizedBox(height: 18),

                          // Raquette de Beach Tennis
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                AppL10n.tr(context, fr: "Votre Raquette de Beach Tennis 🎾", en: "Your Beach Tennis Racket 🎾", pt: "Sua Raquete de Beach Tennis 🎾", es: "Tu Pala de Beach Tennis 🎾", it: "La Tua Racchetta da Beach Tennis 🎾"),
                                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  backgroundColor: const Color(0xFF00E5FF).withValues(alpha: 0.15),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                icon: const Icon(Icons.auto_awesome, color: Color(0xFF00E5FF), size: 14),
                                label: Text(
                                  AppL10n.tr(context, fr: "Configurateur Intelligent", en: "Smart Configurator", pt: "Configurador Inteligente", es: "Configurador Inteligente", it: "Configuratore Intelligente"),
                                  style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                                onPressed: () async {
                                  final appState = context.read<AppState>();
                                  final user = appState.currentUser;
                                  await SmartRacketPickerDialog.show(context, currentUser: user);
                                  if (!mounted) return;
                                  final updated = appState.currentUser;
                                  if (updated?.racket != null) {
                                    setState(() {
                                      _racketController.text = updated!.racket!;
                                    });
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _racketController,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                            decoration: InputDecoration(
                              hintText: AppL10n.tr(
                                context,
                                fr: "Ex: Drop Shot Conqueror, Nox AR10, Heroe's Predator, Sexy...",
                                en: "Ex: Drop Shot Conqueror, Nox AR10, Heroe's Predator, Sexy...",
                                pt: "Ex: Drop Shot Conqueror, Nox AR10, Heroe's...",
                                es: "Ej: Drop Shot Conqueror, Nox AR10, Heroe's Predator, Sexy...",
                                it: "Es: Drop Shot Conqueror, Nox AR10, Heroe's Predator, Sexy...",
                              ),
                              hintStyle: const TextStyle(color: Colors.white54, fontSize: 13),
                              prefixIcon: const Icon(Icons.sports_tennis, color: AppColors.gold),
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: 0.15),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25))),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              "Drop Shot",
                              "Heroe's",
                              "Nox",
                              "Sexy",
                              "Vision",
                              "Quicksand",
                              "MBET",
                              "Turquoise",
                            ].map((brand) => ActionChip(
                              backgroundColor: Colors.white.withValues(alpha: 0.08),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.white.withValues(alpha: 0.2))),
                              label: Text(brand, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                              onPressed: () {
                                setState(() {
                                  if (_racketController.text.isEmpty) {
                                    _racketController.text = brand;
                                  } else if (!_racketController.text.contains(brand)) {
                                    _racketController.text = "$brand ${_racketController.text}".trim();
                                  }
                                });
                              },
                            )).toList(),
                          ),
                          const SizedBox(height: 24),

                          // Partner Finder Switch
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(color: AppColors.coral.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(12)),
                                  child: const Icon(Icons.handshake, color: AppColors.coral),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(AppLocalizations.of(context).profileEditLookingForPartner, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.white)),
                                      const SizedBox(height: 4),
                                      Text(AppLocalizations.of(context).profileEditLookingForPartnerSub, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _isLookingForPartner,
                                  onChanged: (val) {
                                    setState(() {
                                      _isLookingForPartner = val;
                                    });
                                  },
                                  activeThumbColor: AppColors.coral,
                                )
                              ],
                            ),
                          ),
                          const SizedBox(height: 32),

                          // Bouton Enregistrer
                          ElevatedButton(
                            onPressed: _isSaving ? null : _saveProfile,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.coral,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              elevation: 4,
                            ),
                            child: _isSaving 
                                ? const CircularProgressIndicator(color: Colors.white)
                                : Text(AppLocalizations.of(context).profileEditSaveBtn, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(height: 40),
                        ],
                      ),
                    ),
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
