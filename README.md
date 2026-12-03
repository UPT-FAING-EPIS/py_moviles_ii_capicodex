# GameOn Network

## Examen práctico Unidad III — Tipo 2: cobertura con umbral

Repositorio de entrega: [mayrafc/SM2_ExamenUnidad3](https://github.com/mayrafc/SM2_ExamenUnidad3).
Aplicación evaluada: `gameon_mobile/`. Workflow nuevo: `.github/workflows/coverage.yml`.
Los workflows existentes `ci.yml` y `reprogramacion-sql.yml` se conservan.

### Implementación y archivos afectados

| Archivo | Función |
|---|---|
| `.github/workflows/coverage.yml` | Pruebas completas en Ubuntu al hacer push a main o abrir/actualizar un PR hacia main; resumen, HTML, bloqueo y comentario del PR. |
| `scripts/cobertura_por_capa.py` | Lee LCOV, une registros repetidos, filtra generados, calcula porcentajes y devuelve código 1 si una capa incumple. |
| `scripts/umbrales_cobertura.json` | Umbral de dominio y revisión inmutable de la aplicación original para medir los pisos de las otras capas. |
| `scripts/incluir_fuentes_cobertura.py` | Importa temporalmente todas las bibliotecas para incluir también código sin pruebas en el denominador. No crea pruebas de comportamiento ni las sustituye. |
| `scripts/test_cobertura_por_capa.py` | Verifica porcentajes, límites, exclusiones y rechazo de reportes vacíos con datos sintéticos, sin presentarlos como cobertura real. |
| `gameon_mobile/test/domain/modelos_test.dart` | Pruebas con aserciones de reservas, horarios, instituciones, áreas, perfiles, notificaciones, conversaciones, mensajes y validadores. |
| `gameon_mobile/lib/features/perfil/views/perfil_view/authenticated/perfil_authenticated_view.dart` | Elimina una comprobación de tipo redundante que causaba un warning en el CI existente. |
| `gameon_mobile/lib/features/perfil/viewmodels/perfil_viewmodel.dart` | Añade llaves a dos condicionales señalados por el análisis del CI, conservando su comportamiento. |
| `.gitignore` | Excluye cachés de Python. |
| `README.md` | Documenta implementación, verificación y evidencias pendientes. |

### Clasificación adaptada a la arquitectura MVVM de GameOn

| Capa | Rutas | Umbral |
|---|---|---|
| Dominio | `lib/features/**/models/` y `auth_form_validators.dart` | 80 %; las pruebas nuevas buscan superar este valor. |
| Datos | `lib/**/services/` (salvo el validador) y `lib/core/config/` | Porcentaje de la revisión fija, redondeado hacia abajo. |
| Presentación | Resto de `lib/`: vistas, widgets, viewmodels, temas y entrada de la app | Porcentaje de la revisión fija, redondeado hacia abajo. |

Se excluyen `*.g.dart`, `*.freezed.dart`, `*.gr.dart`, `firebase_options.dart` y registradores generados.
La serialización de las entidades se cuenta en dominio porque está implementada en los modelos actuales.
No se mueve lógica entre carpetas para mejorar artificialmente el porcentaje.

### Medición anterior, umbrales y resultado actual

El entorno local de edición bloquea los sockets que necesita `flutter test`, por lo que aquí no se han
obtenido porcentajes reales ni se afirma que la aplicación ya supera el umbral.
Para obtener mediciones reproducibles, el workflow descarga en `antes/` la revisión original de GameOn
indicada en `scripts/umbrales_cobertura.json`, instala dependencias y ejecuta sus pruebas con cobertura.
Se fija Flutter 3.47.4 en ambas mediciones. El repositorio de esa revisión es el proyecto original,
no AppBanca ni PeruFest, y se descarga únicamente para medir el estado anterior.

El primer reporte muestra la cobertura anterior; a partir de ese LCOV se calculan una sola vez por
ejecución los pisos enteros de datos y presentación en un archivo temporal `umbrales.json`.
La revisión anterior es fija: borrar pruebas del PR no cambia estos pisos.
Después se ejecutan **todas** las pruebas de la versión actual y se exige dominio >= 80 % y
las otras capas >= sus pisos. Una capa sin líneas medibles también produce error.
Solo la medición histórica usa `--report-only`, pues sirve para documentar el estado previo;
el paso que decide la aceptación actual siempre exige los umbrales y propaga el error.

En Actions, el resumen contiene ambas tablas. El artefacto `cobertura-gameon` contiene los LCOV,
los resúmenes, los umbrales medidos y el HTML actual en `gameon_mobile/coverage/html/index.html`.
Descarga y descomprime el artefacto para abrir el HTML. El job separado de comentario tiene
`pull-requests: write`; el job de pruebas solo puede leer el contenido. El comentario se actualiza
también cuando el umbral falla, e incluye la capa, el porcentaje y el mínimo requerido.
Los PR de forks no reciben comentarios con permisos de escritura; la demostración del examen
se realiza con una rama del mismo repositorio.

### Comprobación local en PowerShell

Con Python 3 y Flutter disponibles y con permisos normales para ejecutar pruebas:

```powershell
python -m unittest discover -s scripts -p "test_*.py" -v
Set-Location gameon_mobile
flutter pub get
flutter test --coverage --reporter expanded
```

Para aplicar los pisos exactos medidos en Actions, descarga `umbrales.json` del artefacto y ejecuta
desde la raíz del repositorio:

```powershell
python scripts/cobertura_por_capa.py gameon_mobile/coverage/lcov.info --thresholds RUTA/umbrales.json
```

La medición oficial usa el inventario temporal del workflow. Una ejecución local sin ese inventario
puede omitir bibliotecas nunca importadas por las pruebas y no debe usarse como evidencia global.

### Pasos que requieren GitHub y evidencias del examen

1. Subir este proyecto a la rama `main` de `mayrafc/SM2_ExamenUnidad3`, conservando `.github/`
   y excluyendo `build`, `.dart_tool` y `.gradle`. No se ha hecho commit ni push desde esta sesión.
2. Abrir [Actions → Coverage](https://github.com/mayrafc/SM2_ExamenUnidad3/actions/workflows/coverage.yml).
   El primer push debe originar la ejecución. Revisar el job **Cobertura**, ambas tablas del resumen
   y el artefacto **cobertura-gameon**. Confirmar dominio superior al 80 % con el reporte real.
3. En **Settings → Rules → Rulesets** (o **Branches**), proteger `main`, exigir pull request y el
   status check **Cobertura**, activar la regla y evitar excepciones de bypass para la demostración.
   El check aparece para seleccionarlo después de su primera ejecución. Esta configuración no
   puede activarse mediante un archivo YAML del repositorio y aún requiere configurarse en GitHub.
4. Crear la rama `test/quitar-pruebas`, borrar `gameon_mobile/test/domain/modelos_test.dart`, subir
   esa rama y abrir un PR hacia `main`. Verificar en el reporte que dominio baja del 80 %; si no baja,
   retirar también pruebas de dominio adicionales en esa rama. Capturar check rojo, mensaje y
   comentario. No fusionar la versión sin pruebas.
5. Restaurar las pruebas en la misma rama y subir otro commit. Capturar el mismo PR en verde,
   su comentario actualizado y el bloqueo/desbloqueo de la fusión por la regla de protección.
6. Para la evidencia formal antes/después con enlaces a ejecuciones distintas, conservar el enlace
   del PR sin las pruebas y el enlace posterior con las pruebas restauradas; la tabla histórica de
   cada ejecución permite además comparar con el código original. La ejecución roja es deliberada.
7. Confirmar la última ejecución de todos los workflows en `main` en verde, comprobar la app y
   el login en emulador/dispositivo, armar `SI988-EXPRAC-U3-ApellidoNombre.pdf` con capturas y
   sustento de 2 a 4 oraciones por captura, y convocar al docente para la validación en vivo.

La protección de main, el PR rojo/verde, las ejecuciones remotas, el emulador y el PDF aún no son
evidencias realizadas. Los enlaces se completan después de subir los cambios. No se ocultaron
errores de pruebas ni se desactivaron reglas de análisis para aprobar el pipeline.

Verificación realizada en esta sesión: cinco pruebas del script aprobadas; YAML parseado y eventos,
runner y permisos comprobados; análisis Dart de los archivos Dart modificados sin incidencias;
cuatro comprobaciones directas de modelos ejecutadas sin Flutter. El análisis de toda la aplicación
detectó dos advertencias y 123 avisos informativos preexistentes; se corrigieron la advertencia del
archivo de perfil y los dos avisos de condicionales que revisa el CI existente. Quedan avisos
anteriores en otras partes de la app.

Aplicación móvil orientada a deportistas amateur que busca facilitar la búsqueda de instalaciones deportivas, consulta de disponibilidad, coordinación de actividades y gestión de reservas desde un solo lugar.

Proyecto desarrollado para el curso **SI-988 · Soluciones Móviles II** de la Escuela Profesional de Ingeniería de Sistemas de la Universidad Privada de Tacna.

---

## Información del proyecto

| Campo | Detalle |
|---|---|
| Proyecto | GameOn Network |
| Equipo | GameOn Team |
| Curso | SI-988 · Soluciones Móviles II |
| Universidad | Universidad Privada de Tacna |
| Facultad | Facultad de Ingeniería |
| Escuela | Ingeniería de Sistemas |
| Modalidad | Aplicación móvil |
| Estado | En desarrollo |

---

## Problema

Actualmente, los deportistas amateur pueden encontrar dificultades para localizar instalaciones deportivas, conocer su disponibilidad, comparar alternativas y coordinar actividades.

La información suele encontrarse dispersa entre redes sociales, llamadas telefónicas, grupos de mensajería, recomendaciones y consultas directas a los establecimientos.

Esto puede generar pérdida de tiempo, dificultad para coordinar partidos y poca visibilidad sobre las instalaciones deportivas disponibles.

---

## Propuesta de solución

**GameOn Network** busca centralizar la información relacionada con actividades e instalaciones deportivas mediante una aplicación móvil.

La aplicación permitirá progresivamente:

- Visualizar instalaciones deportivas cercanas.
- Buscar espacios según el deporte.
- Consultar información de las instalaciones.
- Revisar horarios y disponibilidad.
- Gestionar reservas.
- Consultar las reservas realizadas.
- Recibir notificaciones y recordatorios.
- Facilitar la coordinación entre deportistas.

Como funcionalidad futura se contempla permitir la creación de partidos abiertos para encontrar otros jugadores interesados en participar.

---

## ¿Por qué una aplicación móvil?

GameOn Network requiere capacidades propias de los dispositivos móviles que permiten mejorar la experiencia del usuario.

Entre ellas se consideran:

- Geolocalización.
- Visualización de instalaciones cercanas mediante mapas.
- Notificaciones.
- Acceso desde cualquier lugar.
- Uso durante el desplazamiento del usuario.
- Posible integración futura con cámara y otras capacidades del dispositivo.

Estas características permiten justificar el desarrollo de una aplicación móvil frente a una solución exclusivamente web.

---

## Público objetivo

El público objetivo principal está compuesto por:

**Deportistas amateur de Tacna** que practican fútbol, vóley, básquet, pádel u otras disciplinas y requieren encontrar instalaciones o coordinar actividades deportivas.

También se considera como usuario del sistema al:

**Administrador de una instalación deportiva**, encargado de registrar y gestionar información relacionada con sus espacios deportivos.

---

## MVP

Para mantener un alcance viable durante el curso, el producto mínimo viable contempla inicialmente:

1. Registro e inicio de sesión.
2. Perfil básico del usuario.
3. Visualización de instalaciones deportivas.
4. Geolocalización y mapa.
5. Búsqueda y filtros por deporte.
6. Información de cada instalación.
7. Consulta de disponibilidad.
8. Reserva de instalaciones.
9. Consulta de reservas realizadas.
10. Notificaciones y recordatorios.

Las funcionalidades adicionales serán evaluadas de acuerdo con el avance de los sprints.

---

## Equipo Scrum

| Integrante | Rol Scrum | Área principal |
|---|---|---|
| Sebastián Fuentes | Product Owner | Desarrollo móvil y diseño UI/UX |
| Gabriela Gutierrez | Scrum Master | Backend y base de datos |
| Mayra Chire | Developer | Pruebas e integración |

---

## Organización del repositorio

```text
pro_moviles_ii_capicodex/
│
├── .github/
│   └── workflows/
│       └── ci.yml
│
├── app/
│
├── docs/
│   ├── arquitectura/
│   ├── decisiones/
│   ├── entorno/
│   ├── equipo/
│   │   ├── EQUIPO.md
│   │   └── ACUERDOS.md
│   │
│   ├── evidencias/
│   │   └── S01/
│   │
│   ├── producto/
│   │   ├── LEAN_CANVAS.md
│   │   ├── VALIDACION.md
│   │   └── VISION.md
│   │
│   └── sprints/
│
├── src/
├── test/
├── .gitignore
├── CONTRIBUTING.md
└── README.md
