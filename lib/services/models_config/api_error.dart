import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Why a model call failed, in categories a learner can act on.
enum ApiErrorKind { auth, modelOrPath, rejected, rateLimit, server, network, timeout, unknown }

class ModelApiException implements Exception {
  ModelApiException(this.kind, this.message, {this.status, this.serverMessage});
  final ApiErrorKind kind;
  final String message; // Chinese, user-ready
  final int? status;
  final String? serverMessage;

  @override
  String toString() => message;
}

/// Pulls `error.message` / `message` / `detail` out of a JSON error body.
String? serverMessageOf(String body) {
  final t = body.trim();
  if (t.isEmpty) return null;
  try {
    final d = jsonDecode(t);
    if (d is Map) {
      final e = d['error'];
      if (e is Map && e['message'] != null) return '${e['message']}';
      if (e is String) return e;
      if (d['message'] != null) return '${d['message']}';
      final detail = d['detail'];
      if (detail is Map && detail['error'] is Map) return '${detail['error']['message']}';
      if (detail != null) return '$detail';
    }
  } catch (_) {}
  return t.length > 200 ? '${t.substring(0, 200)}…' : t;
}

String _strip(String s) {
  // Drop gateway request ids such as "(request id: 2026…)"; keep the reason.
  return s.replaceAll(RegExp(r'\s*\(request id:[^)]*\)'), '').trim();
}

/// Maps an HTTP status + body to a clear Chinese error.
ModelApiException httpFailure(int status, String body, {required String what}) {
  final server = serverMessageOf(body);
  final detail = server == null || server.isEmpty ? '' : '\n服务端说明：${_strip(server)}';
  final lower = body.toLowerCase();
  if (lower.contains('model_not_found') || lower.contains('model not found') ||
      lower.contains('does not exist') && lower.contains('model')) {
    return ModelApiException(
      ApiErrorKind.modelOrPath,
      '$what失败（$status）：这个模型在该服务商不可用，或你的密钥没有开通它。$detail',
      status: status,
      serverMessage: server,
    );
  }
  switch (status) {
    case 401:
      return ModelApiException(ApiErrorKind.auth, '$what失败（401）：密钥不对或已失效。$detail',
          status: status, serverMessage: server);
    case 403:
      return ModelApiException(ApiErrorKind.auth, '$what失败（403）：密钥没有权限调用这个模型或接口。$detail',
          status: status, serverMessage: server);
    case 404:
      return ModelApiException(ApiErrorKind.modelOrPath, '$what失败（404）：模型名或接口地址不对。检查地址是否需要以 /v1 结尾。$detail',
          status: status, serverMessage: server);
    case 400:
    case 415:
    case 422:
      return ModelApiException(ApiErrorKind.rejected, '$what失败（$status）：服务商拒绝了这次请求，通常是这个模型不支持该接口。$detail',
          status: status, serverMessage: server);
    case 429:
      return ModelApiException(ApiErrorKind.rateLimit, '$what失败（429）：请求太频繁或额度用完，请稍后再试。$detail',
          status: status, serverMessage: server);
  }
  if (status >= 500) {
    return ModelApiException(ApiErrorKind.server, '$what失败（$status）：服务商暂时出错，请稍后再试。$detail',
        status: status, serverMessage: server);
  }
  return ModelApiException(ApiErrorKind.unknown, '$what失败（$status）。$detail',
      status: status, serverMessage: server);
}

/// Maps transport errors (no HTTP status) to a clear Chinese error.
ModelApiException transportFailure(Object e, {required String what}) {
  if (e is ModelApiException) return e;
  if (e is TimeoutException) {
    return ModelApiException(ApiErrorKind.timeout, '$what超时：服务商太久没有回应。检查网络，或换一个更快的模型。');
  }
  if (e is SocketException || e is HandshakeException || e is HttpException) {
    return ModelApiException(ApiErrorKind.network, '$what失败：连不上接口地址。检查地址拼写、网络或代理。');
  }
  if (e is FormatException) {
    return ModelApiException(ApiErrorKind.modelOrPath, '$what失败：返回的不是预期的 JSON。接口地址可能指向了网页，检查是否少了 /v1。');
  }
  final s = e.toString();
  if (s.contains('Failed host lookup') || s.contains('Connection refused') || s.contains('ClientException')) {
    return ModelApiException(ApiErrorKind.network, '$what失败：连不上接口地址。检查地址拼写、网络或代理。');
  }
  return ModelApiException(ApiErrorKind.unknown, '$what失败：$s');
}
