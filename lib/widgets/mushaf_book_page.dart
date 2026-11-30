import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../core/theme/zen_theme.dart';
import '../core/audio/audio_player_service.dart';
import '../core/quran/surah_data.dart';
import '../core/quran/tajweed_service.dart';

/// Authentic Flowing Mushaf Book Page Widget for Flutter (Optimized for Low-RAM / Old Phones)
/// Renders ayahs as continuous justified Uthmanic prose split into memoized 10-ayah
/// RepaintBoundary chunks so long Surahs (e.g. Al-Baqarah 286 ayahs) stay silky-smooth
/// and only repaint the 1-2 chunks affected by playback highlight or tap-to-peek.
class MushafBookPage extends StatefulWidget {
  final int surahNumber;
  final String surahNameAr;
  final int startAyah;
  final int endAyah;
  final String riwayah;
  final List<Map<String, dynamic>> ayahs;
  final double fontSize;
  final int maskingTier; // 0 = visible, 1 = blurred, 2 = hidden
  final bool showFirstWordCue;
  final Set<int> peekedAyahs;
  final bool isPlaybackActive;
  final int currentAyahNumber;
  final GoldenLoopPhase activePhase;
  final int activeChainEndAyah;
  final bool tajweedEnabled;
  final Map<int, List<TajweedSegment>> hafsTajweedMap;
  final bool isSimpleReading;
  final void Function(int ayahNum) onAyahTap;
  final void Function(int ayahNum)? onOpenTafsir;

  const MushafBookPage({
    super.key,
    required this.surahNumber,
    required this.surahNameAr,
    required this.startAyah,
    required this.endAyah,
    required this.riwayah,
    required this.ayahs,
    required this.fontSize,
    required this.maskingTier,
    required this.showFirstWordCue,
    required this.peekedAyahs,
    required this.isPlaybackActive,
    required this.currentAyahNumber,
    required this.activePhase,
    required this.activeChainEndAyah,
    this.tajweedEnabled = true,
    this.hafsTajweedMap = const {},
    this.isSimpleReading = false,
    required this.onAyahTap,
    this.onOpenTafsir,
  });

  static String toArabicIndic(int number) {
    const digits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return number.toString().replaceAllMapped(
          RegExp(r'\d'),
          (m) => digits[int.parse(m.group(0)!)],
        );
  }

  @override
  State<MushafBookPage> createState() => _MushafBookPageState();
}

class _MushafBookPageState extends State<MushafBookPage> {
  static const int _chunkSize = 10;
  bool _showTajweedLegend = false;

  String _riwayahLabel(String code) {
    switch (code) {
      case 'warsh':
        return 'رواية ورش عن نافع';
      case 'qalun':
        return 'رواية قالون عن نافع';
      case 'duri':
        return 'رواية الدوري عن أبي عمرو';
      default:
        return 'رواية حفص عن عاصم';
    }
  }

