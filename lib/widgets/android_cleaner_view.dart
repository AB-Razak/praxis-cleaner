import 'package:material_ui/material_ui.dart';

import '../models/cleanup_target.dart';
import '../services/android_adb_cleaner.dart';

class AndroidCleanerView extends StatefulWidget {
  const AndroidCleanerView({super.key});

  @override
  State<AndroidCleanerView> createState() => _AndroidCleanerViewState();
}

class _AndroidCleanerViewState extends State<AndroidCleanerView> {
  final AndroidAdbCleaner _adb = AndroidAdbCleaner();

  bool _loading = true;
  bool _adbFound = true;
  List<AdbDevice> _devices = const [];
  AdbDevice? _selectedDevice;
  List<AdbApkFile> _apks = const [];
  String _status = 'Checking for USB-connected Android devices…';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _status = 'Checking for USB-connected Android devices…';
    });

    final (found, devices) = await _adb.listDevices();
    if (!mounted) return;

    if (!found) {
      setState(() {
        _loading = false;
        _adbFound = false;
        _devices = const [];
        _selectedDevice = null;
        _apks = const [];
        _status = 'ADB was not found. Install Android platform-tools to use phone cleanup.';
      });
      return;
    }

    if (devices.isEmpty) {
      setState(() {
        _loading = false;
        _adbFound = true;
        _devices = const [];
        _selectedDevice = null;
        _apks = const [];
        _status = 'No Android device detected. Plug in via USB and enable USB debugging.';
      });
      return;
    }

    final device = devices.first;
    final apks = await _adb.listDownloadApks(device.serial);
    if (!mounted) return;

    setState(() {
      _loading = false;
      _adbFound = true;
      _devices = devices;
      _selectedDevice = device;
      _apks = apks;
      _status = apks.isEmpty
          ? 'Connected to ${device.model}. No old APK files found in Download/.'
          : 'Connected to ${device.model}. Found ${apks.length} APK file${apks.length == 1 ? '' : 's'} in Download/.';
    });
  }

  Future<void> _trimCaches() async {
    final device = _selectedDevice;
    if (device == null) return;
    final okToTrim = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Trim Android app caches?'),
        content: Text(
          'Ask ${device.model} to clear cached data. Apps may download it again. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Trim caches'),
          ),
        ],
      ),
    );
    if (!mounted || okToTrim != true) return;
    setState(() {
      _loading = true;
      _status = 'Trimming app caches on ${device.model}…';
    });

    final (ok, message) = await _adb.trimAppCaches(device.serial);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(ok ? message : 'Failed: $message')));
    await _refresh();
  }

  Future<void> _deleteSelectedApks() async {
    final device = _selectedDevice;
    final selected = _apks.where((a) => a.selected).toList();
    if (device == null || selected.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0B3A45),
        title: const Text(
          'Delete selected APKs?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Remove ${selected.length} APK installer${selected.length == 1 ? '' : 's'} '
          'permanently from /sdcard/Download on ${device.model}? This cannot be undone.',
          style: const TextStyle(color: Color(0xFFD7EAEB)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF0FC5A9),
              foregroundColor: const Color(0xFF062B35),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete APKs'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _loading = true);
    final (removed, failed) = await _adb.deleteApks(device.serial, selected);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failed == 0
              ? 'Removed $removed APK file${removed == 1 ? '' : 's'}.'
              : 'Removed $removed APK(s), $failed failed.',
        ),
      ),
    );
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final device = _selectedDevice;
    final selectedApks = _apks.where((a) => a.selected).toList();
    final selectedBytes = selectedApks.fold(
      0,
      (sum, apk) => sum + apk.sizeBytes,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0B3A45),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              Icon(
                device != null ? Icons.phone_android : Icons.usb_outlined,
                color: device != null
                    ? const Color(0xFF42E8D1)
                    : const Color(0xFF8AA8AB),
                size: 28,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device?.model ??
                          (_adbFound ? 'No phone connected' : 'ADB not found'),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      device != null
                          ? 'Free: ${formatBytes(device.freeBytes)} of ${formatBytes(device.totalBytes)} (${device.serial})'
                          : _status,
                      style: const TextStyle(
                        color: Color(0xFF9EC0C2),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (device != null)
                FilledButton.tonalIcon(
                  onPressed: _loading ? null : _trimCaches,
                  icon: const Icon(Icons.auto_fix_high, size: 18),
                  label: const Text('Trim app caches'),
                ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _loading ? null : _refresh,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Refresh'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_devices.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<AdbDevice>(
              initialValue: device,
              dropdownColor: const Color(0xFF0B3A45),
              decoration: const InputDecoration(
                labelText: 'Connected device',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: _devices
                  .map(
                    (d) => DropdownMenuItem(
                      value: d,
                      child: Text('${d.model} (${d.serial})'),
                    ),
                  )
                  .toList(),
              onChanged: (d) async {
                if (d == null) return;
                setState(() {
                  _selectedDevice = d;
                  _loading = true;
                });
                final apks = await _adb.listDownloadApks(d.serial);
                if (!mounted) return;
                setState(() {
                  _apks = apks;
                  _loading = false;
                });
              },
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFF42E8D1)),
                )
              : _apks.isEmpty
              ? Center(
                  child: Text(
                    device == null
                        ? 'Connect an Android phone with USB debugging enabled to scan.'
                        : 'No leftover .apk installers found in /sdcard/Download.',
                    style: const TextStyle(color: Color(0xFF9EC0C2)),
                  ),
                )
              : ListView.builder(
                  itemCount: _apks.length,
                  itemBuilder: (_, index) {
                    final apk = _apks[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0B3A45),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: CheckboxListTile(
                        value: apk.selected,
                        activeColor: const Color(0xFF0FC5A9),
                        checkColor: const Color(0xFF062B35),
                        title: Text(
                          apk.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          apk.remotePath,
                          style: const TextStyle(
                            color: Color(0xFF9EC0C2),
                            fontSize: 11.5,
                          ),
                        ),
                        secondary: Text(
                          formatBytes(apk.sizeBytes),
                          style: const TextStyle(
                            color: Color(0xFF42E8D1),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onChanged: (v) {
                          setState(() {
                            _apks[index] = apk.copyWith(selected: v ?? false);
                          });
                        },
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF0B3A45),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'Note: Android allows safe cache trimming and Download/ APK cleanup via USB (ADB). iOS internal app caches cannot be cleaned over USB.',
            style: TextStyle(color: Color(0xFFB8D3D4), fontSize: 12),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0FC5A9),
                foregroundColor: const Color(0xFF062B35),
              ),
              onPressed: _loading || selectedApks.isEmpty
                  ? null
                  : _deleteSelectedApks,
              icon: const Icon(Icons.delete_outline, size: 18),
              label: Text(
                selectedApks.isEmpty
                    ? 'Delete selected APKs'
                    : 'Delete ${selectedApks.length} APK (${formatBytes(selectedBytes)})',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
