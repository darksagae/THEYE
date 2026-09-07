import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../config/control_config.dart';
import '../services/archive_uploader.dart';

/// One film's journey from a disk to a television.
class _Job {
  _Job(this.probe, this.title);

  final FilmProbe probe;
  String title;
  String year = '';
  String? posterPath;

  String stage = 'Ready';
  double? fraction;
  String detail = '';
  String? identifier;
  bool failed = false;

  String get name => p.basename(probe.path);
}

/// Choose films, convert what needs converting, publish to the Archive.
class UploadScreen extends StatefulWidget {
  const UploadScreen({super.key});

  @override
  State<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends State<UploadScreen> {
  final _config = ControlConfig.instance;
  final _uploader = ArchiveUploader();

  late final _accessController = TextEditingController(text: _config.accessKey);
  late final _secretController = TextEditingController(text: _config.secretKey);
  late final _tagController = TextEditingController(text: _config.subjectTag);

  final List<_Job> _jobs = [];
  bool _working = false;
  bool _secretVisible = false;

  @override
  void dispose() {
    _accessController.dispose();
    _secretController.dispose();
    _tagController.dispose();
    _uploader.close();
    super.dispose();
  }

  Future<void> _saveKeys() async {
    _config
      ..accessKey = _accessController.text.trim()
      ..secretKey = _secretController.text.trim()
      ..subjectTag = _tagController.text.trim();
    await _config.save();
    if (mounted) setState(() {});
  }

  Future<void> _pickFilms() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.video,
    );
    if (picked == null) return;

