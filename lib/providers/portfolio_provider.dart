import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import '../models/portfolio_item_model.dart';

/// Écoute en temps réel les médias du portfolio d'un salon (`salonId`), triés du plus récent au plus ancien.
final salonPortfolioProvider =
    StreamProvider.family<List<PortfolioItemModel>, String>((ref, salonId) {
  final targetSalonId = salonId.trim();
  if (targetSalonId.isEmpty) {
    return Stream.value(const <PortfolioItemModel>[]);
  }

  return FirebaseFirestore.instance
      .collection('portfolio')
      .where('salonId', isEqualTo: targetSalonId)
      .snapshots()
      .map((snapshot) {
    final items = snapshot.docs.map((doc) {
      return PortfolioItemModel.fromMap(doc.data(), docId: doc.id);
    }).toList();

    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  });
});

/// Grille 3 colonnes style Instagram réutilisable côté Pro et côté Client.
class PortfolioGridView extends StatelessWidget {
  final List<PortfolioItemModel> items;
  final bool canDelete;
  final Future<void> Function(PortfolioItemModel item)? onDelete;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  const PortfolioGridView({
    super.key,
    required this.items,
    this.canDelete = false,
    this.onDelete,
    this.shrinkWrap = false,
    this.physics,
  });

  void _openFullscreenViewer(BuildContext context, PortfolioItemModel item) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PortfolioFullscreenViewer(
          item: item,
          canDelete: canDelete,
          onDelete: onDelete,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: shrinkWrap,
      physics: physics ?? const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(4),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
        childAspectRatio: 1.0,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return GestureDetector(
          onTap: () => _openFullscreenViewer(context, item),
          onLongPress: (canDelete && onDelete != null)
              ? () => onDelete!(item)
              : null,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF2F2F4),
              borderRadius: BorderRadius.circular(6),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.network(
                  item.thumbnailUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    color: const Color(0xFF1A1A1A),
                    alignment: Alignment.center,
                    child: Icon(
                      item.isVideo
                          ? Icons.videocam_outlined
                          : Icons.image_outlined,
                      color: Colors.white70,
                      size: 26,
                    ),
                  ),
                ),
                if (item.isVideo)
                  Container(
                    color: Colors.black.withValues(alpha: 0.18),
                    alignment: Alignment.center,
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Vue plein écran noire épurée pour afficher une photo ou lire une vidéo avec `video_player`.
class PortfolioFullscreenViewer extends StatefulWidget {
  final PortfolioItemModel item;
  final bool canDelete;
  final Future<void> Function(PortfolioItemModel item)? onDelete;

  const PortfolioFullscreenViewer({
    super.key,
    required this.item,
    this.canDelete = false,
    this.onDelete,
  });

  @override
  State<PortfolioFullscreenViewer> createState() =>
      _PortfolioFullscreenViewerState();
}

class _PortfolioFullscreenViewerState extends State<PortfolioFullscreenViewer> {
  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;
  bool _hasVideoError = false;

  @override
  void initState() {
    super.initState();
    if (widget.item.isVideo) {
      _initVideo();
    }
  }

  Future<void> _initVideo() async {
    try {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.item.url),
      );
      _videoController = controller;
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
      if (mounted) {
        setState(() {
          _isVideoInitialized = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _hasVideoError = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _videoController?.dispose();
    super.dispose();
  }

  void _togglePlayPause() {
    final controller = _videoController;
    if (controller == null || !_isVideoInitialized) return;
    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final caption = widget.item.caption?.trim() ?? '';

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 26),
          tooltip: 'Fermer',
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          if (widget.canDelete && widget.onDelete != null)
            IconButton(
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: Colors.redAccent,
                size: 24,
              ),
              tooltip: 'Supprimer',
              onPressed: () async {
                Navigator.of(context).pop();
                await widget.onDelete!(widget.item);
              },
            ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: widget.item.isVideo
                  ? _buildVideoView()
                  : InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4.0,
                      child: Image.network(
                        widget.item.url,
                        fit: BoxFit.contain,
                        loadingBuilder: (context, child, progress) {
                          if (progress == null) return child;
                          return const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          );
                        },
                        errorBuilder: (_, _, _) => const Center(
                          child: Text(
                            'Impossible de charger l\'image.',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                      ),
                    ),
            ),
            if (caption.isNotEmpty)
              Positioned(
                left: 20,
                right: 20,
                bottom: 24,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Text(
                    caption,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoView() {
    if (_hasVideoError) {
      return const Text(
        'Impossible de lire la vidéo.',
        style: TextStyle(color: Colors.white70, fontSize: 14),
      );
    }

    final controller = _videoController;
    if (!_isVideoInitialized || controller == null) {
      return const CircularProgressIndicator(
        color: Colors.white,
        strokeWidth: 2,
      );
    }

    final isPlaying = controller.value.isPlaying;

    return GestureDetector(
      onTap: _togglePlayPause,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AspectRatio(
            aspectRatio: controller.value.aspectRatio > 0
                ? controller.value.aspectRatio
                : 9 / 16,
            child: VideoPlayer(controller),
          ),
          AnimatedOpacity(
            opacity: isPlaying ? 0.0 : 1.0,
            duration: const Duration(milliseconds: 180),
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 38,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
