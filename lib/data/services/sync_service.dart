// lib/data/services/sync_service.dart
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

typedef PayloadMap = Map<String, dynamic>;

class AuthCheckResult {
  final bool ok;
  final bool existe;
  final int statusCode;
  final PayloadMap? usuario;
  final List<PayloadMap> actividades;
  final String mensaje;

  const AuthCheckResult({
    required this.ok,
    required this.existe,
    required this.statusCode,
    this.usuario,
    this.actividades = const [],
    required this.mensaje,
  });
}

class SyncResult {
  final bool ok;
  final int? usuarioId;
  final bool esNuevo;
  final int actividadesProcesadas;
  final String mensaje;

  const SyncResult({
    required this.ok,
    this.usuarioId,
    this.esNuevo = false,
    required this.actividadesProcesadas,
    required this.mensaje,
  });
}

class SyncService {
  SyncService({
    http.Client? client,
    this.baseUrl = 'https://nuestralenguacholdetabasco.com/api',
    this.timeout = const Duration(seconds: 15),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  Map<String, String> _buildHeaders(String? idToken) {
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
    };
    final token = idToken?.trim() ?? '';
    if (token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  PayloadMap _decodeResponse(http.Response response) {
    final body = response.body.trim();
    if (body.isEmpty) {
      throw FormatException(
        'Respuesta vacía del servidor (HTTP ${response.statusCode}).',
      );
    }
    final decoded = jsonDecode(body);
    if (decoded is! PayloadMap) {
      throw FormatException(
        'Respuesta no JSON del servidor (HTTP ${response.statusCode}).',
      );
    }
    return decoded;
  }

  /// Paso A / B: Consulta si la cuenta de Google ya existe en HostGator y descarga su progreso si existe.
  Future<AuthCheckResult> checkAccount({
    String? idToken,
    String? accessToken,
  }) async {
    final uri = Uri.parse('$baseUrl/auth_check.php');

    final response = await _client
        .post(
          uri,
          headers: _buildHeaders(idToken),
          body: jsonEncode({
            if (idToken != null && idToken.trim().isNotEmpty)
              'id_token': idToken.trim(),
            if (accessToken != null && accessToken.trim().isNotEmpty)
              'access_token': accessToken.trim(),
          }),
        )
        .timeout(timeout);

    final decoded = _decodeResponse(response);
    final httpOk = response.statusCode >= 200 && response.statusCode < 300;
    final ok = decoded['ok'] == true && httpOk;

    final rawUsuario = decoded['usuario'];
    final usuario = rawUsuario is PayloadMap ? rawUsuario : null;

    final rawActividades = decoded['actividades'];
    final actividades = <PayloadMap>[];
    if (rawActividades is List) {
      for (final item in rawActividades) {
        if (item is PayloadMap) {
          actividades.add(item);
        } else if (item is Map) {
          actividades.add(Map<String, dynamic>.from(item));
        }
      }
    }

    return AuthCheckResult(
      ok: ok,
      existe: decoded['existe'] == true,
      statusCode: response.statusCode,
      usuario: usuario,
      actividades: actividades,
      mensaje: (decoded['mensaje'] ?? decoded['error'] ?? 'Sin mensaje')
          .toString(),
    );
  }

  /// Paso C / D: Crea o actualiza usuario y respalda actividades en HostGator.
  Future<SyncResult> syncProgress({
    String? idToken,
    String? accessToken,
    required PayloadMap usuarioPayload,
    required List<PayloadMap> actividadesPayload,
    bool esRegistroInicial = false,
  }) async {
    final uri = Uri.parse('$baseUrl/sync.php');

    final response = await _client
        .post(
          uri,
          headers: _buildHeaders(idToken),
          body: jsonEncode({
            if (idToken != null && idToken.trim().isNotEmpty)
              'id_token': idToken.trim(),
            if (accessToken != null && accessToken.trim().isNotEmpty)
              'access_token': accessToken.trim(),
            'es_registro_inicial': esRegistroInicial,
            'usuario': usuarioPayload,
            'actividades': actividadesPayload,
          }),
        )
        .timeout(timeout);

    final decoded = _decodeResponse(response);
    final ok = decoded['ok'] == true &&
        response.statusCode >= 200 &&
        response.statusCode < 300;

    return SyncResult(
      ok: ok,
      usuarioId: (decoded['usuario_id'] as num?)?.toInt(),
      esNuevo: decoded['es_nuevo'] == true,
      actividadesProcesadas:
          (decoded['actividades_procesadas'] as num?)?.toInt() ?? 0,
      mensaje: (decoded['mensaje'] ?? decoded['error'] ?? 'Sin mensaje')
          .toString(),
    );
  }
}
