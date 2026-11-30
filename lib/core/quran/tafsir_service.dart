import 'dart:convert';
import 'dart:io';

class TafsirBook {
  final String slug;
  final String nameAr;
  final String shortNameAr;
  final String authorAr;
  final String institutionAr;
  final String category;
  final int? quranComId;

  const TafsirBook({
    required this.slug,
    required this.nameAr,
    required this.shortNameAr,
    required this.authorAr,
    required this.institutionAr,
    required this.category,
    this.quranComId,
  });
}

/// Authentic Scholarly Arabic Tafsir Service for Itqan Quran (Flutter).
/// Fetches full-Surah JSON from global jsDelivr CDN (spa5k/tafsir_api sourced
/// from Quran.com / KFGQPC) with automatic Quran.com v4 fallback and in-memory cache.
class TafsirService {
  static const List<TafsirBook> books = [
    TafsirBook(
      slug: 'ar-tafsir-muyassar',
      nameAr: 'التفسير الميسر',
      shortNameAr: 'الميسر',
      authorAr: 'نخبة من العلماء',
      institutionAr: 'مجمع الملك فهد لطباعة المصحف الشريف',
      category: 'مختصر وميسر',
      quranComId: 16,
    ),
    TafsirBook(
      slug: 'ar-tafsir-al-mukhtasar',
      nameAr: 'المختصر في تفسير القرآن الكريم',
      shortNameAr: 'المختصر',
      authorAr: 'لجنة علمية متخصصة',
      institutionAr: 'مركز تفسير للدراسات القرآنية',
      category: 'مختصر وميسر',
    ),
    TafsirBook(
      slug: 'ar-tafseer-al-saddi',
      nameAr: 'تيسير الكريم الرحمن (تفسير السعدي)',
      shortNameAr: 'السعدي',
      authorAr: 'العلامة عبد الرحمن بن ناصر السعدي',
      institutionAr: 'تفسير تربوي ميسر وواضح العبارة',
      category: 'مختصر وميسر',
      quranComId: 91,
    ),
    TafsirBook(
      slug: 'ar-tafsir-ibn-kathir',
      nameAr: 'تفسير القرآن العظيم (ابن كثير)',
      shortNameAr: 'ابن كثير',
      authorAr: 'الحافظ إسماعيل بن عمر بن كثير',
      institutionAr: 'أشهر كتب التفسير بالمأثور',
      category: 'تحليلي ومأثور',
      quranComId: 14,
    ),
    TafsirBook(
      slug: 'ar-tafseer-tahrir-al-tanwir',
      nameAr: 'التحرير والتنوير',
      shortNameAr: 'ابن عاشور',
      authorAr: 'الإمام محمد الطاهر بن عاشور',
      institutionAr: 'شيخ جامع الزيتونة — تونس',
      category: 'تحليلي ومأثور',
    ),
    TafsirBook(
      slug: 'ar-tafsir-al-jalalayn',
      nameAr: 'تفسير الجلالين',
      shortNameAr: 'الجلالين',
      authorAr: 'الإمامان جلال الدين المحلي والسيوطي',
      institutionAr: 'شرح موجز ودقيق لألفاظ الآيات',
      category: 'مختصر وميسر',
    ),
    TafsirBook(
      slug: 'ar-tafsir-al-baghawi',
      nameAr: 'معالم التنزيل (تفسير البغوي)',
      shortNameAr: 'البغوي',
      authorAr: 'الإمام الحسين بن مسعود البغوي',
      institutionAr: 'تفسير أثري معتمد ومختصر',
      category: 'تحليلي ومأثور',
      quranComId: 94,
    ),
    TafsirBook(
      slug: 'asseraj-fi-bayan-gharib-alquran',
      nameAr: 'السراج في بيان غريب القرآن',
      shortNameAr: 'غريب القرآن',
      authorAr: 'د. محمد بن عبد العزيز الخضيري',
      institutionAr: 'معاني الكلمات القرآنية الغريبة بإيجاز',
      category: 'غريب القرآن',
    ),
  ];

  static TafsirBook getBySlug(String slug) {
    return books.firstWhere(
      (b) => b.slug == slug,
      orElse: () => books.first,
    );
  }

  static List<String> sanitizeParagraphs(String raw) {
    final normalized = raw
        .replaceAll(RegExp(r'<\s*br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(r'</\s*(p|div|h1|h2|h3|h4|li)\s*>', caseSensitive: false),
          '\n\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&laquo;', '«')
        .replaceAll('&raquo;', '»')
        .replaceAll('\r\n', '\n')
        .trim();

    return normalized
        .split(RegExp(r'\n+'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
  }

  static final Map<String, Map<int, String>> _cache = {};

  static Future<String?> _httpGet(String url) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'ItqanQuran/1.0');
      final res = await req.close();
      if (res.statusCode != 200) return null;
      return await res.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<Map<int, String>> fetchSurahTafsir(
    String bookSlug,
    int surahNumber,
  ) async {
    final key = '$bookSlug:$surahNumber';
    if (_cache.containsKey(key)) return _cache[key]!;

    // Primary: global jsDelivr CDN (full Surah in 1 JSON call)
    final cdnBody = await _httpGet(
      'https://cdn.jsdelivr.net/gh/spa5k/tafsir_api@main/tafsir/$bookSlug/$surahNumber.json',
    );
    if (cdnBody != null) {
      try {
        final decoded = jsonDecode(cdnBody);
        final list = decoded is List
            ? decoded
            : (decoded is Map && decoded['ayahs'] is List
                ? decoded['ayahs'] as List
                : <dynamic>[]);
        final map = <int, String>{};
        for (final item in list) {
          if (item is Map) {
            final ayah = int.tryParse(item['ayah']?.toString() ?? '');
            final text = item['text']?.toString() ?? '';
            if (ayah != null && text.isNotEmpty) {
              map[ayah] = text;
            }
          }
        }
        if (map.isNotEmpty) {
          _cache[key] = map;
          return map;
        }
      } catch (_) {}
    }

    // Fallback: direct Quran.com v4 API
    final book = getBySlug(bookSlug);
    if (book.quranComId != null) {
      final apiBody = await _httpGet(
        'https://api.quran.com/api/v4/tafsirs/${book.quranComId}/by_chapter/$surahNumber?per_page=300',
      );
      if (apiBody != null) {
        try {
          final decoded = jsonDecode(apiBody);
          final list = (decoded is Map ? decoded['tafsirs'] : null) as List? ?? [];
          final map = <int, String>{};
          for (final item in list) {
            if (item is Map) {
              final vKey = item['verse_key']?.toString() ?? '';
              final parts = vKey.split(':');
              final ayah = parts.length >= 2 ? int.tryParse(parts[1]) : null;
              final text = item['text']?.toString() ?? '';
              if (ayah != null && text.isNotEmpty) {
                map[ayah] = text;
              }
            }
          }
          if (map.isNotEmpty) {
            _cache[key] = map;
            return map;
          }
        } catch (_) {}
      }
    }

    return {};
  }
}
