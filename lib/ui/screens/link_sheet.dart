import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/tokens.dart';
import '../dot_art.dart';
import '../glyphs.dart';
import '../kit.dart';
import 'sheet.dart';

/// Asks for a link. Returns it, or null when dismissed. [onLink] hears each
/// single link as soon as it is pasted or typed, so reading can start early.
Future<String?> showLinkSheet(BuildContext context, {String? initial, void Function(String url)? onLink}) =>
    showAppSheet<String>(
      context,
      (_) => _LinkSheet(initial: initial, onLink: onLink),
    );

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({this.initial, this.onLink});

  final String? initial;
  final void Function(String url)? onLink;

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late final _controller = TextEditingController(text: widget.initial ?? '')..addListener(_typed);
  String? _error;
  Timer? _settle;
  String? _heard;

  @override
  void dispose() {
    _settle?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Passes on one link once the field has held it for a moment.
  void _typed() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 500), _hear);
  }

  void _hear() {
    final urls = findUrls(_controller.text);
    if (urls.length != 1 || urls.first == _heard) return;
    _heard = urls.first;
    widget.onLink?.call(urls.first);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final urls = findUrls(data?.text);
    setState(() {
      if (urls.isEmpty) {
        _error = 'There is no link on the clipboard.';
      } else {
        // Several links stay several: one per line, saved together.
        _controller.text = urls.join('\n');
        _error = null;
      }
    });
    // A pasted link is read straight away, while the person taps Continue.
    _settle?.cancel();
    _hear();
  }

  /// Pops the links found, one per line; the caller opens one or a batch.
  void _submit() {
    final urls = findUrls(_controller.text);
    if (urls.isEmpty) {
      setState(() => _error = 'That doesn’t look like a link. It should start with https://');
      return;
    }
    Navigator.of(context).pop(urls.join('\n'));
  }

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder edge(Color c, [double width = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(Corner.field),
      borderSide: BorderSide(color: c, width: width),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('GOT A LINK?', style: Txt.tag),
                    SizedBox(height: 6),
                    Text('Paste it here', style: Txt.title),
                  ],
                ),
              ),
              ExcludeSemantics(child: DotBadge(state: DotState.ready, size: 48)),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: widget.initial == null,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            minLines: 1,
            maxLines: 4,
            onSubmitted: (_) => _submit(),
            style: Txt.rowTitle,
            cursorColor: Tone.text,
            decoration: InputDecoration(
              hintText: 'https://',
              hintStyle: Txt.rowTitle.copyWith(color: Tone.text3),
              filled: true,
              fillColor: Tone.surface2,
              errorText: _error,
              errorMaxLines: 2,
              errorStyle: Txt.caption.copyWith(color: Tone.error),
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: 14, right: 8),
                child: GlyphIcon(Glyph.link, size: 18, color: Tone.text2),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 20),
              suffixIcon: TextButton(
                onPressed: _paste,
                child: Text('Paste', style: Txt.label.copyWith(color: Tone.text)),
              ),
              enabledBorder: edge(Tone.control),
              focusedBorder: edge(Tone.text),
              errorBorder: edge(Tone.error),
              focusedErrorBorder: edge(Tone.error),
            ),
          ),
          const SizedBox(height: 14),
          const Text('Paste several links, or a playlist, to save them together.', style: Txt.caption),
          const SizedBox(height: 12),
          const Text('Works with links from:', style: Txt.caption),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final site in const ['YouTube', 'Instagram', 'SoundCloud', '1,000+ more'])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Tone.surface2,
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(color: Tone.hairline),
                  ),
                  child: Text(site, style: Txt.label.copyWith(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 18),
          PrimaryButton(label: 'Continue', onTap: _submit),
        ],
      ),
    );
  }
}
