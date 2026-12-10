// lib/ui/screens/perfil/widgets/cuenta_sincronizacion_tab.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app_chol/data/local/app_database.dart';
import 'package:app_chol/data/providers/progreso_providers.dart';
import 'package:app_chol/data/services/google_auth_service.dart';
import 'package:app_chol/data/services/sync_coordinator.dart';
import 'package:app_chol/data/services/sync_service.dart';
import 'package:app_chol/ui/screens/perfil/profile_viewmodel.dart';

class CuentaSincronizacionTab extends ConsumerStatefulWidget {
  final Color cardColor;
  final Color accentColor;
  final Color textPrimary;
  final Color textSecondary;
  final SyncCoordinator? syncCoordinator;
  final AppDatabase? database;

  const CuentaSincronizacionTab({
    super.key,
    required this.cardColor,
    required this.accentColor,
    required this.textPrimary,
    required this.textSecondary,
    this.syncCoordinator,
    this.database,
  });

  @override
  ConsumerState<CuentaSincronizacionTab> createState() =>
      _CuentaSincronizacionTabState();
}

class _CuentaSincronizacionTabState
    extends ConsumerState<CuentaSincronizacionTab> {
  final ScrollController _syncScrollController = ScrollController();
  late AppDatabase _db;
  late SyncCoordinator _coordinator;

  bool _isSyncing = false;
  bool _isLinking = false;
  bool _estaVinculado = false;
  String? _correoVinculado;
  String _lastSyncTime = "Sin sincronizar aún";

  @override
  void initState() {
    super.initState();
    _initDependencies();
    unawaited(_cargarEstadoCuenta());
  }

  @override
  void didUpdateWidget(covariant CuentaSincronizacionTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncCoordinator != widget.syncCoordinator ||
        oldWidget.database != widget.database) {
      _initDependencies();
      unawaited(_cargarEstadoCuenta());
    }
  }

  void _initDependencies() {
    _db = widget.database ?? ref.read(appDatabaseProvider);
    if (widget.syncCoordinator != null) {
      _coordinator = widget.syncCoordinator!;
      return;
    }

    if (widget.database != null) {
      _coordinator = SyncCoordinator(
        db: _db,
        syncService: SyncService(),
      );
      return;
    }

    _coordinator = ref.read(syncCoordinatorProvider);
  }

  Future<void> _cargarEstadoCuenta() async {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    if (!mounted) return;

    final correo = (perfil.email ?? '').trim().toLowerCase();
    final vinculadoValido = perfil.estaVinculado &&
        esCorreoGmailValido(correo) &&
        (perfil.remoteUserId ?? '').trim().isNotEmpty;

    setState(() {
      _estaVinculado = vinculadoValido;
      _correoVinculado = vinculadoValido ? correo : null;
      if (!vinculadoValido) {
        _lastSyncTime = "Modo local (sin cuenta vinculada)";
      } else if (perfil.ultimaSincronizacion != null) {
        final localDt = perfil.ultimaSincronizacion!.toLocal();
        final hora = TimeOfDay.fromDateTime(localDt).format(context);
        _lastSyncTime =
            "Última sync: ${localDt.day}/${localDt.month} a las $hora";
      } else {
        _lastSyncTime = "Cuenta vinculada, lista para respaldar";
      }
    });
  }

  void _refrescarProvidersProgreso() {
    unawaited(ref.read(profileProvider.notifier).recargarDesdeDb());
    ref.invalidate(puntajeTotalProvider);
    for (var m = 1; m <= 5; m++) {
      ref.invalidate(resumenModuloProvider(m));
      ref.invalidate(actividadesCompletadasProvider(m));
    }
  }

  @override
  void dispose() {
    _syncScrollController.dispose();
    super.dispose();
  }

  /// Ejecuta Paso A (verificacion), Paso B (restauracion si existe) o Paso C (registro + respaldo inicial).
  Future<bool> _vincularYRestaurarConGoogle() async {
    if (_isLinking || _isSyncing) return false;
    setState(() => _isLinking = true);

    try {
      final result = await _coordinator.vincularYSincronizarConGoogle();
      if (!mounted) return result.ok;

      if (result.ok) {
        await _cargarEstadoCuenta();
        _refrescarProvidersProgreso();
        if (!mounted) return true;

        final horaActual = TimeOfDay.now().format(context);
        setState(() {
          _lastSyncTime = result.fueRestaurado
              ? "Progreso restaurado hoy a las $horaActual (${result.actividadesProcesadas} act.)"
              : "Respaldo inicial hoy a las $horaActual (${result.actividadesProcesadas} act.)";
        });
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.mensaje)),
      );
      return result.ok;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "No se pudo vincular la cuenta ($e). Tu progreso local sigue intacto.",
          ),
        ),
      );
      return false;
    } finally {
      if (mounted) {
        setState(() => _isLinking = false);
      }
    }
  }

  /// Paso D / Respaldo manual: solo se ejecuta si existe cuenta Google @gmail.com activa.
  Future<void> _ejecutarSincronizacion() async {
    if (_isSyncing || _isLinking) return;

    await _cargarEstadoCuenta();
    if (!mounted) return;

    if (!_estaVinculado || (_correoVinculado ?? '').isEmpty) {
      await _vincularYRestaurarConGoogle();
      return;
    }

    setState(() => _isSyncing = true);

    try {
      final result = await _coordinator.sincronizarPerfilActual();
      if (!mounted) return;

      final horaActual = TimeOfDay.now().format(context);
      setState(() {
        _isSyncing = false;
        _lastSyncTime = result.ok
            ? "Respaldado hoy a las $horaActual (${result.actividadesProcesadas} act.)"
            : "Error: ${result.mensaje}";
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.mensaje)),
      );
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _isSyncing = false;
        _lastSyncTime = "Tiempo de espera agotado";
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "La conexión tardó demasiado. Tu avance sigue guardado en Drift.",
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSyncing = false;
        _lastSyncTime = "Sin conexión o error al respaldar";
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "No se pudo respaldar ($e). Tu avance sigue guardado localmente.",
          ),
        ),
      );
    }
  }

  Future<void> _cerrarSesion() async {
    if (_isSyncing || _isLinking) return;
    setState(() => _isLinking = true);
    try {
      await _coordinator.cerrarSesionGoogle();
      await _cargarEstadoCuenta();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            "Sesión cerrada. Se mantendrá tu avance únicamente de forma local.",
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLinking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _isSyncing || _isLinking;
    final textoCuenta = _estaVinculado && _correoVinculado != null
        ? "Conectado: $_correoVinculado"
        : "Modo local activo (sin cuenta de Google vinculada)";

    return Scrollbar(
      controller: _syncScrollController,
      thumbVisibility: true,
      radius: const Radius.circular(8),
      child: SingleChildScrollView(
        controller: _syncScrollController,
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: widget.cardColor.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: widget.accentColor.withValues(alpha: 0.6),
                  width: 1.5,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.cloud_done_outlined,
                          color: widget.accentColor, size: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          "Respaldo en la Nube con Google",
                          style: TextStyle(
                            color: widget.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "Inicia sesión con una cuenta real de Gmail (@gmail.com) para respaldar tu progreso en HostGator y recuperarlo automáticamente en cualquier dispositivo. En modo invitado, todo se guarda solo en este equipo.",
                    style: TextStyle(
                      color: widget.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Icon(
                        _estaVinculado
                            ? Icons.verified_user
                            : Icons.account_circle_outlined,
                        size: 16,
                        color: _estaVinculado
                            ? widget.accentColor
                            : widget.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          textoCuenta,
                          style: TextStyle(
                            color: widget.textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: busy ? null : _vincularYRestaurarConGoogle,
                        child: Text(
                          _estaVinculado ? "Cambiar cuenta" : "Vincular Google",
                          style: TextStyle(
                            color: widget.accentColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.access_time,
                          size: 16, color: widget.textSecondary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          "Estado: $_lastSyncTime",
                          style: TextStyle(
                            color: widget.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: widget.accentColor,
                        foregroundColor: widget.textPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onPressed: busy ? null : _ejecutarSincronizacion,
                      icon: _isSyncing
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                color: widget.textPrimary,
                                strokeWidth: 2,
                              ),
                            )
                          : Icon(
                              _estaVinculado
                                  ? Icons.cloud_upload_outlined
                                  : Icons.login,
                              size: 18,
                            ),
                      label: Text(
                        _isLinking
                            ? "Verificando con Google..."
                            : _isSyncing
                                ? "Sincronizando..."
                                : _estaVinculado
                                    ? "Respaldar ahora en servidor"
                                    : "Iniciar sesión con Google",
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  if (_estaVinculado) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.textSecondary,
                          side: BorderSide(
                            color: widget.textSecondary.withValues(alpha: 0.4),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: busy ? null : _cerrarSesion,
                        icon: const Icon(Icons.logout, size: 16),
                        label: const Text(
                          "Cerrar sesión (mantener solo en local)",
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: widget.cardColor.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: widget.textSecondary.withValues(alpha: 0.3),
                  width: 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.storage_outlined,
                        color: widget.accentColor,
                        size: 24,
                      ),
                      const SizedBox(width: 12),
                      Text(
                        "Almacenamiento Local (Drift)",
                        style: TextStyle(
                          color: widget.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    "Tu avance siempre se guarda primero en SQLite/Drift. Si no vinculas una cuenta @gmail.com, la sincronización remota permanece bloqueada y tus datos no salen del dispositivo.",
                    style: TextStyle(
                      color: widget.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
