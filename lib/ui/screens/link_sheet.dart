import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../dot_art.dart';
import '../glyphs.dart';
import '../widgets.dart';
import 'sheet.dart';

/// Asks for a link. Returns it, or null when dismissed.
Future<String?> showLinkSheet(BuildContext context, {String? initial}) => showAppSheet<String>(
  context,
  (_) => _LinkSheet(initial: initial),
);

class _LinkSheet extends StatefulWidget {
  const _LinkSheet({this.initial});

  final String? initial;

  @override
  State<_LinkSheet> createState() => _LinkSheetState();
}

class _LinkSheetState extends State<_LinkSheet> {
  late final _controller = TextEditingController(text: widget.initial ?? '');
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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
                    Text('Got a link?', style: TextStyles.overline),
                    SizedBox(height: 4),
                    Text('Paste it here', style: TextStyles.section),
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
            style: TextStyles.title.copyWith(fontWeight: FontWeight.w500),
            decoration: InputDecoration(
              hintText: 'https://',
              hintStyle: TextStyles.title.copyWith(color: Palette.textMuted, fontWeight: FontWeight.w500),
              filled: true,
              fillColor: Palette.glass,
              errorText: _error,
              errorMaxLines: 2,
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              prefixIcon: const Padding(
                padding: EdgeInsets.only(left: 14, right: 8),
                child: GlyphIcon(Glyph.link, size: 20, color: Palette.textSoft),
              ),
              prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 20),
              suffixIcon: TextButton(
                onPressed: _paste,
                child: const Text('Paste', style: TextStyle(color: Palette.accentText, fontWeight: FontWeight.w600)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: Palette.outline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: Palette.accentText, width: 1.4),
              ),
              errorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: Palette.danger),
              ),
              focusedErrorBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(color: Palette.danger, width: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 14),
          const Text('Paste several links, or a playlist, to save them together.', style: TextStyles.meta),
          const SizedBox(height: 10),
          const Text('Works with videos, reels, posts and songs from', style: TextStyles.meta),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final site in const ['YouTube', 'Instagram', 'X', 'Reddit', 'Vimeo', 'SoundCloud', '1,000+ more'])
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0x1F9F56FB),
                    borderRadius: BorderRadius.circular(100),
                    border: Border.all(color: const Color(0x269F56FB)),
                  ),
                  child: Text(site, style: TextStyles.meta.copyWith(fontSize: 12, color: Palette.textSoft)),
                ),
            ],
          ),
          const SizedBox(height: 18),
          AccentButton(label: 'Continue', onTap: _submit),
        ],
      ),
    );
  }
}
