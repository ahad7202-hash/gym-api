import 'package:flutter/material.dart';

/// Shared "energetic" look for the login, sign-up and member screens.
class Fancy {
  static const navy = Color(0xFF0F172A);
  static const blue = Color(0xFF1E3A8A);
  static const violet = Color(0xFF6D28D9);
  static const orange = Color(0xFFFF7A18);
  static const pink = Color(0xFFFF3D77);
  static const cyan = Color(0xFF22D3EE);
  static const green = Color(0xFF10B981);
  static const page = Color(0xFFF4F5FB);
  static const fieldFill = Color(0xFFF3F5FA);

  static const darkGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, blue, violet],
  );
  static const hotGradient = LinearGradient(colors: [orange, pink]);
  static const coolGradient = LinearGradient(colors: [violet, blue]);
  static const freshGradient = LinearGradient(colors: [Color(0xFF06B6D4), green]);

  /// Theme used inside the member area (cards, buttons, nav bar).
  static ThemeData memberTheme(ThemeData base) {
    final scheme = ColorScheme.fromSeed(seedColor: violet, surface: Colors.white);
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: page,
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        shadowColor: Colors.black12,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        elevation: 8,
        indicatorColor: orange.withValues(alpha: 0.18),
        iconTheme: WidgetStateProperty.resolveWith((s) =>
            IconThemeData(color: s.contains(WidgetState.selected) ? pink : Colors.grey.shade600)),
        labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? pink : Colors.grey.shade700)),
      ),
      tabBarTheme: const TabBarThemeData(labelColor: violet, indicatorColor: pink, dividerColor: Colors.transparent),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: violet,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  /// Rounded filled input like on the login page.
  static InputDecoration input(String label, IconData icon, {Widget? suffix}) {
    OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: blue),
      suffixIcon: suffix,
      filled: true,
      fillColor: fieldFill,
      isDense: false,
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      border: border(Colors.transparent),
      enabledBorder: border(Colors.transparent),
      focusedBorder: border(violet, 1.8),
      errorBorder: border(Colors.red.shade300),
      focusedErrorBorder: border(Colors.red, 1.8),
    );
  }

  static List<BoxShadow> softShadow([Color color = Colors.black]) =>
      [BoxShadow(color: color.withValues(alpha: 0.10), blurRadius: 18, offset: const Offset(0, 8))];
}

/// Dark blue-to-violet gradient with soft glowing circles.
class GradientBackground extends StatelessWidget {
  const GradientBackground({super.key});

  Widget _glow(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0.0)]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: Fancy.darkGradient),
      child: Stack(clipBehavior: Clip.hardEdge, children: [
        Positioned(top: -90, right: -70, child: _glow(260, Fancy.orange)),
        Positioned(top: 160, left: -60, child: _glow(160, Fancy.pink)),
        Positioned(bottom: -110, left: -80, child: _glow(300, Fancy.cyan)),
        Positioned(bottom: 120, right: -50, child: _glow(140, Fancy.violet)),
      ]),
    );
  }
}

/// Gradient button with a soft glow. [onPressed] null = disabled.
class GradientButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final Gradient gradient;
  final double height;
  const GradientButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.gradient = Fancy.hotGradient,
    this.height = 54,
  });

  @override
  Widget build(BuildContext context) {
    final glow = gradient is LinearGradient ? (gradient as LinearGradient).colors.last : Fancy.pink;
    return Opacity(
      opacity: onPressed == null ? 0.6 : 1,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: glow.withValues(alpha: 0.35), blurRadius: 16, offset: const Offset(0, 8))],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: SizedBox(
              height: height,
              child: Center(
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 1),
                  child: IconTheme.merge(data: const IconThemeData(color: Colors.white), child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Colourful stat tile (gradient icon bubble, big number, label).
class FancyStat extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final Gradient gradient;
  const FancyStat({super.key, required this.value, required this.label, required this.icon, required this.gradient});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: Fancy.softShadow()),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(gradient: gradient, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: Colors.white, size: 20),
        ),
        const SizedBox(height: 10),
        FittedBox(child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Fancy.navy))),
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.2, color: Colors.grey.shade600)),
      ]),
    );
  }
}

/// White rounded panel with a soft shadow.
class FancyCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const FancyCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: Fancy.softShadow()),
        child: child,
      );
}
