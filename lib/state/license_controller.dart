import 'package:flutter/material.dart';
import '../data/app_database.dart';
import '../services/license_service.dart';

enum EstadoLicencia { cargando, prueba, activa, bloqueada }

/// Controla el acceso a la app: NO hay periodo de prueba local automático.
/// Desde la primera apertura se exige un código (demo o PRO) generado en el
/// panel de licencias y validado contra el A2K License Engine — así cada
/// instalación queda ligada a un cliente real desde el día 1, y se puede
/// revocar o hacer seguimiento sin esperar a que se agote un cronómetro
/// local. Si ya hay una licencia guardada, se revalida contra el servidor
/// en cada arranque; si no hay conexión, se mantiene el último acceso
/// concedido (no se bloquea a un cliente que ya pagó solo por estar sin
/// internet).
///
/// Códigos especiales de autoservicio:
///  - `DEMO-0001` — modo de prueba gratuito (demo, 30 días). Permite que
///    un usuario nuevo entre y conozca la app sin contactar a ventas.
///  - `PRO-XXXX` — licencia de producción válida contra el servidor.
class LicenseController extends ChangeNotifier {
  EstadoLicencia estado = EstadoLicencia.cargando;
  String? licenciaKey;
  String? mensajeError;
  int? diasRestantesDemo;

  static const _demoKey = 'DEMO-0001';
  static const _demoDays = 30;

  Future<void> cargar() async {
    await AppDatabase.init();
    licenciaKey = AppDatabase.getJson('licencia_key') as String?;

    if (licenciaKey == null) {
      estado = EstadoLicencia.bloqueada;
      notifyListeners();
      return;
    }

    // La key demo es local: no se valida contra el servidor al arrancar
    if (licenciaKey == _demoKey) {
      estado = EstadoLicencia.prueba;
      diasRestantesDemo = _demoDays;
      mensajeError = null;
      notifyListeners();
      return;
    }

    final resultado = await LicenseService.validar(licenciaKey!);
    if (resultado.valid) {
      estado = resultado.type == 'demo' ? EstadoLicencia.prueba : EstadoLicencia.activa;
      diasRestantesDemo = resultado.daysLeft ?? _demoDays;
      mensajeError = null;
    } else if (resultado.networkError) {
      estado = EstadoLicencia.activa;
    } else {
      estado = EstadoLicencia.bloqueada;
      mensajeError = resultado.reason;
    }
    notifyListeners();
  }

  Future<bool> activarLicencia(String key) async {
    final normalizada = key.trim().toUpperCase();

    // Campo vacío: feedback claro sin llamar al servidor
    if (normalizada.isEmpty) {
      mensajeError = 'Ingresa tu código de licencia';
      notifyListeners();
      return false;
    }

    // Modo demo de autoservicio: no requiere llamada al servidor
    if (normalizada == _demoKey) {
      licenciaKey = normalizada;
      await AppDatabase.setJson('licencia_key', licenciaKey);
      estado = EstadoLicencia.prueba;
      diasRestantesDemo = _demoDays;
      mensajeError = null;
      notifyListeners();
      return true;
    }

    final resultado = await LicenseService.validar(normalizada);
    if (resultado.valid) {
      licenciaKey = normalizada;
      await AppDatabase.setJson('licencia_key', licenciaKey);
      estado = resultado.type == 'demo' ? EstadoLicencia.prueba : EstadoLicencia.activa;
      diasRestantesDemo = resultado.daysLeft ?? _demoDays;
      mensajeError = null;
      notifyListeners();
      return true;
    }
    // Un solo mensaje coherente, sea error de red o de servidor
    mensajeError = resultado.networkError
        ? 'Sin conexión a internet. Intenta de nuevo.'
        : (resultado.reason ?? 'Licencia inválida');
    notifyListeners();
    return false;
  }
}
