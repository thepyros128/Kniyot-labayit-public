import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../texts.dart';
import 'widgets.dart';

/// Small round thumbnail of a product photo; a tap enlarges it.
class PhotoThumb extends StatelessWidget {
  const PhotoThumb({super.key, required this.bytes, this.size = 40});
  final Uint8List bytes;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => showPhoto(context, bytes),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: size,
          height: size,
          child: Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
        ),
      ),
    );
  }
}

/// Shows the photo full size (zoom possible).
Future<void> showPhoto(BuildContext context, Uint8List bytes) => showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(children: [
          InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true),
          ),
          PositionedDirectional(
            top: 4,
            end: 4,
            child: IconButton(
              tooltip: t('close'),
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(c),
            ),
          ),
        ]),
      ),
    );

/// Takes a photo (camera or gallery). Returns null if cancelled or on error
/// (a message is then shown).
Future<Uint8List?> pickPhoto(BuildContext context, ImageSource source) async {
  try {
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 480,
      maxHeight: 480,
      imageQuality: 60,
    );
    if (file == null) return null;
    return await file.readAsBytes();
  } catch (_) {
    if (context.mounted) toast(context, t('ph_error'));
    return null;
  }
}
