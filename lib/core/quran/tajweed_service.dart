import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';

enum TajweedRule {
  none,
  maddNecessary,   // مد لازم / واجب متصل (٤–٦ حركات)
  maddPermissible, // مد جائز منفصل / عارض للسكون (٢–٤–٦ حركات)
  maddNormal,      // مد طبيعي (حركتان)
  ghunnah,         // غنة (نون وميم مشددتان)
  ikhfa,           // إخفاء وإخفاء شفوي
  idghamGhunnah,   // إدغام بغنة وإدغام شفوي
  iqlab,           // إقلاب
  qalqalah,        // قلقلة (قطب جد)
  silent,          // حرف لا يُنطق / همزة وصل / لام شمسية / إدغام بلا غنة
  imalah,          // إمالة وتقليل (ورش والدوري)
}

class TajweedSegment {
  final String text;
  final TajweedRule rule;

  const TajweedSegment({required this.text, required this.rule});
}

class TajweedLegendItem {
  final TajweedRule rule;
  final String titleAr;
  final String detailAr;

  const TajweedLegendItem({
    required this.rule,
    required this.titleAr,
    required this.detailAr,
  });
}

class _ArabicCluster {
  final String base;
  String marks;
  String raw;

  _ArabicCluster(this.base)
      : marks = '',
        raw = base;
}

/// Hybrid Scholarly Tajweed Service for Itqan Quran (Flutter).
/// - Hafs: Fetches official Quran.com v4 `uthmani_tajweed` (Dar Al-Ma'rifah verified)
///   with instant grapheme-safe offline fallback.
/// - Warsh / Qalun / Al-Duri: Grapheme-cluster-safe KFGQPC Tajweed rule engine
///   preserving 100% authentic KFGQPC glyphs & diacritics (including Imalah/Taqlil).
class TajweedService {
  static const List<TajweedLegendItem> legend = [
    TajweedLegendItem(
      rule: TajweedRule.maddNecessary,
      titleAr: 'مد لازم وواجب',
      detailAr: '٤–٦ حركات',
    ),
    TajweedLegendItem(
      rule: TajweedRule.maddPermissible,
      titleAr: 'مد جائز وعارض',
      detailAr: '٢–٤–٦ حركات',
    ),
    TajweedLegendItem(
      rule: TajweedRule.ghunnah,
      titleAr: 'غنة',
      detailAr: 'نون وميم مشددتان',
    ),
    TajweedLegendItem(
      rule: TajweedRule.ikhfa,
      titleAr: 'إخفاء',
      detailAr: 'حقيقي وشفوي',
    ),
    TajweedLegendItem(
      rule: TajweedRule.idghamGhunnah,
      titleAr: 'إدغام بغنة',
      detailAr: 'ينمو وميم ساكنة',
    ),
    TajweedLegendItem(
      rule: TajweedRule.iqlab,
      titleAr: 'إقلاب',
      detailAr: 'قلب النون ميماً',
    ),
    TajweedLegendItem(
      rule: TajweedRule.qalqalah,
      titleAr: 'قلقلة',
      detailAr: 'ق ط ب ج د ساكنة',
    ),
    TajweedLegendItem(
      rule: TajweedRule.silent,
      titleAr: 'لا يُنطق / بلا غنة',
      detailAr: 'وصل وشمسية وساقط',
    ),
    TajweedLegendItem(
      rule: TajweedRule.imalah,
      titleAr: 'إمالة وتقليل',
      detailAr: 'ورش والدوري',
    ),
  ];

  static Color? colorForRule(TajweedRule rule, bool isDark) {
    switch (rule) {
      case TajweedRule.maddNecessary:
        return isDark ? const Color(0xFFFF6B6B) : const Color(0xFFC62828);
      case TajweedRule.maddPermissible:
        return isDark ? const Color(0xFFFF9E57) : const Color(0xFFD85A00);
      case TajweedRule.maddNormal:
        return isDark ? const Color(0xFFE6957A) : const Color(0xFFA94E32);
      case TajweedRule.ghunnah:
        return isDark ? const Color(0xFF4ADE80) : const Color(0xFF1B8A4C);
      case TajweedRule.ikhfa:
        return isDark ? const Color(0xFF34D399) : const Color(0xFF0D7C66);
      case TajweedRule.idghamGhunnah:
        return isDark ? const Color(0xFFD98AF5) : const Color(0xFF9C27B0);
      case TajweedRule.iqlab:
        return isDark ? const Color(0xFFB794F4) : const Color(0xFF6A35B8);
      case TajweedRule.qalqalah:
        return isDark ? const Color(0xFF60A5FA) : const Color(0xFF1565C0);
      case TajweedRule.silent:
        return isDark ? const Color(0xFF7C8782) : const Color(0xFF9A958C);
      case TajweedRule.imalah:
        return isDark ? const Color(0xFF38BDF8) : const Color(0xFF00798C);
      case TajweedRule.none:
        return null;
    }
  }

