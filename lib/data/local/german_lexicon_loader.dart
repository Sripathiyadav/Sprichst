import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../domain/learning/german_spelling.dart';

const germanWordsAsset = 'assets/dictionary/de_words.txt.gz';

/// Loads the bundled German word list once, off the UI thread.
Future<GermanLexicon> loadGermanLexicon({AssetBundle? bundle}) async {
  final data = await (bundle ?? rootBundle).load(germanWordsAsset);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final text = await compute(_unpack, bytes);
  return GermanLexicon(text);
}

String _unpack(Uint8List gz) =>
    utf8.decode(const GZipDecoder().decodeBytes(gz));
