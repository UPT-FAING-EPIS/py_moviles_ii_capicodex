import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/usuario_deportista.dart';
import 'package:gameon/features/chat/services/user_sync_service.dart';
import 'package:gameon/core/services/notification_service.dart';

enum AppUserMode { deportista, gestor, admin }

class PerfilViewModel extends ChangeNotifier {
  // Form keys could be kept in the view, but we manage simple flags here.
  bool _isSigningUp = false;
  bool get isSigningUp => _isSigningUp;

  bool _isLoggingIn = false;
  bool get isLoggingIn => _isLoggingIn;

  UsuarioDeportista? _profile;
  UsuarioDeportista? get profile => _profile;
  int? _managerId;
  int? get managerId => _managerId;
  int? _managerStatus;
  int? get managerStatus => _managerStatus;
  bool _isAdmin = false;
  bool get isAdmin => _isAdmin;
  AppUserMode _mode = AppUserMode.deportista;
  AppUserMode get mode => _mode;
  bool get hasAthleteProfile => _profile != null;
  bool get hasManagerProfile => _managerId != null;
  bool selectMode(AppUserMode mode) {
    if (mode == AppUserMode.deportista && _profile == null) return false;
    if (mode == AppUserMode.gestor && _managerStatus == null) return false;
    if (mode == AppUserMode.admin && !_isAdmin) return false;
    _mode = mode;
    notifyListeners();
    return true;
  }

  bool get isLoggedIn => supabase.auth.currentSession != null;

  final UserSyncService _userSyncService = UserSyncService();
  final NotificationService? _notificationService;
  Timer? _heartbeatTimer;
  StreamSubscription<String>? _tokenRefreshSubscription;

  PerfilViewModel([this._notificationService]) {
    // Escucha cambios de autenticación para cargar / limpiar perfil
    supabase.auth.onAuthStateChange.listen((event) async {
      final session = event.session;
      switch (event.event) {
        case AuthChangeEvent.signedIn:
        case AuthChangeEvent.tokenRefreshed:
          if (session?.user != null) {
            await _loadProfile();
            if ((_profile != null || _managerId != null) &&
                supabase.auth.currentUser?.id == session!.user.id) {
              _registerFcmToken();
              _userSyncService.setPresence(
                userId: session.user.id,
                isOnline: true,
              );
              startHeartbeat();
            }
          }
          break;
        case AuthChangeEvent.signedOut:
          stopHeartbeat();
          _profile = null;
          _managerId = null;
          _managerStatus = null;
          _isAdmin = false;
          _mode = AppUserMode.deportista;
          notifyListeners();
          break;
        default:
          if (session?.user == null) {
            stopHeartbeat();
            _profile = null;
            _managerId = null;
            _managerStatus = null;
            _isAdmin = false;
            _mode = AppUserMode.deportista;
            notifyListeners();
          }
      }
    });
    // Si ya hay sesión al crear el VM (hot reload), cargar perfil.
    if (supabase.auth.currentSession?.user != null) {
      _loadProfile().then((_) {
        if (_profile != null || _managerId != null) _registerFcmToken();
      });
    }
    // Escuchar rotación del token y actualizar en Supabase
    _tokenRefreshSubscription = _notificationService?.onTokenRefresh.listen((
      token,
    ) {
      _registerFcmToken(token);
    });
  }

  final supabase = Supabase.instance.client;

  Future<SignupResult> signUp({
    required String fullName,
    required String email,
    required String password,
  }) async {
    if (_isSigningUp) return SignupResult.busy();
    _isSigningUp = true;
    notifyListeners();

    try {
      final authResponse = await supabase.auth.signUp(
        email: email.trim(),
        password: password.trim(),
        data: {'full_name': fullName.trim()},
      );

      final user = authResponse.user;
      developer.log(
        'VM signUp user present: ${user != null} session: ${authResponse.session != null}',
      );
      if (user == null) {
        return SignupResult.error(
          'No se pudo crear el usuario (flujo pendiente).',
        );
      }
      final parts = fullName
          .split(RegExp(r'\s+'))
          .where((p) => p.isNotEmpty)
          .toList();
      final nombre = parts.isNotEmpty ? parts.first : 'Usuario';
      final apellidos = parts.length > 1 ? parts.sublist(1).join(' ') : '';

      // Obtener FCM token
      final fcmToken = await _notificationService?.getToken();
      developer.log('VM FCM token obtenido en signup: ${fcmToken != null}');

      final insertPayload = {
        'nombre': nombre,
        'apellidos': apellidos,
        'genero': 'otro',
        'nivel_habilidad': 'Principiante',
        'auth_id': user.id,
        'fcm_token': fcmToken,
      };
      developer.log('VM: creando perfil de usuario');
      try {
        await supabase.from('usuarios_deportistas').insert(insertPayload);
      } on PostgrestException catch (e) {
        developer.log('VM PostgrestException insert: ${e.message}', error: e);
        if (e.message.toLowerCase().contains('permission') ||
            e.code == '42501') {
          return SignupResult.error(
            'Permisos insuficientes para crear perfil (verifica sesión).',
          );
        }
        return SignupResult.error('Error BD: ${e.message}');
      }

      // Pequeño delay para asegurar que la base de datos procese la inserción
      await Future.delayed(const Duration(milliseconds: 500));

      // Tras crear el registro en usuarios_deportistas cargamos perfil.
      await _loadProfile();

      // Verificar que el perfil se haya cargado correctamente
      if (_profile == null) {
        developer.log('VM signup: perfil no se cargó después de crear usuario');
        return SignupResult.error(
          'Error al cargar perfil después de crear cuenta',
        );
      }

      return SignupResult.success();
    } on AuthException catch (e) {
      developer.log('VM AuthException: ${e.message}', error: e);
      return SignupResult.error(e.message);
    } catch (e, st) {
      developer.log('VM Error genérico signup: $e', error: e, stackTrace: st);
      return SignupResult.error('Error inesperado');
    } finally {
      _isSigningUp = false;
      notifyListeners();
    }
  }

