import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class AppColors {
  static const background = Color(0xFFF5F5F7);
  static const card = Color(0xFFFFFFFF);
  static const label = Color(0xFF1D1D1F);
  static const secondary = Color(0xFF626773);
  static const separator = Color(0xFFE2E4E9);
  static const outline = Color(0xFF939BA9);
  static const blue = Color(0xFF285FC9);
  static const brandTint = Color(0xFFEBF2FD);
  static const green = Color(0xFF19734D);
  static const orange = Color(0xFF945715);
  static const red = Color(0xFFB53542);
  static const warningTint = Color(0xFFFAF2E7);
  static const errorTint = Color(0xFFFBEFF0);
  static const neutralTint = Color(0xFFEEF0F4);
  static const purple = Color(0xFF67518A);
  static const teal = Color(0xFF2B7078);
  static const paper = Color(0xFFFCFCFD);
  static const ink = Color(0xFF151B23);
  static const inkBlue = Color(0xFF1669CF);
  static const inkRed = Color(0xFFCF263B);
  static const inkGreen = Color(0xFF137947);
  static const codeKeyword = Color(0xFFB251AD);
  static const codeLiteral = Color(0xFF236DB2);
  static const codeString = Color(0xFF198260);
  static const codeComment = Color(0xFF647487);
}

abstract final class AppSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const page = 20.0;
  static const section = 24.0;
  static const major = 32.0;
  static const spacious = 40.0;
  static const touch = 48.0;
}

abstract final class AppRadius {
  static const control = 10.0;
  static const panel = 14.0;
  static const modal = 20.0;
}

abstract final class AppLayout {
  static const navigation = 760.0;
  static const workspace = 850.0;
  static const splitContent = 760.0;
  static const reading = 720.0;
  static const content = 1040.0;
  static const form = 560.0;

  static bool isWide(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= navigation && size.height >= 520;
  }

  static bool isSplit(BuildContext context, {double? width}) {
    final size = MediaQuery.sizeOf(context);
    return (width ?? size.width) >= workspace && size.width > size.height;
  }

  static double pageInset(BuildContext context) =>
      isWide(context) ? AppSpace.major : AppSpace.page;
}

abstract final class AppText {
  static const largeTitle = TextStyle(
      fontSize: 32,
      fontWeight: FontWeight.w700,
      letterSpacing: -.45,
      height: 1.22,
      color: AppColors.label);
  static const title = TextStyle(
      fontSize: 23,
      fontWeight: FontWeight.w700,
      height: 1.28,
      color: AppColors.label);
  static const headline = TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      height: 1.36,
      color: AppColors.label);
  static const body = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w400,
      height: 1.5,
      color: AppColors.label);
  static const callout = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 1.44,
      color: AppColors.label);
  static const footnote = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.42,
      color: AppColors.secondary);
  static const caption = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      height: 1.35,
      color: AppColors.secondary);
  static const number = TextStyle(
      fontSize: 24,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
      color: AppColors.label);
  static const code = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13,
      height: 1.55,
      color: AppColors.label);
}

const SystemUiOverlayStyle appOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: AppColors.card,
  systemNavigationBarDividerColor: AppColors.card,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

