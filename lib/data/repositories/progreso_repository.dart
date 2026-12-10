// lib/data/repositories/progreso_repository.dart
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import '../local/app_database.dart';

class ResumenModulo {
  final int moduloId;
  final int completadas;
  final int total;

  const ResumenModulo({
    required this.moduloId,
    required this.completadas,
    this.total = 5,
  });

  double get porcentaje => total == 0 ? 0.0 : completadas / total;
}

class ProgresoRepository {
  final AppDatabase _db;
  final void Function()? onProgresoActualizado;

  ProgresoRepository(
    this._db, {
    this.onProgresoActualizado,
  });

  static int totalActividadesPorModulo(int moduloId) {
    switch (moduloId) {
      case 1:
        return 7;
      case 2:
        return 6;
      default:
        return 5;
    }
  }

  Future<PerfilUsuarioData> obtenerPerfilActivo() {
    return _db.obtenerOCrearPerfilInvitado();
  }

  Future<void> actualizarNombrePerfil({required String nombre}) async {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    await (_db.update(_db.perfilUsuario)
          ..where((tbl) => tbl.localUuid.equals(perfil.localUuid)))
        .write(
      PerfilUsuarioCompanion(
        nombre: Value(nombre),
      ),
    );
  }

  Future<void> actualizarPerfilLocal({
    required String nombre,
    required String rangoEdad,
    String? avatarPath,
  }) async {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    await _db.actualizarPerfilCompleto(
      localUuid: perfil.localUuid,
      nombre: nombre,
      rangoEdad: rangoEdad,
      avatarPath: avatarPath ?? perfil.avatarPath,
    );
    onProgresoActualizado?.call();
  }

  Future<void> completarActividad({
    required int moduloId,
    required int actividadNumero,
  }) async {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    await _db.registrarActividadCompletada(
      usuarioLocalUuid: perfil.localUuid,
      moduloId: moduloId,
      actividadNumero: actividadNumero,
    );
    final totalModulo = await _db.contarCompletadasPorModulo(
      usuarioLocalUuid: perfil.localUuid,
      moduloId: moduloId,
    );
    debugPrint(
      '[Cho\'lApp] Completada mod=$moduloId act=$actividadNumero (uuid=${perfil.localUuid}) -> total módulo: $totalModulo',
    );
    // Paso D: si hay sesion de Google activa, sincroniza automaticamente en segundo plano.
    onProgresoActualizado?.call();
  }

  Stream<ResumenModulo> watchResumenModulo(int moduloId) async* {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    final total = totalActividadesPorModulo(moduloId);

    yield* _db
        .watchCompletadasPorModulo(
          usuarioLocalUuid: perfil.localUuid,
          moduloId: moduloId,
        )
        .map(
          (completadas) => ResumenModulo(
            moduloId: moduloId,
            completadas: completadas,
            total: total,
          ),
        );
  }

  Stream<Set<int>> watchActividadesCompletadasNumeros(int moduloId) async* {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    yield* _db.watchActividadesCompletadasNumeros(
      usuarioLocalUuid: perfil.localUuid,
      moduloId: moduloId,
    );
  }

  Stream<int> watchPuntajeTotal() async* {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    final countExp = _db.progresoActividades.id.count();
    final query = _db.selectOnly(_db.progresoActividades)
      ..addColumns([countExp])
      ..where(
        _db.progresoActividades.usuarioLocalUuid.equals(perfil.localUuid) &
            _db.progresoActividades.completada.equals(true),
      );

    yield* query.watchSingle().map(
          (row) => row.read(countExp) ?? 0,
        );
  }

  Future<List<ProgresoActividade>> obtenerPendientesSync() async {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    return _db.obtenerPendientesSincronizacion(perfil.localUuid);
  }

  Future<void> vincularCuentaRemota({
    required String remoteUserId,
    String? email,
  }) async {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    await (_db.update(_db.perfilUsuario)
          ..where((tbl) => tbl.localUuid.equals(perfil.localUuid)))
        .write(
      PerfilUsuarioCompanion(
        remoteUserId: Value(remoteUserId),
        email: Value(email),
        estaVinculado: const Value(true),
      ),
    );
  }

  Future<void> marcarComoSincronizados(List<int> ids) async {
    if (ids.isEmpty) return;
    final ahora = DateTime.now().toUtc();

    await (_db.update(_db.progresoActividades)
          ..where((tbl) => tbl.id.isIn(ids)))
        .write(
      const ProgresoActividadesCompanion(
        sincronizado: Value(true),
      ),
    );

    final perfil = await _db.obtenerOCrearPerfilInvitado();
    await (_db.update(_db.perfilUsuario)
          ..where((tbl) => tbl.localUuid.equals(perfil.localUuid)))
        .write(
      PerfilUsuarioCompanion(
        ultimaSincronizacion: Value(ahora),
      ),
    );
  }
}
