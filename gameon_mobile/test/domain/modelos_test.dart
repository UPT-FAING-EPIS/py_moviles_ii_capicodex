import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gameon/features/chat/models/chat_user.dart';
import 'package:gameon/features/chat/models/conversation.dart';
import 'package:gameon/features/chat/models/message.dart';
import 'package:gameon/features/home/models/area_deportiva.dart';
import 'package:gameon/features/home/models/deporte.dart';
import 'package:gameon/features/home/models/horario_atencion.dart';
import 'package:gameon/features/home/models/institucion_deportiva.dart';
import 'package:gameon/features/notificaciones/models/notificacion.dart';
import 'package:gameon/features/perfil/models/usuario_deportista.dart';
import 'package:gameon/features/perfil/services/auth_form_validators.dart';
import 'package:gameon/features/reservas/models/horario_area.dart';
import 'package:gameon/features/reservas/models/reserva.dart';

void main() {
  test(
    'reserva presencial sin usuario y pago opcional; convierte horas a minutos',
    () {
      final json = <String, dynamic>{
        'id': 4,
        'area_deportiva_id': 2,
        'fecha': '2026-12-03',
        'hora_inicio': '09:30:00',
        'hora_fin': '11:00:00',
        'estado': 'confirmada',
        'creado_en': '2026-12-01T12:00:00',
      };
      final presencial = Reserva.fromJson(json);
      expect(presencial.idUsuario, 0);
      expect(presencial.inicioMin, 570);
      expect(presencial.finMin - presencial.inicioMin, 90);
      expect(presencial.montoPagado, isNull);
      final pagada = Reserva.fromJson({
        ...json,
        'id_usuario': 7,
        'monto_pagado': 90,
        'metodo_pago': 'paypal',
        'paypal_payment_id': 'p1',
      });
      expect(pagada.idUsuario, 7);
      expect(pagada.montoPagado, 90.0);
      expect(pagada.paypalPaymentId, 'p1');
    },
  );

  test('horarios normalizan los siete días y respetan disponibilidad', () {
    expect(List.generate(7, (i) => normalizarDia(DateTime(2026, 11, 30 + i))), [
      'Lunes',
      'Martes',
      'Miercoles',
      'Jueves',
      'Viernes',
      'Sabado',
      'Domingo',
    ]);
    final json = <String, dynamic>{
      'id': 1,
      'area_deportiva_id': 2,
      'dia': 'Lunes',
      'hora_apertura': '08:00:00',
      'hora_cierre': '22:00:00',
    };
    expect(HorarioArea.fromJson(json).disponible, isTrue);
    expect(
      HorarioArea.fromJson({...json, 'disponible': 0}).disponible,
      isFalse,
    );
    final horario = {
      'id': 1,
      'institucion_deportiva_id': 2,
      'dia': 'Lunes',
      'hora_apertura': '08:00',
      'hora_cierre': '22:00',
    };
    expect(HorarioAtencion.fromJson(horario).toJson(), horario);
    expect(Deporte.fromJson({'id': 1, 'nombre': 'Fútbol'}).toJson(), {
      'id': 1,
      'nombre': 'Fútbol',
    });
  });

  test('área convierte tarifa numérica y usa estado activo predeterminado', () {
    final area = AreaDeportiva.fromJson({
      'id': 1,
      'institucion_deportiva_id': 2,
      'deporte_id': 3,
      'nombre_area': 'Cancha A',
      'tarifa_por_hora': 50,
    });
    expect(area.tarifaPorHora, 50.0);
    expect(area.estado, 'activa');
    expect(area.capacidadJugadores, isNull);
  });

  test('institución serializa, conserva y reemplaza sus datos al copiar', () {
    final json = <String, dynamic>{
      'id': 1,
      'usuario_instalacion_id': 2,
      'nombre': 'Centro',
      'direccion': 'Tacna',
      'latitud': -18,
      'longitud': -70,
      'tarifa': 40,
      'telefono': '999',
      'email': 'a@b.pe',
      'estado': 1,
    };
    final base = InstitucionDeportiva.fromJson(json);
    expect(base.calificacion, 0);
    expect(base.copyWith().toJson(), base.toJson());
    final completa = base.copyWith(
      id: 3,
      usuarioInstalacionId: 4,
      nombre: 'Nuevo',
      ruc: '123',
      direccion: 'Av. 1',
      latitud: -17.5,
      longitud: -69.5,
      imagen: 'foto',
      tarifa: 60,
      calificacion: 4.5,
      telefono: '888',
      email: 'c@d.pe',
      descripcion: 'Techada',
      estado: 0,
      servicios: ['Agua'],
      fotografias: ['foto2'],
    );
    expect(
      InstitucionDeportiva.fromJson(completa.toJson()).toJson(),
      completa.toJson(),
    );
    expect(completa.nombre, 'Nuevo');
    expect(completa.servicios, ['Agua']);
    expect(base.nombre, 'Centro');
  });

  test(
    'notificación admite identificadores texto, fecha inválida y valores ausentes',
    () {
      final vacia = Notificacion.fromJson({'id': 9});
      expect(vacia.id, '9');
      expect(vacia.usuarioId, 0);
      expect(vacia.tipo, 'general');
      expect(vacia.leido, isFalse);
      final completa = Notificacion.fromJson({
        'id': 'a',
        'usuario_id': '7',
        'referencia_id': '8',
        'fecha': '2026-12-03',
        'leido': true,
      });
      expect(completa.usuarioId, 7);
      expect(completa.referenciaId, 8);
      expect(completa.fecha, isNotNull);
      expect(completa.leido, isTrue);
      expect(
        Notificacion.fromJson({
          'id': 1,
          'usuario_id': 3,
          'referencia_id': 4,
          'fecha': 'inválida',
        }).fecha,
        isNull,
      );
    },
  );

  test(
    'perfil acepta claves alternativas, fechas y calcula edad con cumpleaños',
    () {
      final empty = UsuarioDeportista.fromJson({});
      expect(empty.nombreCompleto, '');
      expect(empty.edad, isNull);
      final now = DateTime.now();
      final usuario = UsuarioDeportista.fromJson({
        'id': 7,
        'authId': 'u7',
        'nombre': 'Ana',
        'apellidos': 'Pérez',
        'estado': '1',
        'nivelHabilidad': 'intermedio',
        'fecha_nacimiento': DateTime(now.year - 20, 1, 1),
        'created_at': '2026-01-01',
        'deportes_favoritos': ['Fútbol', 2],
      });
      expect(usuario.nombreCompleto, 'Ana Pérez');
      expect(usuario.edad, 20);
      expect(usuario.authId, 'u7');
      expect(usuario.estado, 1);
      expect(usuario.deportesFavoritos, ['Fútbol', '2']);
      final diciembre = UsuarioDeportista.fromJson({
        'fecha_nacimiento': '${now.year - 20}-12-31',
        'auth_id': 'u8',
        'estado': 2,
        'nivel_habilidad': 'alto',
      });
      expect(diciembre.edad, now.month == 12 && now.day == 31 ? 20 : 19);
      expect(diciembre.estado, 2);
    },
  );

  test(
    'usuarios, conversación y mensajes conservan estado y valores predeterminados',
    () {
      final user = ChatUser.fromJson({'id': 'a', 'nombre': 'Ana'});
      expect(ChatUser.fromJson(user.toJson()).isOnline, isFalse);
      final stamp = Timestamp.fromDate(DateTime(2026, 12, 3));
      final json = <String, dynamic>{
        'participant_ids': ['a', 'b'],
        'participants': {
          'a': user.toJson(),
          'b': {'id': 'b', 'nombre': 'Beto'},
        },
        'admin_only': true,
        'admin_id': 'a',
        'is_admin_channel': true,
        'created_at': stamp,
        'updated_at': stamp,
        'last_message_time': stamp,
        'unread_count': {'b': 2},
      };
      final conversation = Conversation.fromJson(json, 'c1');
      expect(conversation.participants['a']!.nombre, contains('GameOn'));
      expect(conversation.getOtherUser('a')!.id, 'b');
      expect(conversation.getUnreadCountForUser('b'), 2);
      expect(conversation.getUnreadCountForUser('x'), 0);
      expect(
        Conversation.fromJson(conversation.toJson(), 'c1').toJson(),
        conversation.toJson(),
      );
      final simple = Conversation.fromJson({
        'participants': {'a': user.toJson()},
      }, 'c2');
      expect(simple.getOtherUser('a')!.id, 'a');
      expect(simple.toJson()['last_message_time'], isNull);
      for (final type in ['text', 'image', 'system', 'desconocido']) {
        final message = Message.fromJson({
          'conversation_id': 'c1',
          'sender_id': 'a',
          'sender_nombre': 'Ana',
          'content': 'Hola',
          'type': type,
          'timestamp': stamp,
        }, 'm1');
        expect(
          message.type,
          type == 'desconocido'
              ? MessageType.text
              : MessageType.values.byName(type),
        );
        expect(message.toJson()['content'], 'Hola');
        expect(message.isRead, isFalse);
      }
      final conRol = Message(
        id: 'm2',
        conversationId: 'c1',
        senderId: 'a',
        senderNombre: 'Ana',
        content: 'Hola',
        timestamp: stamp.toDate(),
        role: 'user',
      );
      expect(conRol.toJson()['role'], 'user');
    },
  );

  test('validadores rechazan nombre y confirmación ausentes', () {
    expect(AuthFormValidators.nombre(null), isNotNull);
    expect(AuthFormValidators.confirmarContrasena(null, '123456'), isNotNull);
    expect(AuthFormValidators.confirmarContrasena('', '123456'), isNotNull);
  });
}
