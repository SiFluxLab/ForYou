part of '../luna_chat_feed.dart';

class _StickerBubble extends StatelessWidget {
  const _StickerBubble({required this.sticker, required this.maxWidth});

  final LunaStickerAttachment sticker;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final ratio = sticker.width / sticker.height;
    final width = math.min(math.min(maxWidth, 146.0), 146.0 * ratio);
    final height = width / ratio;
    final thumbnail = Image.file(
      File(sticker.thumbPath),
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => Center(
        child: LunaGlyph.sticker(
          color: LunaBackdropStyle.glassForegroundOf(context),
        ),
      ),
    );
    return Semantics(
      image: true,
      label: sticker.isAnimated ? '动态表情包' : '表情包',
      child: SizedBox(
        width: math.max(1.0, width),
        height: math.max(1.0, height),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: !sticker.isAnimated
              ? thumbnail
              : Image.file(
                  File(sticker.filePath),
                  cacheWidth: ratio >= 1 ? 448 : null,
                  cacheHeight: ratio < 1 ? 448 : null,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                  frameBuilder: (_, frame, index, loaded) =>
                      index == null && !loaded ? thumbnail : frame,
                  errorBuilder: (_, _, _) => thumbnail,
                ),
        ),
      ),
    );
  }
}

class _PhotoBubbleGroup extends StatelessWidget {
  const _PhotoBubbleGroup({
    required this.photos,
    required this.messageId,
    required this.maxWidth,
    required this.alignRight,
    this.onReply,
  });

  final List<LunaPickedPhoto> photos;
  final String messageId;
  final double maxWidth;
  final bool alignRight;
  final VoidCallback? onReply;

  @override
  Widget build(BuildContext context) {
    if (photos.length == 1) {
      return _PhotoPreviewBubble(
        photo: photos.first,
        heroTag: (messageId, 0),
        width: math.min(220.0, maxWidth),
        height: 176.0,
        onReply: onReply,
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const spacing = 8.0;
          // An avatar or the retry button can leave less room than the feed's
          // nominal bubble width. Size both columns to the room we actually get.
          final tileSize = math.min(
            126.0,
            math.max(0.0, (constraints.maxWidth - spacing) / 2),
          );
          return Wrap(
            spacing: spacing,
            runSpacing: spacing,
            alignment: alignRight ? WrapAlignment.end : WrapAlignment.start,
            children: [
              for (final (index, photo) in photos.indexed)
                _PhotoPreviewBubble(
                  photo: photo,
                  heroTag: (messageId, index),
                  width: tileSize,
                  height: tileSize,
                  onReply: onReply,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PhotoPreviewBubble extends StatelessWidget {
  const _PhotoPreviewBubble({
    required this.photo,
    required this.heroTag,
    required this.width,
    required this.height,
    this.onReply,
  });

  final LunaPickedPhoto photo;
  final Object heroTag;
  final double width;
  final double height;
  final VoidCallback? onReply;

  static Widget _fallback() => const ColoredBox(
    color: Color(0xFF141416),
    child: Center(child: LunaGlyph.photo(size: 28.0)),
  );

  @override
  Widget build(BuildContext context) {
    final preview = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: const Color(0xFF141416),
        borderRadius: BorderRadius.circular(18.0),
        border: Border.all(color: LunaColors.userBubbleBorder, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17.5),
        child: photo.path.isEmpty
            ? _fallback()
            : LunaCoverFileImage(
                path: photo.path,
                resizeGif:
                    photo.path.toLowerCase().endsWith('.gif') ||
                    photo.name.toLowerCase().endsWith('.gif'),
                errorBuilder: (_, _, _) => _fallback(),
              ),
      ),
    );
    if (photo.path.isEmpty) {
      return onReply == null
          ? preview
          : LunaPhotoActions(
              path: photo.path,
              onReply: onReply,
              child: preview,
            );
    }
    void open() {
      // Only the top chat route may open a viewer. In a rapid sequence of
      // taps the old thumbnail can still be painting during the transition.
      if (ModalRoute.isCurrentOf(context) == false) return;
      LunaDiagnostics.record(LunaEvent.mediaOpened);
      unawaited(
        showLunaPhotoViewer(
          context,
          photo.path,
          heroTag,
          thumbnail: FittedBox(fit: BoxFit.contain, child: preview),
        ),
      );
    }

    // 自己和角色发送的图片都能点开大图；tag 由 (messageId, index) 保证唯一，
    // 气泡和 viewer 共用同一个 tag，Hero 才能正确衔接。
    return Semantics(
      button: true,
      label: '查看图片',
      child: LunaPhotoActions(
        path: photo.path,
        onTap: open,
        onReply: onReply,
        child: HeroMode(
          enabled: !MediaQuery.disableAnimationsOf(context),
          child: Hero(tag: heroTag, child: preview),
        ),
      ),
    );
  }
}
