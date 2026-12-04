String signalingErrorMessage(
  dynamic payload, {
  String fallback = 'Erreur',
}) {
  if (payload is Map) {
    final message = payload['message']?.toString().trim();
    if (message != null && message.isNotEmpty) return message;
    final reason = payload['reason']?.toString().trim();
    if (reason != null && reason.isNotEmpty) return reason;
  }
  final raw = payload?.toString().trim();
  if (raw == null || raw.isEmpty) return fallback;
  return raw;
}

bool isTransientVoiceSignalingError(String? message) {
  if (message == null || message.isEmpty) return false;
  return message.contains('Destinataire WebRTC introuvable');
}

String signalingErrorForDisplay(String message) {
  const exceptionPrefix = 'Exception: ';
  final detail = message.startsWith(exceptionPrefix)
      ? message.substring(exceptionPrefix.length)
      : message;
  return switch (detail) {
    'Lobby introuvable.' || 'Lobby not found.' => 'Salon introuvable.',
    'Lobby indisponible.' => 'Salon indisponible.',
    'Lobby introuvable pour démarrer la partie.' =>
      'Salon introuvable pour démarrer la partie.',
    'Lobby introuvable pour resync.' =>
      'Salon introuvable lors de la resynchronisation.',
    'Lobby introuvable pour action.' => 'Salon introuvable pour cette action.',
    'Le host a quitté le lobby' => 'L’organisateur a quitté le salon.',
    'Le host a quitté la partie' => 'L’organisateur a quitté la partie.',
    'Non autorisé à rejoindre en tant que host.' =>
      'Vous ne pouvez pas rejoindre en tant qu’organisateur.',
    'Seul le host peut modifier les roles.' =>
      'Seul l’organisateur peut modifier les rôles.',
    'Seul le host peut modifier les paramètres.' =>
      'Seul l’organisateur peut modifier les paramètres.',
    _ => message,
  };
}
