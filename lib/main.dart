import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const VideosForAyahApp());

class VideosForAyahApp extends StatelessWidget {
  const VideosForAyahApp({super.key});

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF172554);
    return MaterialApp(
      title: 'videos for Ayah',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4568D4)),
        scaffoldBackgroundColor: const Color(0xFFF7F8FC),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF7F8FC)),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
      ),
      home: const HomePage(),
    );
  }
}

class MediaItem {
  MediaItem({
    required this.name,
    required this.path,
    required this.url,
    required this.bytes,
    required this.date,
  });

  final String name;
  final String path;
  final String url;
  final int bytes;
  final DateTime date;

  Map<String, dynamic> toJson() => {
    'name': name, 'path': path, 'url': url,
    'bytes': bytes, 'date': date.toIso8601String(),
  };

  factory MediaItem.fromJson(Map<String, dynamic> json) => MediaItem(
    name: json['name'] as String? ?? 'Downloaded media',
    path: json['path'] as String? ?? '',
    url: json['url'] as String? ?? '',
    bytes: json['bytes'] as int? ?? 0,
    date: DateTime.tryParse(json['date'] as String? ?? '') ?? DateTime.now(),
  );
}

class DownloadTask {
  DownloadTask({required this.url, required this.filename});
  final String url;
  final String filename;
  double progress = 0;
  String status = 'Waiting';
  String? error;
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _urlController = TextEditingController();
  final _dio = Dio();
  final List<MediaItem> _library = [];
  final List<DownloadTask> _tasks = [];
  String? _customFolder;
  bool _running = false;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    _restoreLibrary();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _restoreLibrary() async {
    final prefs = await SharedPreferences.getInstance();
    final entries = prefs.getStringList('media_library') ?? [];
    final items = <MediaItem>[];
    for (final entry in entries) {
      try {
        items.add(MediaItem.fromJson(jsonDecode(entry) as Map<String, dynamic>));
      } catch (_) {}
    }
    if (mounted) setState(() => _library
      ..clear()
      ..addAll(items.reversed));
  }

