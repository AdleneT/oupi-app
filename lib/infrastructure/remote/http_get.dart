import 'dart:convert';
import 'dart:io';

/// Réponse HTTP réduite à ce dont l'appli a besoin. En-têtes en minuscules.
class HttpReply {
  const HttpReply(this.status, this.body, [this.headers = const {}]);
  final int status;
  final String body;
  final Map<String, String> headers;
}

/// Une requête GET. Injectée pour que les tests n'aient pas besoin du réseau.
typedef HttpGet = Future<HttpReply> Function(Uri uri, Map<String, String> headers);

/// Implémentation réelle avec `dart:io`, sans dépendance supplémentaire.
///
/// Les réponses de plus de [maxBytes] sont refusées : un catalogue ne pèse que quelques Ko.
HttpGet ioHttpGet({HttpClient? client, Duration timeout = const Duration(seconds: 8), int maxBytes = 2 << 20}) {
  final http = client ?? (HttpClient()..connectionTimeout = timeout);
  return (uri, headers) async {
    final request = await http.getUrl(uri).timeout(timeout);
    headers.forEach(request.headers.set);
    final response = await request.close().timeout(timeout);
    final bytes = <int>[];
    await for (final chunk in response.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes) throw const HttpException('Réponse trop volumineuse');
    }
    final replyHeaders = <String, String>{};
    response.headers.forEach((name, values) => replyHeaders[name.toLowerCase()] = values.join(','));
    return HttpReply(response.statusCode, utf8.decode(bytes), replyHeaders);
  };
}

/// Une requête POST avec un corps JSON.
typedef HttpPost = Future<HttpReply> Function(Uri uri, Map<String, String> headers, String body);

HttpPost ioHttpPost({HttpClient? client, Duration timeout = const Duration(seconds: 15), int maxBytes = 1 << 20}) {
  final http = client ?? (HttpClient()..connectionTimeout = timeout);
  return (uri, headers, body) async {
    final request = await http.postUrl(uri).timeout(timeout);
    headers.forEach(request.headers.set);
    request.add(utf8.encode(body));
    final response = await request.close().timeout(timeout);
    final bytes = <int>[];
    await for (final chunk in response.timeout(timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes) throw const HttpException('Réponse trop volumineuse');
    }
    return HttpReply(response.statusCode, utf8.decode(bytes));
  };
}
