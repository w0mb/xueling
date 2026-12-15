import 'package:material_ui/material_ui.dart';

import 'session.dart';
import 'translations.dart';

Future<void> openAuth(BuildContext context, Session session) =>
    Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => AuthPage(session)));

class AuthPage extends StatefulWidget {
  final Session session;
  const AuthPage(this.session, {super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  bool registering = false;
  bool hidden = true;
  bool attempted = false;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit(Future<void> Function() action) async {
    if (widget.session.busy) return;
    FocusScope.of(context).unfocus();
    setState(() => attempted = true);
    await action();
    if (mounted && widget.session.signedIn) Navigator.pop(context);
  }

  void credentials() {
    if (form.currentState!.validate()) {
      submit(
        () => widget.session.loginWithEmail(
          email.text,
          password.text,
          register: registering,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.words;
    final session = widget.session;
    const green = Color(0xff184942);
    return ListenableBuilder(
      listenable: session,
      builder: (context, child) {
        final busy = session.busy;
        return PopScope(
          canPop: !busy,
          child: Scaffold(
            appBar: AppBar(title: Text(tr('appTitle'))),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: AutofillGroup(
                      child: Form(
                        key: form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Align(
                              alignment: Alignment.centerLeft,
                              child: Icon(
                                Icons.landscape_outlined,
                                size: 52,
                                color: green,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              tr(registering ? 'newAccount' : 'signIn'),
                              style: const TextStyle(
                                fontSize: 31,
                                fontWeight: FontWeight.bold,
                                color: green,
                              ),
                            ),
                            const SizedBox(height: 24),
                            TextFormField(
                              controller: email,
                              enabled: !busy,
                              decoration: InputDecoration(
                                labelText: tr('email'),
                                border: const OutlineInputBorder(),
                              ),
                              autofillHints: const [AutofillHints.email],
                              autocorrect: false,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                              validator: (s) =>
                                  RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                      .hasMatch(s!.trim())
                                  ? null
                                  : tr('emailInvalid'),
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: password,
                              enabled: !busy,
                              obscureText: hidden,
                              enableSuggestions: false,
                              autocorrect: false,
                              autofillHints: [
                                registering
                                    ? AutofillHints.newPassword
                                    : AutofillHints.password,
                              ],
                              decoration: InputDecoration(
                                labelText: tr('password'),
                                border: const OutlineInputBorder(),
                                helperText: registering
                                    ? tr('passwordLength')
                                    : null,
                                suffixIcon: IconButton(
                                  onPressed: () =>
                                      setState(() => hidden = !hidden),
                                  tooltip: tr(
                                    hidden ? 'showPassword' : 'hidePassword',
                                  ),
                                  icon: Icon(
                                    hidden
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                              validator: (s) =>
                                  s!.length >= 8 && s.length <= 128
                                  ? null
                                  : tr('passwordLength'),
                              onFieldSubmitted: (_) => credentials(),
                            ),
                            const SizedBox(height: 16),
                            if (attempted && session.message != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  tr(session.message!),
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            if (busy)
                              const LinearProgressIndicator()
                            else ...[
                              FilledButton(
                                onPressed: credentials,
                                style: FilledButton.styleFrom(
                                  backgroundColor: green,
                                  minimumSize: const Size.fromHeight(50),
                                ),
                                child: Text(
                                  tr(registering ? 'register' : 'signIn'),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  form.currentState?.reset();
                                  setState(() {
                                    registering = !registering;
                                    attempted = false;
                                    hidden = true;
                                  });
                                },
                                child: Text(
                                  tr(
                                    registering ? 'haveAccount' : 'needAccount',
                                  ),
                                ),
                              ),
                              const Divider(height: 28),
                              OutlinedButton(
                                onPressed: () =>
                                    submit(session.loginWithGoogle),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(50),
                                ),
                                child: Text(tr('googleLogin')),
                              ),
                              TextButton(
                                onPressed: () => submit(session.login),
                                child: Text(tr('legacyLogin')),
                              ),
                            ],
                          ],
                        ),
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
