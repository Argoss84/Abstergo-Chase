import 'dart:async';

import 'package:broken_veil_protocol/app/providers.dart';
import 'package:broken_veil_protocol/features/auth/domain/auth_messages.dart';
import 'package:broken_veil_protocol/features/auth/presentation/login_page.dart';
import 'package:broken_veil_protocol/shared/widgets/app_page_body.dart';
import 'package:broken_veil_protocol/shared/widgets/privacy_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum AccountAccessFlow { signUp, resetPassword }

class AccountAccessPage extends ConsumerStatefulWidget {
  const AccountAccessPage({
    super.key,
    required this.flow,
    this.initialUsername = '',
    this.confirmation = false,
  });

  static const registerPath = '/register';
  static const resetPath = '/reset-password';
  final AccountAccessFlow flow;
  final String initialUsername;
  final bool confirmation;

  @override
  ConsumerState<AccountAccessPage> createState() => _AccountAccessPageState();
}

class _AccountAccessPageState extends ConsumerState<AccountAccessPage> {
  final _formKey = GlobalKey<FormState>();
  late final _username = TextEditingController(text: widget.initialUsername);
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeatPassword = TextEditingController();
  final _code = TextEditingController();
  late bool _confirmation = widget.confirmation;
  bool _hidePassword = true;
  bool _usernameLocked = false;
  bool _minimumAgeConfirmed = false;
  int _resendSeconds = 0;
  Timer? _resendTimer;
  String? _notice;
  bool get _signUp => widget.flow == AccountAccessFlow.signUp;

