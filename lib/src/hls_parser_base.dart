import 'dart:async';
import 'dart:convert';

/// Representa un tag HLS (#EXT-XXX)
class HlsTag {
  String name;
  Map<String, String> attributes;
  List<String> positionalValues;
  String? rawValue;

  HlsTag({
    required this.name,
    Map<String, String>? attributes,
    List<String>? positionalValues,
    this.rawValue,
  })  : attributes = attributes ?? {},
        positionalValues = positionalValues ?? [];

  bool get hasAttributes => attributes.isNotEmpty;
  bool get hasPositional => positionalValues.isNotEmpty;

  @override
  String toString() {
    if (attributes.isEmpty && positionalValues.isEmpty && rawValue == null) {
      return '#$name';
    }

    final parts = <String>[];

    // Atributos key=value
    if (attributes.isNotEmpty) {
      parts.addAll(attributes.entries.map((e) =>
          '${e.key}=${_quoteIfNeeded(e.value)}'));
    }

    // Valores posicionales
    if (positionalValues.isNotEmpty) {
      parts.addAll(positionalValues.map(_quoteIfNeeded));
    }

    // Valor crudo (caso EXTINF:10.0,Title)
    if (rawValue != null && parts.isEmpty) {
      return '#$name:$rawValue';
    }

    return '#$name:${parts.join(",")}';
  }

  static String _quoteIfNeeded(String v) {
    final mustQuote =
        v.isEmpty || RegExp(r'[,\s:"\[\]]').hasMatch(v);
    if (mustQuote) {
      final escaped = v.replaceAll('"', r'\"');
      return '"$escaped"';
    }
    return v;
  }
}

/// Representa una línea URI (segmento o sub-playlist)
class HlsSegment {
  String uri;
  HlsTag? parentTag;

  HlsSegment({required this.uri, this.parentTag});

  @override
  String toString() => uri;
}

/// Representa un comentario (# algo no HLS)
class HlsComment {
  String text;
  HlsComment(this.text);
  @override
  String toString() => '#$text';
}

/// Eventos SAX
sealed class HlsEvent {}
class HlsTagEvent extends HlsEvent { HlsTag tag; HlsTagEvent(this.tag); }
class HlsSegmentEvent extends HlsEvent { HlsSegment seg; HlsSegmentEvent(this.seg); }
class HlsCommentEvent extends HlsEvent { HlsComment comment; HlsCommentEvent(this.comment); }

/// Callbacks
typedef TagCallback = void Function(HlsTag tag);
typedef SegmentCallback = void Function(HlsSegment seg);
typedef CommentCallback = void Function(HlsComment c);

/// Parser SAX-like para HLS (M3U8)
class HlsParser {
  final TagCallback? onTag;
  final SegmentCallback? onSegment;
  final CommentCallback? onComment;

  HlsParser({this.onTag, this.onSegment, this.onComment});

  Future<String> parseStreamToString(Stream<List<int>> input) async {
    final buffer = StringBuffer();
    var streamEvent = parseStream(input);
    await for (final event in streamEvent) {
      if (event is HlsTagEvent) {
        onTag?.call(event.tag);
        buffer.writeln(event.tag.toString());
      } else if (event is HlsSegmentEvent) {
        onSegment?.call(event.seg);
        buffer.writeln(event.seg.toString());
      } else if (event is HlsCommentEvent) {
        onComment?.call(event.comment);
        buffer.writeln(event.comment.toString());
      }
    }
    return buffer.toString();
  }

  Stream<HlsEvent> parseString(String input) {
    StreamController<String> source = StreamController<String>();
    source.add(input);
    var result = parseStreamLines(source.stream);
    source.close();
    return result;
  }
  Stream<HlsEvent> parseStreamLines(Stream<String> source) async* {
    HlsTag? lastTag;
    await for (var line in source) {
      line = line.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#')) {
        if (line.startsWith('#EXT')) {
          final tag = _parseTag(line);
          yield HlsTagEvent(tag);
          lastTag = tag;
        } else {
          final comment = HlsComment(line.substring(1));
          yield HlsCommentEvent(comment);
        }
      } else {
        final seg = HlsSegment(uri: line, parentTag: lastTag);
        yield HlsSegmentEvent(seg);
        lastTag = null;
      }
    }
  }

  /// Parsea un HLS M3U8 desde un Stream<List<int>>, emitiendo eventos SAX-like.
  /// Permite procesar archivos grandes o streams HTTP sin cargar todo en memoria.
  Stream<HlsEvent> parseStream(Stream<List<int>> source) {
    final utf8Stream  = source.cast<List<int>>().transform(utf8.decoder);
    final lines = utf8Stream.transform(const LineSplitter());
    return parseStreamLines(lines);
  }


  HlsTag _parseTag(String line) {
    final nameEnd = line.indexOf(':');
    final name = nameEnd == -1 ? line.substring(1) : line.substring(1, nameEnd);
    if (nameEnd == -1) return HlsTag(name: name);

    final content = line.substring(nameEnd + 1).trim();

    // Si parece key=value
    if (content.contains('=')) {
      final attributes = <String, String>{};
      final positional = <String>[];

      for (final part in _splitAttributes(content)) {
        final eq = part.indexOf('=');
        if (eq == -1) {
          positional.add(_unquote(part));
        } else {
          final key = part.substring(0, eq).trim();
          var value = part.substring(eq + 1).trim();
          value = _unquote(value);
          attributes[key] = value;
        }
      }
      return HlsTag(name: name, attributes: attributes, positionalValues: positional);
    } else {
      // Solo valores separados por coma
      final values = _splitAttributes(content).map(_unquote).toList();
      return HlsTag(name: name, positionalValues: values, rawValue: content);
    }
  }

  Iterable<String> _splitAttributes(String s) sync* {
    final buf = StringBuffer();
    bool inQuotes = false;
    for (var i = 0; i < s.length; i++) {
      final c = s[i];
      if (c == '"') {
        inQuotes = !inQuotes;
        buf.write(c);
      } else if (c == ',' && !inQuotes) {
        yield buf.toString().trim();
        buf.clear();
      } else {
        buf.write(c);
      }
    }
    if (buf.isNotEmpty) yield buf.toString().trim();
  }

  String _unquote(String v) {
    v = v.trim();
    if (v.startsWith('"') && v.endsWith('"')) {
      v = v.substring(1, v.length - 1).replaceAll(r'\"', '"');
    }
    return v;
  }
}