    for (final f in picked.files) {
      final path = f.path;
      if (path == null) continue;
      final probe = await _uploader.probe(path);
      if (probe == null) continue;
      if (!mounted) return;
      setState(() {
        _jobs.add(
          _Job(probe, p.basenameWithoutExtension(path).replaceAll('.', ' ')),
        );
      });
    }
  }

  Future<void> _pickPoster(_Job job) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'gif', 'webp'],
    );
    final path = picked?.files.single.path;
    if (path == null) return;
    setState(() => job.posterPath = path);
  }

  /// Convert if needed, then publish.
  ///
  /// The conversion is not optional politeness: the Archive files a non-mp4
  /// upload under a format Movie Box skips, so it would go up cleanly and
  /// never appear on anybody's screen until the Archive derived its own copy,
  /// hours later for a large film.
  Future<void> _run(_Job job) async {
    setState(() {
      _working = true;
      job.failed = false;
    });

    var toUpload = File(job.probe.path);

    if (!job.probe.uploadableAsIs) {
      final out = p.join(
        Directory.systemTemp.path,
        '${ArchiveUploader.identifierFor(job.title)}.mp4',
      );
      setState(() {
        job.stage = 'Converting';
        job.fraction = 0;
        job.detail = 'to h.264 mp4, so it plays the moment it lands';
      });
      final converted = await _uploader.transcode(
        job.probe,
        out,
        onProgress: (u) => setState(() {
          job.stage = u.stage;
          job.fraction = u.fraction;
        }),
      );
      if (converted == null) {
        setState(() {
          job.stage = 'Failed';
          job.detail = 'Could not convert this file.';
          job.failed = true;
          _working = false;
        });
        return;
      }
      toUpload = converted;
    }

    final identifier = ArchiveUploader.identifierFor(
      job.title,
      suffix: job.year,
    );
    setState(() {
      job.stage = 'Uploading';
      job.fraction = 0;
    });

    final result = await _uploader.upload(
      file: toUpload,
      identifier: identifier,
      title: job.title,
      year: job.year,
      accessKey: _config.accessKey,
      secretKey: _config.secretKey,
      subjectTag: _config.subjectTag,
      onProgress: (u) => setState(() {
        job.stage = u.stage;
        job.fraction = u.fraction;
        job.detail = u.detail;
      }),
    );

    if (!mounted) return;
    setState(() {
      _working = false;
      if (result == null) {
        job.failed = true;
        job.stage = 'Failed';
      } else {
        job.identifier = result;
        job.stage = 'Published';
        job.fraction = 1;
        job.detail =
            'Live at archive.org/details/$result. It may take a few minutes '
            'to appear in search, and so on your players.';
      }
    });

    // The film is already published and playable at this point. A poster that
    // fails is worth saying, but it is not a failed upload, and reporting it
    // as one would send the operator chasing a film that is fine.
    if (result != null && job.posterPath != null) {
      setState(() {
        job.stage = 'Poster';
        job.fraction = null;
        job.detail = 'uploading poster';
      });
      final ok = await _uploader.uploadPoster(
        poster: File(job.posterPath!),
        identifier: result,
        accessKey: _config.accessKey,
        secretKey: _config.secretKey,
      );
      if (!mounted) return;
      setState(() {
        job.stage = 'Published';
        job.fraction = 1;
        job.detail = ok
            ? 'Live at archive.org/details/$result, poster and all.'
            : 'Live at archive.org/details/$result — the film is fine, but '
                  'the poster did not upload. You can add it on archive.org.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Movie Box Control')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          _keysCard(),
          const SizedBox(height: 24),
          _filmsCard(),
        ],
      ),
    );
  }

  Widget _keysCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your Internet Archive keys',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'From archive.org/account/s3.php. They stay on this machine — the '
            'Movie Box players never see them, because they find your films by '
            'searching the public tag.',
          ),
          const SizedBox(height: 8),
          const Text(
            'The Archive is a public library, not private storage. Everything '
            'published is world-readable and effectively permanent, so upload '
            'only films you may lawfully redistribute.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _accessController,
            decoration: const InputDecoration(labelText: 'Access key'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _secretController,
            obscureText: !_secretVisible,
            decoration: InputDecoration(
              labelText: 'Secret key',
              suffixIcon: IconButton(
                icon: Icon(
                  _secretVisible ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () =>
                    setState(() => _secretVisible = !_secretVisible),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tagController,
            decoration: const InputDecoration(
              labelText: 'Tag',
              helperText: 'Written onto every upload, and what the players search for',
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              FilledButton(
                onPressed: _saveKeys,
                child: const Text('Save'),
              ),
              const SizedBox(width: 16),
              if (_config.ready)
                Expanded(
                  child: SelectableText(
                    'Put this in Movie Box → Settings → Your own uploads:\n'
                    '${_config.playerQuery}',
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _filmsCard() => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('Films', style: Theme.of(context).textTheme.titleMedium),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _working ? null : _pickFilms,
                icon: const Icon(Icons.add),
                label: const Text('Choose films'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_jobs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('Nothing chosen yet.'),
            ),
          for (final job in _jobs) _jobTile(job),
        ],
      ),
    ),
  );

  Widget _jobTile(_Job job) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(job.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(
          job.probe.uploadableAsIs
              ? '${job.probe.summary} — ready to publish as it is'
              : '${job.probe.summary} — will be converted to mp4 first',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: job.title,
                decoration: const InputDecoration(labelText: 'Title'),
                onChanged: (v) => job.title = v,
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 100,
              child: TextFormField(
                initialValue: job.year,
                decoration: const InputDecoration(labelText: 'Year'),
                onChanged: (v) => job.year = v,
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: _working ? null : () => _pickPoster(job),
              icon: const Icon(Icons.image_outlined),
              label: Text(job.posterPath == null ? 'Poster' : 'Poster ✓'),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: (_working || !_config.ready || job.identifier != null)
                  ? null
                  : () => _run(job),
              child: Text(job.identifier == null ? 'Publish' : 'Published'),
            ),
          ],
        ),
        if (job.stage != 'Ready') ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: job.fraction),
          const SizedBox(height: 4),
          Text(
            '${job.stage}${job.detail.isEmpty ? '' : ' — ${job.detail}'}',
            style: TextStyle(
              color: job.failed
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
        ],
        const Divider(height: 24),
      ],
    ),
  );
}