  Future<void> _persistLibrary() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'media_library',
      _library.reversed.map((item) => jsonEncode(item.toJson())).toList(),
    );
  }

  Future<String> _getFolder() async {
    if (_customFolder != null) return _customFolder!;
    final base = await getApplicationDocumentsDirectory();
    final folder = Directory('${base.path}${Platform.pathSeparator}VideosForAyah');
    if (!await folder.exists()) await folder.create(recursive: true);
    return folder.path;
  }

  Future<void> _chooseFolder() async {
    final folder = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose a folder for your downloads',
    );
    if (folder != null && mounted) {
      setState(() => _customFolder = folder);
      _message('Save location updated.');
    }
  }

  String _cleanFilename(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'media_${DateTime.now().millisecondsSinceEpoch}.bin' : cleaned;
  }

  String _filenameFromUrl(String url, int index) {
    final uri = Uri.tryParse(url);
    var name = '';
    if (uri != null && uri.pathSegments.isNotEmpty) {
      name = Uri.decodeComponent(uri.pathSegments.last);
    }
    if (name.isEmpty || !name.contains('.')) {
      name = 'download_${DateTime.now().millisecondsSinceEpoch}_$index.bin';
    }
    return _cleanFilename(name);
  }

  List<String> _readUrls() => _urlController.text
      .split(RegExp(r'[\r\n]+'))
      .map((value) => value.trim())
      .where((value) => value.isNotEmpty)
      .toSet()
      .toList();

  Future<void> _beginQueue() async {
    if (_running) return;
    final urls = _readUrls();
    if (urls.isEmpty) {
      _message('Paste at least one direct media-file URL.');
      return;
    }
    for (final url in urls) {
      final uri = Uri.tryParse(url);
      if (uri == null || !uri.hasAuthority ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        _message('Please check the links. Each must begin with http:// or https://');
        return;
      }
    }

    final tasks = <DownloadTask>[];
    for (var i = 0; i < urls.length; i++) {
      tasks.add(DownloadTask(url: urls[i], filename: _filenameFromUrl(urls[i], i)));
    }
    setState(() {
      _tasks
        ..clear()
        ..addAll(tasks);
      _running = true;
    });

    try {
      final folder = await _getFolder();
      for (final task in tasks) {
        if (!mounted) break;
        setState(() => task.status = 'Downloading');
        final destination = '$folder${Platform.pathSeparator}${task.filename}';
        try {
          final response = await _dio.download(
            task.url,
            destination,
            deleteOnError: true,
            options: Options(
              followRedirects: true,
              receiveTimeout: const Duration(minutes: 45),
              headers: const {'Accept': '*/*'},
            ),
            onReceiveProgress: (received, total) {
              if (total > 0 && mounted) {
                setState(() => task.progress = received / total);
              }
            },
          );
          if (response.statusCode != null &&
              response.statusCode! >= 200 && response.statusCode! < 300) {
            final file = File(destination);
            final size = await file.length();
            final item = MediaItem(
              name: task.filename, path: destination, url: task.url,
              bytes: size, date: DateTime.now(),
            );
            _library.insert(0, item);
            await _persistLibrary();
            if (mounted) setState(() {
              task.progress = 1;
              task.status = 'Complete';
            });
          } else {
            throw Exception('Server returned HTTP ${response.statusCode}');
          }
        } catch (error) {
          if (mounted) setState(() {
            task.status = 'Failed';
            task.error = error.toString();
          });
        }
      }
    } catch (error) {
      _message('Could not prepare the download folder: $error');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _removeFromLibrary(MediaItem item) async {
    setState(() => _library.remove(item));
    await _persistLibrary();
  }

  Future<void> _deleteFile(MediaItem item) async {
    try {
      final file = File(item.path);
      if (await file.exists()) await file.delete();
      await _removeFromLibrary(item);
      _message('File deleted.');
    } catch (error) {
      _message('Could not delete file: $error');
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const Row(children: [
          Icon(Icons.video_library_rounded, color: Color(0xFF4568D4)),
          SizedBox(width: 10),
          Text('videos for Ayah', style: TextStyle(fontWeight: FontWeight.w800)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Choose download folder',
            onPressed: _chooseFolder,
            icon: const Icon(Icons.folder_open_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: _selectedTab == 0 ? _downloadScreen() : _libraryScreen(),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedTab,
        onDestinationSelected: (index) => setState(() => _selectedTab = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.download_outlined), selectedIcon: Icon(Icons.download_rounded), label: 'Downloads'),
          NavigationDestination(icon: Icon(Icons.video_collection_outlined), selectedIcon: Icon(Icons.video_collection), label: 'My library'),
        ],
      ),
    );
  }

  Widget _downloadScreen() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(
              begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [Color(0xFF1E347B), Color(0xFF5275D8)],
            ),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_download_rounded, color: Colors.white, size: 34),
              SizedBox(height: 16),
              Text('Keep your media close.',
                style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w800)),
              SizedBox(height: 7),
              Text('Download media you are allowed to save and keep it organised in one library.',
                style: TextStyle(color: Color(0xFFDCE5FF), height: 1.4)),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Text('Add download links', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        const Text('Paste direct media-file links. Add one link per line for a batch.',
          style: TextStyle(color: Colors.black54)),
        const SizedBox(height: 12),
        TextField(
          controller: _urlController,
          minLines: 4,
          maxLines: 7,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            hintText: 'https://example.com/my-video.mp4\nhttps://example.com/audio.mp3',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE1E5EF)),
            ),
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _running ? null : _chooseFolder,
          icon: const Icon(Icons.folder_outlined),
          label: Text(
            _customFolder == null ? 'Choose save location' : _customFolder!,
            maxLines: 1, overflow: TextOverflow.ellipsis,
          ),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _running ? null : _beginQueue,
          icon: const Icon(Icons.download_rounded),
          label: Text(_running ? 'Downloading queue…' : 'Start downloads'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          ),
        ),
        if (_tasks.isNotEmpty) ...[
          const SizedBox(height: 22),
          Row(children: [
            const Expanded(child: Text('Download queue', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            Text('${_tasks.where((t) => t.status == 'Complete').length}/${_tasks.length} complete',
              style: const TextStyle(color: Colors.black54, fontSize: 12)),
          ]),
          const SizedBox(height: 8),
          ..._tasks.map(_taskCard),
        ],
        const SizedBox(height: 22),
        const Text('In this first build', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        const _InfoLine(icon: Icons.link_rounded, text: 'Direct HTTP/HTTPS MP4, MP3 and other file URLs'),
        const _InfoLine(icon: Icons.queue_rounded, text: 'Batch queue with progress and error reporting'),
        const _InfoLine(icon: Icons.folder_rounded, text: 'Choose a destination folder where supported'),
        const _InfoLine(icon: Icons.video_library_rounded, text: 'Persistent download library'),
        const SizedBox(height: 12),
        const Text(
          'This initial version downloads direct media-file URLs. A normal webpage link is not necessarily a media file. Website-specific extraction, background operation after the app is closed, and video-to-MP3 conversion are not included in this first prototype.',
          style: TextStyle(fontSize: 12, color: Colors.black54, height: 1.45),
        ),
      ],
    );
  }

  Widget _taskCard(DownloadTask task) {
    final statusColor = task.status == 'Complete'
        ? Colors.green
        : task.status == 'Failed' ? Colors.red : const Color(0xFF4568D4);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.insert_drive_file_outlined, size: 19),
            const SizedBox(width: 8),
            Expanded(child: Text(task.filename, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600))),
            Text(task.status, style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 9),
          LinearProgressIndicator(value: task.progress, minHeight: 5),
          if (task.error != null) ...[
            const SizedBox(height: 6),
            Text(task.error!, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.red, fontSize: 11)),
          ],
        ]),
      ),
    );
  }

  Widget _libraryScreen() {
    if (_library.isEmpty) {
      return const Center(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.video_library_outlined, size: 58, color: Colors.black26),
          SizedBox(height: 14),
          Text('Your library is empty', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          SizedBox(height: 5),
          Text('Your completed downloads will appear here.', style: TextStyle(color: Colors.black54)),
        ],
      ));
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: _library.length,
      separatorBuilder: (_, __) => const SizedBox(height: 7),
      itemBuilder: (context, index) {
        final item = _library[index];
        final exists = File(item.path).existsSync();
        return Card(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFE9EEFF),
              child: Icon(item.name.toLowerCase().endsWith('.mp3') ? Icons.music_note : Icons.movie_outlined,
                color: const Color(0xFF3659C9)),
            ),
            title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text('${_formatBytes(item.bytes)}  •  ${exists ? 'Available on device' : 'File not found'}'),
            trailing: PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'remove') _removeFromLibrary(item);
                if (value == 'delete') _deleteFile(item);
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'remove', child: Text('Remove from library')),
                PopupMenuItem(value: 'delete', child: Text('Delete file and record')),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Icon(icon, color: const Color(0xFF4568D4), size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(text)),
    ]),
  );
}
