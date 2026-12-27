import 'package:flutter/material.dart';

import '../../browser/browsing_data.dart';
import '../../browser/home_widget.dart';
import '../../browser/passwords.dart';
import '../../browser/spaces.dart';
import '../../browser/tabs.dart';
import '../../core/account.dart';
import '../../core/api.dart';
import '../../core/native.dart';
import '../../core/passcode.dart';
import '../../core/settings.dart';
import '../../widgets/common.dart';
import '../../widgets/ad_level_tile.dart';
import '../../widgets/passcode.dart';
import 'family_screen.dart';
import 'login_screen.dart';
import 'passwords_screen.dart';
import 'remote_screen.dart';
import 'spaces_screen.dart';
import 'widgets_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Account.instance, Passcode.instance, HomeWidgets.instance, Spaces.instance]),
    builder: (context, _) {
      final account = Account.instance;
      final passcode = Passcode.instance;
      const chevron = Icon(Icons.chevron_right_rounded);
      void push(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
      return PageScaffold(
        title: 'Cài đặt',
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Section(
              title: 'Tài khoản',
              footer: 'Dùng chung với các ứng dụng khác trong hệ thống.',
              children: [
                if (account.loggedIn) ...[
                  ListTile(
                    leading: const Icon(Icons.account_circle_rounded),
                    title: Text(account.name ?? ''),
                    subtitle: Text(account.email ?? ''),
                  ),
                  ListTile(
                    leading: const Icon(Icons.tv_rounded),
                    title: const Text('TV của tôi'),
                    trailing: chevron,
                    onTap: () => push(const DevicesScreen()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.family_restroom_rounded),
                    title: const Text('Gia đình'),
                    subtitle: const Text('Người cùng điều khiển TV'),
                    trailing: chevron,
                    onTap: () => push(const FamilyScreen()),
                  ),
                  ListTile(
                    leading: Icon(Icons.logout_rounded, color: Theme.of(context).colorScheme.error),
                    title: const Text('Đăng xuất'),
                    onTap: () async {
                      if (!await confirmDialog(
                        'Đăng xuất?',
                        'Trang yêu thích vẫn còn trong tài khoản. Lịch sử và tab trên máy này được giữ lại.'
                            '${Spaces.instance.items.isEmpty ? '' : '\n\nCác space được gỡ khỏi máy này cùng tab, lịch sử và phiên đăng nhập trong đó.'}'
                            '${Passwords.instance.syncing ? '\n\nMật khẩu đã đồng bộ sẽ được gỡ khỏi máy này, vẫn còn trong tài khoản.' : ''}'
                            '${Passwords.instance.unsent ? ' Có thay đổi chưa gửi được, nếu mất mạng sẽ bị mất.' : ''}',
                        ok: 'Đăng xuất',
                      )) {
                        return;
                      }
                      navigatorKey.currentState?.popUntil((r) => r.isFirst);
                      await signOut();
                    },
                  ),
                ] else
                  ListTile(
                    leading: const Icon(Icons.login_rounded),
                    title: const Text('Đăng nhập'),
                    subtitle: const Text('Để điều khiển TV, đồng bộ trang yêu thích và space'),
                    trailing: chevron,
                    onTap: () => push(const LoginScreen()),
                  ),
              ],
            ),
            Section(
              title: 'Giao diện',
              footer: 'Màu mặc định dùng cho space Chung. Mỗi space khác có màu riêng, đổi trong "Sửa space".',
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Màu mặc định', style: TextStyle(fontSize: 16)),
                      const SizedBox(height: 10),
                      ColorChoices(
                        const [Space.defaultColor, ...Space.colors],
                        selected: Space.general.color,
                        onChanged: (c) async {
                          try {
                            await Spaces.instance.setColor(c == Space.defaultColor ? null : c);
                          } on ApiException catch (e) {
                            toast(e.message);
                          }
                        },
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.widgets_rounded),
                  title: const Text('Widget'),
                  subtitle: Text(HomeWidgets.instance.of(Spaces.instance.current.id).label),
                  trailing: chevron,
                  onTap: () => push(const WidgetsScreen()),
                ),
              ],
            ),
            if (!Native.isDesktop)
              Section(
                title: 'Trang web',
                footer: 'Chỉ áp dụng trên máy này. Đổi riêng từng tab bằng nút "Bản máy tính" / "Bản di động".',
                children: [
                  StatefulBuilder(
                    builder: (context, setState) => SwitchListTile(
                      secondary: Icon(Icons.desktop_windows_rounded, color: Theme.of(context).colorScheme.primary),
                      title: const Text('Luôn mở bản máy tính'),
                      subtitle: const Text('Trang web coi máy này là máy tính'),
                      value: Tabs.desktopSites,
                      onChanged: (on) async {
                        final done = Tabs.instance.setDesktopSites(on);
                        setState(() {});
                        await done;
                        if (context.mounted) setState(() {});
                      },
                    ),
                  ),
                ],
              ),
            Section(
              title: 'Khóa ứng dụng',
              footer: 'Mã khóa của riêng điện thoại này. Mã của TV đặt trong màn Điều khiển TV.',
              children: [
                SwitchListTile(
                  secondary: Icon(Icons.lock_rounded, color: Theme.of(context).colorScheme.primary),
                  title: const Text('Khóa bằng mã'),
                  value: passcode.enabled,
                  onChanged: (on) async {
                    if (on) {
                      if (await setupPasscode(context)) {
                        toast('Đã bật khóa ứng dụng');
                      }
                    } else if (await verifyPasscode(context)) {
                      await passcode.clear();
                    }
                  },
                ),
                if (passcode.enabled) ...[
                  ListTile(
                    leading: const Icon(Icons.password_rounded),
                    title: const Text('Đổi mã'),
                    trailing: chevron,
                    onTap: () async {
                      if (await verifyPasscode(context) && context.mounted && await setupPasscode(context)) {
                        toast('Đã đổi mã khóa');
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.timer_rounded),
                    title: const Text('Tự khóa khi rời app'),
                    trailing: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: passcode.lockAfter,
                        onChanged: (v) async {
                          if (v == null) return;
                          try {
                            await passcode.setLockAfter(v);
                          } on ApiException catch (e) {
                            toast(e.message);
                          }
                        },
                        items: [
                          for (final e in Passcode.lockAfterOptions.entries)
                            DropdownMenuItem(value: e.key, child: Text(e.value)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            Section(
              title: 'Quyền riêng tư',
              children: [
                ListTile(
                  leading: const Icon(Icons.key_rounded),
                  title: const Text('Mật khẩu'),
                  subtitle: const Text('Đã lưu, tự động điền, đồng bộ'),
                  trailing: chevron,
                  onTap: () => openPasswords(context),
                ),
                if (Native.hasAdBlock)
                  StatefulBuilder(
                    builder: (context, setState) => AdLevelTile(
                      value: Settings.instance.adLevel ?? 0,
                      onChanged: (v) async {
                        try {
                          if (Account.instance.loggedIn) await Settings.instance.save({'ad_level': v});
                        } on ApiException catch (e) {
                          toast(e.message);
                          return;
                        }
                        await Settings.instance.applyAdLevel(v);
                        if (context.mounted) setState(() {});
                        toast('Tải lại trang đang mở để áp dụng hết');
                      },
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_rounded),
                  title: const Text('Xóa dữ liệu duyệt web'),
                  subtitle: const Text('Lịch sử, tab, cookie, bộ nhớ đệm'),
                  onTap: () async {
                    if (!await confirmDialog(
                      'Xóa dữ liệu duyệt web?',
                      'Bạn sẽ bị đăng xuất khỏi các trang web và mọi tab sẽ đóng.',
                      ok: 'Xóa',
                      danger: true,
                    )) {
                      return;
                    }
                    await clearBrowsingData();
                    toast('Đã xóa dữ liệu duyệt web');
                  },
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
