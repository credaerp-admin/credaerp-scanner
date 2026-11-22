import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  // Vibrant Modern Medical & Pharmacy Palette
  static const Color primary = Color(0xFF0D9488);        // Vibrant Medical Teal 500
  static const Color primaryDark = Color(0xFF0F766E);    // Deep Pine Teal 700
  static const Color primaryLight = Color(0xFF2DD4BF);   // Crisp Mint 400
  static const Color primarySoft = Color(0xFFF0FDFA);    // Ultra soft teal background

  // Dedicated Advance Order Accent
  static const Color advanceAccent = Color(0xFF2563EB);  // Electric Royal Blue 600
  static const Color advanceBlue = advanceAccent;        // Alias for Advance Order Blue
  static const Color advanceDark = Color(0xFF1D4ED8);    // Deep Blue 700
  static const Color advanceSoft = Color(0xFFEFF6FF);    // Soft Blue 50

  static const Color surface = Color(0xFFFFFFFF);
  static const Color background = Color(0xFFF8FAFC);     // Slate 50 (clean modern bg)
  
  static const Color success = Color(0xFF10B981);        // Emerald 500
  static const Color successSoft = Color(0xFFECFDF5);    // Emerald 50
  
  static const Color warning = Color(0xFFF59E0B);        // Amber 500
  static const Color warningSoft = Color(0xFFFFFBEB);    // Amber 50
  
  static const Color error = Color(0xFFEF4444);          // Red 500
  static const Color errorSoft = Color(0xFFFFF1F2);      // Rose 50
  
  static const Color textMain = Color(0xFF0F172A);       // Slate 900
  static const Color textMuted = Color(0xFF64748B);      // Slate 500
  static const Color border = Color(0xFFE2E8F0);         // Slate 200

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF0F766E), Color(0xFF0D9488)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient advanceGradient = LinearGradient(
    colors: [Color(0xFF1E40AF), Color(0xFF2563EB)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient successGradient = LinearGradient(
    colors: [Color(0xFF047857), Color(0xFF10B981)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static ThemeData get light {
    final baseTheme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        brightness: Brightness.light,
        surface: surface,
      ),
      scaffoldBackgroundColor: background,
    );

    return baseTheme.copyWith(
      textTheme: GoogleFonts.interTextTheme(baseTheme.textTheme).apply(
        bodyColor: textMain,
        displayColor: textMain,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: textMain,
        elevation: 0,
        centerTitle: false,
        scrolledUnderElevation: 2,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        titleTextStyle: GoogleFonts.inter(
          color: textMain,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        iconTheme: const IconThemeData(color: textMain),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: primary,
        unselectedItemColor: textMuted,
        backgroundColor: Colors.white,
        type: BottomNavigationBarType.fixed,
        elevation: 16,
        selectedLabelStyle:
            GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600),
        unselectedLabelStyle:
            GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w500),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: GoogleFonts.inter(
              fontWeight: FontWeight.w600, fontSize: 15, letterSpacing: -0.2),
        ).copyWith(
          overlayColor:
              WidgetStateProperty.all(Colors.white.withValues(alpha: 0.15)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: const BorderSide(color: border, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: GoogleFonts.inter(
              fontWeight: FontWeight.w600, fontSize: 15, letterSpacing: -0.2),
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: border, width: 1),
        ),
        color: Colors.white,
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: primary, width: 2),
        ),
        labelStyle: GoogleFonts.inter(color: textMuted, fontSize: 14),
        hintStyle: GoogleFonts.inter(color: textMuted.withValues(alpha: 0.7), fontSize: 14),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        titleTextStyle: GoogleFonts.inter(
            fontSize: 15, fontWeight: FontWeight.w600, color: textMain),
        subtitleTextStyle: GoogleFonts.inter(fontSize: 13, color: textMuted),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  // Common Box Shadows
  static List<BoxShadow> get subtleShadow => [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.04),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.02),
          blurRadius: 2,
          offset: const Offset(0, 1),
        ),
      ];

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.06),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ];
}

class ConnectionStatusPill extends StatelessWidget {
  final bool isConnected;
  final bool isConnecting;

  const ConnectionStatusPill({
    super.key,
    required this.isConnected,
    required this.isConnecting,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, label, color) = isConnected
        ? (Icons.wifi, 'Connected', AppTheme.success)
        : isConnecting
            ? (Icons.sync, 'Connecting', AppTheme.warning)
            : (Icons.wifi_off, 'Offline', AppTheme.error);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(label,
              style: GoogleFonts.inter(
                  fontSize: 12, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Dynamic, modern Stock Status Pill Badge for In-Stock, Low-Stock, and Out-of-Stock
class StockStatusBadge extends StatelessWidget {
  final num stock;
  final num? requestedQty;

  const StockStatusBadge({
    super.key,
    num? stock,
    num? availableStock,
    num? requestedQty,
    num? requestedQuantity,
  })  : stock = availableStock ?? stock ?? 0,
        requestedQty = requestedQuantity ?? requestedQty;

  @override
  Widget build(BuildContext context) {
    final bool isOut = stock <= 0;
    final bool isLow = !isOut && requestedQty != null && stock < requestedQty!;

    final Color bg = isOut
        ? AppTheme.errorSoft
        : isLow
            ? AppTheme.warningSoft
            : AppTheme.successSoft;

    final Color textCol = isOut
        ? const Color(0xFFE11D48)
        : isLow
            ? const Color(0xFFD97706)
            : const Color(0xFF059669);

    final Color borderCol = isOut
        ? const Color(0xFFFECDD3)
        : isLow
            ? const Color(0xFFFDE68A)
            : const Color(0xFFA7F3D0);

    final String label = isOut
        ? '🔴 Out of Stock'
        : isLow
            ? '🟠 Partial ($stock avail)'
            : '🟢 In Stock ($stock)';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderCol, width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: textCol,
        ),
      ),
    );
  }
}
