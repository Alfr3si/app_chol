// lib/data/services/sync_coordinator.dart
import 'package:flutter/foundation.dart';

import '../local/app_database.dart';
import 'google_auth_service.dart';
import 'sync_service.dart';

class LinkAndSyncResult {
  final bool ok;
  final bool fueRestaurado;
  final bool cancelado;
  final String? email;
  final int actividadesProcesadas;
  final String mensaje;

  const LinkAndSyncResult({
    required this.ok,
    this.fueRestaurado = false,
    this.cancelado = false,
    this.email,
    this.actividadesProcesadas = 0,
    required this.mensaje,
  });
}

class SyncCoordinator {
  SyncCoordinator({
    required this.db,
    required this.syncService,
    GoogleAuthService? googleAuthService,
  }) : googleAuthService = googleAuthService ?? GoogleAuthService();

  final AppDatabase db;
  final SyncService syncService;
  final GoogleAuthService googleAuthService;

  Future<bool>? _syncEnCurso;

  static String _formatUtcMysqlDate(DateTime dt) {
    final utc = dt.toUtc();
    final year = utc.year.toString().padLeft(4, '0');
    final month = utc.month.toString().padLeft(2, '0');
    final day = utc.day.toString().padLeft(2, '0');
    final hour = utc.hour.toString().padLeft(2, '0');
    final minute = utc.minute.toString().padLeft(2, '0');
    final second = utc.second.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute:$second';
  }

