// lib/main.dart
// Root entry point for HBL Vault Mobile Flutter app.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'core/auth_provider.dart';
import 'screens/login_screen.dart';
import 'screens/search_screen.dart';
import 'screens/scan_screen.dart';
import 'screens/my_files_screen.dart';
import 'screens/head_overview_screen.dart';
import 'screens/alerts_screen.dart';
import 'screens/connection_check_screen.dart';

void main() {
  runApp(
    ChangeNotifierProvider(
      create: (_) => AuthProvider(),
      child: const HblVaultApp(),
    ),
  );
}

class HblVaultApp extends StatelessWidget {
  const HblVaultApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HBL Vault',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF009B3A),
          secondary: Color(0xFF009B3A),
          surface: Color(0xFF162033),
        ),
        scaffoldBackgroundColor: const Color(0xFF0A1628),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0A1628),
          elevation: 0,
          iconTheme: IconThemeData(color: Colors.white),
          titleTextStyle: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Color(0xFF0E1A2E),
          selectedItemColor: Color(0xFF009B3A),
          unselectedItemColor: Color(0xFF6B7FA3),
          type: BottomNavigationBarType.fixed,
        ),
      ),
      routes: {
        '/connection-check': (_) => const ConnectionCheckScreen(),
      },
      home: const _RootNavigator(),
    );
  }
}

class _RootNavigator extends StatelessWidget {
  const _RootNavigator();

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    if (auth.loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Color(0xFF009B3A))),
      );
    }

    // Locked screen
    if (auth.isLocked) {
      return _LockScreen(reason: auth.lockReason ?? 'Session ended.');
    }

    // Not logged in → Login
    if (!auth.isLoggedIn) {
      return const LoginScreen();
    }

    // Logged in → role-based tab shell
    return _TabShell(user: auth.user!);
  }
}

class _LockScreen extends StatelessWidget {
  final String reason;
  const _LockScreen({required this.reason});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.lock, color: Colors.amber, size: 64),
            const SizedBox(height: 24),
            const Text('Session Locked',
                style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(reason, style: const TextStyle(color: Color(0xFF6B7FA3)), textAlign: TextAlign.center),
            const SizedBox(height: 32),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF009B3A)),
              onPressed: () => context.read<AuthProvider>().clearLock(),
              child: const Text('Log In Again', style: TextStyle(color: Colors.white)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _TabShell extends StatefulWidget {
  final AppUser user;
  const _TabShell({required this.user});
  @override
  State<_TabShell> createState() => _TabShellState();
}

class _TabShellState extends State<_TabShell> {
  int _idx = 0;

  List<_TabDef> get _tabs {
    final all = <_TabDef>[
      _TabDef('Search', Icons.search, const SearchScreen()),
      _TabDef('Scan', Icons.qr_code_scanner, const ScanScreen()),
      _TabDef('My Files', Icons.folder_open, const MyFilesScreen()),
    ];
    if (widget.user.isHead) {
      all.add(_TabDef('Overview', Icons.dashboard_outlined, const HeadOverviewScreen()));
      all.add(_TabDef('Alerts', Icons.warning_amber_outlined, const AlertsScreen()));
    }
    return all;
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    return GestureDetector(
      onTap: () => context.read<AuthProvider>().resetInactivity(),
      behavior: HitTestBehavior.translucent,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tabs[_idx].label),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(child: Text(widget.user.name,
                  style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 13))),
            ),
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.white70),
              tooltip: 'Logout',
              onPressed: () => context.read<AuthProvider>().logout(),
            ),
          ],
        ),
        body: IndexedStack(index: _idx, children: tabs.map((t) => t.screen).toList()),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _idx,
          onTap: (i) {
            setState(() => _idx = i);
            context.read<AuthProvider>().resetInactivity();
          },
          items: tabs.map((t) => BottomNavigationBarItem(
            icon: Icon(t.icon), label: t.label)).toList(),
        ),
      ),
    );
  }
}

class _TabDef {
  final String label;
  final IconData icon;
  final Widget screen;
  _TabDef(this.label, this.icon, this.screen);
}
