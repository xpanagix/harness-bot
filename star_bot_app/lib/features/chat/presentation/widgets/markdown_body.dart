import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../design/widgets/app_toast.dart';
import '../../../../theme/app_theme.dart';

import 'package:star_bot_app/core/haptics.dart';

class MarkdownBody extends StatelessWidget {
  const MarkdownBody(
    this.data, {
    super.key,
    this.streaming = false,
    this.fontSize = 15,
  });

  final String data;
  final bool streaming;
  final double fontSize;

  Future<void> _openLink(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      AppToast.show(context, '无法打开该链接');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final body = (context.textTheme.bodyLarge ?? const TextStyle()).copyWith(
      color: palette.text,
      fontSize: fontSize,
      height: 1.62,
      letterSpacing: 0.1,
    );
    return GptMarkdown(
      _normalizeTaskMarkers(data),
      style: body,
      isStreaming: streaming,
      animation: streaming
          ? GptMarkdownAnimation.fade
          : GptMarkdownAnimation.none,
      charactersPerSecond: 700,
      useDollarSignsForLatex: true,
      textAlign: TextAlign.start,
      onLinkTap: (url, title) => _openLink(context, url),
      codeBuilder: (context, name, code, closed) =>
          _CodePanel(name: name, code: code),
      tableBuilder: (context, rows, textStyle, config) =>
          _TableBlock(rows: rows),
      checkboxBuilder: (context, checked, content, style) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 16,
            height: 16,
            margin: const EdgeInsets.only(top: 4, right: 8),
            decoration: BoxDecoration(
              color: checked ? palette.limeFill : Colors.transparent,
              border: Border.all(
                color: checked ? palette.limeFill : palette.faint,
                width: 1.4,
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            child: checked
                ? Icon(Icons.check_rounded, size: 12, color: palette.onLimeFill)
                : null,
          ),
          Expanded(child: content),
        ],
      ),
      hrBuilder: (context, style) => Container(
        height: 1,
        margin: const EdgeInsets.symmetric(vertical: 12),
        color: style.color ?? palette.border,
      ),
      styleSheet: GptMarkdownStyleSheet(
        blockSpacing: 10,
        heading: HeadingStyle(
          textStyle: TextStyle(
            color: palette.text,
            fontSize: 17,
            fontWeight: FontWeight.w600,
            height: 1.4,
            letterSpacing: -0.1,
          ),
          padding: const EdgeInsets.only(top: 6, bottom: 2),
        ),
        link: LinkStyle(color: palette.sky, hoverColor: palette.sky),
        list: ListStyle(bulletColor: palette.text),
        table: TableStyle(
          borderColor: palette.border,
          borderWidth: 1,
          borderRadius: const Radius.circular(14),
          cellPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          headerBackground: palette.surfaceHigh,
          headerTextStyle: TextStyle(
            color: palette.text,
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
          rowStripeColor: palette.surfaceHigh.withValues(alpha: 0.3),
          overflow: TableOverflow.scroll,
        ),
        latex: LatexStyle(
          textStyle: TextStyle(color: palette.text),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          backgroundColor: palette.surfaceHigh.withValues(alpha: 0.5),
          borderRadius: const Radius.circular(10),
          scrollBlockHorizontally: true,
        ),
        inlineCode: InlineCodeStyle(
          color: palette.text,
          backgroundColor: palette.surfaceHigh,
          borderColor: palette.border,
          borderRadius: const Radius.circular(6),
        ),
        blockQuote: BlockQuoteStyle(
          backgroundColor: palette.surfaceHigh,
          barColor: palette.lilac,
          barWidth: 2.5,
          barRadius: const Radius.circular(4),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        ),
        hr: HrStyle(color: palette.border),
      ),
    );
  }
}

/// A `- [x]` line is a list item, so its bullet would sit beside the checkbox;
/// the package draws a bare `[x]` line as a checkbox block instead.
String _normalizeTaskMarkers(String source) {
  final buffer = StringBuffer();
  var fenced = false;
  for (final line in source.split('\n')) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
      fenced = !fenced;
      buffer.writeln(line);
      continue;
    }
    buffer.writeln(
      fenced
          ? line
          : line.replaceFirstMapped(
              RegExp(r'^([ \t]*)[-*+][ \t]+(\[[ xX]\][ \t])'),
              (m) => '${m[1]}${m[2]}',
            ),
    );
  }
  return buffer.toString();
}

