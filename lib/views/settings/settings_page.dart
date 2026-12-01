import 'dart:io';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:active_class/widgets/chalk_dialog.dart';
import 'package:active_class/utils/whatsapp_launcher.dart';
import 'package:active_class/utils/firestore_usage.dart';
import 'package:active_class/utils/launch_and_await_return.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:active_class/config/constants.dart';
import 'package:active_class/utils/billing_period.dart';
import 'package:active_class/utils/monthly_report_message.dart';
import 'package:active_class/config/theme.dart';
import 'package:active_class/controllers/theme_controller.dart';
import 'package:active_class/controllers/settings_controller.dart';
import 'package:active_class/controllers/license_controller.dart';
import 'package:active_class/controllers/auth_controller.dart';
import 'package:active_class/controllers/student_controller.dart';
import 'package:active_class/controllers/group_controller.dart';
import 'package:active_class/controllers/exam_controller.dart';
import 'package:active_class/controllers/attendance_controller.dart';
import 'package:active_class/controllers/payment_controller.dart';
import 'package:active_class/controllers/homework_controller.dart';
import 'package:active_class/controllers/dashboard_controller.dart';
import 'package:active_class/views/settings/account_team_screen.dart';
import 'package:active_class/widgets/app_chrome.dart';
import 'package:active_class/widgets/custom_dialogs.dart';
import 'package:active_class/widgets/progress_dialog.dart';
import 'package:active_class/utils/booklet_message.dart';
import 'package:active_class/utils/helpers.dart';
import 'package:active_class/utils/support_contact.dart';
import 'package:active_class/services/database_service.dart';
import 'package:active_class/services/backup_service.dart';
import 'package:active_class/services/team_mode_service.dart';
import 'package:active_class/services/team_settings_service.dart';
import 'package:active_class/services/auth_service.dart';
import 'package:active_class/controllers/google_drive_backup_controller.dart';
import 'package:active_class/services/google_drive_backup_service.dart';
import 'package:active_class/services/auto_backup_service.dart';
import 'package:active_class/models/student_model.dart';
import 'package:active_class/views/license/trial_banner.dart';
import 'package:active_class/widgets/update_dialog.dart';
import 'package:active_class/widgets/hardware_reader_widgets.dart';
import 'package:active_class/views/settings/delete_records_page.dart';
import 'package:active_class/views/settings/wipe_data_page.dart';
import 'package:active_class/views/whatsapp/wa_consent_page.dart';
import 'package:active_class/services/whatsapp_auto_service.dart';
import 'package:active_class/utils/whatsapp_auto_rules.dart';
import 'package:active_class/views/messages/message_templates_page.dart';

import 'package:active_class/views/settings/settings_registry.dart';
import 'package:active_class/views/settings/data_health_page.dart';
import 'package:active_class/views/settings/transfer_suggestions_page.dart';
import 'package:active_class/widgets/whats_new_dialog.dart';

// spec 051 — الشاشة الرئيسية للإعدادات = قائمة فئات. باقي الكود (ودجتس،
// أفعال، حوارات، صفحات الفئات) في ملفات part بنفس الـlibrary (نقل حرفي).
part 'widgets/settings_widgets.dart';
part 'widgets/settings_category_scaffold.dart';
part 'widgets/settings_home_body.dart';
part 'actions/backup_actions.dart';
part 'actions/whatsapp_batch_send.dart';
part 'dialogs/backup_dialogs.dart';
part 'dialogs/parent_portal_tile.dart';
part 'categories/account_team_category.dart';
part 'categories/attendance_category.dart';
part 'categories/billing_category.dart';
part 'categories/whatsapp_category.dart';
part 'categories/wa_auto_category.dart';
part 'categories/followup_category.dart';
part 'categories/appearance_category.dart';
part 'categories/data_category.dart';
part 'categories/about_category.dart';

/// الشاشة الرئيسية للإعدادات: كارت الترخيص + بحث + قائمة الفئات.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: _tk(isDark).page,
      appBar: buildBoardAppBar(context, title: 'الإعدادات'),
      body: _SettingsHomeBody(isDark: isDark),
    );
  }
}
