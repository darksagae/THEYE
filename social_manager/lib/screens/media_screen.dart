import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/social_manager_database.dart';
import '../services/worker_sync.dart';
import '../models/platform.dart';
import '../models/validation.dart';
import '../services/media_store.dart';
import 'package:theye_ui/theme.dart';

/// The media library, with a column that answers the question the composer
/// will otherwise ask too late: **which platforms will take this?**
///
/// A phone photo is 9:16. Instagram accepts 4:5 to 1.91:1. So the single most
/// common file a Ugandan small business has is the one Instagram refuses, and
/// finding that out while scheduling — rather than while looking at the
/// library — is how an evening's planning gets thrown away.
class MediaScreen extends StatefulWidget {
  const MediaScreen({super.key});

  @override
  State<MediaScreen> createState() => _MediaScreenState();
}

class _MediaScreenState extends State<MediaScreen> {
  final _db = SocialDatabase.instance;

  List<Map<String, Object?>> _media = const [];
  final _policies = <Platform, PlatformPolicy>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    for (final p in Platform.values) {
      _policies[p] = await _db.policyFor(p);
    }
    final media = await _db.mediaLibrary();
    if (!mounted) return;
    setState(() {
      _media = media;
      _loading = false;
    });
  }

  Future<void> _import() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const [
        'jpg',
        'jpeg',
        'png',
        'gif',
        'webp',
        'mp4',
        'mov',
      ],
      allowMultiple: true,
    );
    if (picked == null) return;

    var added = 0;
    var refused = 0;
    for (final f in picked.files) {
      final path = f.path;
      if (path == null) continue;
      final stored = await MediaStore.import(path);
      if (stored == null) {
        refused++;
        continue;
      }
      final name = stored.split(RegExp(r'[/\\]')).last;
      await _db.addMedia(
        path: stored,
        filename: name,
        bytes: await File(stored).length(),
        isVideo: MediaStore.isVideo(name),
      );
      added++;
    }

    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$added imported'
          '${refused == 0 ? '' : ', $refused refused — no platform takes that format'}',
        ),
      ),
    );
  }

  /// Which platforms would accept this file, judged by the same validator the
  /// composer uses. One rule, two screens — they cannot disagree.
  List<Platform> _acceptedBy(Map<String, Object?> m) {
    final facts = (
      filename: (m['filename'] ?? '') as String,
      bytes: (m['bytes'] ?? 0) as int,
      width: (m['width'] ?? 0) as int,
      height: (m['height'] ?? 0) as int,
      isVideo: m['is_video'] == 1,
    );
    return [
      for (final p in Platform.values)
        if (!PostValidator.check(
          policy: _policies[p] ?? PlatformPolicy.forPlatform(p),
          // A caption is not what is being judged here, and an empty one
          // would raise "nothing to post" against every platform at once.
          caption: 'x',
          media: <MediaFacts>[facts],
        ).any((problem) => problem.field == 'media' && problem.fatal))
          p,
    ];
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.perm_media_outlined,
        title: 'Media',
        pill: _loading ? null : '${_media.length}',
        actions: [
          GlassActionButton(
            icon: Icons.upload_file,
            label: 'Import',
            onPressed: _import,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _media.isEmpty
          ? const GlassEmptyState(
              icon: Icons.perm_media_outlined,
              title: 'Nothing imported yet',
              subtitle:
                  'Files are copied into the company folder, never linked '
                  'where they were picked from.',
            )
          : SingleChildScrollView(child: _table()),
    );
  }

  Widget _table() => GlassDataTable(
    columnSpacing: 26,
    columns: const ['File', 'Kind', 'Size', 'Accepted by', 'Where Meta reads it'],
    rows: [
      for (final m in _media)
        [
          Text((m['filename'] ?? '') as String),
          Text(
            m['is_video'] == 1 ? 'video' : 'image',
            style: TextStyle(color: GlassLiquidTheme.textSecondary),
          ),
          Text(
            '${(((m['bytes'] ?? 0) as int) / (1024 * 1024)).toStringAsFixed(1)}MB',
            style: TextStyle(color: GlassLiquidTheme.textSecondary),
          ),
          _fitness(m),
          _hosted(m),
        ],
    ],
  );

  /// Whether this file is somewhere Instagram could actually fetch it.
  ///
  /// Worth its own column because it is the requirement people find hardest to
  /// believe: Instagram is not handed the picture, it is handed a URL and goes
  /// and gets it. A file that only exists on this machine cannot be posted to
  /// Instagram at all, however correct its format is — so the two facts sit
  /// side by side rather than one implying the other.
  Widget _hosted(Map<String, Object?> m) {
    final url = WorkerSync.publicUrlFrom((m['remote_url'] ?? '') as String);
    if (url == null) {
      return Text(
        'this machine only',
        style: GlassLiquidTheme.caption.copyWith(
          color: GlassLiquidTheme.textTertiary,
        ),
      );
    }
    return Text(
      Uri.tryParse(url)?.host ?? url,
      style: GlassLiquidTheme.caption.copyWith(
        color: GlassLiquidTheme.accentGreen,
      ),
    );
  }

  Widget _fitness(Map<String, Object?> m) {
    // Video rules — duration, codec, resolution, per-platform ceilings — are
    // not implemented yet, and the validator skips them. Saying "all four"
    // here would be a claim this product cannot support, which is exactly the
    // dishonesty the fitness column exists to prevent.
    if (m['is_video'] == 1) {
      return Text(
        'video — not checked yet',
        style: GlassLiquidTheme.caption.copyWith(
          color: GlassLiquidTheme.textTertiary,
          fontStyle: FontStyle.italic,
        ),
      );
    }

    final accepted = _acceptedBy(m);
    if (accepted.length == Platform.values.length) {
      return Text(
        'all four',
        style: GlassLiquidTheme.caption.copyWith(
          color: GlassLiquidTheme.accentGreen,
          fontWeight: FontWeight.w600,
        ),
      );
    }
    final refused = Platform.values.where((p) => !accepted.contains(p));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final p in accepted)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GlassChip(
              label: p.label,
              color: GlassLiquidTheme.accentGreen,
            ),
          ),
        for (final p in refused)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: GlassChip(
              label: 'not ${p.label}',
              color: GlassLiquidTheme.accentRed,
            ),
          ),
      ],
    );
  }
}
