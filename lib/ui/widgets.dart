import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:material_ui/material_ui.dart';

import '../data/image_store.dart';
import 'theme.dart';

/// Loads a CDN image through [ImageStore], so it comes from disk once saved.
/// Equal for equal URLs, so Flutter's memory cache still applies on top.
class StoredImage extends ImageProvider<StoredImage> {
  const StoredImage(this.url);
  final String url;

  @override
  Future<StoredImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(StoredImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1.0, debugLabel: url);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await ImageStore.instance.bytes(url);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is StoredImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Game image, saved to disk after the first load, with a quiet placeholder
/// when it can't be had.
class GameImage extends StatelessWidget {
  const GameImage(this.url, {super.key, required this.width, required this.height, this.radius = 6});

  final String? url;
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: width,
      height: height,
      color: TomeColors.surfaceHigh,
      alignment: Alignment.center,
      child: Icon(Icons.image_not_supported_outlined,
          size: (height * 0.45).clamp(10.0, 28.0), color: TomeColors.border),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: url == null
          ? placeholder
          : Image(
              image: StoredImage(url!),
              width: width,
              height: height,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
    );
  }
}

/// Small uppercase heading for a block of content.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 8),
        child: Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelSmall),
      );
}

/// Rounded pill, optionally tappable.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.color, this.onTap, this.leading, this.trailing});

  final String label;
  final Color? color;
  final VoidCallback? onTap;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = color ?? TomeColors.textMuted;
    return Material(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(leading == null ? 10 : 4, 4, 10, 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (leading != null) ...[leading!, const SizedBox(width: 6)],
            Text(label, style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w600)),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ]),
        ),
      ),
    );
  }
}

/// Two-column label/value grid that wraps on narrow widths.
class StatGrid extends StatelessWidget {
  const StatGrid(this.rows, {super.key, this.bonuses = const {}});
  final List<(String, String)> rows;

  /// Green bonus numbers shown after the value, by label ("Attack": "+15").
  final Map<String, String> bonuses;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final twoCols = c.maxWidth > 420;
      final w = twoCols ? (c.maxWidth - 16) / 2 : c.maxWidth;
      return Wrap(
        spacing: 16,
        runSpacing: 6,
        children: [
          for (final (label, value) in rows)
            SizedBox(
              width: w,
              child: Row(children: [
                Expanded(child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
                Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                if (bonuses[label] case final bonus?)
                  Text(' $bonus',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: TomeColors.agility)),
              ]),
            ),
        ],
      );
    });
  }
}

/// A bordered card used for abilities and item effects.
class InfoCard extends StatelessWidget {
  const InfoCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: TomeColors.surface,
          border: Border.all(color: TomeColors.border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: child,
      );
}
