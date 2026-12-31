import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'insight/advice.dart';
import 'insight/session.dart';
import 'widgets/android_cleaner_view.dart';
import 'widgets/explorer.dart';
import 'windows_app.dart' as windows;

part 'widgets/overview.dart';
part 'widgets/recommendations.dart';

const _bg = Color(0xff0d1822);
const _panel = Color(0xff152430);
const _edge = Color(0xff293b48);
const _mint = Color(0xff54e3c0);
const _amber = Color(0xffffc477);
const _muted = Color(0xffa4b6c4);
const _white = Color(0xfff2f7fb);
const _body = TextStyle(color: _muted, fontSize: 13, height: 1.45);
const _heading = TextStyle(
  color: _white,
  fontSize: 18,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.4,
);
const _caption = TextStyle(color: _muted, fontSize: 12);

void main() {
  if (Platform.isWindows) {
    runApp(const windows.PraxisApp());
  } else {
    runApp(const PraxisApp());
  }
}

class PraxisApp extends StatelessWidget {
  const PraxisApp({super.key, this.session});
  final ScanSession? session;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Praxis Cleaner',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: _bg,
      dividerColor: _edge,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: _mint,
            brightness: Brightness.dark,
          ).copyWith(
            primary: _mint,
            onPrimary: _bg,
            surface: _panel,
            onSurface: _white,
            outline: _edge,
          ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          foregroundColor: _bg,
          backgroundColor: _mint,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
      tooltipTheme: const TooltipThemeData(
        waitDuration: Duration(milliseconds: 450),
      ),
    ),
    home: CleanerPage(session: session),
  );
}

class CleanerPage extends StatefulWidget {
  const CleanerPage({super.key, this.session});
  final ScanSession? session;
  @override
  State<CleanerPage> createState() => _CleanerPageState();
}

class _CleanerPageState extends State<CleanerPage> {
  late final s = widget.session ?? ScanSession();
  int tab = 0;
  static const sections = [
    (Icons.space_dashboard_outlined, 'Overview'),
    (Icons.auto_awesome_outlined, 'Recommendations'),
    (Icons.folder_open_rounded, 'Storage Explorer'),
    (Icons.layers_outlined, 'Docker'),
    (Icons.phone_android_rounded, 'Android device'),
    (Icons.shield_outlined, 'Protection & history'),
  ];
  @override
  void initState() {
    super.initState();
    s.initialize();
  }

