import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/social_manager_database.dart';
import '../models/platform.dart';
import '../models/post_status.dart';
import '../models/validation.dart';
import '../services/handoff.dart';
import '../services/media_store.dart';
import 'package:theye_ui/theme.dart';

/// Write once, aim at several platforms, and be told what will be refused
/// **before** anything is scheduled.
///
/// That last part is the whole reason this screen is not a text box. A PNG
/// bound for Instagram, a caption four hundred characters over TikTok's limit,
/// a video post with no video — every one of those is knowable while somebody
/// is sitting here typing, and none of them is recoverable at six in the
/// morning when the post was supposed to go out. The platforms answer late and
/// answer badly; this answers now.
class ComposerScreen extends StatefulWidget {
  const ComposerScreen({super.key});

  @override
  State<ComposerScreen> createState() => _ComposerScreenState();
}

class _ComposerScreenState extends State<ComposerScreen> {
  final _db = SocialDatabase.instance;
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _when = DateFormat('d MMM yyyy, HH:mm');

  List<Map<String, Object?>> _accounts = const [];
  List<Map<String, Object?>> _media = const [];
  final _policies = <Platform, PlatformPolicy>{};

  /// Which accounts this post is aimed at.
  final _selected = <int>{};

  /// Per-account caption overrides. Absent means "use the shared body", which
  /// is the common case and should not require typing the same thing twice.
  final _overrides = <int, TextEditingController>{};

  /// Media attached to the whole post, by media id.
  final _attached = <int>[];

