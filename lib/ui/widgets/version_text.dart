import 'package:flutter/material.dart';

const String kVersionFontFamily = 'HanyiWenHei85W';
const List<String> kVersionFontFallback = <String>['MiSans'];

final RegExp _nyeVersionPattern = RegExp(r'NYE\.[A-Za-z0-9]+');

String updateVersionLabel(String version) {
  final trimmed = version.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed.toUpperCase().startsWith('NYE.')) return trimmed;
  return 'v$trimmed';
}

TextSpan buildVersionTextSpan(String text, {TextStyle? style}) {
  final base = style ?? const TextStyle();
  final versionStyle = base.copyWith(
    fontFamily: kVersionFontFamily,
    fontFamilyFallback: kVersionFontFallback,
  );
  final spans = <InlineSpan>[];
  var start = 0;
  for (final match in _nyeVersionPattern.allMatches(text)) {
    if (match.start > start) {
      spans.add(TextSpan(text: text.substring(start, match.start)));
    }
    spans.add(TextSpan(text: match.group(0), style: versionStyle));
    start = match.end;
  }
  if (start < text.length) {
    spans.add(TextSpan(text: text.substring(start)));
  }
  return TextSpan(children: spans);
}

class VersionText extends StatelessWidget {
  const VersionText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      buildVersionTextSpan(text, style: style),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}
