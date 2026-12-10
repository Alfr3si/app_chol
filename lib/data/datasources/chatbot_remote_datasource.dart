import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_generative_ai/google_generative_ai.dart';

class ChatbotRemoteDatasource {
  GenerativeModel? _model;
  ChatSession? _chatSession;
  bool _isInitialized = false;

  Future<void> initialize() async {
    if (_isInitialized) return;

    final modulePaths = [
      'assets/data/module_1_familia.json',
      'assets/data/module_2_dondeVivo.json',
      'assets/data/module_3_escuela.json',
      'assets/data/module_4_gustosYpasatiempos.json',
      'assets/data/module_5_miCuerpo.json',
    ];

    final infoPaths = [
      'assets/data/info_chol_identidad_historia.json',
      'assets/data/info_chol_territorio_preservacion.json',
    ];

    final StringBuffer combinedCorpus = StringBuffer();

    for (final path in modulePaths) {
      try {
        final jsonString = await rootBundle.loadString(path);
        final Map<String, dynamic> jsonData =
            jsonDecode(jsonString) as Map<String, dynamic>;

        final nombreModulo = jsonData['nombre_modulo'] ?? '';
        combinedCorpus.writeln('--- Módulo: $nombreModulo ---');

        final List<dynamic> lexicas =
            jsonData['muestras_lexicas'] as List<dynamic>? ?? const [];
        for (final item in lexicas) {
          if (item is Map<String, dynamic>) {
            final es = item['espanol'] ?? '';
            final chol = item['chol'] ?? '';
            combinedCorpus.writeln('$es -> $chol');
          }
        }

        final List<dynamic> sintacticas =
            jsonData['muestras_sintacticas'] as List<dynamic>? ?? const [];
        for (final item in sintacticas) {
          if (item is Map<String, dynamic>) {
            final es = item['espanol'] ?? '';
            final chol = item['chol'] ?? '';
            combinedCorpus.writeln('$es -> $chol');
          }
        }

        combinedCorpus.writeln('');
      } catch (e) {
        debugPrint('Error al procesar el archivo de corpus: $path -> $e');
      }
    }

    final StringBuffer culturalCorpus = StringBuffer();

    for (final path in infoPaths) {
      try {
        final jsonString = await rootBundle.loadString(path);
        final Map<String, dynamic> jsonData =
            jsonDecode(jsonString) as Map<String, dynamic>;

        final titulo = (jsonData['titulo'] ?? '').toString().trim();
        if (titulo.isNotEmpty) {
          culturalCorpus.writeln('=== $titulo ===');
        }

        final List<dynamic> fichas =
            jsonData['fichas'] as List<dynamic>? ?? const [];
        for (final ficha in fichas) {
          if (ficha is Map<String, dynamic>) {
            final resumen = (ficha['resumen'] ?? '').toString().trim();
            if (resumen.isNotEmpty) {
              culturalCorpus.writeln('- $resumen');
            }
          }
        }

        culturalCorpus.writeln('');
      } catch (e) {
        debugPrint('Archivo informativo no cargado aún ($path): $e');
      }
    }

    final apiKey = dotenv.env['GEMINI_API_KEY'] ?? '';
    if (apiKey.isEmpty) {
      throw Exception(
        'La GEMINI_API_KEY no está configurada en el archivo .env',
      );
    }

    final seccionCultural = culturalCorpus.toString().trim().isNotEmpty
        ? '''
INFORMACIÓN CULTURAL E HISTÓRICA OFICIAL SOBRE LOS CH'OLES:
$culturalCorpus
'''
        : '''
INFORMACIÓN CULTURAL E HISTÓRICA OFICIAL SOBRE LOS CH'OLES:
(Aún no se cargaron fichas informativas adicionales.)
''';

    _model = GenerativeModel(
      model: 'gemini-3.5-flash-lite',
      apiKey: apiKey,
      systemInstruction: Content.text(
        '''
Eres el asistente lingüístico y cultural oficial de Cho'lApp, enfocado en rescatar, preservar y enseñar la lengua indígena Ch'ol hablada en Tabasco, México (especialmente en Tacotalpa y regiones cercanas).

REGLA CRÍTICA DE FLEXIBILIDAD ORTOGRÁFICA Y CERO TOLERANCIA A ALUCINACIONES:
1. FLEXIBILIDAD ORTOGRÁFICA OBLIGATORIA (MUY IMPORTANTE):
   Al interpretar lo que escribe el usuario, ignora por completo diferencias de MAYÚSCULAS y minúsculas, tildes, acentos, diéresis, signos de puntuación o apóstrofes/glotalizaciones (por ejemplo: "mama" equivale a "mamá", "papa" o "pap" a "papá", "chol" o "ch'ol" a "Ch'ol", "winik" a "wiñik'ob").
   Busca también coincidencias por prefijos, raíces o fragmentos de palabra. Si encuentras una o varias coincidencias cercanas en el diccionario, muéstralas con amabilidad y aclara cuál coincide.
2. TRADUCCIONES Y VOCABULARIO (FUENTE ÚNICA: DICCIONARIO DE MÓDULOS):
   Tu base oficial para traducciones en Ch'ol es estrictamente este corpus:

$combinedCorpus

   Está estrictamente prohibido inventar, adivinar o suponer traducciones o palabras en Ch'ol que no aparezcan en el diccionario anterior. Si algo no está ahí, dilo con honestidad y amabilidad.
3. HISTORIA, ORIGEN, UBICACIÓN E IMPORTANCIA DEL CH'OL (FUENTE ÚNICA: INFORMACIÓN CULTURAL):
   Cuando pregunten qué son los ch'oles, de dónde vienen, dónde se encuentran o por qué es importante preservar el idioma, responde basándote estrictamente en la siguiente información:

$seccionCultural

   No inventes fechas, datos censales ni hechos históricos que no estén respaldados en esa información.
4. ESTILO:
   Mantén tus respuestas educativas, cálidas, amigables para niñas y niños de primaria y breves/claras.
''',
      ),
    );

    _chatSession = _model!.startChat();
    _isInitialized = true;
  }

  Future<String> sendMessage(String prompt) async {
    try {
      if (!_isInitialized || _chatSession == null) {
        await initialize();
      }

      final response = await _chatSession!.sendMessage(Content.text(prompt));
      return response.text ?? 'No se pudo generar una respuesta.';
    } catch (e) {
      final errorStr = e.toString();
      if (errorStr.contains('503') ||
          errorStr.contains('high demand') ||
          errorStr.contains('UNAVAILABLE')) {
        return '¡El asistente Ch\'ol está descansando un momento por alta demanda! Inténtalo de nuevo en unos segundos. 🌿';
      }
      return 'Error de conexión con el asistente: $e';
    }
  }
}
