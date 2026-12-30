import '../models/music_models.dart';

class FolderFilter {
  const FolderFilter._();

  static String? normalizeFolderPath(String? path) {
    if (path == null) return null;
    var normalized = path.trim().replaceAll('\\', '/');
    while (normalized.endsWith('/') && normalized.length > 1) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    if (normalized.isEmpty || normalized == '/') return null;
    return normalized.toLowerCase();
  }

  static String? parentFolderOf(String? filePath) {
    if (filePath == null) return null;
    final normalized = filePath.trim().replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    if (index <= 0) return null;
    return normalizeFolderPath(normalized.substring(0, index));
  }

  static bool isPathUnderFolder(String filePath, String folder) {
    final normalizedFolder = normalizeFolderPath(folder);
    if (normalizedFolder == null) return false;
    final parent = parentFolderOf(filePath);
    if (parent == null) return false;
    return parent == normalizedFolder ||
        parent.startsWith('$normalizedFolder/');
  }

  static List<Song> filterSongs(
    List<Song> songs,
    Iterable<String> excludedFolders,
  ) {
    final normalized = excludedFolders
        .map(normalizeFolderPath)
        .whereType<String>()
        .toSet();
    if (normalized.isEmpty) return List<Song>.of(songs);

    return songs.where((song) {
      final parent = parentFolderOf(song.hash);
      return parent == null ||
          (!normalized.contains(parent) &&
              !normalized.any((folder) => parent.startsWith('$folder/')));
    }).toList();
  }

  static List<({String folder, int count})> folderCounts(List<Song> songs) {
    final counts = <String, int>{};
    for (final song in songs) {
      final parent = parentFolderOf(song.hash);
      if (parent == null) continue;
      counts[parent] = (counts[parent] ?? 0) + 1;
    }
    final result =
        counts.entries
            .map((entry) => (folder: entry.key, count: entry.value))
            .toList()
          ..sort((a, b) {
            final byCount = b.count.compareTo(a.count);
            return byCount != 0 ? byCount : a.folder.compareTo(b.folder);
          });
    return result;
  }
}
