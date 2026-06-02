import 'dart:convert';
import 'dart:io';
import 'package:hls_parser/hls_parser.dart';

String b64resolve(Uri uri, String target) {
    if (target.startsWith("http")) {
      return base64Encode(utf8.encode(target)).replaceAll("=", "_");
    } else {
      var b64Target = uri.resolve(target).toString();
      return base64Encode(utf8.encode(b64Target)).replaceAll("=", "_");
    }
  }
void main() async {
  var urlTarget = Uri.parse("https://localhost:8080/videos/v.m3u8");
  var hlsParser = HlsParser(
    onTag: (tag) {
      const hlsTags = ["EXT-X-I-FRAME-STREAM-INF", "EXT-X-MEDIA"];
      //uri is always a playlist (RFC 8216)
      if (hlsTags.contains(tag.name)) {
        if (tag.attributes["URI"] != null) {
          var uri = tag.attributes["URI"]!;
          var b64target = b64resolve(urlTarget, uri);
          tag.attributes["URI"] = "/v/$b64target.m3u8";
        }
      }
    },
    onSegment: (seg) {
      var target = b64resolve(urlTarget, seg.uri);
      var format = seg.parentTag?.name == "EXTINF" ? "ts" : "m3u8";
      seg.uri = "/v/$target.$format";
    },
  );
  var file = File("test/files/sw/index.m3u8");
  var stream = file.openRead();
  final output = await hlsParser.parseStreamToString(stream);
  print(output);
}