  @override
  void initState() {
    super.initState();
    ref.read(authControllerProvider).clearError();
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _resendSeconds--);
      if (_resendSeconds == 0) timer.cancel();
    });
  }

  void _returnToLogin(String message) {
    ref.read(authControllerProvider).clearError();
    context.go(
      Uri(
        path: LoginPage.routePath,
        queryParameters: {
          'username': _username.text.trim(),
          'message': message,
        },
      ).toString(),
    );
  }

  Future<void> _submit() async {
    final auth = ref.read(authControllerProvider);
    if (auth.isSubmitting || !_formKey.currentState!.validate()) return;
    setState(() => _notice = null);
    if (!_confirmation) {
      if (_signUp) {
        final confirmed = await auth.signUp(
          username: _username.text,
          email: _email.text,
          password: _password.text,
        );
        if (!mounted || confirmed == null) return;
        _password.clear();
        _repeatPassword.clear();
        if (confirmed) {
          _returnToLogin('Votre compte est créé. Vous pouvez vous connecter.');
          return;
        }
      } else {
        if (!await auth.requestPasswordReset(_username.text) || !mounted) {
          return;
        }
      }
      setState(() {
        _confirmation = true;
        _usernameLocked = true;
        _notice = _signUp
            ? 'Un code a été envoyé à votre adresse e-mail. Pensez à vérifier les courriers indésirables.'
            : 'Si ce compte existe et possède un e-mail confirmé, un code de récupération a été envoyé.';
      });
      _startResendCooldown();
      return;
    }
    final success = _signUp
        ? await auth.confirmSignUp(username: _username.text, code: _code.text)
        : await auth.confirmPasswordReset(
            username: _username.text,
            code: _code.text,
            password: _password.text,
          );
    if (!mounted || !success) return;
    _password.clear();
    _repeatPassword.clear();
    TextInput.finishAutofillContext(shouldSave: false);
    _returnToLogin(
      _signUp
          ? 'Votre e-mail est confirmé. Vous pouvez vous connecter.'
          : 'Votre mot de passe a été modifié. Vous pouvez vous connecter.',
    );
  }

  Future<void> _resend() async {
    if (_resendSeconds > 0 || _username.text.trim().isEmpty) return;
    final auth = ref.read(authControllerProvider);
    final success = _signUp
        ? await auth.resendSignUpCode(_username.text)
        : await auth.requestPasswordReset(_username.text);
    if (!mounted) return;
    // Cool down failed requests too, to avoid repeated email delivery attempts.
    _startResendCooldown();
    if (success) {
      setState(
        () => _notice =
            'Un nouveau code a été demandé. Utilisez le dernier reçu.',
      );
    }
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    for (final controller in [
      _username,
      _email,
      _password,
      _repeatPassword,
      _code,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) {
        final busy = auth.isSubmitting;
        final showPassword = _signUp ? !_confirmation : _confirmation;
        return Scaffold(
          appBar: AppBar(
            title: Text(_signUp ? 'Créer un compte' : 'Mot de passe oublié'),
          ),
          body: AppPageBody(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AutofillGroup(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AppSectionHeading(
                            title: _confirmation
                                ? 'Vérifiez votre e-mail'
                                : _signUp
                                ? 'Rejoignez votre équipe'
                                : 'Retrouvez votre compte',
                            subtitle: _confirmation
                                ? 'Saisissez le code reçu par e-mail.'
                                : _signUp
                                ? 'Choisissez un nom de joueur et une adresse e-mail pour confirmer votre compte.'
                                : 'Indiquez votre nom de joueur ou votre e-mail confirmé.',
                          ),
                          const SizedBox(height: 24),
                          if (_notice != null) ...[
                            AppNotice(message: _notice!),
                            const SizedBox(height: 16),
                          ],
                          if (auth.error != null) ...[
                            AppNotice(message: auth.error!, isError: true),
                            const SizedBox(height: 16),
                          ],
                          TextFormField(
                            controller: _username,
                            enabled: !busy,
                            readOnly: _usernameLocked,
                            autofillHints: const [AutofillHints.username],
                            autocorrect: false,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: _signUp && !_confirmation
                                  ? 'Nom de joueur'
                                  : 'Nom de joueur ou e-mail',
                            ),
                            validator: _signUp && !_confirmation
                                ? validatePlayerName
                                : (value) => value?.trim().isNotEmpty == true
                                      ? null
                                      : 'Renseignez votre identifiant.',
                          ),
                          if (_signUp && !_confirmation) ...[
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _email,
                              enabled: !busy,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              autocorrect: false,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                labelText: 'Adresse e-mail',
                              ),
                              validator: validateEmail,
                            ),
                          ],
                          if (_confirmation) ...[
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _code,
                              enabled: !busy,
                              keyboardType: TextInputType.number,
                              autofillHints: const [AutofillHints.oneTimeCode],
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(6),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Code de vérification',
                              ),
                              validator: (value) =>
                                  RegExp(
                                    r'^\d{6}$',
                                  ).hasMatch(value?.trim() ?? '')
                                  ? null
                                  : 'Saisissez les 6 chiffres du code.',
                            ),
                          ],
                          if (showPassword) ...[
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _password,
                              enabled: !busy,
                              obscureText: _hidePassword,
                              autofillHints: const [AutofillHints.newPassword],
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                labelText: _signUp
                                    ? 'Mot de passe'
                                    : 'Nouveau mot de passe',
                                helperText:
                                    'Au moins $minimumPasswordLength caractères.',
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
                              validator: validateNewPassword,
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _repeatPassword,
                              enabled: !busy,
                              obscureText: _hidePassword,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: const InputDecoration(
                                labelText: 'Confirmer le mot de passe',
                              ),
                              validator: (value) => value == _password.text
                                  ? null
                                  : 'Les mots de passe sont différents.',
                            ),
                          ],
                          if (_signUp && !_confirmation) ...[
                            const SizedBox(height: 16),
                            FormField<bool>(
                              validator: (_) => _minimumAgeConfirmed
                                  ? null
                                  : 'Le jeu est réservé aux personnes de 13 ans et plus.',
                              builder: (field) => Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CheckboxListTile(
                                    contentPadding: EdgeInsets.zero,
                                    controlAffinity:
                                        ListTileControlAffinity.leading,
                                    value: _minimumAgeConfirmed,
                                    title: const Text('J’ai au moins 13 ans.'),
                                    subtitle: const Text(
                                      'Si je suis mineur, je dispose de l’accord de mon représentant légal lorsque nécessaire.',
                                    ),
                                    onChanged: busy
                                        ? null
                                        : (value) {
                                            setState(
                                              () => _minimumAgeConfirmed =
                                                  value ?? false,
                                            );
                                            field.didChange(value);
                                          },
                                  ),
                                  if (field.hasError)
                                    Text(
                                      field.errorText!,
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const PrivacyLinks(),
                          ],
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: busy || !auth.isConfigured
                                ? null
                                : _submit,
                            child: Text(
                              busy
                                  ? 'Veuillez patienter…'
                                  : _confirmation
                                  ? _signUp
                                        ? 'Confirmer mon compte'
                                        : 'Enregistrer le mot de passe'
                                  : _signUp
                                  ? 'Créer mon compte'
                                  : 'Recevoir un code',
                            ),
                          ),
                          if (_confirmation)
                            TextButton(
                              onPressed: busy || _resendSeconds > 0
                                  ? null
                                  : _resend,
                              child: Text(
                                _resendSeconds > 0
                                    ? 'Renvoyer un code dans ${_resendSeconds}s'
                                    : 'Renvoyer le code',
                              ),
                            ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () {
                                    auth.clearError();
                                    context.go(LoginPage.routePath);
                                  },
                            child: const Text('Retour à la connexion'),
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
      },
    );
  }
}
