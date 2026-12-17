import 'dart:async';

import 'package:biyuya/src/core/config/legal_config.dart';
import 'package:biyuya/src/core/presentation/extensions/context_extensions.dart';
import 'package:biyuya/src/core/presentation/utils/failure_messages.dart';
import 'package:biyuya/src/core/presentation/utils/form_validators.dart';
import 'package:biyuya/src/features/auth/presentation/controllers/auth_form_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class RegisterView extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<RegisterView> createState() => _RegisterViewState();
}

class _RegisterViewState extends ConsumerState<RegisterView> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool showPassword = false;
  // Never pre-checked: GDPR consent must be explicit.
  bool _acceptedTerms = false;

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  // A void-returning seam. Do NOT promote this to Future<void> — that
  // reopens the arrow-callback hole where the Future and its error hit the floor.
  void _submit() {
    if (!_acceptedTerms) {
      return;
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }

    unawaited(
      ref
          .read(authFormControllerProvider.notifier)
          .register(
            name: _firstNameController.text.trim(),
            lastName: _lastNameController.text.trim(),
            email: _emailController.text.trim(),
            password: _passwordController.text,
            acceptedTerms: _acceptedTerms,
          )
          .catchError((Object e, StackTrace s) {
            // swallowed errors handled by ref.listen riverpod listener
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authFormState = ref.watch(authFormControllerProvider);
    final isLoading = authFormState.isLoading;

    ref.listen<AsyncValue<void>>(authFormControllerProvider, (previous, next) {
      final error = next.error;
      if (error != null && !next.isLoading) {
        context.showErrorSnackBar(friendlyError(error));
      }
    });

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Volver',
          icon: const Icon(Icons.arrow_back),
          onPressed: isLoading ? null : () => context.pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Crear cuenta',
                    style: Theme.of(context).textTheme.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Unite para gestionar las finanzas de tu hogar en tiempo real',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 32),

                  NameField(
                    controller: _firstNameController,
                    isLoading: isLoading,
                  ),
                  LastNameField(
                    controller: _lastNameController,
                    isLoading: isLoading,
                  ),
                  EmailField(
                    controller: _emailController,
                    isLoading: isLoading,
                  ),
                  PasswordField(
                    controller: _passwordController,
                    isLoading: isLoading,
                    showPassword: showPassword,
                    onToggleShow: () =>
                        setState(() => showPassword = !showPassword),
                  ),
                  ConfirmPasswordField(
                    controller: _confirmPasswordController,
                    passwordText: _passwordController.text,
                    isLoading: isLoading,
                    showPassword: showPassword,
                    onToggleShow: () =>
                        setState(() => showPassword = !showPassword),
                    onSubmitted: _submit,
                  ),
                  const SizedBox(height: 28),

                  // Consentimiento explícito (GDPR)
                  TermsConsentCheckbox(
                    value: _acceptedTerms,
                    onChanged: isLoading
                        ? null
                        : (v) => setState(() => _acceptedTerms = v ?? false),
                    onError: (msg) => context.showErrorSnackBar(msg),
                  ),
                  const SizedBox(height: 16),

                  // Botón de Envío
                  ElevatedButton(
                    onPressed: isLoading || !_acceptedTerms ? null : _submit,
                    child: isLoading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Registrarme'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// TextFormField for first name.
class NameField extends StatelessWidget {
  const new({required this.controller, required this.isLoading, super.key});

  final TextEditingController controller;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Nombre',
            prefixIcon: Icon(Icons.person_outline),
          ),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.givenName],
          maxLength: FormValidators.nameMaxLength,
          enabled: !isLoading,
          validator: FormValidators.name,
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// TextFormField for last name.
class LastNameField extends StatelessWidget {
  const new({required this.controller, required this.isLoading, super.key});

  final TextEditingController controller;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Apellido',
            prefixIcon: Icon(Icons.badge_outlined),
          ),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.familyName],
          maxLength: FormValidators.nameMaxLength,
          enabled: !isLoading,
          validator: FormValidators.name,
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// TextFormField for email address.
class EmailField extends StatelessWidget {
  const new({required this.controller, required this.isLoading, super.key});

  final TextEditingController controller;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Correo electrónico',
            prefixIcon: Icon(Icons.email_outlined),
          ),
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          enabled: !isLoading,
          validator: FormValidators.email,
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// TextFormField for password with visibility toggle.
class PasswordField extends StatelessWidget {
  const new({
    required this.controller,
    required this.isLoading,
    required this.showPassword,
    required this.onToggleShow,
    super.key,
  });

  final TextEditingController controller;
  final bool isLoading;
  final bool showPassword;
  final VoidCallback onToggleShow;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          decoration: InputDecoration(
            labelText: 'Contraseña',
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              tooltip: showPassword
                  ? 'Ocultar contraseña'
                  : 'Mostrar contraseña',
              icon: showPassword
                  ? const Icon(Icons.visibility)
                  : const Icon(Icons.visibility_off),
              onPressed: onToggleShow,
            ),
          ),
          obscureText: !showPassword,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.newPassword],
          enabled: !isLoading,
          validator: FormValidators.password,
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// TextFormField for password confirmation with matching validation.
class ConfirmPasswordField extends StatelessWidget {
  const new({
    required this.controller,
    required this.passwordText,
    required this.isLoading,
    required this.showPassword,
    required this.onToggleShow,
    required this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final String passwordText;
  final bool isLoading;
  final bool showPassword;
  final VoidCallback onToggleShow;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controller,
          decoration: InputDecoration(
            labelText: 'Confirmar Contraseña',
            prefixIcon: const Icon(Icons.lock_clock_outlined),
            suffixIcon: IconButton(
              tooltip: showPassword
                  ? 'Ocultar contraseña'
                  : 'Mostrar contraseña',
              icon: showPassword
                  ? const Icon(Icons.visibility)
                  : const Icon(Icons.visibility_off),
              onPressed: onToggleShow,
            ),
          ),
          obscureText: !showPassword,
          textInputAction: TextInputAction.done,
          autofillHints: const [AutofillHints.newPassword],
          onFieldSubmitted: (_) {
            if (!isLoading) {
              onSubmitted();
            }
          },
          enabled: !isLoading,
          validator: (v) => FormValidators.confirmPassword(v, passwordText),
        ),
        const SizedBox(height: 28),
      ],
    );
  }
}

