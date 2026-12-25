import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef SourceScriptFetcher = Future<String> Function(Uri uri);

class SourceScriptFailure {
  const SourceScriptFailure(this.uri, this.reason);

  final Uri uri;
  final String reason;
}

class SourceScriptDownloadException implements Exception {
  const SourceScriptDownloadException(this.failures);

  final List<SourceScriptFailure> failures;

  @override
  String toString() {
    final details = failures
        .map((failure) => '${failure.uri.host}：${failure.reason}')
        .join('；');
    return '脚本下载失败（$details）';
  }
}

const String _rawGithubHost = 'raw.githubusercontent.com';
const String _legacyGitMirrorHost = 'raw.gitmirror.com';

List<Uri> buildSourceScriptMirrors(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw const FormatException('URL 格式不正确');
  }
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    throw const FormatException('仅支持 HTTP/HTTPS 链接');
  }

  final normalized = uri.host.toLowerCase() == _legacyGitMirrorHost
      ? uri.replace(scheme: 'https', host: _rawGithubHost)
      : uri;
  final mirrors = <Uri>[normalized];

  if (normalized.host.toLowerCase() == _rawGithubHost) {
    final parts = normalized.pathSegments
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length >= 4) {
      final jsDelivr = Uri.https(
        'cdn.jsdelivr.net',
        '/gh/${parts[0]}/${parts[1]}@${parts[2]}/${parts.sublist(3).join('/')}',
      );
      if (!mirrors.contains(jsDelivr)) mirrors.add(jsDelivr);
    }
  }

  return mirrors;
}

Future<String> downloadSourceScript(
  String input, {
  SourceScriptFetcher? fetch,
}) async {
  final mirrors = buildSourceScriptMirrors(input);
  final fetcher = fetch ?? _fetchScript;
  final failures = <SourceScriptFailure>[];

  for (final uri in mirrors) {
    try {
      return await fetcher(uri);
    } catch (error) {
      failures.add(
        SourceScriptFailure(uri, describeSourceDownloadError(error)),
      );
    }
  }

  throw SourceScriptDownloadException(failures);
}

String describeSourceDownloadError(Object error) {
  if (error is HttpException) return error.message;
  if (error is SocketException) {
    return '网络连接失败（${error.message}）';
  }
  if (error is TimeoutException) return '请求超时';
  if (error is FormatException) return error.message;
  final text = error.toString().replaceFirst('Exception: ', '').trim();
  return text.length <= 80 ? text : '${text.substring(0, 80)}…';
}

Future<String> _fetchScript(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(uri);
    request.headers.set(
      'User-Agent',
      'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36',
    );
    final response = await request.close();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final bytes = await response.fold<List<int>>(
      <int>[],
      (buffer, chunk) => buffer..addAll(chunk),
    );
    return utf8.decode(bytes);
  } finally {
    client.close(force: true);
  }
}
