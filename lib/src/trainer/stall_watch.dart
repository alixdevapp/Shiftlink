// Trainer muet : il reste connecté mais n'envoie plus rien en pleine sortie.
//
// Code écrit pour ShiftLink. On ne relance la connexion que si le cycliste pédalait
// à la dernière trame : un trainer qui se tait à l'arrêt (roue immobile) est laissé tranquille.

class StallWatch {
  /// Silence au-delà duquel le trainer est considéré comme bloqué.
  static const silence = Duration(seconds: 15);

  DateTime? _last;
  bool _moving = false;

  /// Une trame vient d'arriver. [moving] : cadence ou puissance au-dessus de zéro.
  void data({required bool moving, required DateTime now}) {
    _last = now;
    _moving = moving;
  }

  /// Le trainer se tait depuis [silence] alors que le cycliste pédalait.
  bool stalled(DateTime now) {
    final last = _last;
    return last != null && _moving && now.difference(last) >= silence;
  }

  /// Nouvelle connexion : on repart de zéro.
  void reset() {
    _last = null;
    _moving = false;
  }
}
