import 'dart:io';

import 'package:flutter/material.dart';

/// Whether to use the layout made for a hand-held screen. Tablets get the one for computers.
abstract final class Phone {
  /// A real phone or tablet, whatever its size.
  static final bool device = Platform.isAndroid || Platform.isIOS;

  /// Set by tests, which run on a computer.
  static bool pretend = false;
  static bool of(BuildContext context) =>
      (pretend || device) && MediaQuery.sizeOf(context).shortestSide < 600;
}

/// Room at the sides of a page.
double padOf(BuildContext context) => Phone.of(context) ? 18 : 48;

/// Room the phone keeps for its clock at the top.
double topOf(BuildContext context) => MediaQuery.paddingOf(context).top;

/// Height of the tabs at the bottom of a phone, with the room under them.
double tabsOf(BuildContext context) => Phone.of(context) ? barOf(context) + 70 : 0;

/// Where the floating tabs stand above the edge of the screen.
double barOf(BuildContext context) {
  final edge = MediaQuery.paddingOf(context).bottom;
  // Android keeps real buttons there; the iPhone only a thin line.
  return Platform.isAndroid ? edge + 8 : (edge - 12).clamp(12.0, 60.0);
}

TextStyle headingOf(BuildContext context) =>
    TextStyle(fontSize: Phone.of(context) ? 18 : 23, fontWeight: FontWeight.w700);
