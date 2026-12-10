//lib\data\services\sync_service.dart
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

typedef PayloadMap = Map<String, dynamic>;

class SyncResult {
  final bool ok;
  final int? usuarioId;
  final int actividadesProcesadas;
  final String mensaje;

  const SyncResult({
    required this.ok,
    this.usuarioId,
    required this.actividadesProcesadas,
    required this.mensaje,
  });
}

class SyncService {
  SyncService({
    http.Client? client,
    this.baseUrl = 'https://nuestralenguacholdetabasco.com/api',
    this.timeout = const Duration(seconds: 12),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  Future<SyncResult> syncProgress({
    required PayloadMap usuarioPayload,
    required List<PayloadMap> actividadesPayload,
  }) async {
    final uri = Uri.parse('$baseUrl/sync.php');

    final response = await _client
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/json; charset=utf-8',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'usuario': usuarioPayload,
            'actividades': actividadesPayload,
          }),
        )
        .timeout(timeout);

    final decoded = jsonDecode(response.body);
    if (decoded is! PayloadMap) {
      throw FormatException(
        'Respuesta no JSON del servidor (HTTP ${response.statusCode}).',
      );
    }

    final ok = decoded['ok'] == true &&
        response.statusCode >= 200 &&
        response.statusCode < 300;

    return SyncResult(
      ok: ok,
      usuarioId: decoded['usuario_id'] as int?,
      actividadesProcesadas:
          (decoded['actividades_procesadas'] as num?)?.toInt() ?? 0,
      mensaje: (decoded['mensaje'] ?? decoded['error'] ?? 'Sin mensaje')
          .toString(),
    );
  }
}
