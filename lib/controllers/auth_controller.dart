import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import '../core/api_client.dart';
import '../models/music_models.dart';
import '../services/cache_service.dart';
import '../services/music_api.dart';
import '../services/network_monitor.dart';
import '../services/prefs_write.dart';
import '../services/vip_background_task.dart';

class AuthController extends ChangeNotifier {
  AuthController(this._api, this._cacheService) {
    _vipBackgroundTask.onClaimSuccess = () => refreshProfile(silent: true);

    _networkRestoredSub = NetworkMonitor.instance.onConnectivityRestored.listen(
      (_) {
        if (!isLoggedIn) return;
        unawaited(() async {
          await refreshProfile(silent: true);
          _vipBackgroundTask.schedule(session);
        }());
      },
    );
  }

  static const _tokenKey = 'coolquack_token';
  static const _t1Key = 'coolquack_t1';
  static const _sessionIdKey = 'coolquack_session_id';
  static const _userIdKey = 'coolquack_user_id';
  static const _savedAccountsKey = 'coolquack_saved_accounts';

  static const _pendingRemovalKey = 'coolquack_pending_account_removal';
  static const _playlistCachePrefix = 'coolquack_cached_playlists';
  static const _playlistEmptyCountPrefix = 'coolquack_playlist_empty_count';

  static const _likedHashesPrefix = 'coolquack_liked_hashes';
  static const _likedFileIdsPrefix = 'coolquack_liked_fileids';

  static const _legacyLikedHashesKey = 'coolquack_liked_hashes';
  static const _legacyLikedFileIdsKey = 'coolquack_liked_fileids';
  final MusicApi _api;
  final CacheService _cacheService;
  late final VipBackgroundTask _vipBackgroundTask = VipBackgroundTask(_api);

  VipBackgroundTask get vipClaim => _vipBackgroundTask;

  bool isRestoring = true;
  bool isLoading = false;
  String? errorMessage;
  LoginSession? session;
  UserProfile? profile;
  UserVipInfo? vipInfo;
  List<PlaylistSummary> playlists = const [];

  List<SavedAccount> savedAccounts = const [];

  bool _savedAccountsLoaded = false;

  final Set<String> _likedHashes = {};
  final Map<String, int> _hashToFileId = {};
  StreamSubscription<void>? _networkRestoredSub;

  Future<void> _likedMutationLock = Future.value();

  Future<void> _enqueueLikedMutation(Future<void> Function() body) {
    final task = _likedMutationLock.then((_) => body());
    _likedMutationLock = task.catchError((Object _) {});
    return task;
  }

  Future<void> _authOpLock = Future.value();

  Future<void> _enqueueAuthOp(Future<void> Function() body) {
    final task = _authOpLock.then((_) => body());
    _authOpLock = task.catchError((Object _) {});
    return task;
  }

  Future<void> _runIdentityOp(
    Future<void> Function() action, {
    bool silent = false,
  }) => _enqueueAuthOp(() => _run(action, silent: silent));

  int _accountGeneration = 0;

  final Set<Future<void>> _inflightProfileRefreshes = <Future<void>>{};

  String? get currentUserId => session?.userId;

  int get identityRevision => _accountGeneration;

  int _likedRevision = 0;
  int get likedRevision => _likedRevision;
  void _bumpLikedRevision() => _likedRevision++;

  SavedAccount? savedAccountFor(String userId) {
    for (final account in savedAccounts) {
      if (account.userId == userId) return account;
    }
    return null;
  }

  bool get isLoggedIn => session?.isValid == true;

  bool isLiked(Song song) => _likedHashes.contains(song.hash);

  int get likedCount {
    final playlist = likedPlaylist;
    if (playlist != null && playlist.songCount != null) {
      return playlist.songCount!;
    }
    return _likedHashes.length;
  }

  Future<void> toggleLike(Song song) async {
    final playlist = likedPlaylist;
    if (playlist == null) return;

    final targetListId = playlist.listId?.isNotEmpty == true
        ? playlist.listId!
        : playlist.id;

    final wasLiked = _likedHashes.contains(song.hash);
    final prevFileId = _hashToFileId[song.hash];
    if (wasLiked) {
      _likedHashes.remove(song.hash);
      _hashToFileId.remove(song.hash);
    } else {
      _likedHashes.add(song.hash);
    }
    _bumpLikedRevision();
    notifyListeners();

    final gen = _accountGeneration;
    final uid = session?.userId;

    final task = _likedMutationLock.then((_) async {
      if (gen != _accountGeneration || session?.userId != uid) return;
      try {
        Map<String, dynamic>? resp;
        if (wasLiked) {
          var fileId = prevFileId;
          if (fileId == null) {
            final synced = await _syncLikedSongsLocked(gen: gen, uid: uid);

            if (!_sameAccount(gen, uid)) return;
            fileId = _hashToFileId[song.hash];
            if (fileId == null) {
              if (synced) {
                notifyListeners();
                await _persistLikedHashes(uid);
                return;
              }
              fileId = _resolvePlaylistFileId(song);
              if (fileId == null) {
                _likedHashes.add(song.hash);
                if (prevFileId != null) _hashToFileId[song.hash] = prevFileId;
                notifyListeners();
                throw Exception('无法定位歌曲在歌单中的 fileid，请下拉刷新后重试');
              }
            }
          }
          try {
            resp = await _api.removeSongsFromPlaylist(
              targetListId,
              [song],
              fileIds: [fileId],
            );
            if (!_sameAccount(gen, uid)) return;

            _ensurePlaylistMutationSuccess(resp, '取消收藏');
          } catch (error) {
            if (!_sameAccount(gen, uid)) return;

            if (prevFileId != null && fileId == prevFileId) {
              final synced = await _syncLikedSongsLocked(gen: gen, uid: uid);
              if (!_sameAccount(gen, uid)) return;
              final freshId = _hashToFileId[song.hash];
              if (synced && freshId == null) {
                notifyListeners();
                await _persistLikedHashes(uid);
                return;
              }
              if (synced && freshId != null && freshId != prevFileId) {
                resp = await _api.removeSongsFromPlaylist(
                  targetListId,
                  [song],
                  fileIds: [freshId],
                );
                if (!_sameAccount(gen, uid)) return;
                _ensurePlaylistMutationSuccess(resp, '取消收藏');
                _likedHashes.remove(song.hash);
                _hashToFileId.remove(song.hash);
                _updateLikedCountFromResponse(resp);
                notifyListeners();
                await _persistLikedHashes(uid);
                return;
              }
            }
            rethrow;
          }
          if (!_sameAccount(gen, uid)) return;

          _likedHashes.remove(song.hash);
          _hashToFileId.remove(song.hash);
        } else {
          resp = await _api.addToPlaylist(targetListId, song);
          if (!_sameAccount(gen, uid)) return;
          _ensurePlaylistMutationSuccess(resp, '收藏');

          _likedHashes.add(song.hash);
          if (resp != null) {
            final info = resp['info'];
            if (info is List && info.isNotEmpty) {
              final fid = info[0]['fileid'];
              if (fid is int) {
                _hashToFileId[song.hash] = fid;
              } else if (fid is String) {
                final parsed = int.tryParse(fid);
                if (parsed != null) _hashToFileId[song.hash] = parsed;
              }
            }
          }
        }
        _updateLikedCountFromResponse(resp);
        _bumpLikedRevision();

        notifyListeners();
        await _persistLikedHashes(uid);
      } catch (error) {
        if (!_sameAccount(gen, uid)) return;
        if (wasLiked) {
          _likedHashes.add(song.hash);
          if (prevFileId != null) _hashToFileId[song.hash] = prevFileId;
        } else {
          _likedHashes.remove(song.hash);
          _hashToFileId.remove(song.hash);
        }
        _bumpLikedRevision();
        notifyListeners();
        rethrow;
      }
    });

    _likedMutationLock = task.catchError((Object _) {});
    await task;
  }

