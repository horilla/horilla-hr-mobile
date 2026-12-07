import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import 'pressable.dart';

/// The search box that sits above a list: an icon, the text, and a cross to
/// clear it once something is typed.
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.hint,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(left: AppSpace.x16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.field),
        boxShadow: AppShadows.card,
      ),
      child: Row(
        children: [
          const Icon(Icons.search, size: 20, color: AppColors.ink4),
          const SizedBox(width: AppSpace.x10),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: AppText.body.copyWith(fontSize: 14),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hint,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: AppSpace.x16,
                ),
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              if (value.text.isEmpty) {
                return const SizedBox(width: AppSpace.x16);
              }
              return Semantics(
                button: true,
                label: 'Clear search',
                excludeSemantics: true,
                child: Pressable(
                  onTap: () {
                    controller.clear();
                    onChanged('');
                  },
                  child: const SizedBox(
                    width: kMinHitTarget,
                    height: kMinHitTarget,
                    child: Icon(Icons.close, size: 18, color: AppColors.ink3),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