  @override
  void dispose() {
    if (widget.session == null) s.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (context, _) {
      final width = MediaQuery.sizeOf(context).width;
      final narrow = width < 960;
      final pad = width < 950 ? 20.0 : 30.0;
      return Scaffold(
        body: Row(
          children: [
            Container(
              width: narrow ? 72 : 216,
              decoration: const BoxDecoration(
                color: Color(0xff101f2b),
                border: Border(right: BorderSide(color: _edge)),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(narrow ? 10 : 19, 26, 8, 32),
                    child: Row(
                      mainAxisAlignment: narrow
                          ? MainAxisAlignment.center
                          : MainAxisAlignment.start,
                      children: [
                        Image.asset(
                          'assets/praxis_logo.png',
                          width: 40,
                          height: 40,
                          cacheWidth: 100,
                        ),
                        if (!narrow) ...[
                          const SizedBox(width: 10),
                          const Flexible(
                            child: Text(
                              'Praxis Cleaner',
                              style: TextStyle(
                                color: _white,
                                fontWeight: FontWeight.w700,
                                fontSize: 17,
                                letterSpacing: -0.4,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      children: [
                        for (var i = 0; i < sections.length; i++) ...[
                          if (i == 4)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(height: 1, color: _edge),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Tooltip(
                              message: narrow ? sections[i].$2 : '',
                              child: Material(
                                color: tab == i
                                    ? const Color(0xff193d40)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(11),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(11),
                                  onTap: s.working
                                      ? null
                                      : () => setState(() => tab = i),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 13,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          sections[i].$1,
                                          size: 21,
                                          color: tab == i ? _mint : _muted,
                                          semanticLabel: narrow
                                              ? sections[i].$2
                                              : null,
                                        ),
                                        if (!narrow) ...[
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              sections[i].$2,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                color: tab == i
                                                    ? _mint
                                                    : _white,
                                                fontWeight: tab == i
                                                    ? FontWeight.w600
                                                    : FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!narrow)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(22, 10, 10, 22),
                      child: Row(
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 14,
                            color: _muted,
                          ),
                          SizedBox(width: 7),
                          Flexible(
                            child: Text('Local scan  ·  v2.0', style: _caption),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, 24, pad, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sections[tab].$2,
                                style: const TextStyle(
                                  color: _white,
                                  fontSize: 27,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.8,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                s.scanning
                                    ? 'Checking local disk usage…'
                                    : s.completed != null
                                    ? 'Scanned ${s.completed.toString().substring(0, 16)}  ·  Internal drive'
                                    : 'Macintosh HD  ·  Internal drive',
                                style: _caption,
                              ),
                            ],
                          ),
                        ),
                        if (tab != 4 && tab != 5)
                          if (s.scanning)
                            OutlinedButton.icon(
                              onPressed: s.stopping ? null : s.cancel,
                              icon: const Icon(Icons.stop_rounded),
                              label: Text(
                                s.stopping ? 'Stopping…' : 'Stop scan',
                              ),
                            )
                          else if (s.report != null || tab != 0)
                            FilledButton.icon(
                              onPressed: s.busy ? null : s.scan,
                              icon: const Icon(Icons.refresh_rounded, size: 19),
                              label: Text(
                                s.report == null ? 'Scan my Mac' : 'Rescan',
                              ),
                            ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (s.settingsError != null) _warning(s.settingsError!),
                    if (s.error != null) _warning(s.error!),
                    Expanded(child: _content()),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
  Widget _content() {
    if (tab == 4) return const AndroidCleanerView();
    if (tab == 5) return _Settings(s);
    if (s.scanning || s.report == null) return _Start(s);
    return switch (tab) {
      1 => _Recommendations(s),
      2 => Explorer(session: s, key: ObjectKey(s.report)),
      3 => _Docker(s),
      _ => _Overview(s, (i) => setState(() => tab = i)),
    };
  }
}

Widget _box(Widget child, {double padding = 20, Color? color}) => Container(
  padding: EdgeInsets.all(padding),
  decoration: BoxDecoration(
    color: color ?? _panel,
    border: Border.all(color: _edge),
    borderRadius: BorderRadius.circular(15),
  ),
  child: child,
);
Widget _warning(
  String message, {
  VoidCallback? action,
  String label = 'Details',
}) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: _box(
    Row(
      children: [
        const Icon(Icons.info_outline, size: 18, color: _amber),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            message,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _amber, fontSize: 13, height: 1.4),
          ),
        ),
        if (action != null) TextButton(onPressed: action, child: Text(label)),
      ],
    ),
    padding: 12,
    color: const Color(0xff302a25),
  ),
);

Future<void> _details(BuildContext context, String title, List<String> lines) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: SelectableText(lines.join('\n\n'), style: _body),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );

Future<void> _reveal(BuildContext context, String path) async {
  try {
    if (path.startsWith('/') &&
        !path.contains('\x00') &&
        (await Process.run('/usr/bin/open', ['-R', path])).exitCode == 0) {
      return;
    }
  } on ProcessException {
    /* The folder may have moved. */
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cannot reveal this location in Finder. Try rescanning.'),
      ),
    );
  }
}

class _Settings extends StatelessWidget {
  const _Settings(this.s);
  final ScanSession s;
  @override
  Widget build(BuildContext context) => ListView(
    children: [
      _box(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Cleanup protection', style: _heading),
            const SizedBox(height: 10),
            const Text(
              'Only approved caches and verified Flutter outputs can move to Trash. Apps, SDKs, source code, personal files and Docker data stay protected. Protect additional locations in Storage Explorer.',
              style: _body,
            ),
            const SizedBox(height: 12),
            if (s.protected.isEmpty)
              const Text('No extra protected locations.', style: _caption),
            for (final p in s.protected)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.lock_outline, color: _mint),
                title: Text(shortPath(p, s.home), style: _body),
                trailing: TextButton(
                  onPressed: s.busy ? null : () => s.toggleProtection(p),
                  child: const Text('Unprotect'),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _box(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Cleanup history', style: _heading),
            const SizedBox(height: 12),
            if (s.history.isEmpty)
              const Text(
                'No items have been moved to Trash with this version.',
                style: _body,
              ),
            for (final row in s.history)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(row, style: _body),
              ),
          ],
        ),
      ),
    ],
  );
}