  static DateTime _parseRemoteDate(dynamic raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      final normalized = raw.trim().replaceFirst(' ', 'T');
      final withUtc = normalized.endsWith('Z') ? normalized : '${normalized}Z';
      final parsed = DateTime.tryParse(withUtc) ?? DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed.toUtc();
    }
    return DateTime.now().toUtc();
  }

  static List<PayloadMap> _mapActividadesToPayload(
    List<ProgresoActividade> lista,
  ) {
    return lista
        .map(
          (act) => <String, dynamic>{
            'modulo_id': act.moduloId,
            'actividad_numero': act.actividadNumero,
            'actividad_clave': act.actividadClave,
            'completada': act.completada,
            'intentos': act.intentos,
            'fecha_completado': _formatUtcMysqlDate(act.fechaCompletado),
            'actualizado_en': _formatUtcMysqlDate(act.actualizadoEn),
          },
        )
        .toList();
  }

  /// Flujo completo al iniciar sesion con Google:
  /// Paso A: Verifica cuenta existente en HostGator.
  /// Paso B: Si existe, descarga y sobrescribe el progreso local.
  /// Paso C: Si no existe, registra el perfil y sube el progreso local actual.
  Future<LinkAndSyncResult> vincularYSincronizarConGoogle() async {
    try {
      final session = await googleAuthService.signInInteractive();
      if (!session.isGmail || !session.hasValidToken) {
        return const LinkAndSyncResult(
          ok: false,
          mensaje: 'Solo se permiten cuentas reales de Google (@gmail.com).',
        );
      }

      // Paso A: Verificacion de cuenta existente en HostGator
      final check = await syncService.checkAccount(
        idToken: session.idToken,
        accessToken: session.accessToken,
      );

      if (!check.ok) {
        await googleAuthService.signOut();
        return LinkAndSyncResult(
          ok: false,
          mensaje: check.mensaje,
        );
      }

      final perfilLocal = await db.obtenerOCrearPerfilInvitado();

      // Paso B: Cuenta existente -> Restaurar progreso desde MySQL hacia Drift
      if (check.existe && check.usuario != null) {
        final remoteUser = check.usuario!;
        final actividadesRemotas = check.actividades.map((raw) {
          final moduloId = (raw['modulo_id'] as num?)?.toInt() ?? 1;
          final actNum = (raw['actividad_numero'] as num?)?.toInt() ?? 1;
          final clave = (raw['actividad_clave'] ?? 'mod${moduloId}_act$actNum')
              .toString();
          final completada =
              raw['completada'] == true || raw['completada'] == 1;
          final intentos = (raw['intentos'] as num?)?.toInt() ?? 1;

          return RemoteActivityRecord(
            moduloId: moduloId,
            actividadNumero: actNum,
            actividadClave: clave,
            completada: completada,
            intentos: intentos,
            fechaCompletado: _parseRemoteDate(raw['fecha_completado']),
            actualizadoEn: _parseRemoteDate(raw['actualizado_en']),
          );
        }).toList();

        final nombreRemoto = (remoteUser['nombre'] ?? '').toString().trim();
        final rangoRemoto = (remoteUser['rango_edad'] ?? '').toString().trim();
        final avatarRemoto =
            (remoteUser['avatar_path'] ?? '').toString().trim();

        await db.restaurarPerfilYProgresoRemoto(
          localUuid: perfilLocal.localUuid,
          remoteUserId: (remoteUser['google_sub'] ?? session.googleId)
              .toString()
              .trim(),
          email: (remoteUser['email'] ?? session.email).toString().trim(),
          nombre: nombreRemoto.isNotEmpty
              ? nombreRemoto
              : (session.displayName.isNotEmpty
                  ? session.displayName
                  : perfilLocal.nombre),
          rangoEdad:
              rangoRemoto.isNotEmpty ? rangoRemoto : perfilLocal.rangoEdad,
          avatarPath: avatarRemoto.isNotEmpty
              ? avatarRemoto
              : ((session.photoUrl ?? '').isNotEmpty
                  ? session.photoUrl!
                  : perfilLocal.avatarPath),
          actividades: actividadesRemotas,
        );

        return LinkAndSyncResult(
          ok: true,
          fueRestaurado: true,
          email: session.email,
          actividadesProcesadas: actividadesRemotas.length,
          mensaje:
              '¡Bienvenido de nuevo! Se restauraron ${actividadesRemotas.length} actividades desde la nube.',
        );
      }

      // Paso C: Cuenta nueva -> Registrar en MySQL y respaldar todo el progreso local actual
      final nombreInicial = (perfilLocal.nombre.trim().isEmpty ||
              perfilLocal.nombre.trim().toLowerCase() == 'invitado')
          ? (session.displayName.isNotEmpty ? session.displayName : 'Invitado')
          : perfilLocal.nombre.trim();

      final avatarInicial = (perfilLocal.avatarPath.trim() ==
                  'assets/image/learning/grupo.webp' &&
              (session.photoUrl ?? '').isNotEmpty)
          ? session.photoUrl!
          : perfilLocal.avatarPath.trim();

      final todasLocales =
          await db.obtenerTodasActividades(perfilLocal.localUuid);

      final usuarioPayload = <String, dynamic>{
        'nombre': nombreInicial,
        'rango_edad': perfilLocal.rangoEdad.trim().isNotEmpty
            ? perfilLocal.rangoEdad.trim()
            : '8-10 años',
        'avatar_path': avatarInicial,
      };

      final syncResult = await syncService.syncProgress(
        idToken: session.idToken,
        accessToken: session.accessToken,
        usuarioPayload: usuarioPayload,
        actividadesPayload: _mapActividadesToPayload(todasLocales),
        esRegistroInicial: true,
      );

      if (!syncResult.ok) {
        return LinkAndSyncResult(
          ok: false,
          mensaje: syncResult.mensaje,
        );
      }

      await db.vincularCorreoPerfil(
        localUuid: perfilLocal.localUuid,
        email: session.email,
        remoteUserId: session.googleId,
      );
      await db.actualizarPerfilCompleto(
        localUuid: perfilLocal.localUuid,
        nombre: nombreInicial,
        rangoEdad: perfilLocal.rangoEdad,
        avatarPath: avatarInicial,
      );
      await db.marcarActividadesComoSincronizadas(
        usuarioLocalUuid: perfilLocal.localUuid,
        idsActividades: todasLocales.map((e) => e.id).toList(),
      );

      return LinkAndSyncResult(
        ok: true,
        fueRestaurado: false,
        email: session.email,
        actividadesProcesadas: syncResult.actividadesProcesadas,
        mensaje:
            'Cuenta vinculada a ${session.email}. Primer respaldo guardado (${syncResult.actividadesProcesadas} act.).',
      );
    } on GoogleAuthException catch (e) {
      return LinkAndSyncResult(
        ok: false,
        cancelado: e.isCanceled,
        mensaje: e.message,
      );
    } catch (e) {
      return LinkAndSyncResult(
        ok: false,
        mensaje: 'No se pudo completar la vinculación con el servidor ($e).',
      );
    }
  }

  /// Paso D (y respaldo manual):
  /// Regla estricta: SOLO envia datos remotos si existe una sesion real de Google @gmail.com activa.
  Future<SyncResult> sincronizarPerfilActual({bool silencioso = false}) async {
    final perfil = await db.obtenerOCrearPerfilInvitado();
    final correo = (perfil.email ?? '').trim().toLowerCase();
    final remoteId = (perfil.remoteUserId ?? '').trim();

    if (!perfil.estaVinculado ||
        !esCorreoGmailValido(correo) ||
        remoteId.isEmpty) {
      return const SyncResult(
        ok: false,
        actividadesProcesadas: 0,
        mensaje:
            'Modo local activo. Inicia sesión con una cuenta de Google (@gmail.com) para respaldar en la nube.',
      );
    }

    final session =
        await googleAuthService.getActiveSession(expectedEmail: correo);
    if (session == null || !session.hasValidToken || !session.isGmail) {
      return const SyncResult(
        ok: false,
        actividadesProcesadas: 0,
        mensaje:
            'Tu sesión de Google no está activa o expiró. Vuelve a iniciar sesión en la pestaña Cuenta.',
      );
    }

    final pendientes =
        await db.obtenerPendientesSincronizacion(perfil.localUuid);

    final usuarioPayload = <String, dynamic>{
      'nombre':
          perfil.nombre.trim().isNotEmpty ? perfil.nombre.trim() : 'Invitado',
      'rango_edad': perfil.rangoEdad.trim().isNotEmpty
          ? perfil.rangoEdad.trim()
          : '8-10 años',
      'avatar_path': perfil.avatarPath.trim().isNotEmpty
          ? perfil.avatarPath.trim()
          : 'assets/image/learning/grupo.webp',
    };

    try {
      final result = await syncService.syncProgress(
        idToken: session.idToken,
        accessToken: session.accessToken,
        usuarioPayload: usuarioPayload,
        actividadesPayload: _mapActividadesToPayload(pendientes),
      );

      if (result.ok) {
        await db.marcarActividadesComoSincronizadas(
          usuarioLocalUuid: perfil.localUuid,
          idsActividades: pendientes.map((e) => e.id).toList(),
        );
      }
      return result;
    } catch (e) {
      if (silencioso) {
        debugPrint('[Cho\'lApp] Sync en segundo plano pospuesta: $e');
        return SyncResult(
          ok: false,
          actividadesProcesadas: 0,
          mensaje: 'Sincronización pospuesta ($e).',
        );
      }
      rethrow;
    }
  }

  /// Dispara sincronizacion continua segura en segundo plano tras guardar progreso local.
  Future<void> sincronizarEnSegundoPlano() {
    final enCurso = _syncEnCurso;
    if (enCurso != null) {
      return enCurso.then((_) {});
    }

    final future = sincronizarPerfilActual(silencioso: true)
        .then((res) => res.ok)
        .catchError((_) => false)
        .whenComplete(() {
      _syncEnCurso = null;
    });
    _syncEnCurso = future;
    return future.then((_) {});
  }

  Future<void> cerrarSesionGoogle() async {
    await googleAuthService.signOut();
    final perfil = await db.obtenerOCrearPerfilInvitado();
    await db.desvincularPerfil(localUuid: perfil.localUuid);
  }
}
