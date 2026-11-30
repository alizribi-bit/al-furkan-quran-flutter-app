import 'package:flutter/material.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import '../core/theme/zen_theme.dart';
import '../core/quran/surah_data.dart';
import '../core/quran/tafsir_service.dart';
import '../core/quran/tajweed_service.dart';
import 'mushaf_book_page.dart';

/// Book-Grade Authentic Arabic Tafsir Bottom Sheet for Flutter.
/// Displays 8 verified scholarly sources (Al-Muyassar, Al-Mukhtasar, Al-Saadi,
/// Ibn Kathir, Ibn Ashur, Al-Jalalayn, Al-Baghawi, Gharib Al-Quran),
/// adjustable font size, single-ayah / full-range modes, and Tajweed verse preview.
class TafsirSheet extends StatefulWidget {
  final int surahNumber;
  final String surahNameAr;
  final String riwayah;
  final List<Map<String, dynamic>> ayahs;
  final int initialAyahNumber;
  final bool tajweedEnabled;
  final Map<int, List<TajweedSegment>> hafsTajweedMap;

  const TafsirSheet({
    super.key,
    required this.surahNumber,
    required this.surahNameAr,
    required this.riwayah,
    required this.ayahs,
    required this.initialAyahNumber,
    required this.tajweedEnabled,
    required this.hafsTajweedMap,
  });

  @override
  State<TafsirSheet> createState() => _TafsirSheetState();
}