  Future<void> _loadProfile({int maxRetries = 3}) async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    _profile = null;
    _managerId = null;
    _managerStatus = null;
    _isAdmin = false;

    try {
      final status = await supabase.rpc('estado_gestor_actual');
      _managerStatus = status is num ? status.toInt() : int.tryParse('$status');
      _isAdmin = await supabase.rpc('es_admin') == true;
    } on PostgrestException catch (e) {
      developer.log('Roles pendientes de migración: ${e.message}');
    }

    try {
      final manager = await supabase.rpc('gestor_actual');
      if (supabase.auth.currentUser?.id != user.id) return;
      _managerId = manager is num ? manager.toInt() : int.tryParse('$manager');
    } on PostgrestException catch (e) {
      developer.log('No se pudo comprobar cuenta gestora: ${e.message}');
    }

    int attempt = 0;
    while (attempt < maxRetries) {
      try {
        developer.log('VM _loadProfile: intento ${attempt + 1}/$maxRetries');
        final data = await supabase
            .from('usuarios_deportistas')
            .select()
            .eq('auth_id', user.id)
            .maybeSingle();
        if (data != null) {
          // Cargar deportes favoritos del usuario
          final usuarioId = int.tryParse(data['id'].toString());
          if (usuarioId != null) {
            try {
              final deportesData = await supabase
                  .from('usuarios_deportes')
                  .select('deportes(nombre)')
                  .eq('usuario_id', usuarioId);

              final deportes = deportesData
                  .map((e) => e['deportes']?['nombre']?.toString() ?? '')
                  .where((n) => n.isNotEmpty)
                  .toList();

              data['deportes_favoritos'] = deportes;
            } catch (e) {
              developer.log('VM _loadProfile: error al cargar deportes: $e');
              data['deportes_favoritos'] = <String>[];
            }
          }

          // Una consulta iniciada antes de salir no puede restaurar el perfil.
          if (supabase.auth.currentUser?.id != user.id) return;
          _profile = UsuarioDeportista.fromJson(data);
          developer.log('VM _loadProfile: perfil cargado exitosamente');
          // Sincronizar usuario a Firebase tras cargar perfil
          await _userSyncService.syncCurrentUser();
          notifyListeners();
          return; // Éxito, salir del bucle
        } else {
          developer.log(
            'VM _loadProfile: sin registro en usuarios_deportistas en intento ${attempt + 1}',
          );
          if (attempt < maxRetries - 1) {
            await Future.delayed(Duration(milliseconds: 300 * (attempt + 1)));
            attempt++;
            continue;
          }
        }
      } on PostgrestException catch (e) {
        developer.log(
          'VM _loadProfile PostgrestException intento ${attempt + 1}: ${e.message}',
          error: e,
        );
        if (attempt < maxRetries - 1) {
          await Future.delayed(Duration(milliseconds: 300 * (attempt + 1)));
          attempt++;
          continue;
        }
      } catch (e, st) {
        developer.log(
          'VM _loadProfile error genérico intento ${attempt + 1}: $e',
          error: e,
          stackTrace: st,
        );
        if (attempt < maxRetries - 1) {
          await Future.delayed(Duration(milliseconds: 300 * (attempt + 1)));
          attempt++;
          continue;
        }
      }
      break;
    }
    if (_managerStatus != null || _managerId != null || _isAdmin) {
      if (!_isLoggingIn) _mode = AppUserMode.gestor;
      if (_isAdmin && _profile == null && _managerStatus == null) {
        _mode = AppUserMode.admin;
      }
      notifyListeners();
    }
  }

  /// Método público para recargar el perfil desde la base de datos
  Future<void> reloadProfile() async {
    await _loadProfile();
  }

  Future<void> registerManager({
    required String businessName,
    required String ruc,
  }) async {
    await supabase.rpc(
      'solicitar_gestor_actual',
      params: {'p_nombre': businessName.trim(), 'p_ruc': ruc.trim()},
    );
    await _loadProfile();
    if (_managerStatus == null) {
      throw StateError('No se creó la solicitud gestora');
    }
    selectMode(AppUserMode.gestor);
  }

  Future<void> signOut() async {
    stopHeartbeat();
    try {
      await supabase.auth.signOut();
    } finally {
      // Supabase elimina la sesión local al iniciar signOut, incluso si falla
      // la revocación remota. Limpiamos también el perfil visible en memoria.
      _profile = null;
      _managerId = null;
      _managerStatus = null;
      _isAdmin = false;
      _mode = AppUserMode.deportista;
      notifyListeners();
    }
  }

  /// Activa o suspende los avisos remotos para el usuario actual en este
  /// dispositivo. Al suspenderlos, el backend deja de tener un token al cual
  /// enviar notificaciones; al activarlos, registra nuevamente el token actual.
  Future<void> setNotificationsEnabled(bool enabled) async {
    final user = supabase.auth.currentUser;
    if (user == null) return;

    try {
      if (enabled) {
        await _registerFcmToken();
      } else {
        await supabase.rpc('registrar_token_fcm', params: {'p_token': ''});
      }
    } on PostgrestException catch (e) {
      developer.log(
        'VM preferencias de notificaciones: ${e.message}',
        error: e,
      );
      rethrow;
    }
  }

  @override
  void dispose() {
    _tokenRefreshSubscription?.cancel();
    _heartbeatTimer?.cancel();
    super.dispose();
  }

  Future<void> setCurrentUserPresence(bool isOnline) async {
    await _userSyncService.setCurrentUserPresence(isOnline);
  }

  void startHeartbeat({Duration interval = const Duration(seconds: 45)}) {
    _heartbeatTimer?.cancel();
    final user = supabase.auth.currentUser;
    if (user == null) return;
    _userSyncService.updateCurrentUserLastSeen();
    _heartbeatTimer = Timer.periodic(interval, (_) {
      _userSyncService.updateCurrentUserLastSeen();
    });
  }

  void stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<LoginResult> login({
    required String email,
    required String password,
    AppUserMode mode = AppUserMode.deportista,
  }) async {
    if (_isLoggingIn) return LoginResult.busy();
    _isLoggingIn = true;
    _mode = mode;
    notifyListeners();
    try {
      final resp = await supabase.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      if (resp.session == null) {
        return LoginResult.error('Credenciales inválidas');
      }
      await _loadProfile();
      if (!selectMode(mode)) {
        await supabase.auth.signOut();
        return LoginResult.error(switch (mode) {
          AppUserMode.gestor => 'Esta cuenta aún no tiene solicitud gestora.',
          AppUserMode.admin => 'Esta cuenta no tiene rol ADM.',
          AppUserMode.deportista =>
            'Esta cuenta aún no tiene perfil deportista.',
        });
      }
      // Actualizar FCM token tras iniciar sesión
      if (_profile != null || _managerId != null) {
        await _registerFcmToken();
        await _userSyncService.setCurrentUserPresence(true);
      }
      return LoginResult.success();
    } on AuthException catch (e) {
      developer.log('VM login AuthException: ${e.message}', error: e);
      return LoginResult.error(_mapAuthError(e.message));
    } catch (e, st) {
      developer.log('VM login error genérico: $e', error: e, stackTrace: st);
      return LoginResult.error('Error inesperado');
    } finally {
      _isLoggingIn = false;
      notifyListeners();
    }
  }

  // Registrar/actualizar token FCM en Supabase para el usuario autenticado
  Future<void> _registerFcmToken([String? token]) async {
    try {
      final user = supabase.auth.currentUser;
      if (user == null) return;

      final notificationService = _notificationService;
      if (notificationService == null) {
        developer.log('VM FCM: NotificationService no disponible');
        return;
      }

      final t = token ?? await notificationService.getToken();
      if (t == null || t.isEmpty) return;

      await supabase.rpc('registrar_token_fcm', params: {'p_token': t});
    } on PostgrestException catch (e) {
      developer.log('VM FCM PostgrestException: ${e.message}', error: e);
    } catch (e, st) {
      developer.log('VM FCM error genérico: $e', error: e, stackTrace: st);
    }
  }

  String _mapAuthError(String message) {
    final m = message.toLowerCase();
    if (m.contains('invalid login credentials')) {
      return 'El correo no está registrado o la contraseña no coincide.';
    }
    if (m.contains('email not confirmed')) return 'Debes confirmar tu correo';
    return message;
  }
}

class SignupResult {
  final bool ok;
  final String? message;
  final bool isBusy;
  SignupResult._(this.ok, this.message, this.isBusy);
  factory SignupResult.success() => SignupResult._(true, null, false);
  factory SignupResult.error(String msg) => SignupResult._(false, msg, false);
  factory SignupResult.busy() =>
      SignupResult._(false, 'Operación en curso', true);
}

class LoginResult {
  final bool ok;
  final String? message;
  final bool isBusy;
  LoginResult._(this.ok, this.message, this.isBusy);
  factory LoginResult.success() => LoginResult._(true, null, false);
  factory LoginResult.error(String msg) => LoginResult._(false, msg, false);
  factory LoginResult.busy() =>
      LoginResult._(false, 'Operación en curso', true);
}
