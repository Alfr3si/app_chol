// lib/data/services/google_auth_service.dart
import 'dart:async';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_sign_in/google_sign_in.dart';

bool esCorreoGmailValido(String? email) {
  final limpio = (email ?? '').trim().toLowerCase();
  if (limpio.isEmpty || limpio.contains(' ')) return false;
  final partes = limpio.split('@');
  if (partes.length != 2 || partes[0].isEmpty) return false;
  return partes[1] == 'gmail.com';
}

class GoogleAuthSession {
  final String googleId;
  final String email;
  final String displayName;
  final String? photoUrl;
  final String? idToken;
  final String? accessToken;
  final DateTime obtainedAt;

  GoogleAuthSession({
    required this.googleId,
    required this.email,
    required this.displayName,
    this.photoUrl,
    this.idToken,
    this.accessToken,
    DateTime? obtainedAt,
  }) : obtainedAt = obtainedAt ?? DateTime.now().toUtc();

  bool get isGmail => esCorreoGmailValido(email);

  bool get hasValidToken =>
      (idToken != null && idToken!.trim().isNotEmpty) ||
      (accessToken != null && accessToken!.trim().isNotEmpty);

  bool get isFresh =>
      DateTime.now().toUtc().difference(obtainedAt) <
      const Duration(minutes: 50);
}

class GoogleAuthException implements Exception {
  final String message;
  final bool isCanceled;

  const GoogleAuthException(
    this.message, {
    this.isCanceled = false,
  });

  @override
  String toString() => message;
}

class GoogleAuthService {
  GoogleAuthService({
    this.serverClientIdOverride,
  });

  static const String _envDefineClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  final String? serverClientIdOverride;
  Future<void>? _initFuture;
  bool _initialized = false;
  GoogleAuthSession? _cachedSession;

  String _resolveServerClientId() {
    final override = serverClientIdOverride?.trim() ?? '';
    if (override.isNotEmpty) return override;

    String dotEnvVal = '';
    try {
      dotEnvVal = (dotenv.maybeGet('GOOGLE_SERVER_CLIENT_ID') ?? '').trim();
    } catch (_) {
      dotEnvVal = '';
    }
    if (dotEnvVal.isNotEmpty && !dotEnvVal.startsWith('REEMPLAZAR_')) {
      return dotEnvVal;
    }

    final defineVal = _envDefineClientId.trim();
    if (defineVal.isNotEmpty && !defineVal.startsWith('REEMPLAZAR_')) {
      return defineVal;
    }

    return '';
  }

  Future<void> _ensureInitialized() async {
    if (_initialized) return;

    final serverClientId = _resolveServerClientId();
    if (serverClientId.isEmpty) {
      throw const GoogleAuthException(
        'Falta configurar GOOGLE_SERVER_CLIENT_ID en el archivo .env con el Web Client ID de Google Cloud Console.',
      );
    }

    _initFuture ??= GoogleSignIn.instance.initialize(
      serverClientId: serverClientId,
    );

    await _initFuture;
    _initialized = true;
  }

  Future<GoogleAuthSession> _buildSessionFromAccount(
    GoogleSignInAccount account, {
    required bool allowScopePrompt,
  }) async {
    final email = account.email.trim().toLowerCase();
    if (!esCorreoGmailValido(email)) {
      await _safeSignOutPlatform();
      throw const GoogleAuthException(
        'Solo se permiten cuentas reales de Google (@gmail.com).',
      );
    }

    String? idToken = account.authentication.idToken?.trim();
    String? accessToken;

    if (idToken == null || idToken.isEmpty) {
      try {
        final authz = await account.authorizationClient.authorizationForScopes(
              const ['email', 'profile'],
            ) ??
            (allowScopePrompt
                ? await account.authorizationClient.authorizeScopes(
                    const ['email', 'profile'],
                  )
                : null);
        accessToken = authz?.accessToken.trim();
      } catch (_) {
        accessToken = null;
      }
    }

    if ((idToken == null || idToken.isEmpty) &&
        (accessToken == null || accessToken.isEmpty)) {
      await _safeSignOutPlatform();
      throw const GoogleAuthException(
        'No se pudo obtener el idToken de Google. Verifica GOOGLE_SERVER_CLIENT_ID (Web Client ID) y la huella SHA-1 en Google Cloud Console.',
      );
    }

    final session = GoogleAuthSession(
      googleId: account.id.trim(),
      email: email,
      displayName: (account.displayName ?? '').trim(),
      photoUrl: account.photoUrl?.trim(),
      idToken: idToken,
      accessToken: accessToken,
    );
    _cachedSession = session;
    return session;
  }

  Future<void> _safeSignOutPlatform() async {
    _cachedSession = null;
    if (_initialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
  }

  /// Inicia sesion interactiva con Google y valida cuenta real @gmail.com + token.
  Future<GoogleAuthSession> signInInteractive() async {
    await _ensureInitialized();

    final signIn = GoogleSignIn.instance;
    if (!signIn.supportsAuthenticate()) {
      throw const GoogleAuthException(
        'Este dispositivo no soporta el inicio de sesión interactivo con Google.',
      );
    }

    // Cerrar sesion previa en el SDK antes de pedir otra cuenta (recomendado en google_sign_in 7.x).
    try {
      await signIn.signOut();
    } catch (_) {}
    _cachedSession = null;

    try {
      final account = await signIn.authenticate(
        scopeHint: const ['email', 'profile'],
      );
      return await _buildSessionFromAccount(account, allowScopePrompt: true);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const GoogleAuthException(
          'Inicio de sesión con Google cancelado.',
          isCanceled: true,
        );
      }
      throw GoogleAuthException(
        'No se pudo autenticar con Google (${e.description ?? e.code.name}).',
      );
    }
  }

  /// Obtiene la sesion activa en memoria o intenta restaurarla silenciosamente para sync continua.
  Future<GoogleAuthSession?> getActiveSession({String? expectedEmail}) async {
    final cached = _cachedSession;
    if (cached != null && cached.isFresh && cached.hasValidToken) {
      if (expectedEmail == null ||
          cached.email.toLowerCase() == expectedEmail.trim().toLowerCase()) {
        return cached;
      }
    }

    try {
      await _ensureInitialized();
      final attempt = GoogleSignIn.instance.attemptLightweightAuthentication();
      if (attempt == null) return null;

      final account = await attempt;
      if (account == null) return null;

      if (expectedEmail != null &&
          account.email.trim().toLowerCase() !=
              expectedEmail.trim().toLowerCase()) {
        return null;
      }

      return await _buildSessionFromAccount(account, allowScopePrompt: false);
    } catch (_) {
      return null;
    }
  }

  Future<void> signOut() async {
    await _safeSignOutPlatform();
  }
}
