/// 旧关键词是一整条正则，多个词用顶层 `|` 分隔。迁移时只拆顶层，
/// 括号、字符类和转义竖线都保留给正则本身。
library;

import 'package:PiliPlus/utils/filter/filter_rule.dart';

abstract final class LegacyBanWord {
  static final _metachar = RegExp(r'[.*+?^${}()|[\]\\]');
  static final _escapeCode = RegExp(r'[A-Za-z0-9]');
  static const _slash = '\\';

  static List<String> split(String source) {
    if (source.isEmpty) return const [];
    final result = <String>[];
    final buffer = StringBuffer();
    var groupDepth = 0;
    var inCharClass = false;

    void flush() {
      final part = buffer.toString();
      buffer.clear();
      // 空分支在正则里表示匹配任意内容，迁成显式空正则，不能悄悄丢掉。
      result.add(part.isEmpty ? '(?:)' : part);
    }

    for (var i = 0; i < source.length; i++) {
      final char = source[i];
      if (char == _slash) {
        buffer.write(char);
        if (i + 1 < source.length) buffer.write(source[++i]);
        continue;
      }
      if (inCharClass) {
        if (char == ']') inCharClass = false;
        buffer.write(char);
        continue;
      }
      switch (char) {
        case '[':
          inCharClass = true;
        case '(':
          groupDepth++;
        case ')':
          if (groupDepth > 0) groupDepth--;
        case '|' when groupDepth == 0:
          flush();
          continue;
      }
      buffer.write(char);
    }
    flush();
    return result;
  }

  /// 片段里的元字符全部被转义时，它本意就是普通文字；否则按正则迁移。
  static String? asPlainText(String fragment) {
    final buffer = StringBuffer();
    for (var i = 0; i < fragment.length; i++) {
      final char = fragment[i];
      if (char == _slash) {
        if (i + 1 >= fragment.length) return null;
        final next = fragment[++i];
        // \d、\b、\x41、\u0041、\1 等是正则语义，不能拆成普通字母。
        if (_escapeCode.hasMatch(next)) return null;
        buffer.write(next);
        continue;
      }
      if (_metachar.hasMatch(char)) return null;
      buffer.write(char);
    }
    return buffer.toString();
  }

  static FilterCondition condition(String fragment, FilterField field) {
    final plain = asPlainText(fragment);
    return FilterCondition(
      field: field,
      op: plain == null ? FilterOp.matches : FilterOp.contains,
      values: [plain ?? fragment],
    );
  }
}
