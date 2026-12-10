# Cho'lApp (`app_chol`)
![cholapp](assets/image/background/img_splash.webp)

Aplicación móvil educativa e interactiva orientada a la **enseñanza, preservación y revitalización de la lengua indígena Ch'ol** hablada en el estado de Tabasco, México.

Combina exploración en mapas 2D (motor **Flame**), actividades lúdicas por módulos temáticos, una sección cultural bilingüe (*Explora*), un asistente lingüístico con **IA (Google Gemini)** acotado al corpus oficial Ch'ol, y una arquitectura **Offline-First** con base de datos local **SQLite/Drift** y respaldo opcional en la nube (**Google OAuth 2.0 + API PHP/MySQL**).

---

## Tabla de Contenidos

1. [Arquitectura y Características Principales](#arquitectura-y-características-principales)
2. [Stack Tecnológico y Versiones](#stack-tecnológico-y-versiones)
3. [Requisitos Previos](#requisitos-previos)
4. [Estructura de Directorios](#estructura-de-directorios)
5. [Instalación y Configuración Local](#instalación-y-configuración-local)
6. [Configuración de Servicios Externos (Google OAuth 2.0 y Gemini)](#configuración-de-servicios-externos-google-oauth-20-y-gemini)
7. [Despliegue del Backend (`/api` y Base de Datos MySQL)](#despliegue-del-backend-api-y-base-de-datos-mysql)
8. [Comandos de Ejecución, Pruebas y Compilación](#comandos-de-ejecución-pruebas-y-compilación)

---

## Arquitectura y Características Principales

El proyecto sigue una arquitectura por capas inspirada en **MVVM + Clean Architecture** con gestión de estado reactiva mediante **Riverpod** y persistencia **Offline-First**:

- **Flujo Offline-First (Drift / SQLite):**
  - Al iniciar por primera vez, la app crea automáticamente un perfil local en modo **Invitado** dentro de `app_chol_progreso.sqlite` (`PerfilUsuario` y `ProgresoActividades`).
  - Todo el progreso de actividades y edición de perfil se guarda primero de forma local, permitiendo usar la app completa sin internet ni cuenta vinculada.
  - **Regla estricta de sincronización:** Si el usuario está en modo invitado/local o no cuenta con una sesión válida de Google (`@gmail.com`), toda lectura y escritura remota hacia el servidor queda bloqueada.
- **Sincronización Bidireccional en la Nube (HostGator + Google OAuth 2.0):**
  - **Paso A (Verificación):** Al iniciar sesión con Google, el cliente envía el `id_token` a `api/auth_check.php`, donde el servidor lo valida contra Google y consulta si la cuenta existe en MySQL.
  - **Paso B (Recuperación automática):** Si la cuenta ya existe en MySQL, descarga el perfil y las actividades guardadas y sobrescribe/restaura la base local Drift, actualizando de inmediato los providers de UI (`profileProvider`, `puntajeTotalProvider`, `resumenModuloProvider`, `actividadesCompletadasProvider`).
  - **Paso C (Registro inicial):** Si la cuenta es nueva en el servidor, crea el registro en MySQL y sube el progreso local actual como primer respaldo (`api/sync.php`).
  - **Paso D (Sincronización continua):** Con sesión activa de Google, cada actividad completada o cambio en el perfil dispara una sincronización automática en segundo plano hacia `api/sync.php`.
- **Módulos Educativos y Minijuegos 2D (Flame):**
  - 5 módulos temáticos con mapas interactivos en `BaseMapaWorld` y sensores de casas (`HouseSensor`):
    1. *Mi familia y yo* (`familia`, 7 actividades)
    2. *El lugar donde vivo* (`dondeVivo`, 6 actividades)
    3. *Mi escuela* (`escuela`, 5 actividades)
    4. *Gustos y Pasatiempos* (`gustosYpasatiempos`, 5 actividades)
    5. *Mi cuerpo* (`miCuerpo`, 5 actividades)
  - Componentes reutilizables de juego: escucha/audio (`actividad_audio.dart`), imagen-audio (`actividad_imagen_audio.dart`), memorama (`actividad_memorama.dart`), relacionar pares (`actividad_relacionar.dart`) y selección de imagen (`actividad_seleccion_imagen.dart`).
- **Sección Explora:** Vistas culturales con soporte de cambio de idioma en *Cultura* y *Comunidades*, además de *Cuentos* y *Gastronomía* cargados desde JSON locales en `assets/data/`.
- **Asistente Lingüístico con IA (`ChatbotRemoteDatasource`):** Chat integrado mediante `google_generative_ai` (modelo `gemini-3.5-flash-lite`) instruido con el vocabulario léxico/sintáctico de los 5 módulos y las fichas culturales oficiales en `assets/data/`.

---

## Stack Tecnológico y Versiones

### Entorno y SDKs (verificados en el proyecto)

| Componente | Versión / Configuración |
| :--- | :--- |
| **Aplicación** | `app_chol` (`1.0.0+1`) |
| **Flutter SDK** | `3.47.0` |
| **Dart SDK** | `>=3.13.0 <4.0.0` (probado con `3.13.0`) |
| **Android `applicationId`** | `com.educacion.chol.app_chol` |
| **Android `compileSdk` / `minSdk` / `targetSdk`** | Delegados a `flutter.compileSdkVersion`, `flutter.minSdkVersion`, `flutter.targetSdkVersion` |
| **Android NDK** | `28.2.13676358` |
| **Android Gradle Plugin (AGP)** | `9.1.0` |
| **Kotlin Gradle Plugin** | `2.4.0` |
| **Gradle Wrapper** | `9.3.1` |
| **Java / JVM Target** | `JavaVersion.VERSION_17` (`JVM_17`) |
| **Backend Web** | Apache (`.htaccess` + `mod_rewrite`), PHP `>=8.0` con PDO y cURL (verificado con PHP `8.4.28`) |
| **Base de Datos Remota** | MySQL / InnoDB (`utf8mb4_unicode_ci`) en HostGator |

### Dependencias de `pubspec.yaml` (y versiones resueltas en `pubspec.lock`)

| Paquete | Restricción (`pubspec.yaml`) | Versión resuelta (`pubspec.lock`) | Propósito |
| :--- | :--- | :--- | :--- |
| `flame` | `^1.18.0` | `1.38.2` | Motor de videojuegos 2D para mapas y menú animado |
| `flame_audio` | `^2.12.2` | `2.12.2` | Reproducción de música y audios de vocabulario |
| `drift` | `^2.18.0` | `2.35.3` | ORM reactivo sobre SQLite local |
| `sqlite3_flutter_libs` | `^0.5.2` | `0.5.42` | Binarios nativos SQLite para Android |
| `path_provider` | `any` | `2.1.6` | Rutas locales de documentos y avatares |
| `flutter_riverpod` | `^2.6.1` | `2.6.1` | Gestión de estado, inyección de dependencias y streams |
| `google_sign_in` | `^7.2.0` | `7.2.0` | Autenticación OAuth 2.0 real con Google |
| `google_generative_ai` | `^0.4.7` | `0.4.7` | Cliente oficial para chatbot con Gemini |
| `http` | `^1.6.0` | `1.6.0` | Peticiones HTTP hacia la API PHP en HostGator |
| `flutter_dotenv` | `^5.2.1` | `5.2.1` | Carga de variables de entorno desde `.env` |
| `image_picker` | `^1.2.4` | `1.2.4` | Selección de avatar personalizado desde galería |
| `uuid` | `^4.6.0` | `4.6.0` | Generación de UUID local para perfil invitado |
| `cupertino_icons` | `^1.0.8` | `1.0.8` | Iconografía estilo iOS |

### Dependencias de desarrollo (`dev_dependencies`)

| Paquete | Restricción (`pubspec.yaml`) | Versión resuelta (`pubspec.lock`) | Propósito |
| :--- | :--- | :--- | :--- |
| `flutter_test` | `sdk: flutter` | SDK | Framework de pruebas unitarias y de widgets |
| `flutter_lints` | `^6.0.0` | `6.0.0` | Reglas de análisis estático |
| `flutter_launcher_icons` | `^0.14.1` | `0.14.4` | Generación de ícono adaptativo (`assets/image/logo_app.webp`) |
| `build_runner` | `^2.4.13` | `2.17.1` | Ejecutor de generación de código |
| `drift_dev` | `^2.18.0` | `2.35.2` | Generador de `app_database.g.dart` para Drift |

---

## Requisitos Previos

- **Flutter SDK `3.47.0`** (con Dart `3.13+`) configurado en el `PATH`.
- **Android Studio** / Android SDK con NDK `28.2.13676358` y herramientas **ADB** (`platform-tools`).
- **JDK 17** configurado para compilación Gradle.
- **Cuenta de Google Cloud Console** para configurar OAuth 2.0 (cliente Android + cliente Web) y obtener la clave de Gemini API.
- **Hosting Apache con PHP 8.x (PDO MySQL + cURL) y MySQL/phpMyAdmin** (probado para despliegue en HostGator/cPanel).

---

## Estructura de Directorios

```text
app_chol/
├── android/                        # Configuración nativa Android (Gradle 9.3.1, AGP 9.1.0, Manifest)
│   ├── app/
│   │   ├── build.gradle.kts        # applicationId com.educacion.chol.app_chol y firma
│   │   └── src/main/AndroidManifest.xml
│   ├── build.gradle.kts
│   ├── gradle.properties
│   └── settings.gradle.kts
├── api/                            # Backend PHP + PDO para HostGator (subir a public_html/api/)
│   ├── .htaccess                   # Bloquea config.php/helpers.php y reenvía cabecera Authorization
│   ├── auth_check.php              # Paso A/B: valida id_token y recupera progreso remoto si existe
│   ├── config.php                  # Credenciales MySQL y GOOGLE_CLIENT_ID
│   ├── helpers.php                 # CORS, PDO, validación de Google tokeninfo y utilidades UTC
│   └── sync.php                    # Paso C/D: registro inicial y upsert transaccional de actividades
├── assets/                         # Recursos empaquetados (declarados en pubspec.yaml)
│   ├── audio/                      # Música de menú y audios de palabras en Ch'ol
│   ├── data/                       # Corpus JSON de los 5 módulos, cultura, cuentos y gastronomía
│   ├── font/                       # Fuentes tipográficas
│   ├── image/                      # Fondos, avatares, elementos de mapa, explora y vocabulario
│   └── video/                      # Recursos de video
├── lib/
│   ├── core/                       # AudioManager, BrightnessManager y overlay global de brillo
│   ├── data/
│   │   ├── datasources/            # ChatbotRemoteDatasource (Gemini + corpus JSON)
│   │   ├── local/                  # AppDatabase y código generado (app_database.g.dart)
│   │   ├── providers/              # Providers Riverpod (DB, repositorio, sync, puntajes)
│   │   ├── repositories/           # ProgresoRepository y ChatbotRepositoryImpl
│   │   └── services/               # GoogleAuthService, SyncService, SyncCoordinator, AvatarStorageService
│   ├── domain/
│   │   ├── entities/               # ChatMessage, UserProfileEntity
│   │   ├── models/                 # ItemVocabulario
│   │   └── repositories/           # Contratos de repositorio
│   ├── ui/
│   │   ├── core/                   # BaseMapaScreen, PlayerComponent y botones animados
│   │   ├── game_canvas/            # MenuGame, BaseMapaWorld, HouseSensor, MapWrapper (Flame)
│   │   ├── screens/                # Home, Splash, Ajustes, Chat AI, Explora, Módulos y Perfil
│   │   ├── themes/                 # Estilos visuales
│   │   └── widgets/                # Widgets compartidos (PerfilAvatarWidget)
│   └── main.dart                   # Punto de entrada: carga .env, orientación horizontal y ProviderScope
├── sql/                            # Scripts SQL para phpMyAdmin en HostGator
│   ├── schema.sql                  # Creación inicial de tablas usuarios y progreso_actividades
│   └── migration_hostgator.sql     # Migración segura ALTER TABLE si las tablas ya existían
├── test/                           # Pruebas automatizadas
│   ├── sync_coordinator_test.dart  # Pruebas de validación @gmail.com, modo invitado y flujo A/B/C/D
│   └── widget_test.dart            # Archivo base de pruebas de Flutter
├── web/                            # Plantilla web de Flutter
├── .env                            # Variables de entorno locales (incluido como asset en pubspec.yaml)
└── pubspec.yaml                    # Metadatos, dependencias y declaración de assets
```

---

## Instalación y Configuración Local

1. **Clonar el repositorio:**
   ```bash
   git clone <URL_DEL_REPOSITORIO>
   cd app_chol
   ```

2. **Instalar dependencias de Flutter:**
   ```bash
   flutter pub get
   ```

3. **Regenerar archivos de Drift (solo si modificas tablas o columnas en `lib/data/local/app_database.dart`):**
   ```bash
   dart run build_runner build --delete-conflicting-outputs
   ```

4. **Configurar variables de entorno en `.env`:**
   Crea o edita el archivo `.env` en la raíz del proyecto (este archivo está declarado como asset en `pubspec.yaml` para cargarse en tiempo de ejecución). **Nunca subas claves reales a repositorios públicos**:
   ```env
   GEMINI_API_KEY=TU_GEMINI_API_KEY_AQUI
   GOOGLE_SERVER_CLIENT_ID=TU_WEB_CLIENT_ID.apps.googleusercontent.com
   ```
   - `GEMINI_API_KEY`: clave usada por `ChatbotRemoteDatasource`.
   - `GOOGLE_SERVER_CLIENT_ID`: **Web Client ID** de Google Cloud Console requerido por `google_sign_in` en Android para emitir el `idToken`.

---

## Configuración de Servicios Externos (Google OAuth 2.0 y Gemini)

### 1. Obtener la huella digital SHA-1 de Android
Desde la carpeta `android/`, ejecuta el reporte de firmas de Gradle:
```powershell
cd android
.\gradlew signingReport
```
Copia el valor `SHA1` correspondiente a `Variant: debug` (para desarrollo local) y, cuando publiques en producción, genera y registra también el `SHA1` de tu keystore de `release` / Google Play App Signing.

### 2. Crear credenciales en Google Cloud Console
1. Ingresa a [Google Cloud Console](https://console.cloud.google.com/) y selecciona o crea tu proyecto.
2. Configura la **Pantalla de consentimiento de OAuth (OAuth consent screen / Branding & Audience)**:
   - Tipo de usuario: **External**.
   - Alcances: `openid`, `userinfo.email`, `userinfo.profile`.
   - Mientras la app esté en estado *Testing*, agrega las cuentas `@gmail.com` de prueba en **Test users** (o publícala a *In production*).
3. En **APIs y servicios → Credenciales → Crear credenciales → ID de cliente de OAuth 2.0**, crea **dos** clientes dentro del mismo proyecto:
   - **Cliente Android:**
     - Nombre del paquete: `com.educacion.chol.app_chol`
     - Huella SHA-1: la obtenida con `gradlew signingReport`
   - **Cliente Aplicación web (Web application):**
     - Copia el **ID de cliente** generado (`TU_WEB_CLIENT_ID.apps.googleusercontent.com`) y colócalo en:
       - `.env` → `GOOGLE_SERVER_CLIENT_ID`
       - `api/config.php` → `'google_client_id'`
4. Para el chatbot, genera tu clave en **Google AI Studio / Gemini API** y colócala en `GEMINI_API_KEY` dentro de `.env`.

---

## Despliegue del Backend (`/api` y Base de Datos MySQL)

### 1. Base de datos en phpMyAdmin (HostGator)
1. En cPanel → **MySQL Databases**, crea la base de datos y el usuario con todos los privilegios.
2. Abre **phpMyAdmin**, selecciona tu base de datos y ejecuta [sql/schema.sql](sql/schema.sql) para crear las tablas `usuarios` y `progreso_actividades`.
3. Si las tablas ya existían previamente sin columnas de sincronización, ejecuta [sql/migration_hostgator.sql](sql/migration_hostgator.sql).

### 2. Configuración y subida a `public_html/api/`
1. Edita `api/config.php` con tus credenciales reales antes de subirlo (no subas credenciales reales a Git):
   ```php
   return [
       'db_host' => getenv('CHOLAPP_DB_HOST') ?: 'localhost',
       'db_port' => getenv('CHOLAPP_DB_PORT') ?: '3306',
       'db_name' => getenv('CHOLAPP_DB_NAME') ?: 'TU_BD_HOSTGATOR',
       'db_user' => getenv('CHOLAPP_DB_USER') ?: 'TU_USUARIO_MYSQL',
       'db_pass' => getenv('CHOLAPP_DB_PASS') ?: 'TU_PASSWORD_MYSQL',
       'google_client_id' => getenv('CHOLAPP_GOOGLE_CLIENT_ID')
           ?: 'TU_WEB_CLIENT_ID.apps.googleusercontent.com',
       'google_allowed_client_ids' => [],
       'cors_allowed_origin' => '*',
       'app_debug' => false,
   ];
   ```
2. Sube por FTP o Administrador de Archivos de cPanel dentro de `public_html/api/` los siguientes 5 archivos:
   - `api/.htaccess` (protege `config.php` y `helpers.php`, desactiva listado de directorios y reenvía `Authorization`)
   - `api/config.php`
   - `api/helpers.php`
   - `api/auth_check.php`
   - `api/sync.php`

> Verifica que la URL base configurada en `lib/data/services/sync_service.dart` apunte a tu dominio en HTTPS (por defecto `https://nuestralenguacholdetabasco.com/api`).

### 3. Resumen de Endpoints disponibles (`POST`, `application/json`)

| Endpoint | Propósito | Autenticación | Respuestas clave |
| :--- | :--- | :--- | :--- |
| `POST /api/auth_check.php` | **Paso A y B:** Verifica si la cuenta Google existe en MySQL; si existe, devuelve perfil y todas sus actividades. | `id_token` (JSON o `Bearer`) validado en Google `tokeninfo` (`@gmail.com`) | `200` (`existe: true/false`), `400`, `401`, `405`, `500` |
| `POST /api/sync.php` | **Paso C y D:** Crea el usuario nuevo o actualiza perfil y realiza `UPSERT` transaccional en `progreso_actividades`. | `id_token` (JSON o `Bearer`) validado en Google `tokeninfo` (`@gmail.com`) | `200` (`actividades_procesadas`), `400`, `401`, `405`, `500` |

---

## Comandos de Ejecución, Pruebas y Compilación

### Ejecutar en dispositivo físico o emulador
```bash
flutter clean
flutter pub get
flutter run
```
*(Si modificaste `.env`, ejecuta `flutter clean` antes de correr/compilar para asegurar que el asset actualizado se empaquete).*

### Análisis estático y pruebas unitarias
```bash
# Análisis estático de código Dart
flutter analyze

# Pruebas de sincronización y reglas de negocio (Drift en memoria + MockClient HTTP)
flutter test test/sync_coordinator_test.dart
```

### Verificar sintaxis PHP del backend (si tienes PHP en local)
```bash
php -l api/config.php
php -l api/helpers.php
php -l api/auth_check.php
php -l api/sync.php
```

### Generar APK de producción
> Nota: En `android/app/build.gradle.kts`, la configuración `release` actualmente usa `signingConfig = signingConfigs.getByName("debug")`. Antes de publicar en Play Store, configura tu propio `key.properties` / keystore de lanzamiento y registra su SHA-1 en Google Cloud Console.

```bash
flutter build apk --release
```
El APK generado se ubicará en `build/app/outputs/flutter-apk/app-release.apk`.
