enum LyricAuxScope { currentLine, allLines, hidePlayed }

LyricAuxScope auxScopeFromName(String? name) {
  switch (name) {
    case 'allLines':
      return LyricAuxScope.allLines;
    case 'hidePlayed':
      return LyricAuxScope.hidePlayed;
    default:
      return LyricAuxScope.currentLine;
  }
}

String auxScopeLabel(LyricAuxScope scope) {
  switch (scope) {
    case LyricAuxScope.currentLine:
      return '仅当前行';
    case LyricAuxScope.allLines:
      return '所有行';
    case LyricAuxScope.hidePlayed:
      return '已播行除外';
  }
}

double resolveAuxTarget({
  required LyricAuxScope scope,
  required bool enabled,
  required bool hasAuxText,
  required int lineIndex,
  required int currentLineIndex,
}) {
  if (!enabled || !hasAuxText) return 0;
  switch (scope) {
    case LyricAuxScope.currentLine:
      return lineIndex == currentLineIndex ? 1 : 0;
    case LyricAuxScope.allLines:
      return 1;
    case LyricAuxScope.hidePlayed:
      if (currentLineIndex < 0) return 1;
      return lineIndex >= currentLineIndex ? 1 : 0;
  }
}
