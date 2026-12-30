import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../../../widgets/ngam_network_image.dart';

/// Merchant-side Pet Care & Boarding Profile card displayed inside incoming
/// Pet Hotel / Cat Hotel booking details in `Ngam_Business`.
class MerchantPetCareCard extends StatelessWidget {
  final Map<String, dynamic> rawMeta;
  final bool isDark;

  const MerchantPetCareCard({
    super.key,
    required this.rawMeta,
    required this.isDark,
  });

  List<Map<String, dynamic>> get _pets {
    final raw = rawMeta['pet_profiles'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((m) =>
            (m['name'] ?? '').toString().trim().isNotEmpty ||
            (m['breed'] ?? '').toString().trim().isNotEmpty)
        .toList();
  }

  void _openVaccinePreview(BuildContext context, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: NgamNetworkImage(
                imageUrl: url,
                fit: BoxFit.contain,
                cacheWidth: 1080,
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const HugeIcon(
                  icon: HugeIcons.strokeRoundedCancel01,
                  color: Colors.white,
                  size: 22,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _speciesLabel(Map<String, dynamic> p) {
    final sp = (p['species'] ?? 'cat').toString().trim().toLowerCase();
    final other = (p['species_other'] ?? '').toString().trim();
    if (sp == 'other' && other.isNotEmpty) return other;
    return 'pet_stay.species_$sp'.tr();
  }

  @override
  Widget build(BuildContext context) {
    final pets = _pets;
    if (pets.isEmpty) return const SizedBox.shrink();

    const accent = Color(0xFFF59E0B);
    final textPrimary = isDark ? Colors.white : const Color(0xFF0F172A);
    final textSecondary = isDark ? Colors.white70 : const Color(0xFF475569);
    final emergPhone = (rawMeta['pet_emergency_contact'] ?? '').toString().trim();
    final prefVet = (rawMeta['pet_preferred_vet'] ?? '').toString().trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.11 : 0.07),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.34 : 0.26),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const HugeIcon(
                icon: HugeIcons.strokeRoundedSparkles,
                size: 16,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'pet_stay.summary_card_title'.tr(),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'stay_mgmt.pet_pax_unit'.tr(args: ['${pets.length}']),
                  style: const TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (int i = 0; i < pets.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Divider(
                  height: 1,
                  color: accent.withValues(alpha: 0.22),
                ),
              ),
            _buildPetItem(context, pets[i], textPrimary, textSecondary, accent),
          ],
          if (emergPhone.isNotEmpty || prefVet.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1, color: accent.withValues(alpha: 0.22)),
            ),
            if (emergPhone.isNotEmpty)
              _metaRow(
                HugeIcons.strokeRoundedCall02,
                '${'pet_stay.summary_emergency_contact'.tr()}: $emergPhone',
                textPrimary,
              ),
            if (prefVet.isNotEmpty) ...[
              const SizedBox(height: 4),
              _metaRow(
                HugeIcons.strokeRoundedHospital02,
                '${'pet_stay.summary_preferred_vet'.tr()}: $prefVet',
                textSecondary,
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildPetItem(
    BuildContext context,
    Map<String, dynamic> p,
    Color textPrimary,
    Color textSecondary,
    Color accent,
  ) {
    final name = (p['name'] ?? '').toString().trim();
    final breed = (p['breed'] ?? '').toString().trim();
    final petSize = (p['pet_size'] ?? '').toString().trim().toLowerCase();
    final gender = (p['gender'] ?? '').toString().trim().toLowerCase();
    final neutered = p['neutered'];
    final age = (p['age'] ?? '').toString().trim();
    final weight = (p['weight_kg'] ?? '').toString().trim();
    final vacc = (p['vaccinated'] ?? '').toString().trim().toLowerCase();
    final vaccUrl = (p['vaccine_card_url'] ?? '').toString().trim();
    final fleaFree = p['flea_free'] == true;
    final housing = (p['housing_preference'] ?? '').toString().trim().toLowerCase();
    final microchip = (p['microchip_tag'] ?? '').toString().trim();
    final diet = (p['diet_type'] ?? '').toString().trim().toLowerCase();
    final feedSched = (p['feeding_schedule'] ?? '').toString().trim();
    final med = (p['medical_allergies'] ?? '').toString().trim();
    final temps = p['temperament'] is List
        ? (p['temperament'] as List)
            .map((e) => e.toString().trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];

    final isVaccOk = vacc == 'up_to_date';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$name • ${_speciesLabel(p)}${breed.isNotEmpty ? ' ($breed)' : ''}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: textPrimary,
                ),
              ),
            ),
            if (vaccUrl.isNotEmpty)
              GestureDetector(
                onTap: () => _openVaccinePreview(context, vaccUrl),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'pet_stay.vaccine_card_view'.tr(),
                    style: const TextStyle(
                      color: Color(0xFF10B981),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 5,
          children: [
            if (petSize.isNotEmpty)
              _pill('pet_stay.size_$petSize'.tr(), const Color(0xFF6366F1)),
            if (gender == 'male' || gender == 'female')
              _pill('pet_stay.gender_$gender'.tr(), accent),
            if (neutered is bool)
              _pill(
                neutered
                    ? 'pet_stay.neutered_yes'.tr()
                    : 'pet_stay.neutered_no'.tr(),
                const Color(0xFF38BDF8),
              ),
            if (age.isNotEmpty) _pill(age, const Color(0xFFA78BFA)),
            if (weight.isNotEmpty) _pill('$weight kg', const Color(0xFF60A5FA)),
            if (vacc.isNotEmpty)
              _pill(
                'pet_stay.vaccine_$vacc'.tr(),
                isVaccOk ? const Color(0xFF10B981) : const Color(0xFFEF4444),
              ),
            if (fleaFree)
              _pill('pet_stay.summary_flea_free_ok'.tr(), const Color(0xFF10B981)),
            if (housing == 'bring_own_cage')
              _pill('pet_stay.housing_bring_own_cage'.tr(), const Color(0xFF0EA5E9)),
            if (diet.isNotEmpty) _pill('pet_stay.diet_$diet'.tr(), accent),
            for (final t in temps)
              _pill('pet_stay.temp_$t'.tr(), const Color(0xFFEC4899)),
          ],
        ),
        if (microchip.isNotEmpty) ...[
          const SizedBox(height: 6),
          _metaRow(
            HugeIcons.strokeRoundedQrCode,
            '${'pet_stay.microchip_label'.tr()}: $microchip',
            textSecondary,
          ),
        ],
        if (feedSched.isNotEmpty) ...[
          const SizedBox(height: 6),
          _metaRow(
            HugeIcons.strokeRoundedRestaurant01,
            '${'pet_stay.feeding_schedule_label'.tr()}: $feedSched',
            textSecondary,
          ),
        ],
        if (med.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFEF4444).withValues(alpha: isDark ? 0.16 : 0.09),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFFEF4444).withValues(alpha: 0.40),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const HugeIcon(
                  icon: HugeIcons.strokeRoundedFirstAidKit,
                  size: 14,
                  color: Color(0xFFEF4444),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${'pet_stay.summary_medical_alert'.tr()}: $med',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.34)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: isDark ? Colors.white.withValues(alpha: 0.92) : color,
        ),
      ),
    );
  }

  Widget _metaRow(List<List<dynamic>> icon, String text, Color color) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: HugeIcon(icon: icon, size: 13.5, color: color),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, color: color, height: 1.35),
          ),
        ),
      ],
    );
  }
}
