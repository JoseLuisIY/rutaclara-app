import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Reconocimiento de voz para buscar destino hablando en vez de escribir.
/// Usa el motor de reconocimiento de voz que ya trae el celular (el mismo
/// tipo de motor del sistema que usa `flutter_tts` para hablar), sin
/// servidor ni costo.
class SpeechService {
  final _speech = stt.SpeechToText();
  bool _initialized = false;

  /// Pide permiso de micrófono (si hace falta) y prepara el motor de voz.
  /// Devuelve false si el celular no tiene reconocimiento de voz o el
  /// usuario negó el permiso.
  Future<bool> initialize() async {
    if (_initialized) return true;
    _initialized = await _speech.initialize();
    return _initialized;
  }

  /// Empieza a escuchar. Llama a [onResult] con el texto reconocido cada
  /// vez que cambia (incluye resultados parciales, para que se vea
  /// escribirse en vivo mientras se habla), y a [onDone] cuando el motor
  /// de voz termina de escuchar (silencio o resultado final).
  Future<void> listen({
    required ValueChanged<String> onResult,
    required VoidCallback onDone,
  }) async {
    // Busca algún locale en español que el celular tenga instalado (puede
    // ser es_PE, es_ES, es_MX, etc.); si no encuentra ninguno, usa el
    // idioma por defecto del sistema en vez de fallar.
    final locales = await _speech.locales();
    final spanishLocale = locales
        .map((locale) => locale.localeId)
        .where((id) => id.startsWith('es'))
        .cast<String?>()
        .firstWhere((_) => true, orElse: () => null);

    await _speech.listen(
      onResult: (result) {
        onResult(result.recognizedWords);
        if (result.finalResult) onDone();
      },
      listenOptions: stt.SpeechListenOptions(
        localeId: spanishLocale,
        partialResults: true,
        cancelOnError: true,
      ),
    );
  }

  Future<void> stop() => _speech.stop();
}