class _TableBlock extends StatefulWidget {
  const _TableBlock({required this.rows});

  final List<CustomTableRow> rows;

  @override
  State<_TableBlock> createState() => _TableBlockState();
}

class _TableBlockState extends State<_TableBlock> {
  final _controller = ScrollController();
  bool _left = false;
  bool _right = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncFades);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFades());
  }

  @override
  void didUpdateWidget(covariant _TableBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rows != widget.rows) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncFades());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _syncFades() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    final left = position.pixels > 1;
    final right = position.pixels < position.maxScrollExtent - 1;
    if (left != _left || right != _right) {
      setState(() {
        _left = left;
        _right = right;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final line = BorderSide(color: palette.border);
    final cellStyle = TextStyle(
      color: palette.text,
      fontSize: 14,
      height: 1.45,
      letterSpacing: 0.1,
    );
    final headerStyle = cellStyle.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
    );

    final table = Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(horizontalInside: line, verticalInside: line),
      children: [
        for (var row = 0; row < widget.rows.length; row += 1)
          TableRow(
            decoration: widget.rows[row].isHeader
                ? BoxDecoration(color: palette.surfaceHigh)
                : (row.isEven
                      ? BoxDecoration(
                          color: palette.surfaceHigh.withValues(alpha: 0.32),
                        )
                      : null),
            children: [
              for (final field in widget.rows[row].fields)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Text(
                    field.data,
                    textAlign: field.alignment,
                    style: widget.rows[row].isHeader ? headerStyle : cellStyle,
                  ),
                ),
            ],
          ),
      ],
    );

    final scroll = SingleChildScrollView(
      controller: _controller,
      scrollDirection: Axis.horizontal,
      child: table,
    );

    final fade = _left || _right;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: fade
          ? ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) {
                final edge = rect.width <= 0
                    ? 0.0
                    : (30 / rect.width).clamp(0.0, 0.3);
                return LinearGradient(
                  colors: [
                    _left ? const Color(0x00000000) : const Color(0xFF000000),
                    const Color(0xFF000000),
                    const Color(0xFF000000),
                    _right ? const Color(0x00000000) : const Color(0xFF000000),
                  ],
                  stops: [0, edge, 1 - edge, 1],
                ).createShader(rect);
              },
              child: scroll,
            )
          : scroll,
    );
  }
}

class _CodePanel extends StatefulWidget {
  const _CodePanel({required this.name, required this.code});

  final String name;
  final String code;

  @override
  State<_CodePanel> createState() => _CodePanelState();
}

