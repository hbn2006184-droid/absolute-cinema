import 'dart:io';

import 'package:flutter/material.dart';

/// Whether to use the layout made for a hand-held screen. Tablets get the one for computers.
abstract final class Phone {
  /// Set by tests, which run on a computer.
  static bool pretend = false;
  static bool of(BuildContext context) =>
      (pretend || Platform.isAndroid || Platform.isIOS) && MediaQuery.sizeOf(context).shortestSide < 600;
}

/// Room at the sides of a page.
double padOf(BuildContext context) => Phone.of(context) ? 18 : 48;

/// Room the phone keeps for its clock at the top.
double topOf(BuildContext context) => MediaQuery.paddingOf(context).top;

/// Height of the tabs at the bottom of a phone, with the room under them.
double tabsOf(BuildContext context) => Phone.of(context) ? 58 + MediaQuery.paddingOf(context).bottom : 0;

TextStyle headingOf(BuildContext context) =>
    TextStyle(fontSize: Phone.of(context) ? 18 : 23, fontWeight: FontWeight.w700);
