import 'package:flutter/widgets.dart';

String tr(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'en' ? en : zh;
