import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:salatime/service/cloud/phone_cloud_backup.dart';
import 'package:salatime/view/screens/account/account_recovery_screen.dart';

/// Says where readings and settings are kept. There is nothing to turn on:
/// the phone's own backup carries them.
class PhoneBackupCard extends StatelessWidget {
  const PhoneBackupCard({super.key});

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: Icon(
            Icons.cloud_done_outlined,
            color: Theme.of(context).colorScheme.primary,
          ),
          title: Text('backup_title'.tr),
          subtitle: Text(
            PhoneCloudBackup.supported
                ? 'backup_icloud'.tr
                : 'backup_google'.tr,
          ),
        ),
        TextButton(
          key: const ValueKey('recover_former_account'),
          onPressed: () => Get.to(
            () => const AccountRecoveryScreen(),
            routeName: '/accountRecovery',
          ),
          child: Text('recovery_title'.tr),
        ),
      ],
    ),
  );
}