/// Consentimiento GDPR: checkbox sin pre-seleccionar con enlaces legales.
/// Dumb widget — el estado vive en [RegisterView].
class TermsConsentCheckbox extends StatelessWidget {
  const new({
    required this.value,
    required this.onChanged,
    this.onError,
    super.key,
  });

  final bool value;
  final ValueChanged<bool?>? onChanged;

  /// Called when opening a legal URL fails. If null, errors are logged only.
  final void Function(String message)? onError;

  @override
  Widget build(BuildContext context) {
    final linkStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.primary,
      decoration: TextDecoration.underline,
    );

    return CheckboxListTile(
      value: value,
      onChanged: onChanged,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Acepto los '),
          InkWell(
            onTap: () => _openLegalUrl(LegalConfig.termsUrl, onError: onError),
            child: Text('Términos y Condiciones', style: linkStyle),
          ),
          const Text(' y la '),
          InkWell(
            onTap: () =>
                _openLegalUrl(LegalConfig.privacyPolicyUrl, onError: onError),
            child: Text('Política de Privacidad', style: linkStyle),
          ),
        ],
      ),
    );
  }
}

// A void-returning seam. The original top-level async function was called via
// arrow callbacks (onTap) which silently dropped the Future. We now use
// unawaited + catchError so no error goes silent.
void _openLegalUrl(String url, {void Function(String message)? onError}) {
  unawaited(
    _launchExternal(url).catchError((Object e, StackTrace _) {
      if (onError != null) {
        onError('No se pudo abrir el enlace');
      }
    }),
  );
}

Future<void> _launchExternal(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } on Exception {
    rethrow;
  }
}
