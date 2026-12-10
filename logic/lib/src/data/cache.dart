import 'package:http/http.dart' as http;
import 'package:logic/src/data/expansion.dart';

export 'package:logic/src/data/expansion.dart';

/// The base URL for the Melvor CDN.
const String cdnBase = 'https://cdn2-main.melvor.net';

/// The path to the demo game data file (base game items).
const String demoDataPath = 'assets/data/melvorDemo.json';

/// The path to the full game data file (expansion items).
const String fullDataPath = 'assets/data/melvorFull.json';

/// The path to the English language file, which holds the text (lore, notes
/// and so on) that the data files only refer to by key.
const String languageDataPath = 'lang/en.json';

/// Abstract interface for fetching and caching game data from the Melvor CDN.
abstract class Cache {
  /// Ensures the demo game data file is available and returns its parsed
  /// content.
  Future<Map<String, dynamic>> ensureDemoData();

  /// Ensures the full game data file is available and returns its parsed
  /// content.
  Future<Map<String, dynamic>> ensureFullData();

  /// Ensures [expansion]'s data file is available and returns its parsed
  /// content.
  Future<Map<String, dynamic>> ensureExpansionData(Expansion expansion);

  /// Ensures the English language file is available and returns its parsed
  /// content: a flat map of text key to text.
  Future<Map<String, dynamic>> ensureLanguageData();

  /// Closes the HTTP client.
  void close();
}

/// Exception thrown when a cache operation fails.
class CacheException implements Exception {
  CacheException(this.message);
  final String message;

  @override
  String toString() => 'CacheException: $message';
}

/// Creates an HTTP client for use by cache implementations.
http.Client createCacheClient() => http.Client();
