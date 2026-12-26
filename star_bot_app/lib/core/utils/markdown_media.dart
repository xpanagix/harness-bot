class MarkdownImage {
  const MarkdownImage({required this.alt, required this.url});

  final String alt;
  final String url;
}

class MarkdownLink {
  const MarkdownLink({required this.label, required this.url});

  final String label;
  final String url;
}

final _imagePattern = RegExp(
  r'!\[([^\]]*)\]\(\s*([^)\s]+)(?:\s+"[^"]*")?\s*\)',
);
final _linkPattern = RegExp(
  r'(?<!!)\[([^\]]+)\]\(\s*(https?://[^)\s]+)(?:\s+"[^"]*")?\s*\)',
  caseSensitive: false,
);
final _bareLinkPattern = RegExp(
  r'https?://[^\s<>()\[\]"]+',
  caseSensitive: false,
);

List<MarkdownImage> extractMarkdownImages(String content) {
  final seen = <String>{};
  final images = <MarkdownImage>[];
  for (final match in _imagePattern.allMatches(content)) {
    final url = match.group(2)?.trim() ?? '';
    if (url.isEmpty || !seen.add(url)) continue;
    images.add(MarkdownImage(alt: match.group(1)?.trim() ?? '', url: url));
  }
  return images;
}

String stripMarkdownImages(String content) {
  return content
      .replaceAll(_imagePattern, '')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n');
}

List<MarkdownLink> extractMarkdownLinks(String content) {
  final withoutImages = stripMarkdownImages(content);
  final seen = <String>{};
  final links = <MarkdownLink>[];
  for (final match in _linkPattern.allMatches(withoutImages)) {
    final url = _cleanUrl(match.group(2) ?? '');
    if (url.isEmpty || !seen.add(url)) continue;
    links.add(MarkdownLink(label: match.group(1)?.trim() ?? url, url: url));
  }
  for (final match in _bareLinkPattern.allMatches(withoutImages)) {
    final url = _cleanUrl(match.group(0) ?? '');
    if (url.isEmpty || !seen.add(url)) continue;
    links.add(MarkdownLink(label: _hostOf(url), url: url));
  }
  return links;
}

String _cleanUrl(String raw) {
  var url = raw.trim();
  while (url.isNotEmpty) {
    final last = url[url.length - 1];
    if (last == '.' ||
        last == ',' ||
        last == ';' ||
        last == ':' ||
        last == ')' ||
        last == ']' ||
        last == '。' ||
        last == '，') {
      url = url.substring(0, url.length - 1);
    } else {
      break;
    }
  }
  return url;
}

String _hostOf(String url) {
  final uri = Uri.tryParse(url);
  final host = uri?.host ?? '';
  return host.isEmpty ? url : host;
}
