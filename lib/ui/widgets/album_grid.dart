import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../design_tokens.dart';
import '../form_factor.dart';
import 'artwork.dart';
import 'package:coolquack_music/ui/theme/squircle.dart';

const double kAlbumGridTargetCellWidth = 168;

const int kAlbumGridMinColumns = 4;
const int kAlbumGridMaxColumns = 8;

int albumGridColumns(
  double availableWidth, {
  double targetCellWidth = kAlbumGridTargetCellWidth,
  int minColumns = kAlbumGridMinColumns,
  int maxColumns = kAlbumGridMaxColumns,
}) {
  assert(minColumns > 0, 'minColumns 必须为正数');
  assert(minColumns <= maxColumns, 'minColumns 不能大于 maxColumns');
  assert(targetCellWidth > 0, 'targetCellWidth 必须为正数');
  if (availableWidth <= 0) return minColumns;
  return (availableWidth / targetCellWidth).floor().clamp(
    minColumns,
    maxColumns,
  );
}

double albumGridCellExtent(double cellWidth, {double textScale = 1.0}) =>
    cellWidth + 64 * textScale;

const double _kAlbumGridSpacing = 14;

int resolveAlbumGridColumns(double contentWidth) {
  if (contentWidth < 300) {
    return 2;
  }
  if (contentWidth <= 500) {
    return 3;
  }
  return albumGridColumns(contentWidth);
}

class AlbumSliverGridSection extends StatelessWidget {
  const AlbumSliverGridSection({
    super.key,
    required this.albums,
    required this.onTap,
    this.sectionSidePadding = 18,
  });

  final List<ArtistAlbum> albums;
  final ValueChanged<ArtistAlbum> onTap;

  final double sectionSidePadding;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final side = sectionSidePadding;
        final contentWidth = constraints.crossAxisExtent - side * 2;
        final columns = resolveAlbumGridColumns(contentWidth);
        final spacing = columns > 1 ? _kAlbumGridSpacing : 0.0;
        final cellWidth = ((contentWidth - spacing * (columns - 1)) / columns)
            .clamp(0.0, double.infinity);

        final textScale = MediaQuery.textScalerOf(context).scale(13.0) / 13.0;
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(side, 8, side, 8),
                child: Text(
                  '专辑 ${albums.length}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 8),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: _kAlbumGridSpacing,
                  mainAxisSpacing: _kAlbumGridSpacing,
                  mainAxisExtent: albumGridCellExtent(
                    cellWidth,
                    textScale: textScale,
                  ),
                ),
                delegate: SliverChildBuilderDelegate(
                  childCount: albums.length,
                  (context, index) {
                    final album = albums[index];
                    return MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: AlbumGridCard(
                        album: album,
                        onTap: () => onTap(album),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class AlbumGridCard extends StatelessWidget {
  const AlbumGridCard({super.key, required this.album, required this.onTap});

  final ArtistAlbum album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDesktop = isDesktopFormFactor;
    const desktopInset = 6.0;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        CqClipRRect(
          borderRadius: BorderRadius.circular(isDesktop ? 8.0 : AppRadius.md),
          child: AspectRatio(
            aspectRatio: 1,
            child: Artwork(url: album.coverUrl, size: double.infinity),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          album.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            height: 1.35,
          ),
        ),
        if (album.publishDate case final date?)
          Text(
            date,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );

    final padded = isDesktop
        ? Padding(padding: const EdgeInsets.all(desktopInset), child: column)
        : column;

    final ink = InkWell(
      onTap: onTap,
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(isDesktop ? 10.0 : AppRadius.md),
      child: padded,
    );

    if (isDesktop) {
      return Align(alignment: Alignment.topCenter, child: ink);
    }
    return ink;
  }
}
