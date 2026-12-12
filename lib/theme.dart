import 'package:flutter/material.dart';

/// โทนสีของแอป: ขาว / ส้ม rgb(255,130,0) / เทา–เทาเข้ม
const Color kBrandOrange = Color.fromRGBO(255, 130, 0, 1);
const Color kDarkGray = Color(0xFF3A3D42);
const Color kMidGray = Color(0xFF6B7078);

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: kBrandOrange,
    brightness: Brightness.light,
  ).copyWith(
    primary: kBrandOrange,
    onPrimary: const Color(0xFF1F2124), // ตัวอักษรเข้มบนส้ม ให้อ่านชัด (ขาวบนส้มคอนทราสต์ต่ำ)
    primaryContainer: const Color(0xFFFFE9D2),
    onPrimaryContainer: const Color(0xFF3A1D00),
    secondary: kDarkGray,
    onSecondary: Colors.white,
    secondaryContainer: const Color(0xFFE6E7E9),
    onSecondaryContainer: kDarkGray,
    tertiary: kMidGray,
    surface: Colors.white,
    onSurface: const Color(0xFF26282C),
    onSurfaceVariant: kMidGray,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: const Color(0xFFF7F7F8),
    surfaceContainer: const Color(0xFFF2F2F3),
    surfaceContainerHigh: const Color(0xFFECECED),
    surfaceContainerHighest: const Color(0xFFE6E7E9),
    outline: const Color(0xFF9A9EA5),
    outlineVariant: const Color(0xFFD9DADD),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: kDarkGray,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 1,
      iconTheme: IconThemeData(color: kBrandOrange),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 1,
      shadowColor: Colors.black26,
    ),
    // ปุ่มหลัก/บันทึก: เทาเข้มตัวอักษรขาว (อ่านชัด ไม่แย่งสีส้มของไอคอน/หัวข้อ)
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: kDarkGray,
        foregroundColor: Colors.white,
        iconColor: Colors.white,
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: kDarkGray,
        foregroundColor: Colors.white,
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: kDarkGray,
        side: const BorderSide(color: kBrandOrange, width: 1.5),
        minimumSize: const Size(64, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: kBrandOrange, width: 2)),
    ),
    dividerTheme: const DividerThemeData(color: Color(0xFFD9DADD)),
  );
}