  static const Map<String, TajweedRule> _quranComMap = {
    'madda_necessary': TajweedRule.maddNecessary,
    'madda_obligatory': TajweedRule.maddNecessary,
    'madda_permissible': TajweedRule.maddPermissible,
    'madda_normal': TajweedRule.maddNormal,
    'ghunnah': TajweedRule.ghunnah,
    'ikhafa': TajweedRule.ikhfa,
    'ikhafa_shafawi': TajweedRule.ikhfa,
    'idgham_ghunnah': TajweedRule.idghamGhunnah,
    'idgham_shafawi': TajweedRule.idghamGhunnah,
    'iqlab': TajweedRule.iqlab,
    'qalaqah': TajweedRule.qalqalah,
    'ham_wasl': TajweedRule.silent,
    'laam_shamsiyah': TajweedRule.silent,
    'slnt': TajweedRule.silent,
    'idgham_wo_ghunnah': TajweedRule.silent,
    'idgham_mutajanisayn': TajweedRule.silent,
    'idgham_mutaqaribayn': TajweedRule.silent,
  };

  static List<TajweedSegment> _mergeAdjacent(List<TajweedSegment> raw) {
    final merged = <TajweedSegment>[];
    for (final seg in raw) {
      if (seg.text.isEmpty) continue;
      if (merged.isNotEmpty && merged.last.rule == seg.rule) {
        merged[merged.length - 1] = TajweedSegment(
          text: merged.last.text + seg.text,
          rule: seg.rule,
        );
      } else {
        merged.add(seg);
      }
    }
    return merged;
  }

  static List<TajweedSegment> parseQuranComMarkup(String markup) {
    final cleaned = markup
        .replaceAll(
          RegExp(r'''<span\s+class=["']?end["']?[^>]*>.*?</span>''', caseSensitive: false),
          '',
        )
        .trim();

    final segments = <TajweedSegment>[];
    final regex = RegExp(
      r'''<tajweed\s+class=["']?([a-zA-Z0-9_-]+)["']?[^>]*>([\s\S]*?)</tajweed>''',
      caseSensitive: false,
    );

    int lastIdx = 0;
    for (final m in regex.allMatches(cleaned)) {
      if (m.start > lastIdx) {
        final plain = cleaned
            .substring(lastIdx, m.start)
            .replaceAll(RegExp(r'<[^>]+>'), '');
        if (plain.isNotEmpty) {
          segments.add(TajweedSegment(text: plain, rule: TajweedRule.none));
        }
      }
      final cls = (m.group(1) ?? '').toLowerCase();
      final inner = (m.group(2) ?? '').replaceAll(RegExp(r'<[^>]+>'), '');
      if (inner.isNotEmpty) {
        segments.add(
          TajweedSegment(
            text: inner,
            rule: _quranComMap[cls] ?? TajweedRule.none,
          ),
        );
      }
      lastIdx = m.end;
    }

    if (lastIdx < cleaned.length) {
      final tail = cleaned
          .substring(lastIdx)
          .replaceAll(RegExp(r'<[^>]+>'), '');
      if (tail.isNotEmpty) {
        segments.add(TajweedSegment(text: tail, rule: TajweedRule.none));
      }
    }

    return _mergeAdjacent(segments);
  }

  static final Map<int, Map<int, List<TajweedSegment>>> _hafsCache = {};

  /// Fetches & caches official Quran.com v4 scholar-verified Hafs Tajweed markup
  static Future<Map<int, List<TajweedSegment>>> fetchHafsTajweedForSurah(
    int surahNumber,
  ) async {
    if (_hafsCache.containsKey(surahNumber)) {
      return _hafsCache[surahNumber]!;
    }
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse(
        'https://api.quran.com/api/v4/quran/verses/uthmani_tajweed?chapter_number=$surahNumber',
      );
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'ItqanQuran/1.0');
      final res = await req.close();
      if (res.statusCode != 200) return {};
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      final verses = (decoded is Map ? decoded['verses'] : null) as List? ?? [];

