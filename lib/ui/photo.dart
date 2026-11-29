import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../texts.dart';
import 'widgets.dart';

/// Petite vignette ronde d'une photo de produit ; un toucher l'agrandit.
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

/// Affiche la photo en grand (zoom possible).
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

/// Prend une photo (appareil ou galerie). Renvoie null si annulé ou en cas d'erreur
/// (un message est alors affiché).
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
