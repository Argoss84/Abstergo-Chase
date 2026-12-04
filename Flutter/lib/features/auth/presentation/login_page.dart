import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/core/logging/app_logger.dart';
import 'package:broken_veil_protocol/features/auth/presentation/account_access_page.dart';
import 'package:broken_veil_protocol/shared/widgets/app_page_body.dart';
import 'package:broken_veil_protocol/shared/widgets/privacy_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:broken_veil_protocol/features/diagnostics/presentation/error_journal_page.dart';
import 'package:go_router/go_router.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.initialUsername = '', this.message});

  final String initialUsername;
  final String? message;

  static const String routePath = '/login';
  static const String routeName = 'login';

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isSubmittingLocal = false;
  bool _hidePassword = true;
  String? _lastShownAuthError;

  @override
  void initState() {
    super.initState();
    _usernameController.text = widget.initialUsername;
  }

  @override
  void didUpdateWidget(covariant LoginPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialUsername != oldWidget.initialUsername) {
      _usernameController.text = widget.initialUsername;
    }
  }

  void _openAccess(String path, {bool confirmation = false}) {
    ref.read(authControllerProvider).clearError();
    context.push(
      Uri(
        path: path,
        queryParameters: {
          'username': _usernameController.text.trim(),
          if (confirmation) 'confirmation': 'true',
        },
      ).toString(),
    );
  }

  void _showInfo(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  void _showAuthError(String message) {
    final friendlyMessage = _buildFriendlyCredentialsMessage(message);
    if (friendlyMessage == null) {
      _showInfo(message);
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return AlertDialog(
          titlePadding: const EdgeInsets.fromLTRB(24, 16, 8, 0),
          title: Row(
            children: [
              const Expanded(child: Text('Échec de connexion')),
              IconButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                icon: const Icon(Icons.close),
                tooltip: 'Fermer',
              ),
            ],
          ),
          content: Text(friendlyMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Fermer'),
            ),
          ],
        );
      },
    );
  }

  String? _buildFriendlyCredentialsMessage(String message) {
    final normalized = message.toLowerCase();
    final isCredentialsError =
        normalized.contains('notauthorizedexception') ||
        normalized.contains('incorrect username or password') ||
        normalized.contains('incorrect username/password') ||
        normalized.contains('user does not exist') ||
        normalized.contains('usernotfoundexception') ||
        normalized.contains('password attempts exceeded');
    if (!isCredentialsError) {
      return null;
    }
    return 'Le nom d’utilisateur ou le mot de passe est incorrect. '
        'Vérifiez vos identifiants Cognito puis réessayez.';
  }

  Future<void> _submitLogin() async {
    if (_isSubmittingLocal) return;
    setState(() {
      _isSubmittingLocal = true;
    });
    try {
      final auth = ref.read(authControllerProvider);
      if (!auth.isConfigured) {
        _showInfo('Configuration Cognito manquante.');
        return;
      }
      final username = _usernameController.text.trim();
      final password = _passwordController.text;
      if (username.isEmpty || password.isEmpty) {
        _showInfo('Renseignez utilisateur et mot de passe avant de continuer.');
        return;
      }
      await auth.signIn(username: username, password: password);
      if (mounted && auth.usernameAwaitingConfirmation != null) {
        _openAccess(AccountAccessPage.registerPath, confirmation: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmittingLocal = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final isSubmitting = _isSubmittingLocal || auth.isSubmitting;
    if (auth.error == null || auth.error!.isEmpty) {
      _lastShownAuthError = null;
    }
    if (!isSubmitting &&
        auth.error != null &&
        auth.error!.isNotEmpty &&
        auth.error != _lastShownAuthError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showAuthError(auth.error!);
      });
      _lastShownAuthError = auth.error;
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Connexion'),
            if (AppLogger.appVersion.isNotEmpty)
              Text(
                'Version ${AppLogger.appVersion}',
                style: Theme.of(context).textTheme.labelSmall,
              ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: () => context.push(ErrorJournalPage.routePath),
            icon: const Icon(Icons.bug_report_outlined),
            tooltip: 'Journal des erreurs',
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Card(
                  child: Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const AppSectionHeading(
                              title: 'Bienvenue',
                              subtitle:
                                  'Connectez-vous pour retrouver votre équipe.',
                              icon: Icons.shield_outlined,
                            ),
                            const SizedBox(height: 24),
                            OutlinedButton.icon(
                              onPressed: isSubmitting
                                  ? null
                                  : () => _openAccess(
                                      AccountAccessPage.registerPath,
                                    ),
                              icon: const Icon(Icons.person_add_alt),
                              label: const Text('Créer un compte'),
                            ),
                            const Divider(height: 24),
                            if (widget.message != null) ...[
                              AppNotice(message: widget.message!),
                              const SizedBox(height: 16),
                            ],
                            TextField(
                              controller: _usernameController,
                              enabled: !isSubmitting,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              autocorrect: false,
                              decoration: const InputDecoration(
                                labelText: 'Nom de joueur ou e-mail',
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              controller: _passwordController,
                              enabled: !isSubmitting,
                              obscureText: _hidePassword,
                              autofillHints: const [AutofillHints.password],
                              autocorrect: false,
                              enableSuggestions: false,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) async {
                                if (isSubmitting) {
                                  return;
                                }
                                await _submitLogin();
                              },
                              decoration: InputDecoration(
                                labelText: 'Mot de passe',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: _hidePassword
                                      ? 'Afficher le mot de passe'
                                      : 'Masquer le mot de passe',
                                  onPressed: () => setState(
                                    () => _hidePassword = !_hidePassword,
                                  ),
                                  icon: Icon(
                                    _hidePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: isSubmitting ? null : _submitLogin,
                              child: const Text('Se connecter'),
                            ),
                            TextButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => _openAccess(
                                      AccountAccessPage.resetPath,
                                    ),
                              child: const Text('Mot de passe oublié ?'),
                            ),
                            TextButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => _openAccess(
                                      AccountAccessPage.registerPath,
                                      confirmation: true,
                                    ),
                              child: const Text('Confirmer mon adresse e-mail'),
                            ),
                            const PrivacyLinks(),
                          ],
                        ),
                      ),
                      if (isSubmitting)
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.surface.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: const CircularProgressIndicator(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
