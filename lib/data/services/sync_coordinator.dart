//lib\data\services\sync_coordinator.dart
import '../local/app_database.dart';
import 'sync_service.dart';

class SyncCoordinator {
  SyncCoordinator({
    required this.db,
    required this.syncService,
  });

  final AppDatabase db;
  final SyncService syncService;

  static String _formatMysqlDate(DateTime dt) {
    final local = dt.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    final second = local.second.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute:$second';
  }

  static bool _esCorreoValido(String valor) {
    final limpio = valor.trim();
    if (limpio.isEmpty || limpio.contains(' ')) return false;
    final arrobaIdx = limpio.indexOf('@');
    if (arrobaIdx <= 0 || arrobaIdx == limpio.length - 1) return false;
    final dominio = limpio.substring(arrobaIdx + 1);
    return dominio.contains('.') && !dominio.startsWith('.') && !dominio.endsWith('.');
  }

  Future<SyncResult> sincronizarPerfilActual() async {
    final perfil = await db.obtenerOCrearPerfilInvitado();
    final pendientes =
        await db.obtenerPendientesSincronizacion(perfil.localUuid);

    final correo = (perfil.email ?? '').trim();
    if (!perfil.estaVinculado || !_esCorreoValido(correo)) {
      return const SyncResult(
        ok: false,
        actividadesProcesadas: 0,
        mensaje:
            'Vincula tu correo electrónico para sincronizar tu progreso con la nube.',
      );
    }

    final googleSub = (perfil.remoteUserId ?? '').trim().isNotEmpty
        ? perfil.remoteUserId!.trim()
        : perfil.localUuid;

    final usuarioPayload = <String, dynamic>{
      'google_sub': googleSub,
      'email': correo,
      'nombre': perfil.nombre.trim().isNotEmpty ? perfil.nombre.trim() : 'Invitado',
      'rango_edad': perfil.rangoEdad.trim().isNotEmpty
          ? perfil.rangoEdad.trim()
          : '8-10 años',
      'avatar_path': perfil.avatarPath.trim().isNotEmpty
          ? perfil.avatarPath.trim()
          : 'assets/image/learning/grupo.webp',
    };

    final actividadesPayload = pendientes
        .map(
          (act) => <String, dynamic>{
            'modulo_id': act.moduloId,
            'actividad_numero': act.actividadNumero,
            'actividad_clave': act.actividadClave,
            'completada': act.completada,
            'intentos': act.intentos,
            'fecha_completado': _formatMysqlDate(act.fechaCompletado),
            'actualizado_en': _formatMysqlDate(act.actualizadoEn),
          },
        )
        .toList();

    final result = await syncService.syncProgress(
      usuarioPayload: usuarioPayload,
      actividadesPayload: actividadesPayload,
    );

    if (result.ok) {
      await db.marcarActividadesComoSincronizadas(
        usuarioLocalUuid: perfil.localUuid,
        idsActividades: pendientes.map((e) => e.id).toList(),
      );
    }

    return result;
  }
}
