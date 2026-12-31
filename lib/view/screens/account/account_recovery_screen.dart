import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/service/account_recovery.dart';
import 'package:salatime/view/base/custom_app_bar.dart';

/// For people who had an account and changed phones: brings its data here once.
class AccountRecoveryScreen extends StatefulWidget {
  const AccountRecoveryScreen({super.key, this.recovery});
  final AccountRecovery? recovery;

  @override
  State<AccountRecoveryScreen> createState() => _AccountRecoveryScreenState();
}

class _AccountRecoveryScreenState extends State<AccountRecoveryScreen> {
  late final _recovery = widget.recovery ?? AccountRecovery.instance;
  final _email = TextEditingController();
  final _secret = TextEditingController();
  bool _withCode = false, _busy = false, _done = false, _error = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _secret.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    FocusScope.of(context).unfocus();
    if (!AccountRecovery.validEmail(_email.text)) {
      return _show('recovery_invalid_email', error: true);
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
    } on AccountRecoveryException catch (error) {
      _show(error.messageKey, error: true);
    } catch (_) {
      _show('recovery_unavailable', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _show(String key, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = key;
      _error = error;
    });
  }

  Future<void> _sendCode() => _run(() async {
    await _recovery.sendCode(_email.text);
    _secret.clear();
    _withCode = true;
    _show('recovery_code_sent');
  });

  Future<void> _recover() => _run(() async {
    if (_withCode) {
      final code = AccountRecovery.code(_secret.text);
      if (code == null) {
        throw const AccountRecoveryException('recovery_invalid_code');
      }
      await _recovery.recoverWithCode(_email.text, code);
    } else {
      if (_secret.text.isEmpty) {
        throw const AccountRecoveryException('recovery_invalid_credentials');
      }
      await _recovery.recoverWithPassword(_email.text, _secret.text);
    }
    _done = true;
    _show('recovery_done');
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: CustomAppBar(title: 'recovery_title'.tr, isBackButtonExist: true),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!_done) ...[
              Text('recovery_hint'.tr),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('recovery_email'),
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: 'recovery_email'.tr),
              ),
              const SizedBox(height: 12),
              TextField(
                key: ValueKey(
                  _withCode ? 'recovery_code' : 'recovery_password',
                ),
                controller: _secret,
                enabled: !_busy,
                obscureText: !_withCode,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: _withCode ? TextInputType.number : null,
                autofillHints: [
                  _withCode
                      ? AutofillHints.oneTimeCode
                      : AutofillHints.password,
                ],
                onSubmitted: (_) => _recover(),
                decoration: InputDecoration(
                  labelText:
                      (_withCode ? 'recovery_code' : 'recovery_password').tr,
                ),
              ),
            ],
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _message!.tr,
                    style: TextStyle(
                      color: _error ? colors.error : colors.primary,
                    ),
                  ),
                ),
              ),
            if (!_done) ...[
              const SizedBox(height: 20),
              FilledButton(
                key: const ValueKey('recovery_action'),
                onPressed: _busy ? null : _recover,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text('recovery_action'.tr),
              ),
              TextButton(
                key: const ValueKey('recovery_get_code'),
                onPressed: _busy ? null : _sendCode,
                child: Text('recovery_get_code'.tr),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