  String _basmalahForRiwayah(String code) {
    switch (code) {
      case 'warsh':
      case 'qalun':
        return 'بِسْمِ اِ۬للَّهِ اِ۬لرَّحْمَٰنِ اِ۬لرَّحِيمِ';
      case 'duri':
        return 'بِسۡمِ اِ۬للَّهِ اِ۬لرَّحۡمَٰنِ اِ۬لرَّحِيمِ';
      default:
        return 'بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageBg = isDark ? const Color(0xFF161F1B) : const Color(0xFFFFFDF8);
    final outerBorder =
        isDark ? const Color(0xFF26342D) : const Color(0xFFDFD5C3);
    final goldFrame = isDark
        ? const Color(0xFFC8A24A).withValues(alpha: 0.32)
        : const Color(0xFFC8A24A).withValues(alpha: 0.48);
    final goldText = isDark ? const Color(0xFFD9B664) : const Color(0xFFA57E2B);
    final sageColor = isDark ? ZenTheme.darkSage : ZenTheme.lightSage;
    final inkColor = isDark ? const Color(0xFFEDE2CC) : const Color(0xFF1D221F);
    final mutedMeta =
        isDark ? const Color(0xFF93A49C) : const Color(0xFF6B756E);
    final dividerColor =
        isDark ? const Color(0xFF24322B) : const Color(0xFFE8E0D0);

    final activeFontFamily =
        QuranScriptService.fontFamilyForRiwayah(widget.riwayah);

    // In Hafs, Surah 1 Ayah 1 IS the Basmalah; in Warsh, Qalun & Al-Duri, Ayah 1 starts at Al-Hamdu lillah
    final showBasmalah = widget.surahNumber != 9 &&
        widget.startAyah == 1 &&
        (widget.surahNumber != 1 || widget.riwayah != 'hafs');

    final List<List<Map<String, dynamic>>> chunks = [];
    for (int i = 0; i < widget.ayahs.length; i += _chunkSize) {
      final end = (i + _chunkSize < widget.ayahs.length)
          ? i + _chunkSize
          : widget.ayahs.length;
      chunks.add(widget.ayahs.sublist(i, end));
    }

    return Container(
      decoration: BoxDecoration(
        color: pageBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: outerBorder, width: 1.2),
      ),
      child: Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: goldFrame, width: 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Running Mushaf Page Header (Clean Unboxed Metadata)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'سورة ${widget.surahNameAr}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: inkColor,
                  ),
                ),
                Text(
                  '${_riwayahLabel(widget.riwayah)} · ${MushafBookPage.toArabicIndic(widget.startAyah)}–${MushafBookPage.toArabicIndic(widget.endAyah)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: mutedMeta,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Divider(height: 1, color: dividerColor),
            const SizedBox(height: 16),

            // Ornamental Surah Title Cartouche
            Center(
              child: Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1C2822)
                      : const Color(0xFFF7F1E3),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: goldFrame, width: 1),
                ),
                child: Text(
                  'سُورَةُ ${widget.surahNameAr}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: activeFontFamily,
                    fontSize: 24,
                    color: inkColor,
                    height: 1.5,
                  ),
                ),
              ),
            ),

            if (showBasmalah) ...[
              const SizedBox(height: 14),
              Text(
                _basmalahForRiwayah(widget.riwayah),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: activeFontFamily,
                  fontSize: 22,
                  color: inkColor.withValues(alpha: 0.9),
                  height: 1.7,
                ),
              ),
            ],

            const SizedBox(height: 16),

            // Memoized 10-Ayah Chunks (Each wrapped in RepaintBoundary for 60fps on old devices)
            for (int cIdx = 0; cIdx < chunks.length; cIdx++)
              RepaintBoundary(
                child: _MushafAyahChunk(
                  key: ValueKey(
                    'chunk_${widget.surahNumber}_${widget.riwayah}_${chunks[cIdx].first['num']}_${chunks[cIdx].last['num']}',
                  ),
                  ayahs: chunks[cIdx],
                  startAyah: widget.startAyah,
                  riwayah: widget.riwayah,
                  fontFamily: activeFontFamily,
                  fontSize: widget.fontSize,
                  maskingTier: widget.maskingTier,
                  showFirstWordCue: widget.showFirstWordCue,
                  peekedAyahs: widget.peekedAyahs,
                  isPlaybackActive: widget.isPlaybackActive,
                  currentAyahNumber: widget.currentAyahNumber,
                  activePhase: widget.activePhase,
                  activeChainEndAyah: widget.activeChainEndAyah,
                  tajweedEnabled: widget.tajweedEnabled,
                  hafsTajweedMap: widget.hafsTajweedMap,
                  isDark: isDark,
                  sageColor: sageColor,
                  inkColor: inkColor,
                  goldText: goldText,
                  onAyahTap: widget.onAyahTap,
                  onOpenTafsir: widget.onOpenTafsir,
                ),
              ),

            const SizedBox(height: 16),

            // Collapsible Dar Al-Ma'rifah Tajweed Color Key Legend
            if (widget.tajweedEnabled) ...[
              Divider(height: 1, color: dividerColor),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'مصحف التجويد الملون',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: mutedMeta,
                    ),
                  ),
                  InkWell(
                    onTap: () => setState(
                      () => _showTajweedLegend = !_showTajweedLegend,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        _showTajweedLegend
                            ? 'إخفاء دليل الألوان'
                            : 'دليل ألوان التجويد',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: sageColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (_showTajweedLegend) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: TajweedService.legend
                      .where(
                        (item) =>
                            item.rule != TajweedRule.imalah ||
                            widget.riwayah == 'warsh' ||
                            widget.riwayah == 'duri',
                      )
                      .map((item) {
                        final col =
                            TajweedService.colorForRule(item.rule, isDark) ??
                                inkColor;
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: col,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '${item.titleAr} (${item.detailAr})',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: col,
                              ),
                            ),
                          ],
                        );
                      })
                      .toList(),
                ),
              ],
              const SizedBox(height: 10),
            ],

            Divider(height: 1, color: dividerColor),
            const SizedBox(height: 10),

            // Running Mushaf Page Footer
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${widget.isSimpleReading ? 'قراءة عادية' : 'مقطع الحفظ'}: ${MushafBookPage.toArabicIndic(widget.startAyah)} – ${MushafBookPage.toArabicIndic(widget.endAyah)}',
                  style: TextStyle(fontSize: 11, color: mutedMeta),
                ),
                Flexible(
                  child: Text(
                    widget.maskingTier != 0
                        ? 'انقر على الآية للتلصص المؤقت (٢.٥ث)'
                        : 'انقر على أي آية لقراءة تفسيرها الموثوق',
                    textAlign: TextAlign.left,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: sageColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Memoized 10-Ayah Mushaf Prose Block.
/// Caches its TextSpan tree and TapGestureRecognizers so highlighting Ayah 42
/// does NOT rebuild/re-layout Ayahs 1–40 or 51–286!
class _MushafAyahChunk extends StatefulWidget {
  final List<Map<String, dynamic>> ayahs;
  final int startAyah;
  final String riwayah;
  final String fontFamily;
  final double fontSize;
  final int maskingTier;
  final bool showFirstWordCue;
  final Set<int> peekedAyahs;
  final bool isPlaybackActive;
  final int currentAyahNumber;
  final GoldenLoopPhase activePhase;
  final int activeChainEndAyah;
  final bool tajweedEnabled;
  final Map<int, List<TajweedSegment>> hafsTajweedMap;
  final bool isDark;
  final Color sageColor;
  final Color inkColor;
  final Color goldText;
  final void Function(int ayahNum) onAyahTap;
  final void Function(int ayahNum)? onOpenTafsir;

  const _MushafAyahChunk({
    super.key,
    required this.ayahs,
    required this.startAyah,
    required this.riwayah,
    required this.fontFamily,
    required this.fontSize,
    required this.maskingTier,
    required this.showFirstWordCue,
    required this.peekedAyahs,
    required this.isPlaybackActive,
    required this.currentAyahNumber,
    required this.activePhase,
    required this.activeChainEndAyah,
    required this.tajweedEnabled,
    required this.hafsTajweedMap,
    required this.isDark,
    required this.sageColor,
    required this.inkColor,
    required this.goldText,
    required this.onAyahTap,
    required this.onOpenTafsir,
  });

  @override
  State<_MushafAyahChunk> createState() => _MushafAyahChunkState();
}

class _MushafAyahChunkState extends State<_MushafAyahChunk> {
  final Map<int, TapGestureRecognizer> _recognizers = {};
  TextSpan? _cachedTextSpan;
  int _minAyah = 0;
  int _maxAyah = 0;
  int _lastActiveAyahInChunk = -1;
  String _lastPeekSignature = '';
  int _lastChainOverlapEnd = -1;

  @override
  void initState() {
    super.initState();
    _syncBounds();
    _rebuildSpans();
  }

  void _syncBounds() {
    if (widget.ayahs.isEmpty) {
      _minAyah = 0;
      _maxAyah = 0;
    } else {
      _minAyah = widget.ayahs.first['num'] as int;
      _maxAyah = widget.ayahs.last['num'] as int;
    }
  }

  int _computeActiveAyahInChunk(_MushafAyahChunk w) {
    if (!w.isPlaybackActive) return -1;
    if (w.currentAyahNumber >= _minAyah && w.currentAyahNumber <= _maxAyah) {
      return w.currentAyahNumber;
    }
    return -1;
  }

  String _computePeekSignature(_MushafAyahChunk w) {
    if (w.peekedAyahs.isEmpty) return '';
    final buf = StringBuffer();
    for (final a in w.ayahs) {
      final num = a['num'] as int;
      if (w.peekedAyahs.contains(num)) {
        buf.write('$num,');
      }
    }
    return buf.toString();
  }

  int _computeChainOverlapEnd(_MushafAyahChunk w) {
    if (!w.isPlaybackActive || w.activePhase != GoldenLoopPhase.phaseBChainLink) {
      return -1;
    }
    if (w.activeChainEndAyah < _minAyah) return -1;
    return w.activeChainEndAyah >= _maxAyah ? _maxAyah : w.activeChainEndAyah;
  }

  @override
  void didUpdateWidget(covariant _MushafAyahChunk oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncBounds();

    final newActiveInChunk = _computeActiveAyahInChunk(widget);
    final newPeekSig = _computePeekSignature(widget);
    final newChainEnd = _computeChainOverlapEnd(widget);

    final needsRebuild = oldWidget.ayahs.length != widget.ayahs.length ||
        oldWidget.riwayah != widget.riwayah ||
        oldWidget.fontFamily != widget.fontFamily ||
        oldWidget.fontSize != widget.fontSize ||
        oldWidget.maskingTier != widget.maskingTier ||
        oldWidget.showFirstWordCue != widget.showFirstWordCue ||
        oldWidget.tajweedEnabled != widget.tajweedEnabled ||
        oldWidget.isDark != widget.isDark ||
        !identical(oldWidget.hafsTajweedMap, widget.hafsTajweedMap) ||
        newActiveInChunk != _lastActiveAyahInChunk ||
        newPeekSig != _lastPeekSignature ||
        newChainEnd != _lastChainOverlapEnd;

    if (needsRebuild) {
      _rebuildSpans();
    }
  }

  TapGestureRecognizer _recognizerFor(int ayahNum) {
    final existing = _recognizers[ayahNum];
    if (existing != null) {
      existing.onTap = () => _handleTap(ayahNum);
      return existing;
    }
    final created = TapGestureRecognizer()..onTap = () => _handleTap(ayahNum);
    _recognizers[ayahNum] = created;
    return created;
  }

  void _handleTap(int ayahNum) {
    if (widget.maskingTier != 0) {
      widget.onAyahTap(ayahNum);
    } else if (widget.onOpenTafsir != null) {
      widget.onOpenTafsir!(ayahNum);
    }
  }

  (String, String) _splitFirstWord(String text) {
    final trimmed = text.trim();
    final idx = trimmed.indexOf(' ');
    if (idx == -1) return (trimmed, '');
    return (trimmed.substring(0, idx), trimmed.substring(idx));
  }

  void _rebuildSpans() {
    _lastActiveAyahInChunk = _computeActiveAyahInChunk(widget);
    _lastPeekSignature = _computePeekSignature(widget);
    _lastChainOverlapEnd = _computeChainOverlapEnd(widget);

    final isDark = widget.isDark;
    final sageColor = widget.sageColor;
    final inkColor = widget.inkColor;
    final goldText = widget.goldText;
    final List<InlineSpan> spans = [];

    for (final ayah in widget.ayahs) {
      final ayahNum = ayah['num'] as int;
      final ayahText = (ayah['text'] as String).trim();

      final isCurrent = _lastActiveAyahInChunk == ayahNum;
      final isPeeked = widget.peekedAyahs.contains(ayahNum);
      final isInActiveChain = _lastChainOverlapEnd >= ayahNum && ayahNum >= widget.startAyah;

      final isRevealed = widget.maskingTier == 0 || isCurrent || isPeeked;
      final isBlurred = widget.maskingTier == 1 && !isRevealed;
      final isHidden = widget.maskingTier == 2 && !isRevealed;

      final recognizer = (widget.maskingTier != 0 || widget.onOpenTafsir != null)
          ? _recognizerFor(ayahNum)
          : null;

      final baseStyle = TextStyle(
        fontFamily: widget.fontFamily,
        fontSize: widget.fontSize,
        height: 2.28,
        color: isCurrent
            ? (isDark ? const Color(0xFFFFF8EA) : const Color(0xFF12261D))
            : isPeeked
                ? (isDark ? const Color(0xFFE1F7EC) : const Color(0xFF153528))
                : inkColor,
        backgroundColor: isCurrent
            ? sageColor.withValues(alpha: isDark ? 0.24 : 0.16)
            : isPeeked
                ? const Color(0xFF2E7D32).withValues(alpha: isDark ? 0.22 : 0.14)
                : null,
        decoration: isInActiveChain && !isCurrent
            ? TextDecoration.underline
            : TextDecoration.none,
        decorationColor: goldText.withValues(alpha: 0.75),
        decorationThickness: 1.6,
      );

      if (isHidden) {
        final (firstWord, rest) = _splitFirstWord(ayahText);
        if (widget.showFirstWordCue && firstWord.isNotEmpty) {
          spans.add(
            TextSpan(
              text: firstWord,
              recognizer: recognizer,
              style: baseStyle.copyWith(color: sageColor),
            ),
          );
          if (rest.isNotEmpty) {
            spans.add(
              TextSpan(
                text: rest,
                recognizer: recognizer,
                style: baseStyle.copyWith(
                  color: Colors.transparent,
                  backgroundColor: isDark
                      ? const Color(0xFF223029).withValues(alpha: 0.85)
                      : const Color(0xFFEAE2D3).withValues(alpha: 0.8),
                  decoration: TextDecoration.underline,
                  decorationStyle: TextDecorationStyle.dotted,
                  decorationColor: isDark
                      ? const Color(0xFF3A4D43)
                      : const Color(0xFFB8A98E),
                ),
              ),
            );
          }
        } else {
          spans.add(
            TextSpan(
              text: ayahText,
              recognizer: recognizer,
              style: baseStyle.copyWith(
                color: Colors.transparent,
                backgroundColor: isDark
                    ? const Color(0xFF223029).withValues(alpha: 0.85)
                    : const Color(0xFFEAE2D3).withValues(alpha: 0.8),
                decoration: TextDecoration.underline,
                decorationStyle: TextDecorationStyle.dotted,
                decorationColor: isDark
                    ? const Color(0xFF3A4D43)
                    : const Color(0xFFB8A98E),
              ),
            ),
          );
        }
      } else if (isBlurred) {
        final blurPaint = Paint()
          ..color = inkColor.withValues(alpha: 0.55)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.5);

        final (firstWord, rest) = _splitFirstWord(ayahText);
        if (widget.showFirstWordCue && firstWord.isNotEmpty) {
          spans.add(
            TextSpan(
              text: firstWord,
              recognizer: recognizer,
              style: baseStyle.copyWith(color: sageColor),
            ),
          );
          if (rest.isNotEmpty) {
            spans.add(
              TextSpan(
                text: rest,
                recognizer: recognizer,
                style: baseStyle.copyWith(color: null, foreground: blurPaint),
              ),
            );
          }
        } else {
          spans.add(
            TextSpan(
              text: ayahText,
              recognizer: recognizer,
              style: baseStyle.copyWith(color: null, foreground: blurPaint),
            ),
          );
        }
      } else {
        if (widget.tajweedEnabled) {
          final segments = (widget.riwayah == 'hafs' &&
                  (widget.hafsTajweedMap[ayahNum]?.isNotEmpty ?? false))
              ? widget.hafsTajweedMap[ayahNum]!
              : TajweedService.analyzeKfgqpc(ayahText, widget.riwayah);

          for (final seg in segments) {
            final ruleColor = TajweedService.colorForRule(seg.rule, isDark);
            spans.add(
              TextSpan(
                text: seg.text,
                recognizer: recognizer,
                style: ruleColor != null
                    ? baseStyle.copyWith(color: ruleColor)
                    : baseStyle,
              ),
            );
          }
        } else {
          spans.add(
            TextSpan(
              text: ayahText,
              recognizer: recognizer,
              style: baseStyle,
            ),
          );
        }
      }

      // Inline Ornate Verse-End Medallion ﴿١﴾ (Always Crisp & Anchored)
      spans.add(
        TextSpan(
          text: ' ﴿${MushafBookPage.toArabicIndic(ayahNum)}﴾ ',
          recognizer: recognizer,
          style: TextStyle(
            fontFamily: widget.fontFamily,
            fontSize: (widget.fontSize * 0.82).clamp(18.0, 36.0),
            height: 2.28,
            fontWeight:
                (isCurrent || isPeeked) ? FontWeight.bold : FontWeight.normal,
            color: isCurrent
                ? sageColor
                : isPeeked
                    ? const Color(0xFF2E7D32)
                    : goldText,
            backgroundColor: isCurrent
                ? sageColor.withValues(alpha: isDark ? 0.24 : 0.16)
                : isPeeked
                    ? const Color(0xFF2E7D32)
                        .withValues(alpha: isDark ? 0.22 : 0.14)
                    : null,
          ),
        ),
      );
    }

    _cachedTextSpan = TextSpan(children: spans);
  }

  @override
  void dispose() {
    for (final r in _recognizers.values) {
      r.dispose();
    }
    _recognizers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: RichText(
        textAlign: TextAlign.justify,
        textDirection: TextDirection.rtl,
        text: _cachedTextSpan ?? const TextSpan(text: ''),
      ),
    );
  }
}
