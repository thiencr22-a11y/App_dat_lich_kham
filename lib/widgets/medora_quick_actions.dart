import 'package:flutter/material.dart';

class MedoraQuickAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const MedoraQuickAction(this.icon, this.label, this.onTap);
}

class MedoraQuickActions extends StatelessWidget {
  final List<MedoraQuickAction> actions;
  const MedoraQuickActions({super.key, required this.actions});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (actions.isEmpty) return const SizedBox.shrink();
      final columns = constraints.maxWidth >= 700 ? actions.length : 2;
      final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final action in actions)
            SizedBox(
              width: width,
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: action.onTap,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 68),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFDCEAE6)),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          action.icon,
                          color: const Color(0xFF087F8C),
                          size: 23,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            action.label,
                            style: const TextStyle(
                              color: Color(0xFF173B3D),
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