class _CodePanelState extends State<_CodePanel> {
  bool _copied = false;
  Timer? _timer;
  String? _cachedCode;
  bool? _cachedDark;
  List<TextSpan>? _cachedSpans;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.code));
    AppHaptics.selection();
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final language = widget.name.trim();
    final base = TextStyle(
      color: palette.text,
      fontSize: 12.5,
      height: 1.55,
      fontFamily: 'monospace',
    );
    if (_cachedSpans == null ||
        _cachedCode != widget.code ||
        _cachedDark != dark) {
      _cachedSpans = _CodeSyntax.spans(
        language: language,
        code: widget.code,
        dark: dark,
        base: base,
      );
      _cachedCode = widget.code;
      _cachedDark = dark;
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _copy,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 9, 12, 9),
              decoration: BoxDecoration(
                color: palette.surfaceHigh,
                border: Border(bottom: BorderSide(color: palette.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      language.isEmpty ? 'Code' : language,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: kAppDuration,
                    child: Icon(
                      _copied ? AppIcons.check : AppIcons.contentCopy,
                      key: ValueKey(_copied),
                      size: 17,
                      color: _copied ? palette.text : palette.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText.rich(
                TextSpan(style: base, children: _cachedSpans),
                style: base,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CodeSyntax {
  static const _python = {
    'False',
    'None',
    'True',
    'and',
    'as',
    'assert',
    'async',
    'await',
    'break',
    'class',
    'continue',
    'def',
    'del',
    'elif',
    'else',
    'except',
    'finally',
    'for',
    'from',
    'global',
    'if',
    'import',
    'in',
    'is',
    'lambda',
    'match',
    'nonlocal',
    'not',
    'or',
    'pass',
    'raise',
    'return',
    'try',
    'while',
    'with',
    'yield',
  };

  static const _clike = {
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'base',
    'bool',
    'break',
    'byte',
    'case',
    'catch',
    'char',
    'class',
    'const',
    'continue',
    'default',
    'defer',
    'delete',
    'do',
    'double',
    'dynamic',
    'else',
    'enum',
    'export',
    'extends',
    'extension',
    'external',
    'factory',
    'false',
    'final',
    'finally',
    'float',
    'fn',
    'for',
    'func',
    'function',
    'get',
    'goto',
    'if',
    'implements',
    'import',
    'in',
    'instanceof',
    'int',
    'interface',
    'is',
    'late',
    'let',
    'long',
    'mixin',
    'namespace',
    'new',
    'null',
    'on',
    'operator',
    'package',
    'private',
    'protected',
    'pub',
    'public',
    'readonly',
    'required',
    'return',
    'sealed',
    'set',
    'short',
    'static',
    'struct',
    'super',
    'switch',
    'this',
    'throw',
    'trait',
    'true',
    'try',
    'type',
    'typedef',
    'undefined',
    'var',
    'void',
    'when',
    'while',
    'with',
    'yield',
  };

  static const _shell = {
    'alias',
    'apt',
    'awk',
    'bash',
    'case',
    'cat',
    'cd',
    'chmod',
    'chown',
    'cp',
    'curl',
    'do',
    'done',
    'echo',
    'elif',
    'else',
    'env',
    'esac',
    'exit',
    'export',
    'fi',
    'find',
    'for',
    'function',
    'git',
    'grep',
    'head',
    'if',
    'in',
    'kill',
    'ln',
    'local',
    'ls',
    'mkdir',
    'mv',
    'npm',
    'pip',
    'printf',
    'ps',
    'python',
    'python3',
    'read',
    'return',
    'rm',
    'rmdir',
    'sed',
    'set',
    'sh',
    'source',
    'sudo',
    'tail',
    'tar',
    'then',
    'touch',
    'unset',
    'until',
    'which',
    'while',
    'wget',
  };

  static const _sql = {
    'add',
    'all',
    'alter',
    'and',
    'as',
    'asc',
    'begin',
    'between',
    'by',
    'case',
    'commit',
    'create',
    'delete',
    'desc',
    'distinct',
    'drop',
    'else',
    'end',
    'from',
    'group',
    'having',
    'in',
    'index',
    'inner',
    'insert',
    'into',
    'is',
    'join',
    'left',
    'like',
    'limit',
    'not',
    'null',
    'offset',
    'on',
    'or',
    'order',
    'outer',
    'primary',
    'right',
    'rollback',
    'select',
    'set',
    'table',
    'then',
    'union',
    'unique',
    'update',
    'values',
    'view',
    'when',
    'where',
  };

  static const _json = {'true', 'false', 'null'};

  static const _yaml = {'true', 'false', 'null', 'yes', 'no', 'on', 'off'};

  static final _stringRe = RegExp(
    '"""[\\s\\S]*?"""'
    "|'''[\\s\\S]*?'''"
    r"|'(?:\\.|[^'\\\n])*'"
    r'|"(?:\\.|[^"\\\n])*"'
    r'|`[^`]*`',
  );
  static final _numberRe = RegExp(
    r'\b0[xX][0-9a-fA-F]+\b|\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b',
  );
  static final _callRe = RegExp(r'\b[A-Za-z_]\w*(?=\s*\()');

  static List<TextSpan> spans({
    required String language,
    required String code,
    required bool dark,
    required TextStyle base,
  }) {
    if (code.isEmpty) return const [TextSpan(text: '')];
    final family = _family(language);
    final keywords = switch (family) {
      'python' => _python,
      'bash' => _shell,
      'sql' => _sql,
      'json' => _json,
      'yaml' => _yaml,
      'clike' => _clike,
      _ => const <String>{},
    };

    final accepted = <_Token>[];
    bool overlaps(int start, int end) {
      for (final token in accepted) {
        if (start < token.end && end > token.start) return true;
      }
      return false;
    }

    void scan(RegExp re, _TokenKind kind) {
      for (final match in re.allMatches(code)) {
        if (overlaps(match.start, match.end)) continue;
        accepted.add(_Token(match.start, match.end, kind));
      }
    }

    scan(_commentRe(family), _TokenKind.comment);
    scan(_stringRe, _TokenKind.string);
    scan(_numberRe, _TokenKind.number);
    if (keywords.isNotEmpty) {
      final keywordRe = RegExp(
        '\\b(?:${keywords.map(RegExp.escape).join('|')})\\b',
      );
      scan(keywordRe, _TokenKind.keyword);
    }
    scan(_callRe, _TokenKind.call);

    accepted.sort((a, b) => a.start.compareTo(b.start));
    final styles = _styles(dark, base);
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final token in accepted) {
      if (token.start > cursor) {
        spans.add(
          TextSpan(text: code.substring(cursor, token.start), style: base),
        );
      }
      spans.add(
        TextSpan(
          text: code.substring(token.start, token.end),
          style: styles[token.kind],
        ),
      );
      cursor = token.end;
    }
    if (cursor < code.length) {
      spans.add(TextSpan(text: code.substring(cursor), style: base));
    }
    return spans;
  }

  static String _family(String language) {
    final name = language.trim().toLowerCase();
    if (const {
      'python',
      'py',
      'python3',
      'py3',
      'ipython',
      'jupyter',
    }.contains(name)) {
      return 'python';
    }
    if (const {
      'bash',
      'sh',
      'shell',
      'zsh',
      'console',
      'terminal',
      'shellsession',
    }.contains(name)) {
      return 'bash';
    }
    if (const {'json', 'json5', 'jsonc'}.contains(name)) return 'json';
    if (const {'yaml', 'yml'}.contains(name)) return 'yaml';
    if (const {'sql', 'mysql', 'postgresql', 'sqlite'}.contains(name)) {
      return 'sql';
    }
    if (const {
      'dart',
      'js',
      'javascript',
      'jsx',
      'ts',
      'typescript',
      'tsx',
      'java',
      'kotlin',
      'swift',
      'c',
      'h',
      'cc',
      'cpp',
      'c++',
      'cs',
      'go',
      'rust',
      'rs',
      'php',
      'ruby',
      'rb',
      'scala',
      'groovy',
      'objective-c',
      'objc',
    }.contains(name)) {
      return 'clike';
    }
    return 'plain';
  }

  static RegExp _commentRe(String family) {
    if (family == 'sql') {
      return RegExp(r'--[^\n]*|/\*[\s\S]*?\*/');
    }
    if (family == 'python' || family == 'bash' || family == 'yaml') {
      return RegExp(r'#[^\n]*');
    }
    if (family == 'json') {
      return RegExp(r'//[^\n]*|/\*[\s\S]*?\*/');
    }
    return RegExp(r'//[^\n]*|/\*[\s\S]*?\*/');
  }

  static Map<_TokenKind, TextStyle> _styles(bool dark, TextStyle base) {
    final keyword = dark ? const Color(0xFFFF7B72) : const Color(0xFFCF222E);
    final string = dark ? const Color(0xFFA5D6FF) : const Color(0xFF0A7D33);
    final number = dark ? const Color(0xFF79C0FF) : const Color(0xFF0550AE);
    final comment = dark ? const Color(0xFF8B949E) : const Color(0xFF6E7781);
    return {
      _TokenKind.comment: base.copyWith(
        color: comment,
        fontStyle: FontStyle.italic,
      ),
      _TokenKind.string: base.copyWith(color: string),
      _TokenKind.number: base.copyWith(color: number),
      _TokenKind.keyword: base.copyWith(
        color: keyword,
        fontWeight: FontWeight.w600,
      ),
      _TokenKind.call: base.copyWith(fontWeight: FontWeight.w600),
    };
  }
}

enum _TokenKind { comment, string, number, keyword, call }

class _Token {
  const _Token(this.start, this.end, this.kind);

  final int start;
  final int end;
  final _TokenKind kind;
}