class AppTheme {
  static ThemeData light({List<String>? fontFallback}) {
    const control = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.control)),
    );
    const panel = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.panel)),
      side: BorderSide(color: AppColors.separator),
    );
    const modal = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.modal)),
    );
    const border = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppRadius.control)),
      borderSide: BorderSide(color: AppColors.separator),
    );
    final controlText = AppText.callout.copyWith(fontWeight: FontWeight.w600);
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.blue).copyWith(
      primary: AppColors.blue,
      onPrimary: AppColors.card,
      primaryContainer: AppColors.brandTint,
      onPrimaryContainer: AppColors.blue,
      secondary: AppColors.secondary,
      onSecondary: AppColors.card,
      secondaryContainer: AppColors.neutralTint,
      onSecondaryContainer: AppColors.label,
      surface: AppColors.card,
      onSurface: AppColors.label,
      onSurfaceVariant: AppColors.secondary,
      surfaceContainerHighest: AppColors.neutralTint,
      surfaceTint: Colors.transparent,
      outline: AppColors.outline,
      outlineVariant: AppColors.separator,
      error: AppColors.red,
      errorContainer: AppColors.errorTint,
    );

    return ThemeData(
      useMaterial3: true,
      fontFamilyFallback: fontFallback,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.background,
      dividerColor: AppColors.separator,
      iconTheme: const IconThemeData(size: 22, color: AppColors.secondary),
      textTheme: TextTheme(
        displaySmall: AppText.largeTitle,
        headlineSmall: AppText.title,
        titleLarge: AppText.title,
        titleMedium: AppText.headline,
        titleSmall: controlText,
        bodyLarge: AppText.body,
        bodyMedium: AppText.callout,
        bodySmall: AppText.footnote,
        labelLarge: controlText,
        labelMedium: AppText.caption,
        labelSmall: AppText.caption,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.label,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: AppSpace.md,
        titleTextStyle: AppText.headline,
        iconTheme: IconThemeData(color: AppColors.label, size: 22),
        systemOverlayStyle: appOverlayStyle,
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
        minimumSize: const Size(0, AppSpace.touch),
        shape: control,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        textStyle: controlText,
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, AppSpace.touch),
        shape: control,
        side: const BorderSide(color: AppColors.outline),
        textStyle: controlText,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      )),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
        shape: control,
        textStyle: controlText,
        minimumSize: const Size(0, AppSpace.touch),
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
      )),
      iconButtonTheme: IconButtonThemeData(
          style: IconButton.styleFrom(
        shape: control,
        iconSize: 22,
      )),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: AppColors.card,
        contentPadding:
            EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: 14),
        hintStyle: AppText.footnote,
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.control)),
          borderSide: BorderSide(color: AppColors.blue, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.control)),
          borderSide: BorderSide(color: AppColors.red),
        ),
      ),
      cardTheme: const CardThemeData(
        color: AppColors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: panel,
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: AppSpace.lg),
        iconColor: AppColors.secondary,
        titleTextStyle: AppText.callout,
        subtitleTextStyle: AppText.footnote,
      ),
      dividerTheme: const DividerThemeData(
          color: AppColors.separator, thickness: 1, space: 1),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: modal,
        titleTextStyle: AppText.title,
        contentTextStyle: AppText.callout,
        constraints: BoxConstraints(maxWidth: AppLayout.form),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        shape: modal,
        constraints: BoxConstraints(maxWidth: AppLayout.reading),
        dragHandleColor: AppColors.outline,
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: AppColors.card,
        elevation: 4,
        surfaceTintColor: Colors.transparent,
        shape: panel,
        textStyle: AppText.callout,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: AppColors.card,
        height: 64,
        elevation: 0,
        indicatorColor: AppColors.brandTint,
        indicatorShape: control,
        labelTextStyle: WidgetStatePropertyAll(AppText.caption),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
          style: ButtonStyle(
        shape: const WidgetStatePropertyAll(control),
        textStyle: WidgetStatePropertyAll(controlText),
        side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.separator)),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? AppColors.brandTint
                : AppColors.card),
      )),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.blue,
        linearTrackColor: AppColors.neutralTint,
        linearMinHeight: 4,
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.label,
        contentTextStyle:
            TextStyle(fontSize: 14, height: 1.4, color: AppColors.card),
        shape: control,
      ),
      cupertinoOverrideTheme: const CupertinoThemeData(
        primaryColor: AppColors.blue,
        scaffoldBackgroundColor: AppColors.background,
        barBackgroundColor: AppColors.card,
        textTheme: CupertinoTextThemeData(
          primaryColor: AppColors.blue,
          textStyle: AppText.body,
          actionTextStyle: TextStyle(fontSize: 15, color: AppColors.blue),
          tabLabelTextStyle: AppText.caption,
          navTitleTextStyle: AppText.headline,
          navLargeTitleTextStyle: AppText.largeTitle,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      }),
    );
  }
}