      final map = <int, List<TajweedSegment>>{};
      for (final v in verses) {
        if (v is! Map) continue;
        final key = v['verse_key']?.toString() ?? '';
        final parts = key.split(':');
        if (parts.length < 2) continue;
        final ayahNum = int.tryParse(parts[1]);
        final markup = v['text_uthmani_tajweed']?.toString() ?? '';
        if (ayahNum != null && markup.isNotEmpty) {
          map[ayahNum] = parseQuranComMarkup(markup);
        }
      }
      if (map.isNotEmpty) {
        if (_hafsCache.length >= 3) {
          _hafsCache.remove(_hafsCache.keys.first);
        }
        _hafsCache[surahNumber] = map;
      }
      return map;
    } catch (_) {
      return {};
    } finally {
      client.close(force: true);
    }
  }

  // ===========================================================================
  // Grapheme-Cluster-Safe KFGQPC Tajweed Analyzer (Warsh/Qalun/Duri + Fallback)
  // ===========================================================================
  static bool _isCombiningMark(int rune) {
    return (rune >= 0x064B && rune <= 0x065F) ||
        rune == 0x0670 ||
        (rune >= 0x06D6 && rune <= 0x06ED);
  }

  static const Set<String> _vowelMarks = {
    '\u064E', '\u064F', '\u0650', '\u064B', '\u064C', '\u064D',
  };
  static const Set<String> _tanweenMarks = {'\u064B', '\u064C', '\u064D'};
  static const Set<String> _sukunMarks = {'\u0652', '\u06E1'};
  static const String _shaddah = '\u0651';
  static const String _maddah = '\u0653';
  static const Set<String> _smallMeem = {'\u06E2', '\u06ED'};
  static const Set<String> _zeroSilent = {'\u06DF', '\u06E0'};
  static const String _imalahDot = '\u06EA';
  static const String _waslDot = '\u06EC';

  static const Set<String> _qalqalah = {'ق', 'ط', 'ب', 'ج', 'د'};
  static const Set<String> _idghamGhunnah = {'ي', 'ن', 'م', 'و'};
  static const Set<String> _idghamWoGhunnah = {'ل', 'ر'};
  static const Set<String> _ikhfa = {
    'ت', 'ث', 'ج', 'د', 'ذ', 'ز', 'س', 'ش', 'ص', 'ض', 'ط', 'ظ', 'ف', 'ق', 'ك',
  };
  static const Set<String> _maddCarriers = {'ا', 'و', 'ي', 'ى', 'ۦ', 'ۥ'};

  static bool _hasAny(String marks, Set<String> set) {
    for (int i = 0; i < marks.length; i++) {
      if (set.contains(marks[i])) return true;
    }
    return false;
  }

  static int _nextLetterIndex(List<_ArabicCluster> clusters, int from) {
    for (int i = from + 1; i < clusters.length; i++) {
      final b = clusters[i].base;
      if (b == ' ' || b == '\u00A0') continue;
      if ((b == 'ا' || b == 'ٱ' || b == 'ى') && clusters[i].marks.isEmpty) {
        continue;
      }
      return i;
    }
    return -1;
  }

  static final Map<String, List<TajweedSegment>> _kfgqpcCache = {};
  static const int _maxKfgqpcCacheSize = 400;

  static List<TajweedSegment> analyzeKfgqpc(String text, String riwayah) {
    final cacheKey = '$riwayah|$text';
    final cached = _kfgqpcCache[cacheKey];
    if (cached != null) {
      return cached;
    }

    final clusters = <_ArabicCluster>[];
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (_isCombiningMark(rune) && clusters.isNotEmpty) {
        clusters.last.marks += ch;
        clusters.last.raw += ch;
      } else {
        clusters.add(_ArabicCluster(ch));
      }
    }

    final rules = List<TajweedRule>.filled(clusters.length, TajweedRule.none);

    for (int i = 0; i < clusters.length; i++) {
      final c = clusters[i];
      if (c.base == ' ') continue;

      final hasShaddah = c.marks.contains(_shaddah);
      final hasSukun = _hasAny(c.marks, _sukunMarks);
      final hasVowel = _hasAny(c.marks, _vowelMarks);
      final hasTanween = _hasAny(c.marks, _tanweenMarks);
      final hasMaddah = c.marks.contains(_maddah);
      final hasSmallMeem = _hasAny(c.marks, _smallMeem);
      final hasZeroSilent = _hasAny(c.marks, _zeroSilent);

      // 1. Hamzat Wasl & Silent Letters
      if (c.base == 'ٱ' ||
          (c.base == 'ا' && c.marks.contains(_waslDot)) ||
          hasZeroSilent) {
        rules[i] = TajweedRule.silent;
        continue;
      }

      // 2. Warsh & Al-Duri Imalah / Taqlil
      if ((riwayah == 'warsh' || riwayah == 'duri') &&
          c.marks.contains(_imalahDot)) {
        rules[i] = TajweedRule.imalah;
        continue;
      }

      // 3. Madd with Maddah sign
      if (hasMaddah) {
        final nextIdx = _nextLetterIndex(clusters, i);
        final nextC = nextIdx != -1 ? clusters[nextIdx] : null;
        final isLazimOrWajib = nextC != null &&
            (nextC.marks.contains(_shaddah) ||
                _hasAny(nextC.marks, _sukunMarks) ||
                nextC.base == 'ء' ||
                nextC.base == 'أ' ||
                nextC.base == 'إ' ||
                nextC.base == 'ئ' ||
                nextC.base == 'ؤ');
        rules[i] = isLazimOrWajib
            ? TajweedRule.maddNecessary
            : TajweedRule.maddPermissible;
        continue;
      }

      // 4. Iqlab
      if (hasSmallMeem) {
        rules[i] = TajweedRule.iqlab;
        continue;
      }

      // 5. Ghunnah (Noon / Meem Mushaddadah)
      if ((c.base == 'ن' || c.base == 'م') && hasShaddah) {
        rules[i] = TajweedRule.ghunnah;
        continue;
      }

      // 6. Laam Shamsiyah
      if (c.base == 'ل' && !hasVowel && !hasSukun && !hasShaddah) {
        if (i + 1 < clusters.length && clusters[i + 1].marks.contains(_shaddah)) {
          rules[i] = TajweedRule.silent;
          continue;
        }
      }

      // 7. Qalqalah
      if (_qalqalah.contains(c.base) && hasSukun) {
        rules[i] = TajweedRule.qalqalah;
        continue;
      }

      // 8. Noon Sakinah & Tanween
      final isNoonSakinah = c.base == 'ن' && !hasVowel && !hasShaddah;
      if (isNoonSakinah || hasTanween) {
        final nextIdx = _nextLetterIndex(clusters, i);
        if (nextIdx != -1) {
          final nextBase = clusters[nextIdx].base;
          if (nextBase == 'ب') {
            rules[i] = TajweedRule.iqlab;
            continue;
          }
          if (_idghamGhunnah.contains(nextBase)) {
            rules[i] = TajweedRule.idghamGhunnah;
            continue;
          }
          if (_idghamWoGhunnah.contains(nextBase)) {
            rules[i] = TajweedRule.silent;
            continue;
          }
          if (_ikhfa.contains(nextBase)) {
            rules[i] = TajweedRule.ikhfa;
            continue;
          }
        }
      }

      // 9. Meem Sakinah
      if (c.base == 'م' && !hasVowel && !hasShaddah) {
        final nextIdx = _nextLetterIndex(clusters, i);
        if (nextIdx != -1) {
          final nextBase = clusters[nextIdx].base;
          if (nextBase == 'ب') {
            rules[i] = TajweedRule.ikhfa;
            continue;
          }
          if (nextBase == 'م') {
            rules[i] = TajweedRule.idghamGhunnah;
            continue;
          }
        }
      }

      // 10. Subtle natural dagger Alif
      if (c.marks.contains('\u0670') && !_maddCarriers.contains(c.base)) {
        rules[i] = TajweedRule.maddNormal;
      }
    }

    final result = _mergeAdjacent([
      for (int i = 0; i < clusters.length; i++)
        TajweedSegment(text: clusters[i].raw, rule: rules[i]),
    ]);
    if (_kfgqpcCache.length >= _maxKfgqpcCacheSize) {
      _kfgqpcCache.remove(_kfgqpcCache.keys.first);
    }
    _kfgqpcCache[cacheKey] = result;
    return result;
  }
}
