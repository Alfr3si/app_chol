// lib/data/providers/progreso_providers.dart
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../local/app_database.dart';
import '../repositories/progreso_repository.dart';
import '../services/google_auth_service.dart';
import '../services/sync_coordinator.dart';
import '../services/sync_service.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() => db.close());
  return db;
});

final googleAuthServiceProvider = Provider<GoogleAuthService>((ref) {
  return GoogleAuthService();
});

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService();
});

final syncCoordinatorProvider = Provider<SyncCoordinator>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final syncService = ref.watch(syncServiceProvider);
  final googleAuthService = ref.watch(googleAuthServiceProvider);
  return SyncCoordinator(
    db: db,
    syncService: syncService,
    googleAuthService: googleAuthService,
  );
});

final progresoRepositoryProvider = Provider<ProgresoRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final coordinator = ref.watch(syncCoordinatorProvider);
  return ProgresoRepository(
    db,
    onProgresoActualizado: () => unawaited(coordinator.sincronizarEnSegundoPlano()),
  );
});

final resumenModuloProvider =
    StreamProvider.family<ResumenModulo, int>((ref, moduloId) {
  final repo = ref.watch(progresoRepositoryProvider);
  return repo.watchResumenModulo(moduloId);
});

final puntajeTotalProvider = StreamProvider<int>((ref) {
  final repo = ref.watch(progresoRepositoryProvider);
  return repo.watchPuntajeTotal();
});

final actividadesCompletadasProvider =
    StreamProvider.family<Set<int>, int>((ref, moduloId) {
  final repo = ref.watch(progresoRepositoryProvider);
  return repo.watchActividadesCompletadasNumeros(moduloId);
});