  DateTime? _scheduledFor;
  int? _postId;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    for (final c in _overrides.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final accounts = await _db.channels();
    final media = await _db.mediaLibrary();
    for (final p in Platform.values) {
      _policies[p] = await _db.policyFor(p);
    }
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _media = media;
      _loading = false;
    });
  }

  // --------------------------------------------------------------- helpers

  Map<String, Object?>? _account(int id) {
    final match = _accounts.where((a) => a['id'] == id);
    return match.isEmpty ? null : match.first;
  }

  Platform _platformOf(int channelId) =>
      Platform.byId(_account(channelId)?['platform'] as String? ?? '') ??
      Platform.facebook;

  String _captionFor(int channelId) {
    final override = _overrides[channelId];
    if (override != null && override.text.trim().isNotEmpty) {
      return override.text;
    }
    return _body.text;
  }

  List<MediaFacts> get _mediaFacts => [
    for (final id in _attached)
      if (_media.where((m) => m['id'] == id).firstOrNull case final m?)
        (
          filename: (m['filename'] ?? '') as String,
          bytes: (m['bytes'] ?? 0) as int,
          width: (m['width'] ?? 0) as int,
          height: (m['height'] ?? 0) as int,
          isVideo: m['is_video'] == 1,
        ),
  ];

  /// Everything wrong with this post, per platform, right now.
  ///
  /// Recomputed on every keystroke rather than on save: a counter that only
  /// turns red when you press the button has told you at the wrong moment.
  Map<int, List<PostProblem>> get _problems {
    final out = <int, List<PostProblem>>{};
    for (final channelId in _selected) {
      final account = _account(channelId);
      if (account == null) continue;
      final platform = _platformOf(channelId);
      out[channelId] = PostValidator.check(
        policy: _policies[platform] ?? PlatformPolicy.forPlatform(platform),
        caption: _captionFor(channelId),
        media: _mediaFacts,
        scheduledFor: _scheduledFor,
        accountConnected: account['token_state'] == TokenState.connected.id,
        platformAudited: account['audited'] == 1,
      );
    }
    return out;
  }

  bool get _blocked =>
      _problems.values.any(PostValidator.blocks);

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // ----------------------------------------------------------------- media

  Future<void> _attach() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'mp4', 'mov'],
    );
    final path = picked?.files.single.path;
    if (path == null) return;

    final stored = await MediaStore.import(path);
    if (stored == null) {
      _say('That file is not something any of the four platforms will take.');
      return;
    }

    final file = File(stored);
    final name = stored.split(RegExp(r'[/\\]')).last;
    final id = await _db.addMedia(
      path: stored,
      filename: name,
      bytes: await file.length(),
      isVideo: MediaStore.isVideo(name),
    );
    setState(() => _attached.add(id));
    await _load();
  }

  // ------------------------------------------------------------- scheduling

  Future<void> _pickWhen() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledFor ?? now.add(const Duration(hours: 1)),
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _scheduledFor ?? now.add(const Duration(hours: 1)),
      ),
    );
    if (time == null) return;
    setState(() {
      _scheduledFor = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  /// Writes the post and its targets, and schedules them.
  ///
  /// Refuses while anything fatal stands. The refusal is the feature.
  Future<void> _schedule() async {
    if (_selected.isEmpty) {
      _say('Pick at least one account to post to.');
      return;
    }
    final when = _scheduledFor;
    if (when == null) {
      _say('Pick a time first.');
      return;
    }
    if (_blocked) {
      _say('Fix what is listed against each platform first.');
      return;
    }

    final postId = _postId ??
        await _db.createPost(title: _title.text, body: _body.text);
    _postId = postId;
    await _db.updatePost(postId, title: _title.text, body: _body.text);

    for (final mediaId in _attached) {
      await _db.attachMedia(postId: postId, mediaId: mediaId);
    }

    for (final channelId in _selected) {
      final targetId = await _db.addTarget(
        postId: postId,
        channelId: channelId,
        caption: _captionFor(channelId),
      );
      await _db.scheduleTarget(targetId, when);
    }

    if (!mounted) return;
    _say(
      '${_selected.length} target${_selected.length == 1 ? '' : 's'} scheduled '
      'for ${_when.format(when)}. They appear on the Queue.',
    );
    setState(() {
      _postId = null;
      _selected.clear();
      _attached.clear();
      _scheduledFor = null;
      _title.clear();
      _body.clear();
      for (final c in _overrides.values) {
        c.clear();
      }
    });
  }

  /// Phase one's publish: caption to the clipboard, platform's own composer
  /// named. Honest about being a hand-off rather than an integration.
  Future<void> _handoff(int channelId) async {
    final platform = _platformOf(channelId);
    await Handoff.copyCaption(_captionFor(channelId));
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Hand off to ${platform.label}',
        icon: Icons.open_in_new,
        width: 560,
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Handoff.instructionFor(platform),
                style: GlassLiquidTheme.bodyMedium.copyWith(
                  height: 1.5,
                  color: GlassLiquidTheme.textPrimary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _copyRow('Composer', Handoff.composerUrl(platform)),
              if (_attached.isNotEmpty)
                FutureBuilder<Directory>(
                  future: MediaStore.directory(),
                  builder: (context, snap) => snap.hasData
                      ? _copyRow('Media folder', snap.data!.path)
                      : const SizedBox.shrink(),
                ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(
                'Nothing has been published. This copies what you wrote and '
                'tells you where it goes — connected publishing arrives with '
                'the scheduling worker.',
                style: GlassLiquidTheme.caption.copyWith(
                  height: 1.4,
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
            ],
          ),
        ),
        actions: [
          GlassDialogButton(
            label: 'Done',
            primary: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _copyRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: GlassLiquidTheme.caption.copyWith(
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
        ),
        Expanded(
          child: SelectableText(
            value,
            style: GlassLiquidTheme.caption.copyWith(color: GlassLiquidTheme.textPrimary),
          ),
        ),
      ],
    ),
  );

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final problems = _problems;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.edit_note,
        title: 'Composer',
        pill: _selected.isEmpty
            ? null
            : '${_selected.length} target${_selected.length == 1 ? '' : 's'}',
        actions: [
          GlassActionButton(
            icon: Icons.attach_file,
            label: 'Attach media',
            onPressed: _attach,
          ),
          GlassActionButton(
            icon: Icons.schedule,
            label: _scheduledFor == null
                ? 'Pick a time'
                : _when.format(_scheduledFor!),
            onPressed: _pickWhen,
          ),
          GlassActionButton(
            icon: Icons.send,
            label: 'Schedule',
            onPressed: _schedule,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _accounts.isEmpty
          ? const GlassEmptyState(
              icon: Icons.link_off,
              title: 'No accounts connected',
              subtitle: 'Add one on Connections before writing a post.',
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: _write()),
                const SizedBox(width: GlassLiquidTheme.spacingMedium),
                Expanded(flex: 4, child: _perPlatform(problems)),
              ],
            ),
    );
  }

  Widget _write() {
    return ListView(
      children: [
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: _title,
                labelText: 'Title (yours — never published)',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: _body,
                labelText: 'Caption',
                maxLines: 8,
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Post to',
                style: GlassLiquidTheme.bodyLarge.copyWith(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              for (final a in _accounts)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: _selected.contains(a['id']),
                  title: Text(
                    '${Platform.byId(a['platform'] as String)?.label ?? ''}'
                    '  ·  ${a['handle']}',
                    style: TextStyle(color: GlassLiquidTheme.textPrimary, fontSize: 13),
                  ),
                  subtitle: a['token_state'] == TokenState.connected.id
                      ? null
                      : Text(
                          'connection ${a['token_state']}',
                          style: TextStyle(
                            color: GlassLiquidTheme.accentOrange,
                            fontSize: 11,
                          ),
                        ),
                  onChanged: (on) => setState(() {
                    final id = a['id'] as int;
                    if (on == true) {
                      _selected.add(id);
                      _overrides.putIfAbsent(id, TextEditingController.new);
                    } else {
                      _selected.remove(id);
                    }
                  }),
                ),
            ],
          ),
        ),
        if (_attached.isNotEmpty) ...[
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Attached',
                  style: GlassLiquidTheme.bodyLarge.copyWith(
                    color: GlassLiquidTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                for (final facts in _mediaFacts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Icon(
                          facts.isVideo
                              ? Icons.movie_outlined
                              : Icons.image_outlined,
                          size: 15,
                          color: GlassLiquidTheme.textTertiary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            facts.filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: GlassLiquidTheme.textPrimary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Text(
                          '${(facts.bytes / (1024 * 1024)).toStringAsFixed(1)}MB',
                          style: GlassLiquidTheme.caption.copyWith(
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// One card per selected account: its own caption, its own counter, and its
  /// own list of what will be refused.
  Widget _perPlatform(Map<int, List<PostProblem>> problems) {
    if (_selected.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.tune,
        title: 'Pick where this is going',
        subtitle: 'Each platform gets its own caption and its own checks.',
      );
    }

    return ListView(
      children: [
        for (final channelId in _selected)
          if (_account(channelId) case final account?)
            Padding(
              padding: const EdgeInsets.only(
                bottom: GlassLiquidTheme.spacingMedium,
              ),
              child: _platformCard(
                account,
                problems[channelId] ?? const [],
              ),
            ),
      ],
    );
  }

  Widget _platformCard(
    Map<String, Object?> account,
    List<PostProblem> problems,
  ) {
    final channelId = account['id'] as int;
    final platform = _platformOf(channelId);
    final policy =
        _policies[platform] ?? PlatformPolicy.forPlatform(platform);
    final caption = _captionFor(channelId);
    final length = caption.runes.length;
    final over = length > policy.captionLimit;

    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${platform.label}  ·  ${account['handle']}',
                  style: GlassLiquidTheme.bodyLarge.copyWith(
                    color: GlassLiquidTheme.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '$length / ${policy.captionLimit}',
                style: GlassLiquidTheme.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: over
                      ? GlassLiquidTheme.accentRed
                      : GlassLiquidTheme.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          GlassInputField(
            controller: _overrides.putIfAbsent(
              channelId,
              TextEditingController.new,
            ),
            labelText: 'Caption for ${platform.label} (blank uses the shared one)',
            maxLines: 4,
            onChanged: (_) => setState(() {}),
          ),
          if (problems.isNotEmpty) ...[
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            for (final problem in problems)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      problem.fatal
                          ? Icons.block
                          : Icons.info_outline,
                      size: 14,
                      color: problem.fatal
                          ? GlassLiquidTheme.accentRed
                          : GlassLiquidTheme.accentOrange,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        problem.message,
                        style: GlassLiquidTheme.caption.copyWith(
                          height: 1.35,
                          color: problem.fatal
                              ? GlassLiquidTheme.accentRed
                              : GlassLiquidTheme.accentOrange,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          Row(
            children: [
              if (problems.isEmpty)
                Text(
                  'Ready',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentGreen,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              const Spacer(),
              GlassActionButton(
                icon: Icons.content_copy,
                label: 'Copy & open',
                onPressed: () => _handoff(channelId),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