class _TafsirSheetState extends State<TafsirSheet> {
  late String _selectedBookSlug;
  late int _activeAyahNumber;
  bool _rangeMode = false;
  double _fontSize = 18.0;
  Map<int, String> _tafsirMap = {};
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _selectedBookSlug = _loadSavedBook();
    _fontSize = _loadSavedFontSize();
    _activeAyahNumber = widget.initialAyahNumber;
    _loadTafsir();
  }

  String _loadSavedBook() {
    try {
      if (Hive.isBoxOpen('hifz_box')) {
        final saved = Hive.box('hifz_box').get('preferred_tafsir_book')?.toString();
        if (saved != null && TafsirService.books.any((b) => b.slug == saved)) {
          return saved;
        }
      }
    } catch (_) {}
    return TafsirService.books.first.slug;
  }

  double _loadSavedFontSize() {
    try {
      if (Hive.isBoxOpen('hifz_box')) {
        final saved = Hive.box('hifz_box').get('tafsir_font_size');
        if (saved is num && saved >= 14 && saved <= 28) {
          return saved.toDouble();
        }
      }
    } catch (_) {}
    return 18.0;
  }

  void _selectBook(String slug) {
    setState(() => _selectedBookSlug = slug);
    try {
      if (Hive.isBoxOpen('hifz_box')) {
        Hive.box('hifz_box').put('preferred_tafsir_book', slug);
      }
    } catch (_) {}
    _loadTafsir();
  }

  void _adjustFontSize(double delta) {
    final next = (_fontSize + delta).clamp(14.0, 28.0);
    setState(() => _fontSize = next);
    try {
      if (Hive.isBoxOpen('hifz_box')) {
        Hive.box('hifz_box').put('tafsir_font_size', next);
      }
    } catch (_) {}
  }

  Future<void> _loadTafsir() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    final map = await TafsirService.fetchSurahTafsir(
      _selectedBookSlug,
      widget.surahNumber,
    );
    if (!mounted) return;
    setState(() {
      _tafsirMap = map;
      _loading = false;
      _error = map.isEmpty;
    });
  }

  List<String> _paragraphsForAyah(int ayahNum) {
    final direct = _tafsirMap[ayahNum];
    if (direct != null && direct.isNotEmpty) {
      return TafsirService.sanitizeParagraphs(direct);
    }
    if (_tafsirMap.isNotEmpty) {
      final keys = _tafsirMap.keys.toList()..sort();
      if (ayahNum > keys.last) {
        return TafsirService.sanitizeParagraphs(_tafsirMap[keys.last]!);
      }
    }
    return [];
  }

  Widget _buildVerseCard({
    required Map<String, dynamic> ayah,
    required bool isDark,
    required Color inkColor,
    required Color goldText,
    required Color sageColor,
    String? headerMeta,
  }) {
    final ayahNum = ayah['num'] as int;
    final ayahText = (ayah['text'] as String).trim();
    final fontFamily = QuranScriptService.fontFamilyForRiwayah(widget.riwayah);
    final baseStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: (_fontSize + 8).clamp(22.0, 34.0),
      height: 2.15,
      color: inkColor,
    );

    final List<InlineSpan> spans = [];
    if (widget.tajweedEnabled) {
      final segments = (widget.riwayah == 'hafs' &&
              (widget.hafsTajweedMap[ayahNum]?.isNotEmpty ?? false))
          ? widget.hafsTajweedMap[ayahNum]!
          : TajweedService.analyzeKfgqpc(ayahText, widget.riwayah);
      for (final seg in segments) {
        final c = TajweedService.colorForRule(seg.rule, isDark);
        spans.add(
          TextSpan(
            text: seg.text,
            style: c != null ? baseStyle.copyWith(color: c) : baseStyle,
          ),
        );
      }
    } else {
      spans.add(TextSpan(text: ayahText, style: baseStyle));
    }

    spans.add(
      TextSpan(
        text: ' ﴿${MushafBookPage.toArabicIndic(ayahNum)}﴾',
        style: baseStyle.copyWith(color: goldText),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF19241F) : const Color(0xFFF8F3E6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF27362F) : const Color(0xFFDFD4BE),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (headerMeta != null) ...[
            Text(
              headerMeta,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: sageColor,
              ),
            ),
            const SizedBox(height: 8),
            Divider(
              height: 1,
              color: isDark ? const Color(0xFF24322B) : const Color(0xFFE8DFCE),
            ),
            const SizedBox(height: 10),
          ],
          Directionality(
            textDirection: TextDirection.rtl,
            child: RichText(
              textAlign: TextAlign.right,
              textDirection: TextDirection.rtl,
              text: TextSpan(children: spans),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141D19) : const Color(0xFFFFFDF8);
    final surfaceBg = isDark ? const Color(0xFF17211C) : const Color(0xFFFBF7EE);
    final inkColor = isDark ? const Color(0xFFEDE2CC) : const Color(0xFF1D221F);
    final bodyColor = isDark ? const Color(0xFFE7DFCE) : const Color(0xFF222825);
    final mutedColor = isDark ? const Color(0xFF93A49C) : const Color(0xFF6B756E);
    final dividerColor = isDark ? const Color(0xFF23302A) : const Color(0xFFE8E0D0);
    final sageColor = isDark ? ZenTheme.darkSage : ZenTheme.lightSage;
    final goldText = isDark ? const Color(0xFFD9B664) : const Color(0xFFA57E2B);

    final activeBook = TafsirService.getBySlug(_selectedBookSlug);
    final activeIdx = widget.ayahs.indexWhere(
      (a) => (a['num'] as int) == _activeAyahNumber,
    );
    final safeIdx = activeIdx >= 0 ? activeIdx : 0;
    final activeAyah =
        widget.ayahs.isNotEmpty ? widget.ayahs[safeIdx] : null;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        height: MediaQuery.of(context).size.height * 0.88,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2F4037) : const Color(0xFFD6CCBA),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: sageColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.menu_book, color: sageColor, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'التفسير الموثوق · سورة ${widget.surahNameAr}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: inkColor,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${activeBook.nameAr} — ${activeBook.institutionAr}',
                          style: TextStyle(fontSize: 11, color: mutedColor),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  // Font size - / +
                  Container(
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(Icons.remove, size: 16, color: sageColor),
                          onPressed: () => _adjustFontSize(-2),
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
                          padding: EdgeInsets.zero,
                          tooltip: 'تصغير خط التفسير',
                        ),
                        Text(
                          '${_fontSize.round()}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: inkColor,
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.add, size: 16, color: sageColor),
                          onPressed: () => _adjustFontSize(2),
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 34),
                          padding: EdgeInsets.zero,
                          tooltip: 'تكبير خط التفسير',
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close, color: mutedColor),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: dividerColor),

            // Book selector + single/range mode
            Container(
              color: surfaceBg,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: TafsirService.books.map((book) {
                        final isSel = book.slug == _selectedBookSlug;
                        return Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: InkWell(
                            onTap: () => _selectBook(book.slug),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isSel
                                    ? sageColor
                                    : (isDark
                                        ? const Color(0xFF1C2621)
                                        : const Color(0xFFFFFDF8)),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSel ? sageColor : dividerColor,
                                ),
                              ),
                              child: Text(
                                book.shortNameAr,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: isSel ? Colors.white : inkColor,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${activeBook.authorAr} · ${activeBook.category}',
                          style: TextStyle(fontSize: 11, color: mutedColor),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => setState(() => _rangeMode = false),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: !_rangeMode ? bg : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'آية بآية',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: !_rangeMode ? inkColor : mutedColor,
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () => setState(() => _rangeMode = true),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: _rangeMode ? bg : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  'كامل المقطع (${MushafBookPage.toArabicIndic(widget.ayahs.length)})',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _rangeMode ? inkColor : mutedColor,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Divider(height: 1, color: dividerColor),

            // Body
            Expanded(
              child: _loading
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: sageColor),
                          const SizedBox(height: 12),
                          Text(
                            'جاري تحميل ${activeBook.nameAr}...',
                            style: TextStyle(fontSize: 13, color: mutedColor),
                          ),
                        ],
                      ),
                    )
                  : _error
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'تعذر تحميل التفسير حالياً. يرجى التحقق من اتصال الإنترنت.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 14, color: mutedColor),
                                ),
                                const SizedBox(height: 14),
                                ElevatedButton.icon(
                                  onPressed: _loadTafsir,
                                  icon: const Icon(Icons.refresh, size: 18),
                                  label: const Text('إعادة المحاولة'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: sageColor,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : !_rangeMode && activeAyah != null
                          ? ListView(
                              padding: const EdgeInsets.all(18),
                              children: [
                                _buildVerseCard(
                                  ayah: activeAyah,
                                  isDark: isDark,
                                  inkColor: inkColor,
                                  goldText: goldText,
                                  sageColor: sageColor,
                                  headerMeta:
                                      'سورة ${widget.surahNameAr} · الآية ${MushafBookPage.toArabicIndic(activeAyah['num'] as int)}',
                                ),
                                const SizedBox(height: 18),
                                ..._paragraphsForAyah(activeAyah['num'] as int).map(
                                  (p) => Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: SelectableText(
                                      p,
                                      textAlign: TextAlign.justify,
                                      style: TextStyle(
                                        fontSize: _fontSize,
                                        height: 1.95,
                                        color: bodyColor,
                                      ),
                                    ),
                                  ),
                                ),
                                if (_paragraphsForAyah(activeAyah['num'] as int).isEmpty)
                                  Text(
                                    'لم يتوفر نص تفسير لهذه الآية في هذا الكتاب؛ جرب اختيار «التفسير الميسر» أو «السعدي».',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 13, color: mutedColor),
                                  ),
                              ],
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.all(18),
                              itemCount: widget.ayahs.length,
                              separatorBuilder: (_, __) => Padding(
                                padding: const EdgeInsets.symmetric(vertical: 16),
                                child: Divider(height: 1, color: dividerColor),
                              ),
                              itemBuilder: (ctx, idx) {
                                final ayah = widget.ayahs[idx];
                                final ayahNum = ayah['num'] as int;
                                final paras = _paragraphsForAyah(ayahNum);
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    _buildVerseCard(
                                      ayah: ayah,
                                      isDark: isDark,
                                      inkColor: inkColor,
                                      goldText: goldText,
                                      sageColor: sageColor,
                                    ),
                                    const SizedBox(height: 12),
                                    ...paras.map(
                                      (p) => Padding(
                                        padding: const EdgeInsets.only(bottom: 10),
                                        child: SelectableText(
                                          p,
                                          textAlign: TextAlign.justify,
                                          style: TextStyle(
                                            fontSize: _fontSize,
                                            height: 1.9,
                                            color: bodyColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
            ),

            // Footer with Ayah Stepper & Attribution
            Container(
              color: surfaceBg,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!_rangeMode) ...[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: safeIdx > 0
                                  ? () => setState(() {
                                        _activeAyahNumber =
                                            widget.ayahs[safeIdx - 1]['num'] as int;
                                      })
                                  : null,
                              icon: const Icon(Icons.chevron_right, size: 18),
                              label: const Text('الآية السابقة'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: inkColor,
                                side: BorderSide(color: dividerColor),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: safeIdx < widget.ayahs.length - 1
                                  ? () => setState(() {
                                        _activeAyahNumber =
                                            widget.ayahs[safeIdx + 1]['num'] as int;
                                      })
                                  : null,
                              icon: const Icon(Icons.chevron_left, size: 18),
                              label: const Text('الآية التالية'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: sageColor,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                    Text(
                      'المصدر الموثوق: ${activeBook.nameAr} · ${activeBook.institutionAr}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: mutedColor),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