  PlaylistSummary? get likedPlaylist {
    for (final playlist in playlists) {
      if (playlist.isLikedPlaylist) {
        return playlist;
      }
    }
    return null;
  }

  List<PlaylistSummary> get createdPlaylists {
    return playlists
        .where(
          (playlist) =>
              !playlist.isCollectedAlbum &&
              (playlist.isCreatedPlaylist || playlist.isSystemDefaultCollect),
        )
        .toList();
  }

  List<PlaylistSummary> get collectedPlaylists {
    return playlists
        .where(
          (playlist) =>
              !playlist.isLikedPlaylist &&
              !playlist.isCollectedAlbum &&
              !playlist.isSystemDefaultCollect &&
              !playlist.isCreatedPlaylist,
        )
        .toList();
  }

  List<PlaylistSummary> get collectedAlbums {
    return playlists.where((playlist) => playlist.isCollectedAlbum).toList();
  }

  PlaylistSummary? findUserPlaylist(PlaylistSummary playlist) {
    for (final item in playlists) {
      if (item.id == playlist.id ||
          (playlist.listId != null && item.listId == playlist.listId) ||
          (item.sourceGlobalId != null && item.sourceGlobalId == playlist.id) ||
          (playlist.sourceGlobalId != null &&
              item.sourceGlobalId == playlist.sourceGlobalId)) {
        return item;
      }
    }
    return null;
  }

  bool isPlaylistInLibrary(PlaylistSummary playlist) {
    return findUserPlaylist(playlist) != null;
  }

  bool canEditPlaylist(PlaylistSummary playlist) {
    if (!isLoggedIn) return false;
    final item = findUserPlaylist(playlist);
    if (item != null) {
      return item.canEditTracks;
    }
    final myUserId = session?.userId;
    if (myUserId != null &&
        myUserId.isNotEmpty &&
        playlist.creatorUserId != null &&
        playlist.creatorUserId!.isNotEmpty &&
        myUserId == playlist.creatorUserId) {
      return playlist.canEditTracks;
    }
    return false;
  }

