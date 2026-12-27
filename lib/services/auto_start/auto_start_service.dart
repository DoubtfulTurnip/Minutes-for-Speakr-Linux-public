import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Windows: talks to the native `speakr/autostart` MethodChannel (a per-user
/// `HKCU\\...\\Run` value). Linux: writes an XDG autostart entry in
/// `~/.config/autostart`. Other platforms are a no-op.
class AutoStartService {
  AutoStartService();

  static const _channel = MethodChannel('speakr/autostart');

  bool get supported => Platform.isWindows || Platform.isLinux;

  File get _linuxEntry {
    final home = Platform.environment['HOME'] ?? '';
    final base = Platform.environment['XDG_CONFIG_HOME'] ?? p.join(home, '.config');
    return File(p.join(base, 'autostart', 'minutes-for-speakr.desktop'));
  }

  Future<bool> isEnabled() async {
    if (Platform.isLinux) return _linuxEntry.existsSync();
    if (!supported) return false;
    final result = await _channel.invokeMethod<bool>('isEnabled');
    return result ?? false;
  }

  Future<bool> setEnabled(bool value) async {
    if (Platform.isLinux) {
      final f = _linuxEntry;
      if (!value) {
        if (f.existsSync()) f.deleteSync();
        return true;
      }
      f.parent.createSync(recursive: true);
      f.writeAsStringSync('[Desktop Entry]\n'
          'Type=Application\n'
          'Name=Minutes for Speakr\n'
          'Exec=env GDK_BACKEND=x11 ${Platform.resolvedExecutable}\n'
          'Icon=minutes-for-speakr\n'
          'Terminal=false\n'
          'X-GNOME-Autostart-enabled=true\n');
      return true;
    }
    if (!supported) return false;
    final result = await _channel.invokeMethod<bool>('setEnabled', value);
    return result ?? false;
  }
}
