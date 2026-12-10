// lib/ui/screens/perfil/widgets/cuenta_sincronizacion_tab.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:app_chol/data/local/app_database.dart';
import 'package:app_chol/data/services/sync_coordinator.dart';
import 'package:app_chol/data/services/sync_service.dart';

class CuentaSincronizacionTab extends StatefulWidget {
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
  State<CuentaSincronizacionTab> createState() =>
      _CuentaSincronizacionTabState();
}

class _CuentaSincronizacionTabState extends State<CuentaSincronizacionTab> {
  static const String _googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  final ScrollController _syncScrollController = ScrollController();
  AppDatabase? _fallbackDb;
  SyncService? _fallbackSyncService;
  late AppDatabase _db;
  late SyncCoordinator _coordinator;

  bool _googleSignInInitialized = false;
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
    _db = widget.database ?? (_fallbackDb ??= AppDatabase());
    if (widget.syncCoordinator != null) {
      _coordinator = widget.syncCoordinator!;
      return;
    }

    final service = _fallbackSyncService ??= SyncService();
    _coordinator = SyncCoordinator(db: _db, syncService: service);
  }

  Future<void> _cargarEstadoCuenta() async {
    final perfil = await _db.obtenerOCrearPerfilInvitado();
    if (!mounted) return;

    final correo = (perfil.email ?? '').trim();
    setState(() {
      _estaVinculado = perfil.estaVinculado && correo.isNotEmpty;
      _correoVinculado = correo.isNotEmpty ? correo : null;
      if (perfil.ultimaSincronizacion != null) {
        final localDt = perfil.ultimaSincronizacion!.toLocal();
        final hora = TimeOfDay.fromDateTime(localDt).format(context);
        _lastSyncTime =
            "Última sync: ${localDt.day}/${localDt.month} a las $hora";
      }
    });
  }

  @override
  void dispose() {
    _syncScrollController.dispose();
    unawaited(_fallbackDb?.close());
    super.dispose();
  }

  Future<bool> _asegurarGoogleSignInListo() async {
    final signIn = GoogleSignIn.instance;
    if (!_googleSignInInitialized) {
      await signIn.initialize(
        serverClientId:
            _googleServerClientId.isNotEmpty ? _googleServerClientId : null,
      );
      _googleSignInInitialized = true;
    }

    if (!signIn.supportsAuthenticate()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Este dispositivo no soporta el inicio de sesión con Google. Tu avance sigue guardado en local.",
            ),
          ),
        );
      }
      return false;
    }
    return true;
  }

  Future<bool> _vincularConGoogle() async {
    if (_isLinking) return false;
    setState(() => _isLinking = true);

    try {
      final listo = await _asegurarGoogleSignInListo();
      if (!listo) return false;

      final GoogleSignInAccount account =
          await GoogleSignIn.instance.authenticate();
      final correo = account.email.trim();
      if (correo.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                "La cuenta seleccionada no devolvió un correo válido.",
              ),
            ),
          );
        }
        return false;
      }

      final perfil = await _db.obtenerOCrearPerfilInvitado();
      await _db.vincularCorreoPerfil(
        localUuid: perfil.localUuid,
        email: correo,
        remoteUserId: account.id,
      );

      await _cargarEstadoCuenta();
      if (!mounted) return true;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Respaldo vinculado a: $correo")),
      );
      return true;
    } on GoogleSignInException catch (e) {
      if (!mounted) return false;
      final mensaje = e.code == GoogleSignInExceptionCode.canceled
          ? "Vinculación omitida. Puedes seguir usando la app en local."
          : "No se pudo verificar con Google (${e.description ?? e.code}).";
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensaje)),
      );
      return false;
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

  Future<void> _ejecutarSincronizacion() async {
    if (_isSyncing || _isLinking) return;

    await _cargarEstadoCuenta();
    if (!mounted) return;

    if (!_estaVinculado || (_correoVinculado ?? '').isEmpty) {
      final vinculada = await _vincularConGoogle();
      if (!vinculada || !mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final busy = _isSyncing || _isLinking;
    final textoCuenta = _estaVinculado && _correoVinculado != null
        ? "Respaldo: $_correoVinculado"
        : "Modo local activo (respaldo opcional sin vincular)";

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
                      Text(
                        "Respaldo en la Nube (Opcional)",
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
                    "Puedes usar toda la app en local sin cuenta. Si deseas respaldar tu avance en el servidor, vincula una cuenta real de Google.",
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
                        onPressed: busy ? null : _vincularConGoogle,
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
                          : const Icon(Icons.cloud_upload_outlined, size: 18),
                      label: Text(
                        _isLinking
                            ? "Verificando con Google..."
                            : _isSyncing
                                ? "Respaldando..."
                                : "Respaldar en servidor",
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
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
                    "Tu avance se guarda localmente en SQLite/Drift sin necesidad de conexión a internet ni cuenta vinculada.",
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
