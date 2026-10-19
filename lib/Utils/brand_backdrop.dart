import 'package:material_ui/material_ui.dart';

/// The splash's background, static: deep navy, soft light near the top and
/// two colour glows in the corners. Shared by the first-run screens
/// (onboarding, permissions) so they read as one flow with the splash.
class BrandBackdrop extends StatelessWidget {
  const BrandBackdrop({super.key});

  static const Color background = Color(0xFF081740);
  static const Color purple = Color(0xFF4E14D1);
  static const Color purpleLight = Color(0xFF8B5CF6);
  static const Color blue = Color(0xFF3B82F6);

  /// Buttons, active dots.
  static const LinearGradient accent = LinearGradient(
    colors: [purple, blue],
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
  );

  /// Icon tiles.
  static const LinearGradient tile = LinearGradient(
    colors: [purple, purpleLight],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.5),
                radius: 1.1,
                colors: [Color(0xFF1C2F78), background],
              ),
            ),
          ),
          _glow(const Alignment(1.1, -0.9), purple, 0.35),
          _glow(const Alignment(-1.1, 0.7), blue, 0.22),
        ],
      ),
    );
  }

  Widget _glow(Alignment alignment, Color color, double opacity) {
    return Align(
      alignment: alignment,
      child: Container(
        width: 320,
        height: 320,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [
              color.withValues(alpha: opacity),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full-width gradient button used on the first-run screens.
class BrandButton extends StatelessWidget {
  const BrandButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Shows a spinner in place of the icon and ignores taps.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: BrandBackdrop.accent,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: BrandBackdrop.purple.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: busy ? null : onTap,
          child: SizedBox(
            height: 54,
            width: double.infinity,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Poppins',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                if (busy || icon != null) const SizedBox(width: 10),
                if (busy)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else if (icon != null)
                  Icon(icon, color: Colors.white, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