  Future<void> createPlaylist(String name, {bool private = false}) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await _run(() async {
      await _api.createPlaylist(trimmed, private: private);
      playlists = await _loadUserPlaylistsWithCache();
    });
  }

  Future<void> collectPlaylist(PlaylistSummary playlist) async {
    await _run(() async {
      await _api.collectPlaylist(
        name: playlist.title,
        globalCollectionId: playlist.id,
      );
      playlists = await _loadUserPlaylistsWithCache();
    });
  }

  Future<void> deleteOrUncollectPlaylist(PlaylistSummary playlist) async {
    final target = findUserPlaylist(playlist) ?? playlist;
    if (target.isLikedPlaylist || target.isSystemDefaultCollect) {
      throw Exception(
        target.isSystemDefaultCollect ? '「默认收藏」为系统歌单，无法删除' : '「我喜欢」无法删除',
      );
    }
    final listId = _playlistListId(target);
    if (listId == null) {
      throw Exception('无法删除：缺少歌单 listid');
    }
    await _run(() async {
      await _api.deletePlaylist(listId);
      playlists = await _loadUserPlaylistsWithCache();
      await _syncLikedSongs();
    });
  }

  Future<void> addSongToPlaylist(PlaylistSummary playlist, Song song) async {
    await addSongsToPlaylist(playlist, [song]);
  }

  Future<void> addSongsToPlaylist(
    PlaylistSummary playlist,
    List<Song> songs,
  ) async {
    if (songs.isEmpty) return;
    final listId = _playlistListId(playlist);
    if (listId == null) return;

    final gen = _accountGeneration;
    final uid = session?.userId;
    await _run(() async {
      final resp = await _api.addSongsToPlaylist(listId, songs);

      if (!_sameAccount(gen, uid)) return;

      final refreshedPlaylists = await _loadUserPlaylistsWithCache(uid);
      if (!_sameAccount(gen, uid)) return;
      playlists = refreshedPlaylists;
      if (playlist.isLikedPlaylist) {
        await _enqueueLikedMutation(() async {
          if (!_sameAccount(gen, uid)) return;
          for (final song in songs) {
            if (song.hash.isNotEmpty) {
              _likedHashes.add(song.hash);
            }
          }
          final info = resp?['info'];
          if (info is List) {
            for (var i = 0; i < info.length && i < songs.length; i++) {
              final item = info[i];
              if (item is Map) {
                final fid = item['fileid'];
                final hash = songs[i].hash;
                if (fid is int && hash.isNotEmpty) {
                  _hashToFileId[hash] = fid;
                }
              }
            }
          }
          await _persistLikedHashes(uid);
        });
      }
    });
  }

  Future<void> removeSongFromPlaylist(
    PlaylistSummary playlist,
    Song song,
  ) async {
    await removeSongsFromPlaylist(playlist, [song]);
  }

  Future<void> removeSongsFromPlaylist(
    PlaylistSummary playlist,
    List<Song> songs,
  ) async {
    if (songs.isEmpty) return;
    final target = findUserPlaylist(playlist) ?? playlist;
    final listId = _playlistListId(target);
    if (listId == null) return;

    final gen = _accountGeneration;
    final uid = session?.userId;
    await _run(() async {
      if (target.isLikedPlaylist) {
        final missing = songs.any((s) => _resolvePlaylistFileId(s) == null);
        if (missing) {
          await _syncLikedSongs();
          if (!_sameAccount(gen, uid)) return;
        }
      }
      final fileIds = <int>[];
      for (final song in songs) {
        final fid = _resolvePlaylistFileId(song);
        if (fid != null) fileIds.add(fid);
      }
      if (fileIds.isEmpty) {
        throw Exception('无法定位歌曲在歌单中的 fileid');
      }
      await _api.removeSongsFromPlaylist(listId, songs, fileIds: fileIds);
      if (!_sameAccount(gen, uid)) return;

      final refreshedPlaylists = await _loadUserPlaylistsWithCache(uid);
      if (!_sameAccount(gen, uid)) return;
      playlists = refreshedPlaylists;
      if (target.isLikedPlaylist) {
        await _enqueueLikedMutation(() async {
          if (!_sameAccount(gen, uid)) return;
          for (final song in songs) {
            _likedHashes.remove(song.hash);
            _hashToFileId.remove(song.hash);
          }
          await _persistLikedHashes(uid);
        });
      }
    });
  }

  int? _resolvePlaylistFileId(Song song) {
    final mapped = _hashToFileId[song.hash];
    if (mapped != null && mapped != 0) {
      return mapped;
    }

    final fromId = int.tryParse(song.id);
    if (fromId != null && fromId != 0) {
      return fromId;
    }
    return null;
  }

  Future<void> restore() async {
    final gen = _accountGeneration;
    String? restoreUid;
    bool stillCurrent() =>
        gen == _accountGeneration &&
        session != null &&
        (restoreUid == null ||
            session!.userId == null ||
            session!.userId == restoreUid);
    try {
      final prefs = await SharedPreferences.getInstance();

      await _loadSavedAccounts();
      if (gen != _accountGeneration) return;
      final storedUserId = prefs.getString(_userIdKey);
      final restored = LoginSession(
        userId: storedUserId,
        token: prefs.getString(_tokenKey),
        t1: prefs.getString(_t1Key),
        sessionId: prefs.getString(_sessionIdKey),
      );

      if (!restored.isValid) {
        return;
      }

      final removedUid = prefs.getString(_pendingRemovalKey);
      if (storedUserId != null &&
          storedUserId.isNotEmpty &&
          storedUserId == removedUid &&
          savedAccountFor(storedUserId) == null) {
        debugPrint('[KGGM][auth] 账号已移除但活动键残留，补完登出清理');

        session = restored;
        _api.setSession(restored);
        if (!stillCurrent()) return;
        await prefs.removeIfExists(_pendingRemovalKey);
        if (!stillCurrent()) return;
        await _clearSession();
        return;
      }

      session = restored;
      _api.setSession(restored);
      restoreUid = restored.userId;

      try {
        final refreshed = await _api.refreshToken();

        if (gen != _accountGeneration) return;
        if (storedUserId != null &&
            storedUserId.isNotEmpty &&
            refreshed.userId != null &&
            storedUserId != refreshed.userId) {
          savedAccounts = savedAccounts
              .where((account) => account.userId != storedUserId)
              .toList();
          await _persistSavedAccounts();
          if (!stillCurrent()) return;
          await _clearSession();
          return;
        }
        session = refreshed;
        _api.setSession(refreshed);
        restoreUid = refreshed.userId ?? restoreUid;
        await prefs.setStringIfChanged(_tokenKey, refreshed.token ?? '');
        if (!stillCurrent()) return;
        await prefs.setStringIfChanged(_t1Key, refreshed.t1 ?? '');
        if (!stillCurrent()) return;
        await _writeUserIdKey(prefs, refreshed.userId);
        if (!stillCurrent()) return;
      } catch (_) {}
      if (gen != _accountGeneration) return;

      final cachedPlaylists = await _loadCachedPlaylists(restoreUid);
      if (!stillCurrent()) return;
      playlists = cachedPlaylists;

      final sessionUserId = session?.userId;
      final allowLegacyLikedMigration =
          sessionUserId != null && sessionUserId == storedUserId;
      await _loadLikedHashes(
        uid: restoreUid,
        generation: gen,
        allowLegacyMigration: allowLegacyLikedMigration,
      );
      if (!stillCurrent()) return;

      final cachedProfile = await _cacheService.read<UserProfile>(
        _userCacheKeyFor(restoreUid),
        decode: UserProfile.fromCache,
        ttl: AppConfig.userProfileTtl,
      );
      if (!stillCurrent()) return;
      if (cachedProfile != null) {
        profile = cachedProfile.data;
      }

      final restoredSession = session;
      if (restoredSession != null) {
        if (gen != _accountGeneration) return;
        await _upsertSavedAccount(
          restoredSession,
          generation: gen,
          expectedUid: restoreUid,
        );
        if (!stillCurrent()) return;
      }

      if (!stillCurrent()) return;
      isRestoring = false;
      notifyListeners();
      await refreshProfile(silent: true);
      if (!stillCurrent()) return;
      _vipBackgroundTask.schedule(session);
    } catch (error) {
      if (stillCurrent()) errorMessage = error.toString();
    } finally {
      if (stillCurrent()) {
        isRestoring = false;
        notifyListeners();
      } else {
        isRestoring = false;
      }
    }
  }

  String? _playlistListId(PlaylistSummary playlist) {
    final raw = playlist.listId?.trim();
    if (raw != null && raw.isNotEmpty && int.tryParse(raw) != null) {
      return raw;
    }

    final source = playlist.sourceListId?.trim();
    if (source != null && source.isNotEmpty && int.tryParse(source) != null) {
      return source;
    }

    final id = playlist.id;
    final m = RegExp(r'collection_\d+_\d+_(\d+)_\d+').firstMatch(id);
    if (m != null) {
      return m.group(1);
    }
    return null;
  }

  Future<void> sendCode(String mobile) async {
    await _run(() => _api.sendLoginCode(mobile));
  }

  Future<void> loginWithSession(LoginSession session) async {
    await _runIdentityOp(() async {
      if (this.session?.userId != null &&
          this.session!.userId != session.userId) {
        await _retireLegacyLikedKeys();
      }
      this.session = session;
      _api.setSession(session);

      _accountGeneration++;
      _resetAccountMemory();

      await _dropHomeCache();
      await _clearPendingRemoval();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringIfChanged(_tokenKey, session.token ?? '');
      await prefs.setStringIfChanged(_t1Key, session.t1 ?? '');

      await prefs.setStringIfChanged(_sessionIdKey, _api.clientSessionId ?? '');
      await _writeUserIdKey(prefs, session.userId);

      if (session.t1 == null || session.t1!.isEmpty) {
        try {
          final refreshed = await _api.refreshToken();
          if (refreshed.token != null && refreshed.token!.isNotEmpty) {
            session = LoginSession(
              userId: refreshed.userId ?? session.userId,
              token: refreshed.token,
              t1: refreshed.t1,
              sessionId: _api.clientSessionId,
              nickname: session.nickname,
              avatarUrl: session.avatarUrl,
            );
            this.session = session;
            _api.setSession(session);
            await prefs.setStringIfChanged(_tokenKey, session.token ?? '');
            await prefs.setStringIfChanged(_t1Key, session.t1 ?? '');
            await prefs.setStringIfChanged(
              _sessionIdKey,
              _api.clientSessionId ?? '',
            );
            await _writeUserIdKey(prefs, session.userId);
          }
        } catch (_) {}
      }

      if (session.nickname != null && session.nickname!.isNotEmpty) {
        profile = UserProfile(
          nickname: session.nickname!,
          avatarUrl: session.avatarUrl,
        );
      }

      await _upsertSavedAccount(this.session!);

      await refreshProfile(silent: true);
      _vipBackgroundTask.schedule(session);
    });
  }

  Future<PhoneLoginResult?> login(
    String mobile,
    String code, {
    String? userId,
  }) async {
    PhoneLoginResult? result;

    await _runIdentityOp(() async {
      if (session == null) {
        _api.setSession(null);
      } else {
        _api.clearClientSessionId();
      }
      result = await _api.loginWithPhone(
        mobile: mobile,
        code: code,
        userId: userId,
      );
      if (result?.requiresUserSelection == true) {
        return;
      }
      final nextSession = result!.session!;
      if (session?.userId != null && session!.userId != nextSession.userId) {
        await _retireLegacyLikedKeys();
      }
      session = nextSession;
      _api.setSession(nextSession);

      _accountGeneration++;
      _resetAccountMemory();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringIfChanged(_tokenKey, nextSession.token ?? '');
      await prefs.setStringIfChanged(_t1Key, nextSession.t1 ?? '');

      await prefs.setStringIfChanged(_sessionIdKey, _api.clientSessionId ?? '');
      await _writeUserIdKey(prefs, nextSession.userId);

      await _dropHomeCache();
      await _clearPendingRemoval();

      await _upsertSavedAccount(nextSession);
      await refreshProfile(silent: true);
      _vipBackgroundTask.schedule(session);
    });
    return result;
  }

  Future<void> _writeUserIdKey(SharedPreferences prefs, String? userId) async {
    if (userId == null || userId.isEmpty) {
      await prefs.removeIfExists(_userIdKey);
    } else {
      await prefs.setStringIfChanged(_userIdKey, userId);
    }
  }

  Future<void> refreshProfile({bool silent = false}) {
    final gen = _accountGeneration;
    final uid = session?.userId;
    if (uid == null || uid.isEmpty) {
      return Future<void>.value();
    }
    final task = _run(() async {
      if (!_sameAccount(gen, uid)) return;

      final fetchedProfile = await _api.userDetail();
      if (!_sameAccount(gen, uid)) return;
      profile = fetchedProfile;

      try {
        await _cacheService.write(
          _userCacheKeyFor(uid),
          fetchedProfile.toCache(),
        );
      } catch (_) {}
      if (!_sameAccount(gen, uid)) return;

      UserVipInfo? fetchedVip;
      try {
        fetchedVip = await _api.userVipDetail();
      } catch (_) {
        fetchedVip = null;
      }
      if (!_sameAccount(gen, uid)) return;
      vipInfo = fetchedVip;

      final fetchedPlaylists = await _loadUserPlaylistsWithCache(uid);
      if (!_sameAccount(gen, uid)) return;
      playlists = fetchedPlaylists;

      await _syncLikedSongs();
      if (!_sameAccount(gen, uid)) return;

      final current = session;
      if (current == null) return;

      await _upsertSavedAccount(current, profile: profile);
    }, silent: silent);

    final tracked = task.timeout(const Duration(seconds: 15), onTimeout: () {});
    _inflightProfileRefreshes.add(tracked);
    tracked.whenComplete(() {
      _inflightProfileRefreshes.remove(tracked);
    }).ignore();
    return task;
  }

  bool _sameAccount(int gen, String? uid) =>
      gen == _accountGeneration && session?.userId == uid;

  void _resetAccountMemory() {
    profile = null;
    vipInfo = null;
    playlists = const [];
    _likedHashes.clear();
    _hashToFileId.clear();
    _bumpLikedRevision();
  }

  Future<bool> switchAccount(String userId) async {
    var switched = false;
    try {
      await _enqueueAuthOp(() async {
        switched = await _switchAccountLocked(userId);
      });
    } catch (error) {
      debugPrint('[KGGM][auth] 切号异常（已按失败处理）: $error');
      if (errorMessage == null || errorMessage!.isEmpty) {
        errorMessage = _errorText(error);
      }
      return false;
    }
    return switched;
  }

  Future<bool> _switchAccountLocked(String targetUserId) async {
    errorMessage = null;
    if (isRestoring) {
      errorMessage = '正在恢复登录状态，请稍候';
      return false;
    }
    if (isLoading) return false;
    if (session?.userId == targetUserId) return false;
    final target = savedAccountFor(targetUserId);
    if (target == null) return false;

    final prevSession = session;
    final prevProfile = profile;
    final prevVipInfo = vipInfo;
    final prevPlaylists = playlists;
    final prevLiked = Set<String>.of(_likedHashes);
    final prevFileIds = Map<String, int>.of(_hashToFileId);

    final prevSavedAccounts = List<SavedAccount>.of(savedAccounts);
    final prefs = await SharedPreferences.getInstance();
    final prevToken = prefs.getString(_tokenKey);
    final prevT1 = prefs.getString(_t1Key);
    final prevSessionId = prefs.getString(_sessionIdKey);
    final prevUserId = prefs.getString(_userIdKey);

    isLoading = true;
    notifyListeners();

    Future<void> rollback() => _rollbackSwitch(
      prevSession: prevSession,
      token: prevToken,
      t1: prevT1,
      sessionId: prevSessionId,
      userId: prevUserId,
      profile: prevProfile,
      vipInfo: prevVipInfo,
      playlists: prevPlaylists,
      liked: prevLiked,
      fileIds: prevFileIds,
      accounts: prevSavedAccounts,
    );

    final myGen = ++_accountGeneration;

    try {
      final inflight = List<Future<void>>.of(_inflightProfileRefreshes);
      if (inflight.isNotEmpty) {
        try {
          await Future.wait<void>(
            inflight.map((task) => task.catchError((Object _) {})),
          ).timeout(
            const Duration(seconds: 3),
            onTimeout: () => const <void>[],
          );
        } catch (_) {}
      }

      if (myGen != _accountGeneration) return false;

      await _vipBackgroundTask.idle.timeout(
        const Duration(seconds: 12),
        onTimeout: _vipBackgroundTask.invalidateInflightClaim,
      );
      if (myGen != _accountGeneration) return false;

      _resetAccountMemory();

      final nextSession = target.toLoginSession();
      if (nextSession.sessionId == null || nextSession.sessionId!.isEmpty) {
        _api.setSession(null);
      }
      session = nextSession;
      _api.setSession(nextSession);
      await prefs.setStringIfChanged(_tokenKey, nextSession.token ?? '');
      await prefs.setStringIfChanged(_t1Key, nextSession.t1 ?? '');
      await prefs.setStringIfChanged(
        _sessionIdKey,
        nextSession.sessionId ?? _api.clientSessionId ?? '',
      );
      await prefs.setStringIfChanged(_userIdKey, targetUserId);

      if (myGen != _accountGeneration) return false;

      LoginSession? refreshed;
      try {
        refreshed = await _api.refreshToken();
      } catch (error) {
        if (error is ApiException &&
            (error.statusCode == 400 ||
                error.statusCode == 401 ||
                error.statusCode == 403)) {
          await rollback();
          errorMessage = '该账号登录态已失效，请重新登录';
          return false;
        }
        debugPrint('[KGGM][auth] 切号时刷新 token 失败，按离线处理: $error');
        refreshed = null;
      }
      if (myGen != _accountGeneration) return false;
      if (refreshed != null) {
        final newToken = refreshed.token;
        final newUserId = refreshed.userId;
        final tokenMissing = newToken == null || newToken.isEmpty;
        final identityMismatch =
            newUserId != null &&
            newUserId.isNotEmpty &&
            newUserId != targetUserId;
        if (tokenMissing || identityMismatch) {
          await rollback();
          errorMessage = '该账号登录态已失效，请重新登录';
          return false;
        }
      }

      final adopted = LoginSession(
        userId: targetUserId,
        token: refreshed?.token ?? target.token,
        t1: refreshed?.t1 ?? target.t1,
        sessionId:
            refreshed?.sessionId ?? _api.clientSessionId ?? target.sessionId,
        nickname: target.nickname,
        avatarUrl: target.avatarUrl,
      );
      session = adopted;
      _api.setSession(adopted);

      await _retireLegacyLikedKeys();
      await prefs.setStringIfChanged(_tokenKey, adopted.token ?? '');
      await prefs.setStringIfChanged(_t1Key, adopted.t1 ?? '');
      await prefs.setStringIfChanged(_sessionIdKey, adopted.sessionId ?? '');
      await prefs.setStringIfChanged(_userIdKey, targetUserId);

      await _dropHomeCache();
      await _clearPendingRemoval();
      if (myGen != _accountGeneration) return false;

      if (adopted.token == null || adopted.token!.isEmpty) {
        await rollback();
        errorMessage = '该账号登录态已失效，请重新登录';
        return false;
      }

      playlists = await _loadCachedPlaylists(targetUserId);
      await _loadLikedHashes(uid: targetUserId);
      if (myGen != _accountGeneration) return false;

      await _upsertSavedAccount(adopted);
      notifyListeners();

      await refreshProfile(silent: true);
      final adoptedForClaim = session;

      final claimWasRunning = _vipBackgroundTask.isClaiming;
      _vipBackgroundTask.schedule(adoptedForClaim);
      if (claimWasRunning) {
        unawaited(
          _vipBackgroundTask.idle.then((_) {
            if (session?.userId == targetUserId) {
              _vipBackgroundTask.schedule(adoptedForClaim);
            }
          }),
        );
      }
      notifyListeners();
      return true;
    } catch (error) {
      if (myGen != _accountGeneration) return false;

      try {
        await rollback();
      } catch (rollbackError) {
        debugPrint('[KGGM][auth] 切号回滚失败（保留失败结论）: $rollbackError');
      }
      errorMessage = _errorText(error);
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _rollbackSwitch({
    required LoginSession? prevSession,
    required String? token,
    required String? t1,
    required String? sessionId,
    required String? userId,
    UserProfile? profile,
    UserVipInfo? vipInfo,
    List<PlaylistSummary> playlists = const [],
    Set<String>? liked,
    Map<String, int>? fileIds,
    List<SavedAccount>? accounts,
  }) async {
    final restoredSession = (sessionId != null && sessionId.isNotEmpty)
        ? LoginSession(
            userId: userId,
            token: token,
            t1: t1,
            sessionId: sessionId,
            nickname: prevSession?.nickname,
            avatarUrl: prevSession?.avatarUrl,
          )
        : prevSession;
    session = restoredSession;
    _api.setSession(restoredSession);
    this.profile = profile;
    this.vipInfo = vipInfo;
    this.playlists = playlists;
    if (liked != null) {
      _likedHashes
        ..clear()
        ..addAll(liked);
    }
    if (fileIds != null) {
      _hashToFileId
        ..clear()
        ..addAll(fileIds);
    }

    if (accounts != null) {
      savedAccounts = List<SavedAccount>.of(accounts);
    }
    final prefs = await SharedPreferences.getInstance();

    Future<void> writeOrRemove(String key, String? value) async {
      if (value == null || value.isEmpty) {
        await prefs.removeIfExists(key);
      } else {
        await prefs.setStringIfChanged(key, value);
      }
    }

    await writeOrRemove(_tokenKey, token);
    await writeOrRemove(_t1Key, t1);
    await writeOrRemove(_sessionIdKey, sessionId);
    await writeOrRemove(_userIdKey, userId);

    if (accounts != null) {
      await _persistSavedAccounts();
    }

    _accountGeneration++;

    await _dropHomeCache();

    _vipBackgroundTask.schedule(restoredSession);
  }

  Future<void> removeAccount(String userId) async {
    await _enqueueAuthOp(() async {
      await _run(() async {
        final uid = userId.trim();
        if (uid.isEmpty) return;

        if (!_savedAccountsLoaded) await _loadSavedAccounts();
        final isCurrent = session?.userId == uid;
        if (isCurrent) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringIfChanged(_pendingRemovalKey, uid);
        }
        savedAccounts = savedAccounts
            .where((account) => account.userId != uid)
            .toList();
        await _persistSavedAccounts();
        if (!isCurrent) {
          await _clearUserData(uid);
          notifyListeners();
          return;
        }
        try {
          await _api.logout();
        } catch (error) {
          debugPrint('[KGGM][auth] 移除当前账号时服务端登出失败: $error');
        }
        await _clearSession();

        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.removeIfExists(_pendingRemovalKey);
        } catch (_) {}
      });
    });
  }

  Future<void> logout() async {
    await _enqueueAuthOp(() async {
      await _run(() async {
        if (!_savedAccountsLoaded) await _loadSavedAccounts();
        try {
          await _api.logout();
        } catch (error) {
          debugPrint('[KGGM][auth] 服务端登出失败（本地照常清理）: $error');
        }
        final uid = session?.userId;
        if (uid != null && uid.isNotEmpty) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringIfChanged(_pendingRemovalKey, uid);
          savedAccounts = savedAccounts
              .where((account) => account.userId != uid)
              .toList();
          await _persistSavedAccounts();
        }
        await _clearSession();
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.removeIfExists(_pendingRemovalKey);
        } catch (_) {}
      });
    });
  }

  void _updateLikedCountFromResponse(Map<String, dynamic>? resp) {
    if (resp == null) return;
    final count = resp['count'];
    if (count is! int) return;
    final index = playlists.indexWhere((p) => p.isLikedPlaylist);
    if (index < 0) return;
    playlists[index] = playlists[index].copyWith(songCount: count);
  }

  void _ensurePlaylistMutationSuccess(
    Map<String, dynamic>? resp,
    String action,
  ) {
    if (resp == null) return;
    final status = resp['status'];
    final errorCode = resp['error_code'] ?? resp['errcode'];
    final okStatus = status == null || status == 1 || status == 200;
    final okCode = errorCode == null || errorCode == 0;
    if (okStatus && okCode) return;
    final msg = resp['error'] ?? resp['err'] ?? resp['msg'] ?? resp['message'];
    final detail = msg is String && msg.trim().isNotEmpty
        ? '：$msg'
        : errorCode != null
        ? '（错误码 $errorCode）'
        : '';
    throw ApiException('$action失败$detail');
  }

  Future<void> _syncLikedSongs() {
    final gen = _accountGeneration;
    final uid = session?.userId;
    return _enqueueLikedMutation(() async {
      if (!_sameAccount(gen, uid)) return;
      await _syncLikedSongsLocked(gen: gen, uid: uid);
    });
  }

  Future<bool> _syncLikedSongsLocked({int? gen, String? uid}) async {
    try {
      final playlist = likedPlaylist;
      if (playlist == null) return false;
      final songs = await _api.playlistSongs(playlist.id, fetchAll: true);
      if (gen != null && !_sameAccount(gen, uid)) return false;
      _likedHashes.clear();
      _hashToFileId.clear();
      for (final song in songs) {
        _likedHashes.add(song.hash);
        final fid = int.tryParse(song.id);
        if (fid != null) _hashToFileId[song.hash] = fid;
      }
      _bumpLikedRevision();
      await _persistLikedHashes(uid);
      return true;
    } catch (_) {
      try {
        if (gen == null || _sameAccount(gen, uid)) {
          await _loadLikedHashes(uid: uid);
        }
      } catch (_) {}
      return false;
    }
  }

  Future<void> _persistLikedHashes([String? userId, int? generation]) async {
    final owner = userId ?? session?.userId;
    if (owner == null || owner.isEmpty) {
      return;
    }
    final suffix = _uidSuffix(owner);
    final hashes = jsonEncode(_likedHashes.toList());
    final fileIds = jsonEncode(_hashToFileId.map((k, v) => MapEntry(k, v)));
    final prefs = await SharedPreferences.getInstance();
    if (generation != null && !_sameAccount(generation, owner)) return;
    await prefs.setStringIfChanged('${_likedHashesPrefix}_$suffix', hashes);
    if (generation != null && !_sameAccount(generation, owner)) return;

    try {
      await prefs.setStringIfChanged('${_likedFileIdsPrefix}_$suffix', fileIds);
    } catch (_) {}
  }

  Future<void> _loadLikedHashes({
    String? uid,
    bool allowLegacyMigration = false,
    int? generation,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final owner = uid ?? session?.userId;
    if (generation != null && !_sameAccount(generation, owner)) return;
    final suffix = _uidSuffix(owner);
    final raw = prefs.getString('${_likedHashesPrefix}_$suffix');
    final loadedHashes = <String>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          loadedHashes.addAll(list.whereType<String>());
        }
      } catch (_) {}
    }

    final rawIds = prefs.getString('${_likedFileIdsPrefix}_$suffix');
    final legacyRaw = prefs.getString(_legacyLikedHashesKey);
    final legacyIds = prefs.getString(_legacyLikedFileIdsKey);
    if (generation != null && !_sameAccount(generation, owner)) return;
    _likedHashes.addAll(loadedHashes);
    if (rawIds != null && rawIds.isNotEmpty) _readFileIdMap(rawIds);
    _bumpLikedRevision();

    if (!allowLegacyMigration) return;
    if (legacyRaw == null && legacyIds == null) return;

    if (raw == null || raw.isEmpty) {
      try {
        final list = jsonDecode(legacyRaw ?? '[]');
        if (list is List) {
          if (generation != null && !_sameAccount(generation, owner)) return;
          _likedHashes.addAll(list.whereType<String>());
          _bumpLikedRevision();
        }
      } catch (_) {}
    }
    if ((rawIds == null || rawIds.isEmpty) && legacyIds != null) {
      if (generation != null && !_sameAccount(generation, owner)) return;
      _readFileIdMap(legacyIds);
    }
    await _persistLikedHashes(owner, generation);
    if (generation != null && !_sameAccount(generation, owner)) return;
    await prefs.removeIfExists(_legacyLikedHashesKey);
    if (generation != null && !_sameAccount(generation, owner)) return;
    await prefs.removeIfExists(_legacyLikedFileIdsKey);
  }

  void _readFileIdMap(String rawIds) {
    try {
      final map = jsonDecode(rawIds);
      if (map is Map) {
        map.forEach((key, value) {
          if (key is! String || key.isEmpty) return;
          if (value is int && value != 0) {
            _hashToFileId[key] = value;
          } else if (value is String) {
            final parsed = int.tryParse(value);
            if (parsed != null && parsed != 0) _hashToFileId[key] = parsed;
          }
        });
      }
    } catch (_) {}
  }

  Future<List<PlaylistSummary>> _loadUserPlaylistsWithCache([
    String? uid,
  ]) async {
    final owner = uid ?? session?.userId;
    final fetched = await _api.userPlaylists(pageSize: 100);

    if (owner == null || owner.isEmpty) {
      return fetched;
    }
    final prefs = await SharedPreferences.getInstance();

    if (fetched.isNotEmpty) {
      await prefs.setIntIfChanged(_playlistEmptyCountKeyFor(owner), 0);
      await _saveCachedPlaylists(fetched, owner);
      return fetched;
    }

    final emptyCount =
        (prefs.getInt(_playlistEmptyCountKeyFor(owner)) ?? 0) + 1;
    await prefs.setIntIfChanged(_playlistEmptyCountKeyFor(owner), emptyCount);

    final cached = await _loadCachedPlaylists(owner);
    if (cached.isNotEmpty && emptyCount < 2) {
      return cached;
    }

    await prefs.removeIfExists(_playlistCacheKeyFor(owner));
    await _cacheService.remove(_playlistCacheKeyV2For(owner));
    return const [];
  }

  Future<List<PlaylistSummary>> _loadCachedPlaylists([String? uid]) async {
    final owner = uid ?? session?.userId;
    if (owner == null || owner.isEmpty) {
      return const [];
    }

    final cached = await _cacheService.read<List<PlaylistSummary>>(
      _playlistCacheKeyV2For(owner),
      decode: (json) => (json['playlists'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PlaylistSummary.fromCache)
          .where((playlist) => playlist.id.isNotEmpty)
          .toList(),
      ttl: AppConfig.userProfileTtl,
    );
    if (cached != null) {
      return cached.data;
    }

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playlistCacheKeyFor(owner));
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    try {
      final json = jsonDecode(raw);
      if (json is! List) {
        return const [];
      }
      return json
          .whereType<Map>()
          .map((item) => PlaylistSummary.fromCache(asMap(item)))
          .where((playlist) => playlist.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveCachedPlaylists(
    List<PlaylistSummary> playlists, [
    String? uid,
  ]) async {
    final owner = uid ?? session?.userId;
    if (owner == null || owner.isEmpty) {
      return;
    }

    await _cacheService.write(_playlistCacheKeyV2For(uid), {
      'playlists': playlists.map((p) => p.toCache()).toList(),
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringIfChanged(
      _playlistCacheKeyFor(uid),
      jsonEncode(playlists.map((playlist) => playlist.toCache()).toList()),
    );
  }

  static String _uidSuffix(String? userId) =>
      (userId == null || userId.isEmpty) ? 'default' : userId;

  String? _keyUid(String? userId) => userId ?? session?.userId;

  String _playlistCacheKeyFor(String? userId) =>
      '${_playlistCachePrefix}_${_uidSuffix(_keyUid(userId))}';

  String _playlistEmptyCountKeyFor(String? userId) =>
      '${_playlistEmptyCountPrefix}_${_uidSuffix(_keyUid(userId))}';

  String _likedHashesKeyFor(String? userId) =>
      '${_likedHashesPrefix}_${_uidSuffix(_keyUid(userId))}';

  String _likedFileIdsKeyFor(String? userId) =>
      '${_likedFileIdsPrefix}_${_uidSuffix(_keyUid(userId))}';

  String get _playlistCacheKey => _playlistCacheKeyFor(session?.userId);

  String get _playlistEmptyCountKey =>
      _playlistEmptyCountKeyFor(session?.userId);

  String get _likedHashesKey => _likedHashesKeyFor(session?.userId);

  String get _likedFileIdsKey => _likedFileIdsKeyFor(session?.userId);

  String _userCacheKeyFor(String? userId) =>
      'cache_user_${_uidSuffix(_keyUid(userId))}';

  String _playlistCacheKeyV2For(String? userId) =>
      'cache_user_playlists_${_uidSuffix(_keyUid(userId))}';

  Future<void> _loadSavedAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    _savedAccountsLoaded = true;
    final raw = prefs.getString(_savedAccountsKey);
    if (raw == null || raw.isEmpty) {
      savedAccounts = const [];
      return;
    }

    Future<void> quarantine(Object error) async {
      savedAccounts = const [];
      debugPrint('[KGGM][auth] 保存账号列表损坏，已按空处理并备份: $error');
      try {
        await prefs.setString('${_savedAccountsKey}_corrupt', raw);
      } catch (_) {}
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        await quarantine(FormatException('顶层不是数组：${decoded.runtimeType}'));
        return;
      }
      final byUid = <String, SavedAccount>{};
      for (final item in decoded.whereType<Map>()) {
        final account = SavedAccount.fromJson(asMap(item));
        if (!account.isValid) continue;
        final existing = byUid[account.userId];
        if (existing == null || account.lastUsedAt >= existing.lastUsedAt) {
          byUid[account.userId] = account;
        }
      }
      savedAccounts = byUid.values.toList()
        ..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    } catch (error) {
      await quarantine(error);
    }
  }

  Future<void> _persistSavedAccounts({
    int? generation,
    String? expectedUid,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (generation != null && !_sameAccount(generation, expectedUid ?? '')) {
      return;
    }
    await prefs.setStringIfChanged(
      _savedAccountsKey,
      jsonEncode(savedAccounts.map((account) => account.toJson()).toList()),
    );
  }

  Future<void> _upsertSavedAccount(
    LoginSession session, {
    UserProfile? profile,
    int? generation,
    String? expectedUid,
  }) async {
    final uid = session.userId?.trim() ?? '';
    if (uid.isEmpty) return;
    bool stillCurrent() =>
        generation == null || _sameAccount(generation, expectedUid ?? uid);

    if (!_savedAccountsLoaded) {
      await _loadSavedAccounts();
      if (!stillCurrent()) return;
    }
    if (!stillCurrent()) return;
    var newest = 0;
    for (final account in savedAccounts) {
      if (account.lastUsedAt > newest) newest = account.lastUsedAt;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final lastUsedAt = now > newest ? now : newest + 1;
    final old = savedAccountFor(uid);
    final nickname = (profile?.nickname ?? session.nickname)?.trim();
    final avatarUrl = profile?.avatarUrl ?? session.avatarUrl;
    final merged = SavedAccount(
      userId: uid,
      nickname: (nickname != null && nickname.isNotEmpty)
          ? nickname
          : old?.nickname,
      avatarUrl: (avatarUrl != null && avatarUrl.isNotEmpty)
          ? avatarUrl
          : old?.avatarUrl,
      token: session.token ?? old?.token,
      t1: session.t1 ?? old?.t1,
      sessionId: session.sessionId ?? old?.sessionId,
      lastUsedAt: lastUsedAt,
    );
    savedAccounts = [merged, ...savedAccounts.where((a) => a.userId != uid)]
      ..sort((a, b) => b.lastUsedAt.compareTo(a.lastUsedAt));
    if (!stillCurrent()) return;
    await _persistSavedAccounts(
      generation: generation,
      expectedUid: expectedUid ?? uid,
    );
  }

  Future<void> _retireLegacyLikedKeys() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.removeIfExists(_legacyLikedHashesKey);
    await prefs.removeIfExists(_legacyLikedFileIdsKey);
  }

  Future<void> _clearUserData(String? userId) async {
    if (userId == null || userId.trim().isEmpty) {
      return;
    }
    final suffix = _uidSuffix(userId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.removeIfExists('${_playlistCachePrefix}_$suffix');
    await prefs.removeIfExists('${_playlistEmptyCountPrefix}_$suffix');
    await prefs.removeIfExists('${_likedHashesPrefix}_$suffix');
    await prefs.removeIfExists('${_likedFileIdsPrefix}_$suffix');
    await _cacheService.remove('cache_user_$suffix');
    await _cacheService.remove('cache_user_playlists_$suffix');
  }

  Future<void> _dropHomeCache() async {
    try {
      await _cacheService.remove(CacheService.homeCacheKey);
    } catch (error) {
      debugPrint('[KGGM][auth] 清理首页缓存失败: $error');
    }
  }

  Future<void> _clearPendingRemoval() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.removeIfExists(_pendingRemovalKey);
    } catch (error) {
      debugPrint('[KGGM][auth] 清理移除标记失败: $error');
    }
  }

  Future<void> _clearSession() async {
    final prefs = await SharedPreferences.getInstance();

    final uid = session?.userId;

    _vipBackgroundTask.schedule(null);
    _vipBackgroundTask.invalidateInflightClaim();
    final playlistCacheKey = _playlistCacheKey;
    final playlistEmptyCountKey = _playlistEmptyCountKey;
    final likedHashesKey = _likedHashesKey;
    final likedFileIdsKey = _likedFileIdsKey;

    _accountGeneration++;
    session = null;
    profile = null;
    vipInfo = null;
    playlists = const [];
    _likedHashes.clear();
    _hashToFileId.clear();
    _api.setSession(null);
    await prefs.removeIfExists(_tokenKey);
    await prefs.removeIfExists(_t1Key);
    await prefs.removeIfExists(_sessionIdKey);
    await prefs.removeIfExists(_userIdKey);
    await prefs.removeIfExists(playlistCacheKey);
    await prefs.removeIfExists(playlistEmptyCountKey);
    await prefs.removeIfExists(likedHashesKey);
    await prefs.removeIfExists(likedFileIdsKey);

    await prefs.removeIfExists(_legacyLikedHashesKey);
    await prefs.removeIfExists(_legacyLikedFileIdsKey);

    await _clearUserData(uid);

    await _dropHomeCache();
    notifyListeners();
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool silent = false,
  }) async {
    if (!silent) {
      isLoading = true;
      errorMessage = null;
      notifyListeners();
    }

    try {
      await action();

      if (!silent) errorMessage = null;
    } catch (error) {
      if (!silent) {
        errorMessage = _errorText(error);
      } else {
        debugPrint('[KGGM][auth] 静默操作失败（不写入 UI 错误）: $error');
      }
    } finally {
      if (!silent) isLoading = false;
      notifyListeners();
    }
  }

  String _errorText(Object error) {
    if (error is ApiException) {
      return error.message;
    }
    return error.toString();
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _networkRestoredSub?.cancel();

    _vipBackgroundTask.onClaimSuccess = null;
    super.dispose();
  }
}
